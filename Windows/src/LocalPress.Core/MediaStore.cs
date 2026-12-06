// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace LocalPress.Core;

/// Workspace data: the track list, stored artwork and delivery history. Original files are never written to.
public sealed class MediaStore(string root)
{
    public string Root { get; } = root;
    public string Covers => Path.Combine(Root, "Artwork");
    public string HistoryDirectory => Path.Combine(Root, "History");
    public string WorkspaceFile => Path.Combine(Root, "workspace.json");

    public static string DefaultRoot => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "LocalPress");

    internal static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    public string CoverPath(string key) => Path.Combine(Covers, key);

    public static string Hash(string path)
    {
        using var stream = File.OpenRead(path);
        return Convert.ToHexStringLower(SHA256.HashData(stream));
    }

    /// Store a JPEG or PNG under its content hash and return the key.
    public string StoreImage(byte[] data)
    {
        if (data.Length > 32 * 1024 * 1024 || !(Artwork.IsJpeg(data) || Artwork.IsPng(data)))
            throw new PressException("Choose a JPEG or PNG image up to 32 MB.");
        var key = Convert.ToHexStringLower(SHA256.HashData(data)) + (Artwork.IsPng(data) ? ".png" : ".jpg");
        Directory.CreateDirectory(Covers);
        var file = CoverPath(key);
        if (!File.Exists(file)) AtomicWrite(file, data);
        return key;
    }

    public Track Inspect(string source)
    {
        source = Path.GetFullPath(source);
        if (!Tags.Formats.Contains(Path.GetExtension(source).ToLowerInvariant()))
            throw new PressException("Unsupported format. Choose MP3, AAC in M4A, or Apple Lossless in M4A.");
        double duration;
        Dictionary<Field, string> tags;
        byte[]? cover;
        try
        {
            duration = Tags.Duration(source);
            tags = Tags.Read(source);
            cover = Tags.ReadCover(source);
        }
        catch (Exception e) when (e is not PressException)
        {
            throw new PressException("Invalid or unsupported audio stream.");
        }
        if (duration <= 0) throw new PressException("The audio has no readable frames.");
        string? coverKey = null;
        if (cover is not null && (Artwork.IsJpeg(cover) || Artwork.IsPng(cover))) coverKey = StoreImage(cover);
        return new Track
        {
            Source = source, Digest = Hash(source), Duration = duration,
            Bytes = new FileInfo(source).Length, Original = tags, OriginalCover = coverKey,
        };
    }

    /// Publish a verified copy with the track's edits. A failed write can only affect a private staging folder.
    public string Prepare(Track track, string destination)
    {
        if (Fields.Validate(track.Patch).FirstOrDefault() is { } issue) throw new PressException(issue);
        Directory.CreateDirectory(destination);
        var free = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(destination))!).AvailableFreeSpace;
        if (free < track.Bytes + 40L * 1024 * 1024) throw new PressException("There is insufficient free storage for a prepared copy.");
        var staging = Path.Combine(destination, ".localpress-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(staging);
        try
        {
            var ext = Path.GetExtension(track.Source).ToLowerInvariant();
            var copy = Path.Combine(staging, "working" + ext);
            File.Copy(track.Source, copy);
            File.SetAttributes(copy, FileAttributes.Normal);
            if (Hash(copy) != track.Digest) throw new PressException("Source changed since it was added. Add it again to review its current tags.");
            var before = Tags.PayloadSignature(copy);
            var duration = Tags.Duration(copy);

            var cover = track.CoverChanged ? (track.Cover is { } key ? File.ReadAllBytes(CoverPath(key)) : []) : null;
            Tags.Write(copy, track.Patch, cover);
            Verify(copy, track.Expected, cover);
            if (Tags.PayloadSignature(copy) != before) throw new PressException("Encoded audio changed during tagging.");
            if (Math.Abs(Tags.Duration(copy) - duration) > 0.01) throw new PressException("Audio duration changed during tagging.");
            return Publish(copy, track.Title, ext, destination);
        }
        finally
        {
            TryDelete(staging);
        }
    }

    static void Verify(string path, IReadOnlyDictionary<Field, string> expected, byte[]? cover)
    {
        var written = Tags.Read(path);
        foreach (var (field, value) in expected)
        {
            if (written.GetValueOrDefault(field, "") != value) throw new PressException($"Tag verification failed for {field.Label()}.");
        }
        if (cover is not null)
        {
            var embedded = Tags.ReadCover(path) ?? [];
            if (!embedded.AsSpan().SequenceEqual(cover)) throw new PressException("Embedded artwork verification failed.");
        }
    }

    /// Spotify's phone app plays only MP3 local files, so AAC and Apple Lossless are re-encoded, tagged again and checked.
    public string PrepareForSpotify(Track track, string destination, Action<string, string> encode)
    {
        if (!Spotify.NeedsEncoding(track)) return Prepare(track, destination);
        Directory.CreateDirectory(destination);
        var staging = Path.Combine(destination, ".localpress-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(staging);
        try
        {
            var verified = Prepare(track, staging);
            var tags = Tags.Read(verified);
            var cover = Tags.ReadCover(verified);
            var encoded = Path.Combine(staging, "encoded.mp3");
            encode(verified, encoded);
            if (!File.Exists(encoded)) throw new PressException("The MP3 encoder produced no file.");
            Tags.Write(encoded, Fields.All.ToDictionary(f => f, f => tags.GetValueOrDefault(f, "")), cover ?? []);
            Verify(encoded, Fields.All.ToDictionary(f => f, f => tags.GetValueOrDefault(f, "")), cover);
            if (!Tags.AudioCodec(encoded).Contains("MPEG", StringComparison.OrdinalIgnoreCase))
                throw new PressException("The encoder did not produce MP3 audio.");
            var duration = Tags.Duration(encoded);
            if (Math.Abs(duration - track.Duration) > 0.25)
                throw new PressException($"The MP3 copy runs {duration:0.00} s instead of {track.Duration:0.00} s.");
            return Publish(encoded, track.Title, ".mp3", destination);
        }
        finally
        {
            TryDelete(staging);
        }
    }

    /// Move a finished copy into `destination` under the track's title, never replacing an existing file.
    public static string Publish(string file, string title, string ext, string destination)
    {
        var invalid = Path.GetInvalidFileNameChars().Concat(['/', '\\', ':', '*', '?', '"', '<', '>', '|']).ToHashSet();
        var clean = new string(title.Select(c => invalid.Contains(c) || char.IsControl(c) ? '-' : c).ToArray()).Trim(' ', '.');
        if (clean.Length > 160) clean = clean[..160].Trim(' ', '.');
        if (clean.Length == 0) clean = "Untitled";
        for (var number = 1; number <= 10000; number++)
        {
            var output = Path.Combine(destination, clean + (number == 1 ? "" : $" ({number})") + ext);
            if (File.Exists(output)) continue;
            try
            {
                File.Move(file, output, overwrite: false);
                return output;
            }
            catch (IOException) when (File.Exists(output)) { }
        }
        throw new PressException("Too many files share this name at the destination.");
    }

    public Receipt Deliver(Track track, string destination, bool forSpotify, Action<string, string>? encode = null)
    {
        var receipt = new Receipt
        {
            TrackId = track.Id, Title = track.Title, Digest = track.Digest,
            Destination = forSpotify ? "Spotify" : "Folder", State = DeliveryState.Exported,
        };
        try
        {
            if (forSpotify)
            {
                receipt.File = PrepareForSpotify(track, destination, encode ?? ((_, _) => throw new PressException("The MP3 encoder is missing.")));
                receipt.Detail = Spotify.NeedsEncoding(track)
                    ? "Converted to MP3 for Spotify. Tags, artwork and length verified."
                    : "Copied to the Spotify folder. Tags, artwork and audio verified.";
            }
            else
            {
                receipt.File = Prepare(track, destination);
                receipt.Detail = "Verified tags and encoded audio.";
            }
        }
        catch (Exception e)
        {
            receipt.State = DeliveryState.Failed;
            receipt.Detail = e.Message;
        }
        Save(receipt);
        return receipt;
    }

    public void Save(Receipt receipt)
    {
        Directory.CreateDirectory(HistoryDirectory);
        AtomicWrite(Path.Combine(HistoryDirectory, receipt.Id + ".json"), JsonSerializer.SerializeToUtf8Bytes(receipt, Json));
    }

    public List<Receipt> History()
    {
        if (!Directory.Exists(HistoryDirectory)) return [];
        return Directory.EnumerateFiles(HistoryDirectory, "*.json")
            .Select(f => { try { return JsonSerializer.Deserialize<Receipt>(File.ReadAllBytes(f), Json); } catch { return null; } })
            .OfType<Receipt>().OrderByDescending(r => r.Date).ToList();
    }

    public List<Track> LoadTracks()
    {
        if (!File.Exists(WorkspaceFile)) return [];
        return JsonSerializer.Deserialize<List<Track>>(File.ReadAllBytes(WorkspaceFile), Json) ?? [];
    }

    public void SaveTracks(IEnumerable<Track> tracks)
    {
        Directory.CreateDirectory(Root);
        AtomicWrite(WorkspaceFile, JsonSerializer.SerializeToUtf8Bytes(tracks.ToList(), Json));
    }

    static void AtomicWrite(string path, byte[] data)
    {
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        File.WriteAllBytes(temporary, data);
        File.Move(temporary, path, overwrite: true);
    }

    static void TryDelete(string directory)
    {
        try { Directory.Delete(directory, recursive: true); } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }
}
