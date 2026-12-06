// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Security.Cryptography;

namespace LocalPress.Core;

/// Tag access through TagLib#, which handles ID3v2 in MP3 and iTunes atoms in M4A.
public static class Tags
{
    public static readonly string[] Formats = [".mp3", ".m4a"];

    public static Dictionary<Field, string> Read(string path)
    {
        using var file = TagLib.File.Create(path);
        var t = file.Tag;
        var values = new Dictionary<Field, string>
        {
            [Field.Title] = t.Title ?? "",
            [Field.Artist] = string.Join("; ", t.Performers ?? []),
            [Field.Album] = t.Album ?? "",
            [Field.AlbumArtist] = string.Join("; ", t.AlbumArtists ?? []),
            [Field.Genre] = string.Join("; ", t.Genres ?? []),
            [Field.Date] = t.Year == 0 ? "" : t.Year.ToString(),
            [Field.Track] = Pair(t.Track, t.TrackCount),
            [Field.Disc] = Pair(t.Disc, t.DiscCount),
            [Field.Composer] = string.Join("; ", t.Composers ?? []),
            [Field.Comment] = t.Comment ?? "",
            [Field.Lyrics] = t.Lyrics ?? "",
            [Field.Bpm] = t.BeatsPerMinute == 0 ? "" : t.BeatsPerMinute.ToString(),
            [Field.Copyright] = t.Copyright ?? "",
            [Field.SortTitle] = t.TitleSort ?? "",
            [Field.SortArtist] = string.Join("; ", t.PerformersSort ?? []),
            [Field.SortAlbum] = t.AlbumSort ?? "",
            [Field.Producer] = Custom(file, "PRODUCER") ?? "",
            [Field.Featured] = Custom(file, "FEATUREDARTISTS") ?? "",
            [Field.Compilation] = Compilation(file) switch { true => "1", false => "", null => "" },
        };
        return values.Where(v => v.Value.Length > 0).ToDictionary();
    }

    static string Pair(uint number, uint total) => number == 0 ? "" : total == 0 ? $"{number}" : $"{number}/{total}";

    static (uint, uint) Split(string value)
    {
        if (value.Length == 0) return (0, 0);
        var parts = value.Split('/');
        return (uint.Parse(parts[0]), parts.Length > 1 ? uint.Parse(parts[1]) : 0);
    }

