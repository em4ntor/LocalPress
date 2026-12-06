// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.ObjectModel;
using System.Text.Json;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// What the view models need from the window: file pickers, the Send dialog and Explorer.
public interface IDialogs
{
    Task<IReadOnlyList<string>> OpenFiles(string title, bool multiple, params string[] patterns);
    Task<string?> OpenFolder(string title);
    Task<bool> Send(SendViewModel send);
    void Reveal(string path);
}

public enum Page { Library, Convert, History }

/// Settings kept beside the workspace.
public sealed class Settings
{
    public string SpotifyFolder { get; set; } = Spotify.DefaultFolder;
    public string ConvertFolder { get; set; } = Environment.GetFolderPath(Environment.SpecialFolder.MyMusic);
    public bool OpenSpotify { get; set; } = true;
    public string Format { get; set; } = "MP3";
    public bool AddConversions { get; set; } = true;

    static string FileIn(MediaStore store) => Path.Combine(store.Root, "settings.json");
    public static Settings Load(MediaStore store)
    {
        try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FileIn(store))) ?? new(); }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { return new(); }
    }
    public void Save(MediaStore store)
    {
        Directory.CreateDirectory(store.Root);
        File.WriteAllText(FileIn(store), JsonSerializer.Serialize(this));
    }
}

public sealed partial class TrackItem(Track track, MediaStore store) : ObservableObject
{
    public Track Track { get; } = track;
    public string Title => Track.Title;
    public string Subtitle => string.Join(" · ", new[] { Track.Value(Field.Artist), Track.Value(Field.Album) }.Where(s => s.Length > 0));
    public string Format => Track.Format;
    public string Length => TimeSpan.FromSeconds(Track.Duration).ToString(Track.Duration >= 3600 ? @"h\:mm\:ss" : @"m\:ss");
    public bool Edited => Track.Patch.Count > 0 || Track.CoverChanged;

    Bitmap? cover;
    bool loaded;
    public Bitmap? Cover
    {
        get
        {
            if (loaded) return cover;
            loaded = true;
            cover = LoadCover(store, Track.Cover, 96);
            return cover;
        }
    }

    public static Bitmap? LoadCover(MediaStore store, string? key, int width)
    {
        if (key is null) return null;
        try { using var stream = File.OpenRead(store.CoverPath(key)); return Bitmap.DecodeToWidth(stream, width); }
        catch (Exception) { return null; }
    }

    public void Refresh()
    {
        loaded = false;
        OnPropertyChanged(string.Empty);
    }

    public bool Matches(string search) =>
        search.Length == 0 || new[] { Title, Track.Value(Field.Artist), Track.Value(Field.Album), Track.Value(Field.AlbumArtist) }
            .Any(v => v.Contains(search, StringComparison.CurrentCultureIgnoreCase));
}

public sealed partial class FieldEditor(Field field) : ObservableObject
{
    public Field Field { get; } = field;
    public string Label => Field.Label();
    public bool Multiline => Field is Field.Comment or Field.Lyrics;
    string initial = "";
    [ObservableProperty] public partial string Value { get; set; } = "";
    [ObservableProperty] public partial bool Mixed { get; set; }
    public string Placeholder => Mixed ? "Mixed" : "";
    public bool Changed => Value != initial;

    public void Load(IReadOnlyList<Track> tracks)
    {
        var values = tracks.Select(t => t.Value(Field)).Distinct().ToList();
        Mixed = values.Count > 1;
        initial = Mixed ? "" : values.FirstOrDefault() ?? "";
        Value = initial;
        OnPropertyChanged(nameof(Placeholder));
    }
}

public sealed partial class JobItem(string source) : ObservableObject
{
    public string Source { get; } = source;
    public string Name { get; } = File.Exists(source) ? Path.GetFileName(source) : source;
    [ObservableProperty] public partial string Stage { get; set; } = "Waiting";
    [ObservableProperty] public partial double Fraction { get; set; }
    [ObservableProperty] public partial bool Indeterminate { get; set; }
    [ObservableProperty] public partial bool Running { get; set; }
    [ObservableProperty] public partial bool Failed { get; set; }
    [ObservableProperty] public partial string? Output { get; set; }
}

public sealed class ReceiptItem(Receipt receipt)
{
    public Receipt Receipt { get; } = receipt;
    public string Title => Receipt.Title;
    public string Detail => Receipt.Detail;
    public bool Failed => Receipt.State == DeliveryState.Failed;
    public string Summary => $"{Receipt.Destination} · {Receipt.Date:g}";
    public bool HasFile => Receipt.File is { } f && File.Exists(f);
}

