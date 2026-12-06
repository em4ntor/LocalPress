// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json.Serialization;

namespace LocalPress.Core;

/// The tags LocalPress edits, the same set as the Mac app.
public enum Field
{
    Title, Artist, Album, AlbumArtist, Genre, Date, Track, Disc, Composer, Producer, Featured,
    Comment, Lyrics, Compilation, Bpm, Copyright, SortTitle, SortArtist, SortAlbum,
}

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
        Field.Featured => "Featured artists",
        Field.Compilation => "Compilation (0 or 1)",
        Field.SortTitle => "Sort title",
        Field.SortArtist => "Sort artist",
        Field.SortAlbum => "Sort album",
        Field.Bpm => "BPM",
        Field.Comment => "Comments",
        _ => field.ToString(),
    };

    /// Compact labels for the inspector form.
    public static string ShortLabel(this Field field) => field switch
    {
        Field.AlbumArtist => "Album Artist",
        Field.Featured => "Featuring",
        Field.Compilation => "Compilation",
        Field.SortTitle => "Sort Title",
        Field.SortArtist => "Sort Artist",
        Field.SortAlbum => "Sort Album",
        Field.Track => "Track",
        Field.Disc => "Disc",
        _ => field.Label(),
    };

    public static string Hint(this Field field) => field switch
    {
        Field.Track => "1/12",
        Field.Disc => "1/2",
        Field.Date => "2026",
        Field.Compilation => "0 or 1",
        Field.Bpm => "120",
        _ => "",
    };

    public static bool Multiline(this Field field) => field is Field.Comment or Field.Lyrics;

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
        if (values.TryGetValue(Field.Bpm, out var bpm) && bpm.Length > 0 && !(uint.TryParse(bpm, out var b) && b is >= 1 and <= 65535 && b.ToString() == bpm))
            yield return "BPM must be a whole number from 1 to 65535.";
        if (values.TryGetValue(Field.Compilation, out var compilation) && compilation is not ("" or "0" or "1"))
            yield return "Compilation must be 0 or 1.";
    }
}

public enum ReleaseKind { Single, Album, EP, Mixtape, Compilation, Live, Collection }

public static class ReleaseKinds
{
    public static readonly ReleaseKind[] All = Enum.GetValues<ReleaseKind>();
    public static string Name(this ReleaseKind kind) => kind switch { ReleaseKind.Live => "Live recording", _ => kind.ToString() };
    public static string Plural(this ReleaseKind kind) => kind switch
    {
        ReleaseKind.EP => "EPs",
        ReleaseKind.Live => "Live Recordings",
        _ => kind + "s",
    };
}

public sealed class Track
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string Source { get; set; }
    public required string Digest { get; set; }
    public double Duration { get; set; }
    public long Bytes { get; set; }
    public DateTime Added { get; set; } = DateTime.UtcNow;
    public Dictionary<Field, string> Original { get; set; } = [];
    public Dictionary<Field, string> Edits { get; set; } = [];
    /// Key of the embedded cover in the artwork store, if the file had one.
    public string? OriginalCover { get; set; }
    /// Null inherits (from the collection, then the file), "" removes the artwork, anything else is an artwork key.
    public string? CoverOverride { get; set; }
    public Guid? ReleaseId { get; set; }
    /// The channel or uploader, for tracks that came from a link.
    public string? Uploader { get; set; }

    [JsonIgnore] public string Format => Path.GetExtension(Source).TrimStart('.').ToUpperInvariant();
    [JsonIgnore] public string FileName => Path.GetFileName(Source);

    public Track Copy()
    {
        var copy = (Track)MemberwiseClone();
        copy.Original = new(Original);
        copy.Edits = new(Edits);
        return copy;
    }
}

/// A single, album, EP or other collection. Its shared values apply to member tracks without edits of their own.
public sealed class Release
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string Name { get; set; }
    public ReleaseKind Kind { get; set; }
    public Dictionary<Field, string> Shared { get; set; } = [];
    public string? Cover { get; set; }
    public bool DefaultsInitialized { get; set; }
}

