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

    /// %LOCALAPPDATA%\LocalPress on Windows. Elsewhere (running the Windows app on a Mac while developing) a folder
    /// of its own, because ~/Library/Application Support/LocalPress belongs to the Mac app and uses another format.
    public static string DefaultRoot => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        OperatingSystem.IsWindows() ? "LocalPress" : "LocalPress for Windows");

    internal static readonly JsonSerializerOptions Json = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    public static JsonSerializerOptions JsonOptions => Json;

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
    public string Prepared => Path.Combine(Root, "Prepared");
    /// Updated copies of the link downloader (yt-dlp), newer than the one bundled with the app.
    public string Downloader => Path.Combine(Root, "Downloader");

    public string Prepare(Track track, Project project, string destination)
    {
        var patch = project.Patch(track);
        if (Fields.Validate(patch).FirstOrDefault() is { } issue) throw new PressException(issue);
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

            var cover = project.CoverChanged(track) ? (project.Cover(track) is { } key ? File.ReadAllBytes(CoverPath(key)) : []) : null;
            Tags.Write(copy, patch, cover);
            Verify(copy, project.Expected(track), cover);
            if (Tags.PayloadSignature(copy) != before) throw new PressException("Encoded audio changed during tagging.");
            if (Math.Abs(Tags.Duration(copy) - duration) > 0.01) throw new PressException("Audio duration changed during tagging.");
            return Publish(copy, project.Title(track), ext, destination);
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
    public string PrepareForSpotify(Track track, Project project, string destination, Action<string, string> encode)
    {
        if (!Spotify.NeedsEncoding(track)) return Prepare(track, project, destination);
        Directory.CreateDirectory(destination);
        var staging = Path.Combine(destination, ".localpress-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(staging);
        try
        {
            var verified = Prepare(track, project, staging);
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
            return Publish(encoded, project.Title(track), ".mp3", destination);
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

    /// Prepare a verified copy for `destination` and record the outcome. Apple Music copies go to `folder`, its
    /// Automatically Add folder; `watch` waits for Apple Music to take them (null skips waiting, as in tests).
    public async Task<Receipt> Deliver(Track track, Project project, Destination destination, string folder,
        Action<string, string>? encode = null, TimeSpan? watch = null)
    {
        var receipt = new Receipt
        {
            TrackId = track.Id, ProjectId = project.Id, Title = project.Title(track), Digest = track.Digest,
            Destination = destination.Name(), State = DeliveryState.Exported,
        };
        try
        {
            switch (destination)
            {
                case Destination.Spotify:
                    receipt.File = PrepareForSpotify(track, project, folder, encode ?? ((_, _) => throw new PressException("The MP3 encoder is missing.")));
                    receipt.Detail = Spotify.NeedsEncoding(track)
                        ? "Converted to MP3 for Spotify. Tags, artwork and length verified."
                        : "Copied to the Spotify folder. Tags, artwork and audio verified.";
                    break;
                case Destination.AppleMusic:
                    var rejected = AppleMusic.Rejected(folder);
                    var prepared = Prepare(track, project, Prepared);
                    receipt.File = prepared;
                    var handed = AppleMusic.Hand(prepared, folder);
                    receipt.State = DeliveryState.Waiting;
                    receipt.Detail = "Handed to Apple Music. Check Apple Music before sending it again.";
                    Save(receipt);
                    if (watch is { } timeout) (receipt.State, receipt.Detail) = await AppleMusic.Watch(handed, rejected, timeout);
                    break;
                default:
                    receipt.File = Prepare(track, project, folder);
                    receipt.Detail = "Verified tags and encoded audio.";
                    break;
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

    /// The saved workspace. A file from the first Windows release (a bare track list) becomes one project.
    public Library LoadLibrary()
    {
        if (!File.Exists(WorkspaceFile)) return Library.Empty();
        try
        {
            var bytes = File.ReadAllBytes(WorkspaceFile);
            Library? library;
            if (JsonDocument.Parse(bytes).RootElement.ValueKind == JsonValueKind.Array)
            {
                var project = new Project { Name = "My workspace", Tracks = JsonSerializer.Deserialize<List<Track>>(bytes, Json) ?? [] };
                library = new Library { Projects = [project], Current = project.Id };
            }
            else library = JsonSerializer.Deserialize<Library>(bytes, Json);
            if (library is null || library.Projects.Count == 0 || library.Projects.Any(p => p.Name is null || p.Tracks is null))
                throw new JsonException();
            if (library.Projects.All(p => p.Id != library.Current)) library.Current = library.Projects[0].Id;
            return library;
        }
        catch (JsonException)
        {
            throw new PressException($"{WorkspaceFile} isn't a LocalPress for Windows workspace, so it was left untouched.");
        }
    }

    public void SaveLibrary(Library library)
    {
        Directory.CreateDirectory(Root);
        AtomicWrite(WorkspaceFile, JsonSerializer.SerializeToUtf8Bytes(library, Json));
    }

    internal static void AtomicWrite(string path, byte[] data)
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
