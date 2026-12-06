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

    public static Project Project(params Track[] tracks) => new() { Name = "Test", Tracks = [.. tracks] };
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
        var project = Fixture.Project(track);
        var output = store.Prepare(track, project, destination);

        Assert.Equal("Échos - One" + Path.GetExtension(file), Path.GetFileName(output));
        var reopened = store.Inspect(output);
        foreach (var (field, value) in track.Edits) Assert.Equal(value, reopened.Original[field]);
        Assert.Equal(track.CoverOverride, reopened.OriginalCover);
        Assert.Equal(Tags.PayloadSignature(Fixture.Path(file)), Tags.PayloadSignature(output));
        Assert.Equal(track.Digest, MediaStore.Hash(Fixture.Path(file)));

        // A second pass clears a tag and the cover, and gets its own name.
        reopened.Edits = new() { [Field.Genre] = "" };
        reopened.CoverOverride = "";
        var second = store.Prepare(reopened, Fixture.Project(reopened), destination);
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
        var project = Fixture.Project(track);
        var bad = Assert.Throws<PressException>(() => store.Prepare(track, project, Path.Combine(store.Root, "Out")));
        Assert.Contains("Track number", bad.Message);
        track.Edits.Remove(Field.Track);
        File.AppendAllText(copy, "changed");
        var changed = Assert.Throws<PressException>(() => store.Prepare(track, project, Path.Combine(store.Root, "Out")));
        Assert.Contains("Source changed", changed.Message);
        Assert.Empty(Directory.GetFileSystemEntries(Path.Combine(store.Root, "Out")));
    }

    [Fact]
    public async Task WorkspaceAndHistoryReload()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "silence.mp3");
        var library = Library.Empty();
        library.Project.Tracks.Add(track);
        store.SaveLibrary(library);
        var loaded = new MediaStore(store.Root).LoadLibrary();
        var reloaded = Assert.Single(loaded.Project.Tracks);
        Assert.Equal(track.Id, reloaded.Id);
        Assert.Equal("Échos / One", loaded.Project.Value(Field.Title, reloaded));
        Assert.Equal(track.CoverOverride, loaded.Project.Cover(reloaded));

        // A workspace in another format (such as the Mac app's) is refused, not overwritten.
        var foreign = new MediaStore(Path.Combine(store.Root, "Foreign"));
        Directory.CreateDirectory(foreign.Root);
        File.WriteAllText(foreign.WorkspaceFile, "{\"projects\":[]}");
        Assert.Throws<PressException>(() => foreign.LoadLibrary());
        Assert.DoesNotContain("Application Support/LocalPress" + Path.DirectorySeparatorChar, MediaStore.DefaultRoot + Path.DirectorySeparatorChar);

        var receipt = await store.Deliver(track, loaded.Project, Destination.Folder, Path.Combine(store.Root, "Out"));
        Assert.Equal(DeliveryState.Exported, receipt.State);
        var history = Assert.Single(store.History());
        Assert.Equal(receipt.File, history.File);
        Assert.Equal(loaded.Project.Id, history.ProjectId);
    }

    [Fact]
    public void FirstReleaseWorkspacesBecomeAProject()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "silence.mp3");
        Directory.CreateDirectory(store.Root);
        File.WriteAllBytes(store.WorkspaceFile, System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(new[] { track }, MediaStore.JsonOptions));
        var library = store.LoadLibrary();
        Assert.Equal(track.Id, Assert.Single(library.Project.Tracks).Id);
        Assert.Equal(library.Projects[0].Id, library.Current);
    }

    [Theory]
    [InlineData("silence.mp3")]
    [InlineData("no-tags.m4a")]
    public void EveryMacFieldRoundTrips(string file)
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = store.Inspect(Fixture.Path(file));
        track.Edits = new()
        {
            [Field.Title] = "Title", [Field.Producer] = "A Producer", [Field.Featured] = "Guest One; Guest Two",
            [Field.Compilation] = "1", [Field.SortTitle] = "Title, The", [Field.SortArtist] = "Artist, An",
            [Field.SortAlbum] = "Album, An", [Field.Bpm] = "120", [Field.Composer] = "Writer",
        };
        var output = store.Prepare(track, Fixture.Project(track), Path.Combine(store.Root, "Out"));
        var tags = Tags.Read(output);
        foreach (var (field, value) in track.Edits) Assert.Equal(value, tags.GetValueOrDefault(field));

        var cleared = store.Inspect(output);
        cleared.Edits = new() { [Field.Producer] = "", [Field.Compilation] = "" };
        var second = Tags.Read(store.Prepare(cleared, Fixture.Project(cleared), Path.Combine(store.Root, "Out")));
        Assert.False(second.ContainsKey(Field.Producer));
        Assert.False(second.ContainsKey(Field.Compilation));
        Assert.Equal("Guest One; Guest Two", second[Field.Featured]);
    }
}