public sealed partial class SendViewModel : ObservableObject
{
    readonly IDialogs dialogs;
    public SendViewModel(IDialogs dialogs, int count, int converting, Settings settings, IEnumerable<string> issues)
    {
        this.dialogs = dialogs;
        Count = count;
        Converting = converting;
        SpotifyFolder = settings.SpotifyFolder;
        OpenSpotify = settings.OpenSpotify;
        Issues = issues.Take(4).ToList();
    }
    public int Count { get; }
    public int Converting { get; }
    public List<string> Issues { get; }
    public bool CanSend => Issues.Count == 0 && Count > 0;
    public string Heading => Count == 1 ? "Send 1 Track" : $"Send {Count} Tracks";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Note), nameof(ActionTitle))] public partial bool ToSpotify { get; set; } = true;
    [ObservableProperty] public partial string SpotifyFolder { get; set; }
    [ObservableProperty] public partial bool OpenSpotify { get; set; }
    public string? FolderChoice { get; set; }
    public string ActionTitle => ToSpotify ? "Send to Spotify" : "Export…";
    public string Note => ToSpotify
        ? (Converting == 0 ? "MP3 copies go" : $"{Converting} AAC or Apple Lossless track{(Converting == 1 ? "" : "s")} will be converted to 320 kbps MP3, which Spotify can play on every device, and go")
          + " into the Spotify folder."
        : "You’ll choose the folder next. Existing files are never overwritten.";
    public const string SetupSteps = "First time only: in Spotify, open Settings, turn on Show Local Files, click Add a source and choose this folder. To play on your phone, add the songs to a playlist and download it on the same Wi‑Fi.";

    [RelayCommand]
    async Task ChangeFolder()
    {
        if (await dialogs.OpenFolder("Choose the Spotify folder") is { } folder) SpotifyFolder = folder;
    }

    [RelayCommand]
    void ShowFolder()
    {
        Directory.CreateDirectory(SpotifyFolder);
        dialogs.Reveal(SpotifyFolder);
    }
}

public sealed partial class MainViewModel : ObservableObject
{
    public MediaStore Store { get; }
    public Engine? Engine { get; }
    public IDialogs? Dialogs { get; set; }
    readonly Settings settings;
    List<TrackItem> selection = [];
    CancellationTokenSource? sending;

    public ObservableCollection<TrackItem> Tracks { get; } = [];
    public ObservableCollection<TrackItem> Visible { get; } = [];
    public ObservableCollection<FieldEditor> Editors { get; } = new(Fields.All.Select(f => new FieldEditor(f)));
    public ObservableCollection<JobItem> Jobs { get; } = [];
    public ObservableCollection<ReceiptItem> History { get; } = [];
    public List<string> Formats { get; }
    readonly Dictionary<string, List<string>> qualities;

    public MainViewModel(MediaStore store, Engine? engine)
    {
        Store = store;
        Engine = engine;
        settings = Settings.Load(store);
        var presets = engine?.Presets() ?? [];
        if (presets.Count == 0)
        {
            presets =
            [
                new("MP3", ["320 kbps", "256 kbps", "192 kbps"]), new("M4A", ["256 kbps AAC", "192 kbps AAC", "Apple Lossless"]),
                new("FLAC", ["Lossless"]), new("WAV", ["24-bit PCM"]),
                new("MP4", ["High quality", "Smaller file", "Copy original streams"]), new("MKV", ["Copy original streams"]),
            ];
        }
        qualities = presets.ToDictionary(p => p.Name, p => p.Qualities);
        Formats = presets.Select(p => p.Name).ToList();
        SelectedFormat = Formats.Contains(settings.Format) ? settings.Format : Formats[0];
        ConvertFolder = settings.ConvertFolder;
        AddConversions = settings.AddConversions;
        try
        {
            foreach (var track in store.LoadTracks()) Tracks.Add(new TrackItem(track, store));
            foreach (var receipt in store.History()) History.Add(new ReceiptItem(receipt));
            Status = Tracks.Count == 0 ? "Add music to get started" : "Workspace ready";
        }
        catch (Exception e)
        {
            Status = "The workspace could not be read: " + e.Message;
        }
        Filter();
        LoadInspector();
    }

    // MARK: Navigation and status

