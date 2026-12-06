// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Globalization;
using System.Text.RegularExpressions;

namespace LocalPress.Core;

public sealed record ReviewIssue(string Title, IReadOnlySet<Guid> Tracks);

public enum TrackSort { Workspace, Newest, Oldest, TitleAscending, TitleDescending, Shortest, Longest }

public static class Sorting
{
    public static string Name(this TrackSort sort) => sort switch
    {
        TrackSort.Workspace => "Workspace Order",
        TrackSort.Newest => "Date Added · Newest First",
        TrackSort.Oldest => "Date Added · Oldest First",
        TrackSort.TitleAscending => "Title · A to Z",
        TrackSort.TitleDescending => "Title · Z to A",
        TrackSort.Shortest => "Length · Shortest First",
        _ => "Length · Longest First",
    };

    public static IEnumerable<Track> Sorted(this IEnumerable<Track> tracks, TrackSort sort, Project project) => sort switch
    {
        TrackSort.Newest => tracks.OrderByDescending(t => t.Added),
        TrackSort.Oldest => tracks.OrderBy(t => t.Added),
        TrackSort.TitleAscending => tracks.OrderBy(project.Title, StringComparer.Create(CultureInfo.CurrentCulture, CompareOptions.IgnoreCase | CompareOptions.NumericOrdering)),
        TrackSort.TitleDescending => tracks.OrderByDescending(project.Title, StringComparer.Create(CultureInfo.CurrentCulture, CompareOptions.IgnoreCase | CompareOptions.NumericOrdering)),
        TrackSort.Shortest => tracks.OrderBy(t => t.Duration),
        TrackSort.Longest => tracks.OrderByDescending(t => t.Duration),
        _ => tracks,
    };
}

public static class Review
{
    /// The checks the Mac app runs before a Send: artwork, album artist and track or disc numbering.
    public static List<ReviewIssue> Issues(Project project, IReadOnlyCollection<Track> delivery)
    {
        var selected = delivery.Select(t => t.Id).ToHashSet();
        var issues = new List<ReviewIssue>();
        void Add(string title, IEnumerable<Track> candidates)
        {
            var ids = candidates.Select(t => t.Id).Where(selected.Contains).ToHashSet();
            if (ids.Count > 0) issues.Add(new ReviewIssue(title, ids));
        }
        Add("Missing artwork", delivery.Where(t => project.Cover(t) is null));
        Add("Missing album artist", delivery.Where(t => project.Value(Field.AlbumArtist, t).Trim().Length == 0));

        List<int> Parts(Field field, Track track) =>
            project.Value(field, track).Split('/').Select(p => int.TryParse(p, out var n) ? n : (int?)null).OfType<int>().ToList();
        var groups = project.Tracks.GroupBy(t =>
        {
            if (t.ReleaseId is { } release) return release.ToString();
            var album = project.Value(Field.Album, t);
            return album.Length == 0 ? t.Id.ToString() : album + "\0" + project.Value(Field.AlbumArtist, t);
        });
        var repeats = new List<Track>();
        var discs = new List<Track>();
        foreach (var group in groups.Where(g => g.Any(t => selected.Contains(t.Id))))
        {
            var positions = new Dictionary<string, List<Track>>();
            var totals = group.Select(t => Parts(Field.Disc, t)).Where(p => p.Count > 1).Select(p => p[1]).ToHashSet();
            var numbered = group.Any(t => Parts(Field.Disc, t).Count > 0);
            foreach (var t in group)
            {
                var disc = Parts(Field.Disc, t);
                if (totals.Count > 1 || (numbered && disc.Count == 0) || (disc.Count > 0 && totals.Count > 0 && disc[0] > totals.Max()))
                    discs.Add(t);
                if (Parts(Field.Track, t) is [var number, ..])
                {
                    var key = $"{(disc.Count > 0 ? disc[0] : 1)}/{number}";
                    if (!positions.TryGetValue(key, out var list)) positions[key] = list = [];
                    list.Add(t);
                }
            }
            repeats.AddRange(positions.Values.Where(v => v.Count > 1).SelectMany(v => v));
        }
        Add("Repeated track number on the same disc", repeats);
        Add("Inconsistent disc numbering", discs);
        return issues;
    }

    /// Tracks that share a file, a location, or the same artist and title.
    public static HashSet<Guid> Duplicates(Project project)
    {
        var seen = new Dictionary<string, Guid>();
        var flagged = new HashSet<Guid>();
        foreach (var track in project.Tracks)
        {
            var keys = new List<string> { "hash:" + track.Digest, "path:" + track.Source.ToLowerInvariant() };
            var artist = project.Value(Field.Artist, track);
            var title = project.Value(Field.Title, track);
            if (artist.Length > 0 && title.Length > 0) keys.Add("tags:" + artist.ToLowerInvariant() + "\0" + title.ToLowerInvariant());
            foreach (var key in keys)
            {
                if (seen.TryGetValue(key, out var previous)) { flagged.Add(previous); flagged.Add(track.Id); }
                else seen[key] = track.Id;
            }
        }
        return flagged;
    }
}