public class CollectionTests
{
    static Track Track(string title, string album = "", string artist = "Artist") => new()
    {
        Source = $"/music/{title}.mp3", Digest = title,
        Original = new() { [Field.Title] = title, [Field.Album] = album, [Field.Artist] = artist },
    };

    [Fact]
    public void CollectionsShareValuesUntilATrackOverridesThem()
    {
        var a = Track("A", "Old");
        var b = Track("B", "Old");
        var project = Fixture.Project(a, b);
        var release = new Release { Name = "New Album", Kind = ReleaseKind.Album };
        release.Shared[Field.Album] = "New Album";
        project.Releases.Add(release);
        // As Create Collection does: defaults come from the tracks being grouped.
        project.InitializeDefaults(release.Id, [a, b], includeAlbum: false);
        project.AddTracks(new HashSet<Guid> { a.Id, b.Id }, release);

        Assert.Equal("New Album", project.Value(Field.Album, a));
        Assert.Equal("Artist", release.Shared[Field.Artist]);
        Assert.Equal("New Album", project.Patch(b)[Field.Album]);
        b.Edits[Field.Album] = "Bonus";
        Assert.Equal("Bonus", project.Value(Field.Album, b));
        Assert.Equal("New Album", project.Value(Field.Album, a));

        project.Number(new HashSet<Guid> { a.Id, b.Id });
        Assert.Equal("1/2", project.Value(Field.Track, a));
        Assert.Equal("2/2", project.Value(Field.Track, b));

        foreach (var t in project.Tracks) t.ReleaseId = null;
        project.PruneReleases();
        Assert.Empty(project.Releases);
        Assert.Equal("Old", project.Value(Field.Album, a));
    }

    [Fact]
    public void JoiningACollectionCanKeepTheTracksOwnAlbum()
    {
        var a = Track("A", "Mine");
        var b = Track("B", "Theirs");
        var project = Fixture.Project(a, b);
        var release = new Release { Name = "Theirs", Kind = ReleaseKind.Album };
        project.Releases.Add(release);
        project.AddTracks(new HashSet<Guid> { b.Id }, release);
        project.AddTracks(new HashSet<Guid> { a.Id }, release, applyAlbum: false);
        Assert.Equal("Mine", project.Value(Field.Album, a));
        Assert.Equal(release.Id, a.ReleaseId);

        // Undo snapshots are deep copies.
        var snapshot = new Library { Projects = [project], Current = project.Id }.Copy();
        a.Edits[Field.Album] = "Changed";
        Assert.Equal("Mine", snapshot.Project.Value(Field.Album, snapshot.Project.Tracks[0]));
    }

    [Fact]
    public void ReviewFindsMissingDetailsAndRepeatedNumbers()
    {
        var a = Track("A", "Album");
        var b = Track("B", "Album");
        a.Original[Field.Track] = "1";
        b.Original[Field.Track] = "1";
        var c = Track("C", "Single");
        c.Original[Field.AlbumArtist] = "Artist";
        var project = Fixture.Project(a, b, c);
        var issues = Review.Issues(project, project.Tracks).ToDictionary(i => i.Title, i => i.Tracks);
        Assert.Equal(3, issues["Missing artwork"].Count);
        Assert.Equal(new HashSet<Guid> { a.Id, b.Id }, issues["Missing album artist"]);
        Assert.Equal(2, issues["Repeated track number on the same disc"].Count);

        var copy = Track("A again", "Elsewhere");
        copy.Digest = a.Digest;
        var other = Track("D");
        project.Tracks.AddRange([copy, other]);
        Assert.Equal(new HashSet<Guid> { a.Id, copy.Id }, Review.Duplicates(project));
    }

