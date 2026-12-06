// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Text.Json;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using LocalPress.Core;

namespace LocalPress.App;

/// What the view models need from the window: pickers, dialogs, Explorer and the track list's selection.
public interface IDialogs
{
    Task<IReadOnlyList<string>> OpenFiles(string title, bool multiple, params string[] patterns);
    Task<string?> OpenFolder(string title, string? start = null);
    Task<bool> Show(DialogModel dialog);
    void Reveal(string path);
    void Select(IReadOnlyCollection<TrackItem> items);
}

/// Base for dialog view models. The window closes when the model asks.
public abstract class DialogModel : ObservableObject
{
    public event Action<bool>? CloseRequested;
    public void Close(bool confirmed) => CloseRequested?.Invoke(confirmed);
}

public enum Page { Library, Convert, Queue, PastConversions, History }
public enum ScopeKind { All, Ungrouped, Duplicates, Kind, Release }
public sealed record Scope(ScopeKind Kind, Guid? Release = null, ReleaseKind? ReleaseKind = null)
{
    public static readonly Scope All = new(ScopeKind.All);
}

/// Settings kept beside the workspace.
public sealed class Settings
{
    public string SpotifyFolder { get; set; } = Spotify.DefaultFolder;
    public string? AppleMusicFolder { get; set; }
    public string ConvertFolder { get; set; } = Environment.GetFolderPath(Environment.SpecialFolder.MyMusic);
    public bool OpenSpotify { get; set; } = true;
    public bool SkipDuplicates { get; set; } = true;
    public Destination Destination { get; set; } = Destination.AppleMusic;
    public string Format { get; set; } = "MP3";
    public string? Quality { get; set; }
    public AfterConversion After { get; set; } = AfterConversion.AddToProject;
    public bool FlacCopy { get; set; }
    public bool Grid { get; set; } = true;
    public double ThumbSize { get; set; } = 150;
    public TrackSort Sort { get; set; }
    public bool Inspector { get; set; } = true;
    public double Volume { get; set; } = 0.8;
    public FilenamePattern FilenamePattern { get; set; }
    public List<Field> CatalogFields { get; set; } = [.. Catalog.Importable];
    public bool CatalogCover { get; set; }
    public List<ConversionPreset> Presets { get; set; } = [];

    static readonly JsonSerializerOptions Options = new() { WriteIndented = true, Converters = { new System.Text.Json.Serialization.JsonStringEnumConverter() } };
    static string FileIn(MediaStore store) => Path.Combine(store.Root, "settings.json");

    public static Settings Load(MediaStore store)
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FileIn(store)), Options) ?? new(); }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { return new(); }
    }

    public void Save(MediaStore store)
    {
        try
        {
            Directory.CreateDirectory(store.Root);
            File.WriteAllText(FileIn(store), JsonSerializer.Serialize(this, Options));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// The chosen folder if it still exists, otherwise the one Apple Music uses.
    public string? AppleMusicWatchFolder() =>
        AppleMusicFolder is { } chosen && Directory.Exists(chosen) ? chosen : AppleMusic.FindWatchFolder();
}

/// Decoded artwork, shared by every view that shows the same image at the same size.
public static class Covers
{
    static readonly Dictionary<(string, int), Bitmap?> cache = [];

    public static Bitmap? Load(MediaStore store, string? key, int width)
    {
        if (key is null) return null;
        if (cache.TryGetValue((key, width), out var hit)) return hit;
        Bitmap? bitmap;
        try { using var stream = File.OpenRead(store.CoverPath(key)); bitmap = Bitmap.DecodeToWidth(stream, width); }
        catch (Exception) { bitmap = null; }
        if (cache.Count > 600) cache.Clear();
        return cache[(key, width)] = bitmap;
    }

    public static Bitmap? Decode(byte[] data, int width)
    {
        try { using var stream = new MemoryStream(data); return Bitmap.DecodeToWidth(stream, width); }
        catch (Exception) { return null; }
    }
}

public sealed partial class TrackItem(Track track, Project project, MediaStore store, bool duplicate) : ObservableObject
{
    public Track Track { get; } = track;
    public Guid Id => Track.Id;
    public string Title => project.Title(Track);
    public string Artist => project.Value(Field.Artist, Track);
    public string Album => project.Value(Field.Album, Track);
    public string Subtitle => string.Join(" · ", new[] { Artist, Album }.Where(s => s.Length > 0));
    public string Number => project.Value(Field.Track, Track).Split('/')[0];
    public string Format => Track.Format;
    public string Length => Formatting.Time(Track.Duration);
    public bool Edited => project.Edited(Track);
    public bool Duplicate { get; } = duplicate;
    public bool Missing => !File.Exists(Track.Source);
    public Bitmap? Cover => Covers.Load(store, project.Cover(Track), 256);
    public Bitmap? Thumb => Covers.Load(store, project.Cover(Track), 96);

    public bool Matches(string search) =>
        search.Length == 0 || new[] { Title, Artist, Album, Track.FileName }.Any(v => v.Contains(search, StringComparison.CurrentCultureIgnoreCase));
}

/// One row in the sidebar.
public sealed partial class NavItem : ObservableObject
{
    public required string Title { get; init; }
    public string Icon { get; init; } = "";
    public bool IsHeader { get; init; }
    public Page Page { get; init; }
    public Scope? Scope { get; init; }
    [ObservableProperty] public partial string Count { get; set; } = "";
    public Avalonia.Thickness Indent => new(Scope?.Kind == ScopeKind.Release ? 26 : 0, 0, 0, 0);
    public Avalonia.Media.Geometry? Glyph => Icon.Length == 0 ? null : Avalonia.Media.StreamGeometry.Parse(Icon);
    public bool HasGlyph => Icon.Length > 0;
}

public sealed partial class FieldEditor(Field field, Action<FieldEditor> commit) : ObservableObject
{
    public Field Field { get; } = field;
    public string Label => Field.ShortLabel();
    public string Hint => Mixed ? "Mixed" : Inherited is { Length: > 0 } inherited ? inherited : Field.Hint();
    public bool Multiline => Field.Multiline();
    public bool Wide => Field is not (Field.Genre or Field.Date or Field.Track or Field.Disc or Field.Bpm or Field.Compilation);
    public double Width => Wide ? 292 : 142;
    string initial = "";
    bool loading;
    [ObservableProperty] public partial string Value { get; set; } = "";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Hint))] public partial bool Mixed { get; set; }
    /// What the field falls back to (the collection default or the file's tag) when it is left empty.
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Hint))] public partial string? Inherited { get; set; }
    [ObservableProperty] public partial string? Issue { get; set; }
    public bool Changed => Value != initial;

    public void Load(IEnumerable<string> values, string? inherited = null)
    {
        var distinct = values.Distinct().ToList();
        loading = true;
        Mixed = distinct.Count > 1;
        initial = Mixed ? "" : distinct.FirstOrDefault() ?? "";
        Value = initial;
        Inherited = inherited;
        Issue = null;
        loading = false;
    }

    public void Commit()
    {
        if (!loading && Changed) commit(this);
    }

    public void Accept() => initial = Value;
}

