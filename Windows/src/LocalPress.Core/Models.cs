// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Serialization;

namespace LocalPress.Core;

/// The tags LocalPress edits. Keys match the Mac app's property names.
public enum Field { Title, Artist, Album, AlbumArtist, Genre, Date, Track, Disc, Composer, Comment, Lyrics, Bpm, Copyright }

public static class Fields
{
    public static readonly Field[] All = Enum.GetValues<Field>();
    public static readonly Field[] Essential = [Field.Title, Field.Artist, Field.Album, Field.AlbumArtist, Field.Genre, Field.Date];

    public static string Label(this Field field) => field switch
    {
        Field.AlbumArtist => "Album artist",
        Field.Date => "Year",
        Field.Track => "Track number / total",
        Field.Disc => "Disc number / total",
        Field.Bpm => "BPM",
        _ => field.ToString(),
    };

    /// Problems that would stop a verified copy, in the same words as the Mac app.
    public static IEnumerable<string> Validate(IReadOnlyDictionary<Field, string> values)
    {
        foreach (var field in new[] { Field.Track, Field.Disc })
        {
            if (!values.TryGetValue(field, out var value) || value.Length == 0) continue;
            var parts = value.Split('/');
            if (parts.Length is < 1 or > 2 || !parts.All(p => uint.TryParse(p, out var n) && n is >= 1 and <= 65535 && n.ToString() == p))
                yield return $"{field.Label()} requires a positive number or a pair such as 2/12.";
        }
        if (values.TryGetValue(Field.Date, out var date) && date.Length > 0 && !(uint.TryParse(date, out var year) && year is >= 1 and <= 9999))
            yield return "Year must be a number such as 2026.";
        if (values.TryGetValue(Field.Bpm, out var bpm) && bpm.Length > 0 && !(uint.TryParse(bpm, out var b) && b is >= 1 and <= 65535))
            yield return "BPM must be a whole number from 1 to 65535.";
    }
}

public sealed class Track
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string Source { get; set; }
    public required string Digest { get; set; }
    public double Duration { get; set; }
    public long Bytes { get; set; }
    public DateTime Added { get; init; } = DateTime.UtcNow;
    public Dictionary<Field, string> Original { get; set; } = [];
    public Dictionary<Field, string> Edits { get; set; } = [];
    /// Key of the embedded cover in the artwork store, if the file had one.
    public string? OriginalCover { get; set; }
    /// Null keeps the original cover, "" removes it, anything else is an artwork key.
    public string? CoverOverride { get; set; }

    [JsonIgnore] public string Format => Path.GetExtension(Source).TrimStart('.').ToUpperInvariant();
    public string Value(Field field) => Edits.TryGetValue(field, out var v) ? v : Original.GetValueOrDefault(field, "");
    public string? Cover => CoverOverride is null ? OriginalCover : CoverOverride.Length == 0 ? null : CoverOverride;
    public bool CoverChanged => CoverOverride is not null && CoverOverride != OriginalCover;
    [JsonIgnore] public string Title => Value(Field.Title) is { Length: > 0 } t ? t : Path.GetFileNameWithoutExtension(Source);
    /// Only the values that differ from the file.
    public Dictionary<Field, string> Patch => Edits.Where(e => Original.GetValueOrDefault(e.Key, "") != e.Value).ToDictionary();
    public Dictionary<Field, string> Expected => Fields.All.ToDictionary(f => f, Value);
}

public enum DeliveryState { Exported, Failed, Skipped }

public sealed class Receipt
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public DateTime Date { get; init; } = DateTime.Now;
    public Guid TrackId { get; init; }
    public required string Title { get; init; }
    public required string Digest { get; init; }
    public DeliveryState State { get; set; }
    public string Detail { get; set; } = "";
    public string? File { get; set; }
    public string Destination { get; init; } = "";
}

public sealed class PressException(string message) : Exception(message);