    [Fact]
    public void SortingFollowsTheChosenOrder()
    {
        var a = Track("Track 10");
        var b = Track("track 2");
        a.Duration = 5;
        b.Duration = 50;
        var project = Fixture.Project(a, b);
        Assert.Equal([b, a], project.Tracks.Sorted(TrackSort.TitleAscending, project));
        Assert.Equal([b, a], project.Tracks.Sorted(TrackSort.Longest, project));
        Assert.Equal([a, b], project.Tracks.Sorted(TrackSort.Workspace, project));
    }
}

public class ToolTests
{
    [Fact]
    public void FilenamesBecomeTags()
    {
        var tags = FilenamePattern.NumberedArtist.Tags("C:/Music/03 - Nils - Says - Hello.mp3")!;
        Assert.Equal("3", tags[Field.Track]);
        Assert.Equal("Nils", tags[Field.Artist]);
        Assert.Equal("Says - Hello", tags[Field.Title]);
        Assert.Null(FilenamePattern.Numbered.Tags("Intro.mp3"));
        Assert.Equal("Intro", FilenamePattern.Title.Tags("Intro.mp3")![Field.Title]);
    }

    [Fact]
    public void TrimRangesParseAndFormat()
    {
        var ranges = ClipRange.Parse("0:05-0:30, 1:00:00-1:00:02.5");
        Assert.Equal(new ClipRange(5, 30), ranges[0]);
        Assert.Equal(new ClipRange(3600, 3602.5), ranges[1]);
        Assert.Equal("0:05.0-0:30.0", ClipRange.Text([ranges[0]]));
        Assert.Equal(ranges[0], ClipRange.Parse(ClipRange.Text([ranges[0]]))[0]);
        Assert.Empty(ClipRange.Parse("  "));
        Assert.Throws<PressException>(() => ClipRange.Parse("0:30-0:05"));
        Assert.Throws<PressException>(() => ClipRange.Parse("0:75-1:00"));
        Assert.Throws<PressException>(() => ClipRange.Parse("5"));
    }

    [Fact]
    public void MusicBrainzResultsBecomeOneRowPerRelease()
    {
        const string json = """
        {"recordings":[{"id":"r1","title":"Song","artist-credit":[{"name":"A","joinphrase":" & "},{"artist":{"name":"B"}}],
          "releases":[{"id":"0c5c8a59-7e5e-4a5b-9b52-8f4b2a1e2d11","title":"Album","date":"2019-05-03","country":"NZ",
            "artist-credit":[{"name":"A"}]},{"title":"No ID"}]},
         {"id":"r2","title":"Bare"}]}
        """;
        var hits = Catalog.Hits(json);
        Assert.Equal(3, hits.Count);
        Assert.Equal("A & B", hits[0].Value(Field.Artist));
        Assert.Equal("2019", hits[0].Value(Field.Date));
        Assert.Equal("NZ", hits[0].Country);
        Assert.NotNull(hits[0].ReleaseId);
        Assert.Null(hits[1].ReleaseId);
        Assert.Equal("Bare", hits[2].Value(Field.Title));

        var changes = Catalog.Changes(new Dictionary<Field, string> { [Field.Title] = "Song", [Field.Album] = "Old" }, hits[0],
            new HashSet<Field> { Field.Title, Field.Album });
        Assert.Equal(ChangeKind.Same, changes.Single(c => c.Field == Field.Title).Kind);
        Assert.Equal(ChangeKind.Changed, changes.Single(c => c.Field == Field.Album).Kind);
        Assert.Equal(ChangeKind.Skipped, changes.Single(c => c.Field == Field.Artist).Kind);
        Assert.Contains("%22Song%22", Catalog.SearchUri("Song", "").AbsoluteUri);
        Assert.StartsWith("LocalPress/0.9.0", Catalog.UserAgent("0.9.0"));
    }