public sealed class Project
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string Name { get; set; }
    public List<Track> Tracks { get; set; } = [];
    public List<Release> Releases { get; set; } = [];

    public Release? Release(Track track) => track.ReleaseId is { } id ? Releases.FirstOrDefault(r => r.Id == id) : null;

    /// Track edit, then collection default, then the file's own tag.
    public string Value(Field field, Track track) =>
        track.Edits.TryGetValue(field, out var own) ? own
        : Release(track)?.Shared.TryGetValue(field, out var shared) == true ? shared!
        : track.Original.GetValueOrDefault(field, "");

    public string Title(Track track) => Value(Field.Title, track) is { Length: > 0 } t ? t : Path.GetFileNameWithoutExtension(track.Source);

    public string? Cover(Track track)
    {
        var key = track.CoverOverride ?? Release(track)?.Cover ?? track.OriginalCover;
        return string.IsNullOrEmpty(key) ? null : key;
    }

    public bool CoverChanged(Track track) => Cover(track) != track.OriginalCover;

    /// Only the values that differ from the file.
    public Dictionary<Field, string> Patch(Track track)
    {
        var merged = new Dictionary<Field, string>(Release(track)?.Shared ?? []);
        foreach (var (field, value) in track.Edits) merged[field] = value;
        return merged.Where(e => track.Original.GetValueOrDefault(e.Key, "") != e.Value).ToDictionary();
    }

    public Dictionary<Field, string> Expected(Track track) => Fields.All.ToDictionary(f => f, f => Value(f, track));
    public bool Edited(Track track) => Patch(track).Count > 0 || CoverChanged(track);

    public IEnumerable<Track> Members(Release release) => Tracks.Where(t => t.ReleaseId == release.Id);

    /// Seed collection defaults once from values all members share. Later edits belong to the track.
    public void InitializeDefaults(Guid id, IReadOnlyList<Track> members, bool includeAlbum = true, bool includeCover = true)
    {
        if (Releases.FirstOrDefault(r => r.Id == id) is not { DefaultsInitialized: false } release) return;
        var fields = new List<Field> { Field.Artist, Field.AlbumArtist, Field.Genre, Field.Date, Field.Copyright };
        if (includeAlbum) fields.Add(Field.Album);
        foreach (var field in fields.Where(f => !release.Shared.ContainsKey(f)))
        {
            var values = members.Select(t => Value(field, t)).Where(v => v.Length > 0).Distinct().ToList();
            if (values.Count == 1) release.Shared[field] = values[0];
        }
        if (includeCover && release.Cover is null) release.Cover = members.Select(Cover).FirstOrDefault(c => c is not null);
        release.DefaultsInitialized = true;
    }

    public void AddTracks(IReadOnlySet<Guid> ids, Release release, bool applyAlbum = true, bool applyArtist = true, bool applyCover = true)
    {
        if (ids.Count == 0 || !Releases.Any(r => r.Id == release.Id)) return;
        InitializeDefaults(release.Id, Members(release).ToList());
        foreach (var track in Tracks.Where(t => ids.Contains(t.Id)))
        {
            if (!applyAlbum) track.Edits[Field.Album] = Value(Field.Album, track);
            if (!applyArtist) track.Edits[Field.AlbumArtist] = Value(Field.AlbumArtist, track);
            if (!applyCover) track.CoverOverride = Cover(track) ?? "";
            track.ReleaseId = release.Id;
        }
        PruneReleases();
    }

    public void PruneReleases()
    {
        var used = Tracks.Select(t => t.ReleaseId).OfType<Guid>().ToHashSet();
        Releases.RemoveAll(r => !used.Contains(r.Id));
    }

    /// Number the selected tracks 1/n in their current order, per disc.
    public void Number(IReadOnlySet<Guid> ids)
    {
        foreach (var disc in Tracks.Where(t => ids.Contains(t.Id)).GroupBy(t => Value(Field.Disc, t).Split('/')[0]))
        {
            var members = disc.ToList();
            for (var i = 0; i < members.Count; i++) members[i].Edits[Field.Track] = $"{i + 1}/{members.Count}";
        }
    }

    public Project Copy() => new()
    {
        Id = Id, Name = Name,
        Tracks = Tracks.Select(t => t.Copy()).ToList(),
        Releases = Releases.Select(r => new Release
        {
            Id = r.Id, Name = r.Name, Kind = r.Kind, Shared = new(r.Shared), Cover = r.Cover, DefaultsInitialized = r.DefaultsInitialized,
        }).ToList(),
    };
}

/// Everything in the workspace file: projects and the one that is open.
public sealed class Library
{
    public List<Project> Projects { get; set; } = [];
    public Guid Current { get; set; }

    public static Library Empty()
    {
        var project = new Project { Name = "My workspace" };
        return new Library { Projects = [project], Current = project.Id };
    }

    [JsonIgnore] public Project Project => Projects.FirstOrDefault(p => p.Id == Current) ?? Projects[0];
    public Library Copy() => new() { Projects = Projects.Select(p => p.Copy()).ToList(), Current = Current };
}

/// Where a Send goes.
public enum Destination { AppleMusic, Spotify, Folder }

public static class Destinations
{
    public static string Name(this Destination destination) => destination switch
    {
        Destination.AppleMusic => "Apple Music",
        _ => destination.ToString(),
    };
    public static string Progress(this Destination destination) => destination switch
    {
        Destination.AppleMusic => "Sending to Apple Music",
        Destination.Spotify => "Sending to Spotify",
        _ => "Exporting",
    };
}

public enum DeliveryState
{
    /// A verified copy is in a folder (including the Spotify folder).
    Exported,
    /// Handed to Apple Music's Automatically Add folder; Apple Music hasn't picked it up yet.
    Waiting,
    /// Apple Music took the file from its Automatically Add folder.
    Imported,
    Failed,
    Skipped,
}

public sealed class Receipt
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public DateTime Date { get; init; } = DateTime.Now;
    public Guid TrackId { get; init; }
    public Guid ProjectId { get; init; }
    public required string Title { get; init; }
    public required string Digest { get; init; }
    public DeliveryState State { get; set; }
    public string Detail { get; set; } = "";
    public string? File { get; set; }
    public string Destination { get; init; } = "";
}

public sealed class PressException(string message) : Exception(message);