    static string[] List(string value) =>
        value.Split(';', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    public static byte[]? ReadCover(string path)
    {
        using var file = TagLib.File.Create(path);
        var pictures = file.Tag.Pictures ?? [];
        var front = pictures.FirstOrDefault(p => p.Type == TagLib.PictureType.FrontCover) ?? pictures.FirstOrDefault();
        return front?.Data?.Data;
    }

    /// Write every value in `values` (an empty string clears that tag). `cover` null leaves artwork alone;
    /// an empty array removes it.
    public static void Write(string path, IReadOnlyDictionary<Field, string> values, byte[]? cover)
    {
        using var file = TagLib.File.Create(path);
        if (file is TagLib.Mpeg.AudioFile) file.GetTag(TagLib.TagTypes.Id3v2, true);
        var t = file.Tag;
        foreach (var (field, value) in values)
        {
            switch (field)
            {
                case Field.Title: t.Title = Empty(value); break;
                case Field.Artist: t.Performers = List(value); break;
                case Field.Album: t.Album = Empty(value); break;
                case Field.AlbumArtist: t.AlbumArtists = List(value); break;
                case Field.Genre: t.Genres = List(value); break;
                case Field.Date: t.Year = value.Length == 0 ? 0 : uint.Parse(value); break;
                case Field.Track: (t.Track, t.TrackCount) = Split(value); break;
                case Field.Disc: (t.Disc, t.DiscCount) = Split(value); break;
                case Field.Composer: t.Composers = List(value); break;
                case Field.Comment: t.Comment = Empty(value); break;
                case Field.Lyrics: t.Lyrics = Empty(value); break;
                case Field.Bpm: t.BeatsPerMinute = value.Length == 0 ? 0 : uint.Parse(value); break;
                case Field.Copyright: t.Copyright = Empty(value); break;
                case Field.SortTitle: t.TitleSort = Empty(value); break;
                case Field.SortArtist: t.PerformersSort = List(value); break;
                case Field.SortAlbum: t.AlbumSort = Empty(value); break;
                case Field.Producer: SetCustom(file, "PRODUCER", value); break;
                case Field.Featured: SetCustom(file, "FEATUREDARTISTS", value); break;
                case Field.Compilation: SetCompilation(file, value == "1"); break;
            }
        }
        if (cover is not null)
        {
            t.Pictures = cover.Length == 0 ? [] :
            [
                new TagLib.Picture(new TagLib.ByteVector(cover))
                {
                    Type = TagLib.PictureType.FrontCover,
                    MimeType = Artwork.IsPng(cover) ? "image/png" : "image/jpeg",
                    Description = "Cover",
                },
            ];
        }
        file.Save();
    }

    static string? Empty(string value) => value.Length == 0 ? null : value;

    // Producer and featured artists have no standard field. Like the Mac app (TagLib), they are a TXXX frame in
    // MP3 and an iTunes freeform atom in M4A. A producer stored in an ID3v2.4 TIPL frame is read too.
    static string? Custom(TagLib.File file, string name)
    {
        if (Apple(file) is { } apple)
            return apple.GetDashBox("com.apple.iTunes", name) is { Length: > 0 } box ? box : null;
        if (file.GetTag(TagLib.TagTypes.Id3v2) is TagLib.Id3v2.Tag id3)
        {
            var frame = TagLib.Id3v2.UserTextInformationFrame.Get(id3, name, TagLib.StringType.UTF8, false, true);
            if (frame?.Text is { Length: > 0 } text && string.Join("; ", text) is { Length: > 0 } joined) return joined;
            if (name == "PRODUCER" && TagLib.Id3v2.TextInformationFrame.Get(id3, "TIPL", false) is { Text: { } pairs })
            {
                var names = pairs.Chunk(2).Where(p => p.Length == 2 && p[0].Equals("producer", StringComparison.OrdinalIgnoreCase)).Select(p => p[1]).ToList();
                if (names.Count > 0) return string.Join("; ", names);
            }
        }
        return null;
    }

    static void SetCustom(TagLib.File file, string name, string value)
    {
        if (Apple(file) is { } apple)
        {
            apple.SetDashBox("com.apple.iTunes", name, value.Length == 0 ? null : value);
            return;
        }
        if (file.GetTag(TagLib.TagTypes.Id3v2, true) is TagLib.Id3v2.Tag id3)
        {
            var frame = TagLib.Id3v2.UserTextInformationFrame.Get(id3, name, TagLib.StringType.UTF8, false, true);
            if (frame is not null) id3.RemoveFrame(frame);
            if (name == "PRODUCER" && TagLib.Id3v2.TextInformationFrame.Get(id3, "TIPL", false) is { } tipl)
            {
                var others = (tipl.Text ?? []).Chunk(2).Where(p => p.Length == 2 && !p[0].Equals("producer", StringComparison.OrdinalIgnoreCase)).SelectMany(p => p).ToArray();
                if (others.Length == 0) id3.RemoveFrame(tipl); else tipl.Text = others;
            }
            if (value.Length > 0)
                TagLib.Id3v2.UserTextInformationFrame.Get(id3, name, TagLib.StringType.UTF8, true, true)!.Text = [value];
        }
    }

    static TagLib.Mpeg4.AppleTag? Apple(TagLib.File file) =>
        file is TagLib.Mpeg4.File ? file.GetTag(TagLib.TagTypes.Apple, true) as TagLib.Mpeg4.AppleTag : null;

    static bool? Compilation(TagLib.File file) =>
        Apple(file) is { } apple ? apple.IsCompilation
        : file.GetTag(TagLib.TagTypes.Id3v2) is TagLib.Id3v2.Tag id3 ? id3.IsCompilation : null;

    static void SetCompilation(TagLib.File file, bool on)
    {
        if (Apple(file) is { } apple) apple.IsCompilation = on;
        else if (file.GetTag(TagLib.TagTypes.Id3v2, true) is TagLib.Id3v2.Tag id3) id3.IsCompilation = on;
    }

    /// Length in seconds as decoded from the audio stream headers.
    public static double Duration(string path)
    {
        using var file = TagLib.File.Create(path);
        return file.Properties.Duration.TotalSeconds;
    }

    public static string AudioCodec(string path)
    {
        using var file = TagLib.File.Create(path);
        return file.Properties.Codecs.FirstOrDefault(c => c is TagLib.IAudioCodec)?.Description ?? "";
    }

    /// SHA-256 of the region TagLib treats as tag-free (the encoded audio), so tagging can be shown not to touch it.
    public static string PayloadSignature(string path)
    {
        long start, end;
        using (var file = TagLib.File.Create(path))
        {
            start = file.InvariantStartPosition;
            end = file.InvariantEndPosition;
        }
        using var stream = File.OpenRead(path);
        if (end <= start || end > stream.Length) throw new PressException("Could not identify the encoded audio for verification.");
        stream.Position = start;
        using var sha = SHA256.Create();
        var buffer = new byte[128 * 1024];
        var remaining = end - start;
        while (remaining > 0)
        {
            var read = stream.Read(buffer, 0, (int)Math.Min(buffer.Length, remaining));
            if (read <= 0) throw new PressException("Encoded audio ended unexpectedly.");
            sha.TransformBlock(buffer, 0, read, null, 0);
            remaining -= read;
        }
        sha.TransformFinalBlock([], 0, 0);
        return Convert.ToHexStringLower(sha.Hash!);
    }
}

public static class Artwork
{
    public static bool IsPng(byte[] data) => data.Length > 4 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47;
    public static bool IsJpeg(byte[] data) => data.Length > 3 && data[0] == 0xFF && data[1] == 0xD8 && data[2] == 0xFF;
}