    [Fact]
    public void FinishedConversionsAreOfferedForReuse()
    {
        using var temp = new TemporaryStore();
        Directory.CreateDirectory(temp.Store.Root);
        var output = Path.Combine(temp.Store.Root, "song.mp3");
        File.Copy(Fixture.Path("silence.mp3"), output);
        var done = new ConversionJob { Link = "https://example.com/v", Format = "MP3", Quality = "320 kbps", Folder = temp.Store.Root, Output = output, Stage = JobStage.Finished };
        var again = new ConversionJob { Link = "https://example.com/v", Format = "M4A", Quality = "256 kbps AAC", Folder = temp.Store.Root };
        var flac = new ConversionJob { Link = "https://example.com/v", Format = "FLAC", Quality = "Lossless", Folder = temp.Store.Root, ExactFormat = true };
        var clip = new ConversionJob { Link = "https://example.com/v", Format = "MP3", Quality = "320 kbps", Folder = temp.Store.Root, Clip = new(1, 2) };
        Assert.Same(done, again.Reusable([done, again]));
        Assert.Null(flac.Reusable([done, flac]));
        Assert.Null(clip.Reusable([done, clip]));

        var stuck = new ConversionJob { Link = "x", Format = "MP3", Quality = "320 kbps", Folder = "", Stage = JobStage.Converting };
        ConversionJournal.Save(temp.Store, [done, stuck]);
        var loaded = ConversionJournal.Load(temp.Store);
        Assert.Equal(JobStage.Failed, loaded[1].Stage);
        Assert.Equal(new ClipRange(1, 2), System.Text.Json.JsonSerializer.Deserialize<ConversionJob>(
            System.Text.Json.JsonSerializer.Serialize(clip))!.Clip);
    }
}

public class AppleMusicTests
{
    [Fact]
    public void TheWatchFolderIsFoundInsideTheMediaFolder()
    {
        using var temp = new TemporaryStore();
        var music = Path.Combine(temp.Store.Root, "Music");
        Assert.Null(AppleMusic.FindWatchFolder(music));
        var custom = Path.Combine(music, "Elsewhere", "Media", "Automatically Add to Apple Music");
        Directory.CreateDirectory(custom);
        Assert.Equal(custom, AppleMusic.FindWatchFolder(music));
        var standard = Path.Combine(music, "iTunes", "iTunes Media", "Automatically Add to iTunes");
        Directory.CreateDirectory(standard);
        Assert.Equal(standard, AppleMusic.FindWatchFolder(music));
        Assert.True(AppleMusic.IsWatchFolder(standard));
    }

    [Fact]
    public async Task VerifiedCopiesAreHandedToAppleMusic()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var watch = Path.Combine(store.Root, "Media", "Automatically Add to Apple Music");
        Directory.CreateDirectory(watch);
        var track = Fixture.Edited(store, "no-tags.m4a");
        var project = Fixture.Project(track);

        // Nobody empties the folder: the copy waits there, verified, and nothing else is left behind.
        var waiting = await store.Deliver(track, project, Destination.AppleMusic, watch, watch: TimeSpan.FromMilliseconds(600));
        Assert.Equal(DeliveryState.Waiting, waiting.State);
        var handed = Assert.Single(Directory.GetFiles(watch));
        Assert.Equal("Échos - One.m4a", Path.GetFileName(handed));
        Assert.Equal("Échos / One", Tags.Read(handed)[Field.Title]);
        Assert.Equal(new[] { watch }, Directory.GetFileSystemEntries(Path.GetDirectoryName(watch)!));

        // Apple Music takes the next one.
        var importer = Task.Run(async () =>
        {
            while (Directory.GetFiles(watch).Length < 2) await Task.Delay(50);
            foreach (var file in Directory.GetFiles(watch).Where(f => f != handed)) File.Delete(file);
        });
        var imported = await store.Deliver(track, project, Destination.AppleMusic, watch, watch: TimeSpan.FromSeconds(10));
        await importer;
        Assert.Equal(DeliveryState.Imported, imported.State);

        // A rejected file is reported.
        var rejecter = Task.Run(async () =>
        {
            while (Directory.GetFiles(watch).Length < 2) await Task.Delay(50);
            Directory.CreateDirectory(Path.Combine(watch, "Not Added"));
            foreach (var file in Directory.GetFiles(watch).Where(f => f != handed))
                File.Move(file, Path.Combine(watch, "Not Added", Path.GetFileName(file)));
        });
        var rejected = await store.Deliver(track, project, Destination.AppleMusic, watch, watch: TimeSpan.FromSeconds(10));
        await rejecter;
        Assert.Equal(DeliveryState.Failed, rejected.State);
        Assert.Contains("Not Added", rejected.Detail);