public sealed partial class JobItem(ConversionJob job) : ObservableObject
{
    public ConversionJob Job { get; } = job;
    public string Name => Job.Name;
    public string Settings => string.Join(" · ", new[] { Job.Format, Job.Quality,
        Job.Clip is { } c ? ClipRange.Format(c.Start) + "–" + ClipRange.Format(c.End) : null,
        Job.After != AfterConversion.ExportOnly ? Job.After.Name() : null }.OfType<string>());
    [ObservableProperty] public partial string Stage { get; set; } = "Waiting";
    [ObservableProperty] public partial double Fraction { get; set; }
    [ObservableProperty] public partial bool Indeterminate { get; set; }

    public bool Running => Job.Stage is JobStage.Converting or JobStage.Adding or JobStage.Sending or JobStage.Cancelling;
    public bool Failed => Job.Stage == JobStage.Failed;
    public bool Finished => Job.Stage == JobStage.Finished;
    public bool Choosing => Job.Stage == JobStage.ChooseExisting;
    public bool CanCancel => !Job.IsPast && Job.Stage is not (JobStage.Cancelling or JobStage.ChooseExisting);
    public bool CanRetry => Job.Stage is JobStage.Failed or JobStage.Cancelled;
    public bool HasOutput => Job.Output is { } f && File.Exists(f);
    public string When => Job.Submitted.ToString("g");

    public void Refresh()
    {
        Stage = Job.Stage switch
        {
            JobStage.Queued => "Waiting",
            JobStage.Converting => Stage is "Waiting" ? "Starting…" : Stage,
            JobStage.Cancelling => "Cancelling…",
            JobStage.ChooseExisting => "Already converted. Use the earlier file, or convert it again?",
            JobStage.Adding => "Adding to " + Job.ProjectName + "…",
            JobStage.Sending => "Sending…",
            JobStage.Finished => Job.Detail.Length > 0 ? Job.Detail : "Saved as " + Path.GetFileName(Job.Output ?? ""),
            JobStage.Cancelled => "Cancelled",
            _ => Job.Detail,
        };
        if (Job.Stage != JobStage.Converting) { Indeterminate = Job.Stage is JobStage.Adding or JobStage.Sending; Fraction = Job.IsPast ? 1 : 0; }
        OnPropertyChanged(nameof(Running));
        OnPropertyChanged(nameof(Failed));
        OnPropertyChanged(nameof(Finished));
        OnPropertyChanged(nameof(Choosing));
        OnPropertyChanged(nameof(CanCancel));
        OnPropertyChanged(nameof(CanRetry));
        OnPropertyChanged(nameof(HasOutput));
    }
}

public sealed class ReceiptItem(Receipt receipt)
{
    public Receipt Receipt { get; } = receipt;
    public string Title => Receipt.Title;
    public string Detail => Receipt.Detail;
    public bool Failed => Receipt.State == DeliveryState.Failed;
    public bool Pending => Receipt.State == DeliveryState.Waiting;
    public bool Done => !Failed && !Pending;
    public string State => Receipt.State switch
    {
        DeliveryState.Exported => "Exported",
        DeliveryState.Waiting => "Check Apple Music",
        DeliveryState.Imported => "Imported",
        DeliveryState.Skipped => "Skipped",
        _ => "Needs attention",
    };
    public string Summary => $"{Receipt.Destination} · {Receipt.Date:g}";
    public bool HasFile => Receipt.File is { } f && File.Exists(f);
}