/// Reading tags from names like "01 - Artist - Title.mp3".
public enum FilenamePattern { NumberedArtist, Artist, Numbered, Title }

public static class FilenamePatterns
{
    public static readonly FilenamePattern[] All = Enum.GetValues<FilenamePattern>();

    public static string Name(this FilenamePattern pattern) => pattern switch
    {
        FilenamePattern.NumberedArtist => "01 - Artist - Title",
        FilenamePattern.Artist => "Artist - Title",
        FilenamePattern.Numbered => "01 - Title",
        _ => "Title",
    };

    public static Dictionary<Field, string>? Tags(this FilenamePattern pattern, string file)
    {
        var parts = Path.GetFileNameWithoutExtension(file).Split(" - ").Select(p => p.Trim()).ToList();
        var tags = new Dictionary<Field, string>();
        if (pattern is FilenamePattern.NumberedArtist or FilenamePattern.Numbered)
        {
            if (parts.Count < 2 || !int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var n) || n <= 0) return null;
            parts.RemoveAt(0);
            tags[Field.Track] = n.ToString(CultureInfo.InvariantCulture);
        }
        if (pattern is FilenamePattern.Artist or FilenamePattern.NumberedArtist)
        {
            if (parts.Count < 2 || parts[0].Length == 0) return null;
            tags[Field.Artist] = parts[0];
            parts.RemoveAt(0);
        }
        var title = string.Join(" - ", parts);
        if (title.Length == 0) return null;
        tags[Field.Title] = title;
        return tags;
    }
}

/// A part of a recording to keep, in seconds. Each range becomes its own file.
public sealed record ClipRange(double Start, double End)
{
    public double Length => End - Start;

    /// "0:05-0:30, 1:00-1:20": seconds, minutes:seconds or hours:minutes:seconds.
    public static List<ClipRange> Parse(string text)
    {
        if (string.IsNullOrWhiteSpace(text)) return [];
        static double Seconds(string time)
        {
            var parts = time.Trim().Split(':');
            if (parts.Length is < 1 or > 3) throw new PressException("Use seconds or minutes:seconds.");
            var value = 0.0;
            for (var i = 0; i < parts.Length; i++)
            {
                if (!double.TryParse(parts[i], NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var number)
                    || !double.IsFinite(number) || number < 0 || (i > 0 && number >= 60))
                    throw new PressException("Invalid timestamp: " + time.Trim());
                value = value * 60 + number;
            }
            return value;
        }
        return text.Split(',').Select(range =>
        {
            var parts = range.Split('-');
            if (parts.Length != 2) throw new PressException("Enter each range as start-end.");
            var (start, end) = (Seconds(parts[0]), Seconds(parts[1]));
            if (end <= start) throw new PressException("Each end must be later than its start.");
            return new ClipRange(start, end);
        }).ToList();
    }

    /// Text that Parse reads back, to a tenth of a second.
    public static string Format(double seconds)
    {
        var tenths = (int)Math.Round(Math.Max(0, seconds) * 10);
        return string.Create(CultureInfo.InvariantCulture, $"{tenths / 600}:{(tenths % 600) / 10.0:00.0}");
    }

    public static string Text(IEnumerable<ClipRange> ranges) =>
        string.Join(", ", ranges.OrderBy(r => r.Start).Select(r => Format(r.Start) + "-" + Format(r.End)));
}

public static class Formatting
{
    public static string Time(double seconds)
    {
        var s = (int)Math.Max(0, seconds);
        return s >= 3600 ? $"{s / 3600}:{s / 60 % 60:00}:{s % 60:00}" : $"{s / 60}:{s % 60:00}";
    }

    public static string Quantity(int count, string noun) => $"{count} {noun}{(count == 1 ? "" : "s")}";

    public static string Duration(double seconds)
    {
        var minutes = (int)Math.Round(seconds / 60);
        if (minutes < 60) return Quantity(minutes, "minute");
        return Quantity(minutes / 60, "hour") + (minutes % 60 > 0 ? ", " + Quantity(minutes % 60, "minute") : "");
    }

    public static string Bytes(long bytes) => bytes >= 1 << 20 ? $"{bytes / 1048576.0:0.0} MB" : $"{bytes / 1024.0:0} KB";

    static readonly Regex Year = new(@"^\d{4}", RegexOptions.Compiled);
    /// The year of a date such as 2019-05-03; LocalPress for Windows stores years.
    public static string? YearOf(string? date) => date is not null && Year.Match(date) is { Success: true } m ? m.Value : null;
}
