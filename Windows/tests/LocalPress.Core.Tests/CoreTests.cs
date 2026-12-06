using LocalPress.Core;

namespace LocalPress.Core.Tests;

public sealed class TemporaryStore : IDisposable
{
    public MediaStore Store { get; } = new(Path.Combine(Path.GetTempPath(), "localpress-" + Guid.NewGuid().ToString("N")));
    public void Dispose() { try { Directory.Delete(Store.Root, recursive: true); } catch (DirectoryNotFoundException) { } }
}

public static class Fixture
{
    public static string Path(string name) => System.IO.Path.Combine(AppContext.BaseDirectory, "Fixtures", name);

    public static readonly byte[] Png = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jXioAAAAASUVORK5CYII=");

    /// The FFmpeg that the Mac packaging step cached, or LOCALPRESS_FFMPEG.
    public static string? FFmpeg
    {
        get
        {
            if (Environment.GetEnvironmentVariable("LOCALPRESS_FFMPEG") is { Length: > 0 } env && File.Exists(env)) return env;
            var dir = new DirectoryInfo(AppContext.BaseDirectory);
            while (dir is not null && !File.Exists(System.IO.Path.Combine(dir.FullName, "Package.swift"))) dir = dir.Parent;
            var engine = dir is null ? null : System.IO.Path.Combine(dir.FullName, ".build", "engine");
            if (engine is null || !Directory.Exists(engine)) return null;
            return Directory.EnumerateDirectories(engine, "packages-*")
                .Select(p => System.IO.Path.Combine(p, "imageio_ffmpeg", "binaries"))
                .Where(Directory.Exists)
                .SelectMany(b => Directory.EnumerateFiles(b, "ffmpeg-*")).FirstOrDefault();
        }
    }

    public static Track Edited(MediaStore store, string file)
    {
        var track = store.Inspect(Path(file));
        track.Edits = new()
        {
            [Field.Title] = "Échos / One", [Field.Artist] = "LocalPress", [Field.Album] = "Local Files",
            [Field.AlbumArtist] = "Artist", [Field.Track] = "2/3", [Field.Disc] = "1/2", [Field.Date] = "2026",
            [Field.Genre] = "Ambient", [Field.Comment] = "Keep this",
        };
        track.CoverOverride = store.StoreImage(Png);
        return track;
    }
}

public class CoreTests
{
    [Theory]
    [InlineData("silence.mp3")]
    [InlineData("empty_alac.m4a")]
    [InlineData("no-tags.m4a")]
    public void TagsArtworkAndAudioRoundTrip(string file)
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, file);
        var destination = Path.Combine(store.Root, "Out");
        var output = store.Prepare(track, destination);

        Assert.Equal("Échos - One" + Path.GetExtension(file), Path.GetFileName(output));
        var reopened = store.Inspect(output);
        foreach (var (field, value) in track.Edits) Assert.Equal(value, reopened.Original[field]);
        Assert.Equal(track.CoverOverride, reopened.OriginalCover);
        Assert.Equal(Tags.PayloadSignature(Fixture.Path(file)), Tags.PayloadSignature(output));
        Assert.Equal(track.Digest, MediaStore.Hash(Fixture.Path(file)));

        // A second pass clears a tag and the cover, and gets its own name.
        reopened.Edits = new() { [Field.Genre] = "" };
        reopened.CoverOverride = "";
        var second = store.Prepare(reopened, destination);
        Assert.NotEqual(output, second);
        var result = store.Inspect(second);
        Assert.False(result.Original.ContainsKey(Field.Genre));
        Assert.Equal("Keep this", result.Original[Field.Comment]);
        Assert.Null(result.OriginalCover);
        Assert.Equal(2, Directory.GetFiles(destination).Length);
        Assert.Empty(Directory.GetDirectories(destination));
    }

    [Fact]
    public void ChangedSourceAndBadNumbersAreRejected()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var copy = Path.Combine(store.Root, "copy.mp3");
        Directory.CreateDirectory(store.Root);
        File.Copy(Fixture.Path("silence.mp3"), copy);
        var track = store.Inspect(copy);
        track.Edits[Field.Track] = "0";
        var bad = Assert.Throws<PressException>(() => store.Prepare(track, Path.Combine(store.Root, "Out")));
        Assert.Contains("Track number", bad.Message);
        track.Edits.Remove(Field.Track);
        File.AppendAllText(copy, "changed");
        var changed = Assert.Throws<PressException>(() => store.Prepare(track, Path.Combine(store.Root, "Out")));
        Assert.Contains("Source changed", changed.Message);
        Assert.Empty(Directory.GetFileSystemEntries(Path.Combine(store.Root, "Out")));
    }

    [Fact]
    public void WorkspaceAndHistoryReload()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "silence.mp3");
        store.SaveTracks([track]);
        var loaded = Assert.Single(new MediaStore(store.Root).LoadTracks());
        Assert.Equal(track.Id, loaded.Id);
        Assert.Equal("Échos / One", loaded.Value(Field.Title));
        Assert.Equal(track.CoverOverride, loaded.Cover);

        var receipt = store.Deliver(track, Path.Combine(store.Root, "Out"), forSpotify: false);
        Assert.Equal(DeliveryState.Exported, receipt.State);
        var history = Assert.Single(store.History());
        Assert.Equal(receipt.File, history.File);
    }
}