        var missing = await store.Deliver(track, project, Destination.AppleMusic, Path.Combine(store.Root, "nowhere"));
        Assert.Equal(DeliveryState.Failed, missing.State);
        Assert.Contains("Settings", missing.Detail);
    }
}

public class SpotifyTests
{
    [Fact]
    public async Task Mp3TracksAreCopiedWithoutEncoding()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "silence.mp3");
        var receipt = await store.Deliver(track, Fixture.Project(track), Destination.Spotify, Path.Combine(store.Root, "Spotify"),
            (_, _) => throw new Exception("MP3 tracks must not be re-encoded"));
        Assert.Equal(DeliveryState.Exported, receipt.State);
        Assert.Equal(Tags.PayloadSignature(track.Source), Tags.PayloadSignature(receipt.File!));
    }

    [SkippableTheory]
    [InlineData("no-tags.m4a")]
    [InlineData("empty_alac.m4a")]
    public async Task AacAndLosslessBecomeTaggedMp3(string file)
    {
        Skip.If(Fixture.FFmpeg is null, "No FFmpeg build is available; run Scripts/package.sh or set LOCALPRESS_FFMPEG.");
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, file);
        var folder = Path.Combine(store.Root, "Spotify");
        var receipt = await store.Deliver(track, Fixture.Project(track), Destination.Spotify, folder, Spotify.Encoder(Fixture.FFmpeg!));
        Assert.True(receipt.State == DeliveryState.Exported, receipt.Detail);
        Assert.EndsWith(".mp3", receipt.File);
        var reopened = store.Inspect(receipt.File!);
        foreach (var (field, value) in track.Edits) Assert.Equal(value, reopened.Original[field]);
        Assert.Equal(track.CoverOverride, reopened.OriginalCover);
        Assert.InRange(reopened.Duration, track.Duration - 0.25, track.Duration + 0.25);
        Assert.Equal(new[] { receipt.File! }, Directory.GetFileSystemEntries(folder));
    }

    [Fact]
    public async Task AnEncodeThatChangesTheLengthIsRejected()
    {
        using var temp = new TemporaryStore();
        var store = temp.Store;
        var track = Fixture.Edited(store, "no-tags.m4a");
        var folder = Path.Combine(store.Root, "Spotify");
        var receipt = await store.Deliver(track, Fixture.Project(track), Destination.Spotify, folder,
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
    public async Task TheBundledLinkDownloaderIsUsedUntilAnUpdateArrives()
    {
        var engine = Find();
        Skip.If(engine is null, "No converter engine; set LOCALPRESS_ENGINE.");
        using var temp = new TemporaryStore();
        engine!.DownloaderFolder = temp.Store.Downloader;
        var (version, updated) = await engine.DownloaderVersion();
        Assert.Matches(@"^\d{4}\.\d{2}\.\d{2}", version);
        Assert.False(updated);
    }

    [SkippableFact]
    public async Task RangesBecomeSeparateClips()
    {
        var engine = Find();
        Skip.If(engine is null, "No converter engine; set LOCALPRESS_ENGINE.");
        using var temp = new TemporaryStore();
        var folder = Path.Combine(temp.Store.Root, "Converted");
        var (file, _) = await engine!.Convert(Fixture.Path("no-tags.m4a"), "MP3", "320 kbps", folder, (_, _) => { },
            CancellationToken.None, new ClipRange(0.5, 2));
        Assert.InRange(temp.Store.Inspect(file).Duration, 1.3, 1.7);
    }

    [SkippableFact]
    public async Task WaveformsAreDrawnFromAnyFormat()
    {
        Skip.If(Fixture.FFmpeg is null, "No FFmpeg build is available.");
        var waveform = await Waveform.Load(Fixture.FFmpeg!, Fixture.Path("no-tags.m4a"), buckets: 200);
        Assert.InRange(waveform.Duration, 3.4, 3.9);
        Assert.InRange(waveform.Peaks.Length, 150, 200);
        Assert.All(waveform.Peaks, p => Assert.InRange(p, 0f, 1f));
        await Assert.ThrowsAsync<PressException>(() => Waveform.Load(Fixture.FFmpeg!, Fixture.Path("missing.flac")));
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