    [ObservableProperty, NotifyPropertyChangedFor(nameof(IsLibrary), nameof(IsConvert), nameof(IsHistory), nameof(PageIndex))]
    public partial Page Page { get; set; }
    public bool IsLibrary => Page == Page.Library;
    public bool IsConvert => Page == Page.Convert;
    public bool IsHistory => Page == Page.History;
    public int PageIndex { get => (int)Page; set => Page = (Page)value; }

    [ObservableProperty] public partial string Status { get; set; } = "";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Sending))] public partial double? Progress { get; set; }
    public bool Sending => Progress is not null;
    [ObservableProperty] public partial bool Stopping { get; set; }
    public string Heading => $"{Tracks.Count} track{(Tracks.Count == 1 ? "" : "s")}";

    [ObservableProperty] public partial string Search { get; set; } = "";
    partial void OnSearchChanged(string value) => Filter();

    void Filter()
    {
        Visible.Clear();
        foreach (var item in Tracks.Where(t => t.Matches(Search.Trim()))) Visible.Add(item);
        OnPropertyChanged(nameof(Heading));
        OnPropertyChanged(nameof(IsEmpty));
    }
    public bool IsEmpty => Tracks.Count == 0;

    void Save()
    {
        try { Store.SaveTracks(Tracks.Select(t => t.Track)); }
        catch (Exception e) { Status = "Could not save the workspace: " + e.Message; }
    }
    public void Flush() { Save(); settings.Save(Store); }

    // MARK: Adding music

    static readonly HashSet<string> Convertible = [".flac", ".wav", ".aif", ".aiff", ".ogg", ".opus", ".wma", ".aac", ".mp4", ".mkv", ".mov", ".webm", ".m4v"];

    [RelayCommand]
    async Task AddFiles()
    {
        if (Dialogs is null) return;
        var files = await Dialogs.OpenFiles("Add music", true, "*.mp3", "*.m4a");
        await AddPaths(files);
    }

    [RelayCommand]
    async Task AddFolder()
    {
        if (Dialogs is null || await Dialogs.OpenFolder("Add a folder of music") is not { } folder) return;
        await AddPaths([folder]);
    }

    /// Add MP3 and M4A files to the library; other media goes to the Convert page.
    public async Task AddPaths(IEnumerable<string> paths)
    {
        var files = paths.SelectMany(p => Directory.Exists(p)
            ? Directory.EnumerateFiles(p, "*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true })
            : [p]).ToList();
        var audio = files.Where(f => Tags.Formats.Contains(Path.GetExtension(f).ToLowerInvariant())).ToList();
        var media = files.Where(f => Convertible.Contains(Path.GetExtension(f).ToLowerInvariant())).ToList();
        var known = Tracks.Select(t => t.Track.Digest).ToHashSet();
        var problems = new List<string>();
        var added = 0;
        for (var i = 0; i < audio.Count; i++)
        {
            Status = $"Reading {i + 1} of {audio.Count} · {Path.GetFileName(audio[i])}";
            try
            {
                var file = audio[i];
                var track = await Task.Run(() => Store.Inspect(file));
                if (!known.Add(track.Digest)) continue;
                Tracks.Add(new TrackItem(track, Store));
                added++;
            }
            catch (Exception e) { problems.Add($"{Path.GetFileName(audio[i])}: {e.Message}"); }
        }
        if (added > 0) { Save(); Filter(); }
        if (media.Count > 0)
        {
            ConvertLinks = string.Join(Environment.NewLine, new[] { ConvertLinks.Trim() }.Where(s => s.Length > 0).Concat(media));
            Page = Page.Convert;
        }
        Status = (added, problems.Count) switch
        {
            (0, 0) when media.Count > 0 => $"{media.Count} file{(media.Count == 1 ? "" : "s")} ready to convert",
            (0, 0) => "Nothing new to add",
            (_, 0) => $"Added {added} track{(added == 1 ? "" : "s")}",
            _ => $"Added {added}; {problems.Count} could not be read: {problems[0]}",
        };
    }

    [RelayCommand]
    void RemoveSelected()
    {
        foreach (var item in selection) Tracks.Remove(item);
        Save();
        Filter();
        UpdateSelection([]);
        Status = "Removed from LocalPress. The files themselves are untouched.";
    }

    // MARK: Inspector

    [ObservableProperty] public partial string SelectionTitle { get; set; } = "No Selection";
    [ObservableProperty] public partial bool HasSelection { get; set; }
    [ObservableProperty] public partial Bitmap? SelectionCover { get; set; }
    [ObservableProperty] public partial bool CoverMixed { get; set; }
    [ObservableProperty] public partial string? EditIssue { get; set; }

    public void UpdateSelection(IEnumerable<TrackItem> items)
    {
        selection = items.ToList();
        LoadInspector();
    }

    void LoadInspector()
    {
        var tracks = selection.Select(i => i.Track).ToList();
        HasSelection = tracks.Count > 0;
        SelectionTitle = tracks.Count switch { 0 => "No Selection", 1 => tracks[0].Title, var n => $"{n} Tracks Selected" };
        foreach (var editor in Editors) editor.Load(tracks);
        var covers = tracks.Select(t => t.Cover).Distinct().ToList();
        CoverMixed = covers.Count > 1;
        SelectionCover = covers.Count == 1 ? TrackItem.LoadCover(Store, covers[0], 480) : null;
        EditIssue = null;
        SendCommand.NotifyCanExecuteChanged();
        RemoveSelectedCommand.NotifyCanExecuteChanged();
    }

    [RelayCommand]
    void ApplyEdits()
    {
        var changes = Editors.Where(e => e.Changed).ToDictionary(e => e.Field, e => e.Value.Trim());
        if (Fields.Validate(changes).FirstOrDefault() is { } issue) { EditIssue = issue; return; }
        foreach (var item in selection)
        {
            foreach (var (field, value) in changes)
            {
                if (item.Track.Original.GetValueOrDefault(field, "") == value) item.Track.Edits.Remove(field);
                else item.Track.Edits[field] = value;
            }
            item.Refresh();
        }
        Save();
        LoadInspector();
        Status = changes.Count == 0 ? "No changes to apply" : $"Updated {changes.Count} field{(changes.Count == 1 ? "" : "s")} on {selection.Count} track{(selection.Count == 1 ? "" : "s")}";
    }

    [RelayCommand]
    void RevertEdits()
    {
        foreach (var item in selection) { item.Track.Edits.Clear(); item.Track.CoverOverride = null; item.Refresh(); }
        Save();
        LoadInspector();
        Status = "Restored the files’ own tags and artwork";
    }

    [RelayCommand]
    async Task ChooseArtwork()
    {
        if (Dialogs is null || selection.Count == 0) return;
        var files = await Dialogs.OpenFiles("Choose artwork", false, "*.jpg", "*.jpeg", "*.png");
        if (files.Count == 0) return;
        try
        {
            var key = Store.StoreImage(await File.ReadAllBytesAsync(files[0]));
            foreach (var item in selection) { item.Track.CoverOverride = key == item.Track.OriginalCover ? null : key; item.Refresh(); }
            Save();
            LoadInspector();
        }
        catch (Exception e) { EditIssue = e.Message; }
    }

    [RelayCommand]
    void RemoveArtwork()
    {
        foreach (var item in selection) { item.Track.CoverOverride = item.Track.OriginalCover is null ? null : ""; item.Refresh(); }
        Save();
        LoadInspector();
    }

    // MARK: Sending

    bool CanSend() => !Sending && (selection.Count > 0 || Tracks.Count > 0);

    [RelayCommand(CanExecute = nameof(CanSend))]
    async Task Send()
    {
        if (Dialogs is null) return;
        var tracks = (selection.Count > 0 ? selection : Tracks.ToList()).Select(i => i.Track).ToList();
        var issues = tracks.SelectMany(t => Fields.Validate(t.Patch).Select(i => $"{t.Title}: {i}"));
        var converting = tracks.Count(Spotify.NeedsEncoding);
        var sheet = new SendViewModel(Dialogs, tracks.Count, converting, settings, issues);
        if (!await Dialogs.Send(sheet)) return;
        string destination;
        if (sheet.ToSpotify)
        {
            settings.SpotifyFolder = sheet.SpotifyFolder;
            settings.OpenSpotify = sheet.OpenSpotify;
            settings.Save(Store);
            destination = sheet.SpotifyFolder;
            if (converting > 0 && Engine?.FFmpeg is null)
            {
                Status = "The converter engine is missing, so AAC and Apple Lossless tracks can't be turned into MP3 for Spotify.";
                return;
            }
        }
        else if (await Dialogs.OpenFolder("Export to folder") is { } folder) destination = folder;
        else return;

        var encoder = Engine?.FFmpeg is { } ffmpeg ? Spotify.Encoder(ffmpeg) : null;
        sending = new CancellationTokenSource();
        Progress = 0;
        SendCommand.NotifyCanExecuteChanged();
        var failed = 0;
        var done = 0;
        foreach (var track in tracks)
        {
            if (sending.IsCancellationRequested) break;
            Status = $"{(sheet.ToSpotify ? "Sending to Spotify" : "Exporting")} · {done + 1} of {tracks.Count} · {track.Title}";
            var receipt = await Task.Run(() => Store.Deliver(track, destination, sheet.ToSpotify, encoder));
            History.Insert(0, new ReceiptItem(receipt));
            if (receipt.State == DeliveryState.Failed) failed++;
            done++;
            Progress = (double)done / tracks.Count;
        }
        var stopped = done < tracks.Count;
        Progress = null;
        Stopping = false;
        SendCommand.NotifyCanExecuteChanged();
        Status = (stopped ? $"Stopped after {done} of {tracks.Count}" : $"Finished {done} track{(done == 1 ? "" : "s")}")
                 + (failed > 0 ? $" · {failed} need attention" : "");
        if (sheet.ToSpotify && sheet.OpenSpotify && done > failed && !Spotify.Open())
            Status += " · Spotify isn’t installed, so the MP3s are waiting in the Spotify folder";
        Page = Page.History;
    }

    [RelayCommand]
    void StopSending()
    {
        sending?.Cancel();
        Stopping = true;
        Status = "Stopping after the current track…";
    }

    [RelayCommand]
    void Reveal(ReceiptItem item)
    {
        if (item.Receipt.File is { } file && File.Exists(file)) Dialogs?.Reveal(file);
    }

    // MARK: Converting

    [ObservableProperty] public partial string ConvertLinks { get; set; } = "";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Qualities))] public partial string SelectedFormat { get; set; }
    public List<string> Qualities => qualities.GetValueOrDefault(SelectedFormat, []);
    [ObservableProperty] public partial string? SelectedQuality { get; set; }
    [ObservableProperty] public partial string ConvertFolder { get; set; }
    [ObservableProperty] public partial bool AddConversions { get; set; }
    [ObservableProperty] public partial bool Converting { get; set; }
    public bool EngineMissing => Engine is null;

    partial void OnSelectedFormatChanged(string value)
    {
        SelectedQuality = Qualities.FirstOrDefault();
        settings.Format = value;
    }

    [RelayCommand]
    async Task ChooseConvertFiles()
    {
        if (Dialogs is null) return;
        var files = await Dialogs.OpenFiles("Choose media to convert", true);
        if (files.Count > 0) ConvertLinks = string.Join(Environment.NewLine, new[] { ConvertLinks.Trim() }.Where(s => s.Length > 0).Concat(files));
    }

    [RelayCommand]
    async Task ChooseConvertFolder()
    {
        if (Dialogs is not null && await Dialogs.OpenFolder("Save conversions to") is { } folder)
        {
            ConvertFolder = folder;
            settings.ConvertFolder = folder;
            settings.Save(Store);
        }
    }

    [RelayCommand]
    async Task Convert()
    {
        if (Engine is null || Converting) return;
        var sources = ConvertLinks.Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Distinct().ToList();
        if (sources.Count == 0 || SelectedQuality is null) return;
        settings.AddConversions = AddConversions;
        settings.Save(Store);
        var jobs = sources.Select(s => new JobItem(s)).ToList();
        foreach (var job in jobs) Jobs.Insert(0, job);
        ConvertLinks = "";
        Converting = true;
        string format = SelectedFormat, quality = SelectedQuality, folder = ConvertFolder;
        foreach (var job in jobs)
        {
            job.Running = true;
            try
            {
                var (file, _) = await Engine.Convert(job.Source, format, quality, folder, (stage, fraction) => Dispatcher.UIThread.Post(() =>
                {
                    job.Stage = stage;
                    job.Indeterminate = fraction is null;
                    job.Fraction = fraction ?? 0;
                }), CancellationToken.None);
                job.Output = file;
                job.Stage = "Saved as " + Path.GetFileName(file);
                job.Fraction = 1;
                job.Indeterminate = false;
                if (AddConversions && Tags.Formats.Contains(Path.GetExtension(file).ToLowerInvariant())) await AddPaths([file]);
            }
            catch (Exception e)
            {
                job.Failed = true;
                job.Stage = e.Message;
                job.Indeterminate = false;
            }
            job.Running = false;
        }
        Converting = false;
    }

    [RelayCommand]
    void RevealJob(JobItem job)
    {
        if (job.Output is { } file && File.Exists(file)) Dialogs?.Reveal(file);
    }
}