public class SpotifyTests
{
    [Fact]
    public void Mp3TracksAreCopiedWithoutEncoding()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "silence.mp3");
        var receipt = store.Deliver(track, Path.Combine(store.Root, "Spotify"), forSpotify: true,
            (_, _) => throw new Exception("MP3 tracks must not be re-encoded"));
        Assert.Equal(DeliveryState.Exported, receipt.State);
        Assert.Equal(Tags.PayloadSignature(track.Source), Tags.PayloadSignature(receipt.File!));
    }

    [SkippableTheory]
    [InlineData("no-tags.m4a")]
    [InlineData("empty_alac.m4a")]
    public void AacAndLosslessBecomeTaggedMp3(string file)
    {
        Skip.If(Fixture.FFmpeg is null, "No FFmpeg build is available; run Scripts/package.sh or set LOCALPRESS_FFMPEG.");
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, file);
        var folder = Path.Combine(store.Root, "Spotify");
        var receipt = store.Deliver(track, folder, forSpotify: true, Spotify.Encoder(Fixture.FFmpeg!));
        Assert.True(receipt.State == DeliveryState.Exported, receipt.Detail);
        Assert.EndsWith(".mp3", receipt.File);
        var reopened = store.Inspect(receipt.File!);
        foreach (var (field, value) in track.Edits) Assert.Equal(value, reopened.Original[field]);
        Assert.Equal(track.CoverOverride, reopened.OriginalCover);
        Assert.InRange(reopened.Duration, track.Duration - 0.25, track.Duration + 0.25);
        Assert.Equal(new[] { receipt.File! }, Directory.GetFileSystemEntries(folder));
    }

    [Fact]
    public void AnEncodeThatChangesTheLengthIsRejected()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "no-tags.m4a");
        var folder = Path.Combine(store.Root, "Spotify");
        var receipt = store.Deliver(track, folder, forSpotify: true,
            (_, output) => File.Copy(Fixture.Path("silence.mp3"), output));
        Assert.Equal(DeliveryState.Failed, receipt.State);
        Assert.Contains("runs", receipt.Detail);
        Assert.Empty(Directory.GetFileSystemEntries(folder));
    }

    [Fact]
    public void EncoderKeepsMp3SampleRates()
    {
        Assert.DoesNotContain("-ar", Spotify.EncoderArguments("in.m4a", "out.mp3", 44100));
        Assert.Contains("48000", Spotify.EncoderArguments("in.m4a", "out.mp3", 96000));
        Assert.Contains("44100", Spotify.EncoderArguments("in.m4a", "out.mp3", 88200));
    }
}

public class EngineTests
{
    /// LOCALPRESS_ENGINE, or the engine inside the packaged Mac app while developing on a Mac.
    static Engine? Find()
    {
        if (Engine.Locate() is { } engine) return engine;
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "Package.swift"))) dir = dir.Parent;
        var mac = dir is null ? null : Path.Combine(dir.FullName, "dist", "LocalPress.app", "Contents", "Resources", "MediaPress");
        return mac is not null && File.Exists(Path.Combine(mac, "converter.py")) ? new Engine(mac) : null;
    }

    [SkippableFact]
    public async Task ConverterTurnsALocalFileIntoATaggedMp3()
    {
        var engine = Find();
        Skip.If(engine is null, "No converter engine; set LOCALPRESS_ENGINE.");
        using var temp = new TemporaryStore();
        var folder = Path.Combine(temp.Store.Root, "Converted");
        var stages = new List<string>();
        var (file, _) = await engine!.Convert(Fixture.Path("no-tags.m4a"), "MP3", "320 kbps", folder,
            (stage, _) => stages.Add(stage), CancellationToken.None);
        Assert.Equal("no-tags.mp3", Path.GetFileName(file));
        Assert.Contains("Creating MP3", stages);
        var track = temp.Store.Inspect(file);
        Assert.InRange(track.Duration, 3.4, 3.9);
        Assert.Equal([Path.GetFileName(file)], Directory.GetFileSystemEntries(folder).Select(Path.GetFileName));
        Assert.Contains("MP3", engine.Presets().Select(p => p.Name));
    }

    [SkippableFact]
    public async Task ConverterErrorsComeBackAsMessages()
    {
        var engine = Find();
        Skip.If(engine is null, "No converter engine; set LOCALPRESS_ENGINE.");
        using var temp = new TemporaryStore();
        var error = await Assert.ThrowsAsync<PressException>(() => engine!.Convert("not a link", "MP3", "320 kbps",
            Path.Combine(temp.Store.Root, "Converted"), (_, _) => { }, CancellationToken.None));
        Assert.Contains("https://", error.Message);
    }
}
