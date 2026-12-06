// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// A name, or just a question with a confirm button.
public sealed partial class PromptModel(string title, string message, string label, string text, string action, IEnumerable<string>? taken = null) : DialogModel
{
    readonly HashSet<string> taken = (taken ?? []).ToHashSet(StringComparer.CurrentCultureIgnoreCase);
    public string Title { get; } = title;
    public string Message { get; } = message;
    public string Label { get; } = label;
    public string Action { get; } = action;
    public bool HasField => Label.Length > 0;
    [ObservableProperty, NotifyPropertyChangedFor(nameof(CanConfirm), nameof(Issue))] public partial string Text { get; set; } = text;
    public string? Issue => taken.Contains(Text.Trim()) ? "That name is already used." : null;
    public bool CanConfirm => !HasField || (Text.Trim().Length > 0 && Issue is null);
}

public sealed partial class GroupModel(string name, ReleaseKind kind) : DialogModel
{
    public string Title { get; init; } = "Create Collection";
    public string Action { get; init; } = "Create";
    public bool ShowNumber { get; init; } = true;
    public IReadOnlyList<ReleaseKind> Kinds { get; } = ReleaseKinds.All;
    [ObservableProperty, NotifyPropertyChangedFor(nameof(CanConfirm))] public partial string Name { get; set; } = name;
    [ObservableProperty] public partial ReleaseKind Kind { get; set; } = kind;
    [ObservableProperty] public partial bool SetAlbum { get; set; } = true;
    [ObservableProperty] public partial bool Number { get; set; } = kind != ReleaseKind.Single;
    public bool CanConfirm => Name.Trim().Length > 0;
}

public sealed record OrderRow(Guid Id, string Title, string Number);

public sealed partial class FolderReleaseModel : DialogModel
{
    readonly MediaStore store;
    readonly IDialogs dialogs;
    public FolderReleaseModel(MediaStore store, IDialogs dialogs, List<(Guid Id, string Title, string Number)> rows, string name, string artist, string? cover, string folder)
    {
        this.store = store;
        this.dialogs = dialogs;
        Rows = new(rows.Select(r => new OrderRow(r.Id, r.Title, r.Number)));
        Name = name;
        Artist = artist;
        Cover = cover;
        Kind = rows.Count == 1 ? ReleaseKind.Single : rows.Count <= 6 ? ReleaseKind.EP : ReleaseKind.Album;
        Subtitle = $"Added {Formatting.Quantity(rows.Count, "track")} from “{folder}”. Make them one collection?";
    }
    public string Subtitle { get; }
    public ObservableCollection<OrderRow> Rows { get; }
    public IReadOnlyList<ReleaseKind> Kinds { get; } = ReleaseKinds.All;
    [ObservableProperty, NotifyPropertyChangedFor(nameof(CanConfirm))] public partial string Name { get; set; }
    [ObservableProperty] public partial string Artist { get; set; }
    [ObservableProperty] public partial ReleaseKind Kind { get; set; }
    [ObservableProperty] public partial bool Number { get; set; } = true;
    [ObservableProperty, NotifyPropertyChangedFor(nameof(CoverImage), nameof(HasCover))] public partial string? Cover { get; set; }
    [ObservableProperty] public partial OrderRow? SelectedRow { get; set; }
    public Bitmap? CoverImage => Covers.Load(store, Cover, 256);
    public bool HasCover => Cover is not null;
    public bool CanConfirm => Name.Trim().Length > 0;

    [RelayCommand]
    async Task ChooseCover()
    {
        var files = await dialogs.OpenFiles("Choose artwork", false, "*.jpg", "*.jpeg", "*.png");
        if (files.Count == 0) return;
        try { Cover = store.StoreImage(await File.ReadAllBytesAsync(files[0])); } catch (PressException) { }
    }

    [RelayCommand]
    void RemoveCover() => Cover = null;

    [RelayCommand]
    void Up() => Move(-1);
    [RelayCommand]
    void Down() => Move(1);

    void Move(int offset)
    {
        if (SelectedRow is not { } row) return;
        var index = Rows.IndexOf(row);
        if (index + offset < 0 || index + offset >= Rows.Count) return;
        Rows.Move(index, index + offset);
        SelectedRow = row;
    }
}

/// Previews what joining a collection changes before it happens.
public sealed partial class AssignModel : DialogModel
{
    readonly MediaStore store;
    readonly Project project;
    readonly Release release;
    readonly IReadOnlySet<Guid> ids;

    public AssignModel(MediaStore store, Project project, Release release, IReadOnlySet<Guid> ids)
    {
        this.store = store;
        this.project = project;
        this.release = release;
        this.ids = ids;
        Tracks = project.Tracks.Where(t => ids.Contains(t.Id)).ToList();
        Preview = Tracks[0];
        Update();
    }

    public string Title => $"Add to “{release.Name}”";
    public string Subtitle => Tracks.Count > 1 ? $"Changes apply to all {Tracks.Count} selected tracks." : project.Title(Tracks[0]);
    public List<Track> Tracks { get; }
    public List<string> TrackTitles => Tracks.Select(project.Title).ToList();
    public bool Several => Tracks.Count > 1;
    [ObservableProperty] public partial Track Preview { get; set; }
    [ObservableProperty] public partial int PreviewIndex { get; set; }
    partial void OnPreviewIndexChanged(int value) { if (value >= 0 && value < Tracks.Count) { Preview = Tracks[value]; Update(); } }
    [ObservableProperty] public partial bool Album { get; set; } = true;
    [ObservableProperty] public partial bool Artist { get; set; } = true;
    [ObservableProperty] public partial bool Cover { get; set; } = true;
    partial void OnAlbumChanged(bool value) => Update();
    partial void OnArtistChanged(bool value) => Update();
    partial void OnCoverChanged(bool value) => Update();

    [ObservableProperty] public partial string AlbumBefore { get; set; } = "";
    [ObservableProperty] public partial string AlbumAfter { get; set; } = "";
    [ObservableProperty] public partial string ArtistBefore { get; set; } = "";
    [ObservableProperty] public partial string ArtistAfter { get; set; } = "";
    [ObservableProperty] public partial string AlbumArtistBefore { get; set; } = "";
    [ObservableProperty] public partial string AlbumArtistAfter { get; set; } = "";
    [ObservableProperty] public partial Bitmap? CoverBefore { get; set; }
    [ObservableProperty] public partial Bitmap? CoverAfter { get; set; }

    void Update()
    {
        var copy = project.Copy();
        copy.AddTracks(ids, copy.Releases.First(r => r.Id == release.Id), Album, Artist, Cover);
        var after = copy.Tracks.First(t => t.Id == Preview.Id);
        static string Dash(string s) => s.Length == 0 ? "—" : s;
        AlbumBefore = Dash(project.Value(Field.Album, Preview));
        AlbumAfter = Dash(copy.Value(Field.Album, after));
        ArtistBefore = Dash(project.Value(Field.Artist, Preview));
        ArtistAfter = Dash(copy.Value(Field.Artist, after));
        AlbumArtistBefore = Dash(project.Value(Field.AlbumArtist, Preview));
        AlbumArtistAfter = Dash(copy.Value(Field.AlbumArtist, after));
        CoverBefore = Covers.Load(store, project.Cover(Preview), 128);
        CoverAfter = Covers.Load(store, copy.Cover(after), 128);
    }
}

public sealed partial class IssueRow(ReviewIssue issue, Action<IReadOnlySet<Guid>> select) : ObservableObject
{
    public string Title => issue.Title;
    public string Count => Formatting.Quantity(issue.Tracks.Count, "track");
    [RelayCommand]
    void Select() => select(issue.Tracks);
}

public sealed partial class SendModel : DialogModel
{
    readonly IDialogs dialogs;
    public event Action<IReadOnlySet<Guid>>? SelectIssue;

    public SendModel(IDialogs dialogs, Project project, IReadOnlyList<Track> tracks, Settings settings, Destination destination)
    {
        this.dialogs = dialogs;
        Count = tracks.Count;
        Converting = tracks.Count(Spotify.NeedsEncoding);
        SpotifyFolder = settings.SpotifyFolder;
        AppleMusicFolder = settings.AppleMusicWatchFolder();
        OpenSpotify = settings.OpenSpotify;
        SkipDuplicates = settings.SkipDuplicates;
        Blocking = tracks.SelectMany(t => Fields.Validate(project.Patch(t)).Select(i => $"{project.Title(t)}: {i}")).Take(4).ToList();
        Issues = Review.Issues(project, tracks).Select(i => new IssueRow(i, ids => { SelectIssue?.Invoke(ids); Close(false); })).ToList();
        Destination = destination;
    }

    public int Count { get; }
    public int Converting { get; }
    public List<string> Blocking { get; }
    public List<IssueRow> Issues { get; }
    public bool HasIssues => Issues.Count > 0;
    public string Heading => Count == 1 ? "Send 1 Track" : $"Send {Count} Tracks";

    [ObservableProperty, NotifyPropertyChangedFor(nameof(ToAppleMusic), nameof(ToSpotify), nameof(ToFolder), nameof(Note), nameof(ActionTitle), nameof(CanSend), nameof(SkipLabel))]
    public partial Destination Destination { get; set; }
    public bool ToAppleMusic { get => Destination == Destination.AppleMusic; set { if (value) Destination = Destination.AppleMusic; } }
    public bool ToSpotify { get => Destination == Destination.Spotify; set { if (value) Destination = Destination.Spotify; } }
    public bool ToFolder { get => Destination == Destination.Folder; set { if (value) Destination = Destination.Folder; } }

    [ObservableProperty] public partial string SpotifyFolder { get; set; }
    [ObservableProperty, NotifyPropertyChangedFor(nameof(CanSend), nameof(AppleMusicFound), nameof(AppleMusicMissing))] public partial string? AppleMusicFolder { get; set; }
    public bool AppleMusicFound => AppleMusicFolder is not null;
    public bool AppleMusicMissing => AppleMusicFolder is null;
    [ObservableProperty] public partial bool OpenSpotify { get; set; }
    [ObservableProperty] public partial bool SkipDuplicates { get; set; }
    public bool CanSend => Blocking.Count == 0 && Count > 0 && (Destination != Destination.AppleMusic || AppleMusicFolder is not null);
    public string ActionTitle => Destination switch
    {
        Destination.AppleMusic => "Send to Apple Music",
        Destination.Spotify => "Send to Spotify",
        _ => "Export…",
    };
    public string SkipLabel => Destination == Destination.AppleMusic ? "Skip tracks already sent to Apple Music" : "Skip tracks already in that folder";
    public string Note => Destination switch
    {
        Destination.AppleMusic => "Verified copies go into Apple Music’s Automatically Add folder, and Apple Music adds them to your library with their tags and artwork. Keep Apple Music open while sending.",
        Destination.Spotify => (Converting == 0 ? "MP3 copies go" : $"{Formatting.Quantity(Converting, "AAC or Apple Lossless track")} will be converted to 320 kbps MP3, which Spotify can play on every device, and go") + " into the Spotify folder.",
        _ => "You’ll choose the folder next. Existing files are never overwritten.",
    };
    public const string SpotifySetup = "First time only: in Spotify, open Settings, turn on Show Local Files, click Add a source and choose this folder. To play on your phone, add the songs to a playlist and download it on the same Wi‑Fi.";
    public const string AppleMusicSetup = "LocalPress looks in your Music folder for Apple Music’s “Automatically Add to Apple Music” folder (or iTunes’ “Automatically Add to iTunes”). Its location is the Media folder shown in Apple Music › Settings › Files.";

    [RelayCommand]
    async Task ChangeSpotifyFolder()
    {
        if (await dialogs.OpenFolder("Choose the Spotify folder", SpotifyFolder) is { } folder) SpotifyFolder = folder;
    }

    [RelayCommand]
    void ShowSpotifyFolder()
    {
        Directory.CreateDirectory(SpotifyFolder);
        dialogs.Reveal(SpotifyFolder);
    }

    [RelayCommand]
    async Task ChooseAppleMusicFolder()
    {
        if (await dialogs.OpenFolder("Choose Apple Music’s Automatically Add folder", AppleMusicFolder) is { } folder) AppleMusicFolder = folder;
    }

    [RelayCommand]
    void ShowAppleMusicFolder()
    {
        if (AppleMusicFolder is { } folder) dialogs.Reveal(folder);
    }
}

public sealed record FilenameRow(string File, string Number, string Artist, string Title, bool NumberChanged, bool ArtistChanged, bool TitleChanged);

public sealed partial class FilenameTagsModel : DialogModel
{
    readonly Project project;
    readonly IReadOnlyList<Track> tracks;
    public FilenameTagsModel(Project project, IReadOnlyList<Track> tracks, FilenamePattern pattern)
    {
        this.project = project;
        this.tracks = tracks;
        Pattern = pattern;
        Update();
    }
    public IReadOnlyList<FilenamePattern> Patterns { get; } = FilenamePatterns.All;
    [ObservableProperty] public partial FilenamePattern Pattern { get; set; }
    partial void OnPatternChanged(FilenamePattern value) => Update();
    [ObservableProperty] public partial List<FilenameRow> Rows { get; set; } = [];
    [ObservableProperty] public partial string Summary { get; set; } = "";
    [ObservableProperty] public partial string ActionTitle { get; set; } = "";
    [ObservableProperty] public partial bool CanApply { get; set; }

    void Update()
    {
        var matches = 0;
        Rows = tracks.Select(t =>
        {
            var tags = Pattern.Tags(t.Source);
            if (tags is null) return new FilenameRow(t.FileName, "", "", "No match", false, false, false);
            matches++;
            string Show(Field f, out bool changed)
            {
                var old = project.Value(f, t);
                if (!tags.TryGetValue(f, out var value)) { changed = false; return old.Length == 0 ? "—" : old; }
                changed = value != old;
                return value;
            }
            return new FilenameRow(t.FileName, Show(Field.Track, out var n), Show(Field.Artist, out var a), Show(Field.Title, out var ti), n, a, ti);
        }).ToList();
        Summary = $"{Formatting.Quantity(matches, "match")} of {tracks.Count}";
        ActionTitle = "Apply to " + Formatting.Quantity(matches, "Track");
        CanApply = matches > 0;
    }
}

public sealed record LookupResult(Dictionary<Field, string> Tags, string? Cover);

public sealed partial class ChangeRow(CatalogChange change, bool included, Action<Field, bool> toggle) : ObservableObject
{
    public Field Field => change.Field;
    public string Label => change.Field.ShortLabel();
    public string Current => change.Current.Length == 0 ? "—" : change.Current;
    public string New => change.Kind switch
    {
        ChangeKind.Same => "Unchanged",
        ChangeKind.Missing => "Not in this match",
        _ => change.New ?? "—",
    };
    public bool Changed => change.Kind == ChangeKind.Changed;
    public double Dim => change.Kind == ChangeKind.Skipped ? 0.45 : 1;
    public bool Included { get => included; set { included = value; toggle(Field, value); } }
}

public sealed partial class LookupModel : DialogModel
{
    readonly MediaStore store;
    readonly Project project;
    readonly Track track;
    readonly Settings settings;
    readonly string userAgent = Catalog.UserAgent(typeof(LookupModel).Assembly.GetName().Version?.ToString(3) ?? "1.0", "https://github.com/em4ntor/LocalPress");
    readonly Dictionary<Guid, Bitmap?> coverCache = [];
    CancellationTokenSource? coverLoad;

    public LookupModel(MediaStore store, Project project, Track track, Settings settings)
    {
        this.store = store;
        this.project = project;
        this.track = track;
        this.settings = settings;
        Title = project.Value(Field.Title, track) is { Length: > 0 } t ? t : Path.GetFileNameWithoutExtension(track.Source);
        Artist = project.Value(Field.Artist, track);
        CurrentCover = Covers.Load(store, project.Cover(track), 192);
    }

    [ObservableProperty] public partial string Title { get; set; }
    [ObservableProperty] public partial string Artist { get; set; }
    public ObservableCollection<CatalogHit> Hits { get; } = [];
    [ObservableProperty, NotifyPropertyChangedFor(nameof(HasHit), nameof(NoHit))] public partial CatalogHit? Hit { get; set; }
    public bool HasHit => Hit is not null;
    public bool NoHit => Hit is null;
    [ObservableProperty] public partial string Message { get; set; } = "Search to see matching recordings.";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Idle))] public partial bool Busy { get; set; }
    public bool Idle => !Busy;
    [ObservableProperty] public partial List<ChangeRow> Changes { get; set; } = [];
    public Bitmap? CurrentCover { get; }
    [ObservableProperty] public partial Bitmap? NewCover { get; set; }
    [ObservableProperty] public partial string CoverState { get; set; } = "";
    [ObservableProperty] public partial string ApplyLabel { get; set; } = "Apply";
    [ObservableProperty] public partial bool CanApply { get; set; }
    public LookupResult? Result { get; private set; }

    public bool UseCover
    {
        get => settings.CatalogCover;
        set { settings.CatalogCover = value; OnPropertyChanged(); Update(); }
    }

    partial void OnHitChanged(CatalogHit? value)
    {
        Update();
        _ = LoadCover(value);
    }

    void Update()
    {
        var fields = settings.CatalogFields.ToHashSet();
        if (Hit is null) { Changes = []; ApplyLabel = "Apply"; CanApply = false; return; }
        var current = Catalog.Importable.ToDictionary(f => f, f => project.Value(f, track));
        Changes = Catalog.Changes(current, Hit, fields).Select(c => new ChangeRow(c, fields.Contains(c.Field), Toggle)).ToList();
        var count = Catalog.Importable.Count(f => fields.Contains(f) && Hit.Tags.ContainsKey(f));
        ApplyLabel = (count, UseCover) switch
        {
            (0, true) => "Apply Cover",
            (_, true) => "Apply Cover and " + Formatting.Quantity(count, "Tag"),
            _ => "Apply " + Formatting.Quantity(count, "Tag"),
        };
        CanApply = !Busy && (count > 0 || (UseCover && Hit.ReleaseId is not null));
    }

    void Toggle(Field field, bool on)
    {
        if (on && !settings.CatalogFields.Contains(field)) settings.CatalogFields.Add(field);
        if (!on) settings.CatalogFields.Remove(field);
        Update();
    }

    [RelayCommand]
    void AllParts() { settings.CatalogFields = [.. Catalog.Importable]; UseCover = true; }
    [RelayCommand]
    void TagsOnly() { settings.CatalogFields = [.. Catalog.Importable]; UseCover = false; }
    [RelayCommand]
    void CoverOnly() { settings.CatalogFields = []; UseCover = true; }

    [RelayCommand]
    async Task Search()
    {
        if (Busy || Title.Trim().Length == 0) return;
        Busy = true;
        Hits.Clear();
        Hit = null;
        Message = "Searching MusicBrainz…";
        try
        {
            var hits = await Catalog.Search(Title, Artist, userAgent, attempt => Avalonia.Threading.Dispatcher.UIThread.Post(() =>
                Message = $"MusicBrainz is busy. Trying again ({attempt} of {Catalog.RetryDelays.Length})…"));
            foreach (var hit in hits) Hits.Add(hit);
            Message = hits.Count == 0 ? "No matches. Try another title or artist." : $"{hits.Count} matches.";
        }
        catch (Exception e)
        {
            Message = e is HttpRequestException or TaskCanceledException ? "MusicBrainz couldn’t be reached. Check your connection and try again." : e.Message;
        }
        finally
        {
            Busy = false;
            Update();
        }
    }

    async Task LoadCover(CatalogHit? hit)
    {
        coverLoad?.Cancel();
        NewCover = null;
        if (hit?.ReleaseId is not { } release) { CoverState = hit is null ? "" : "No cover"; return; }
        if (coverCache.TryGetValue(release, out var cached)) { NewCover = cached; CoverState = cached is null ? "No cover" : ""; return; }
        var cancel = coverLoad = new CancellationTokenSource();
        CoverState = "Loading…";
        try
        {
            var data = await Catalog.Fetch(Catalog.CoverUri(release, 250), userAgent, cancel: cancel.Token);
            coverCache[release] = NewCover = Covers.Decode(data, 192);
            CoverState = NewCover is null ? "No cover" : "";
        }
        catch (Exception) when (!cancel.IsCancellationRequested)
        {
            coverCache[release] = null;
            CoverState = "No cover";
        }
        catch (Exception) { }
    }

    [RelayCommand]
    async Task Apply()
    {
        if (Hit is not { } hit) return;
        Busy = true;
        CanApply = false;
        try
        {
            string? key = null;
            if (UseCover)
            {
                if (hit.ReleaseId is not { } release) throw new PressException("This match has no release, so it has no cover.");
                key = store.StoreImage(await Catalog.Fetch(Catalog.CoverUri(release, 500), userAgent));
            }
            var fields = settings.CatalogFields.ToHashSet();
            Result = new LookupResult(hit.Tags.Where(t => fields.Contains(t.Key)).ToDictionary(), key);
            Close(true);
        }
        catch (Exception e)
        {
            Message = (e is HttpRequestException ? "The cover couldn’t be downloaded." : e.Message) + (UseCover ? " To apply just the tags, uncheck Front Cover." : "");
        }
        finally
        {
            Busy = false;
            Update();
        }
    }
}

public sealed record CompareRow(string Label, string Left, string Right, bool Differs);

public sealed partial class CompareModel : DialogModel
{
    public CompareModel(MediaStore store, Project project, Track a, Track b, Player player)
    {
        Player = player;
        A = Side(store, project, a);
        B = Side(store, project, b);
        Rows = Fields.All.Select(f => (f, l: project.Value(f, a), r: project.Value(f, b)))
            .Where(x => x.l.Length > 0 || x.r.Length > 0)
            .Select(x => new CompareRow(x.f.ShortLabel(), x.l.Length == 0 ? "—" : x.l, x.r.Length == 0 ? "—" : x.r, x.l != x.r)).ToList();
    }

    static CompareSide Side(MediaStore store, Project project, Track t) => new(t.Id, project.Title(t), t.Source,
        $"{t.Format} · {Formatting.Time(t.Duration)} · {Formatting.Bytes(t.Bytes)}", Covers.Load(store, project.Cover(t), 192), project.Value(Field.Artist, t));

    public Player Player { get; }
    public CompareSide A { get; }
    public CompareSide B { get; }
    public List<CompareRow> Rows { get; }
    public Guid? Keep { get; private set; }

    [RelayCommand]
    void KeepA() { Keep = A.Id; Close(true); }
    [RelayCommand]
    void KeepB() { Keep = B.Id; Close(true); }
    [RelayCommand]
    Task PlayA() => Player.Toggle(A.Path, A.Title, A.Artist);
    [RelayCommand]
    Task PlayB() => Player.Toggle(B.Path, B.Title, B.Artist);
}

public sealed record CompareSide(Guid Id, string Title, string Path, string Details, Bitmap? Cover, string Artist);

public sealed partial class RangeItem(ClipRange range, Action<RangeItem> remove) : ObservableObject
{
    public ClipRange Range { get; } = range;
    public string Text => $"{ClipRange.Format(Range.Start)} – {ClipRange.Format(Range.End)}";
    public string Length => Formatting.Time(Range.Length) + (Range.Length < 60 ? $" ({Range.Length:0.0} s)" : "");
    [RelayCommand]
    void Remove() => remove(this);
}

/// Draw ranges on a waveform. Each range becomes its own file.
public sealed partial class TrimModel : DialogModel
{
    readonly string ffmpeg;
    readonly Dictionary<string, Waveform> loaded = [];

    public TrimModel(List<string> files, string ffmpeg, IEnumerable<ClipRange> ranges, Player player)
    {
        Files = files;
        this.ffmpeg = ffmpeg;
        Player = player;
        foreach (var r in ranges) Ranges.Add(new RangeItem(r, Remove));
        File = files[0];
    }

    public List<string> Files { get; }
    public bool SeveralFiles => Files.Count > 1;
    public Player Player { get; }
    public ObservableCollection<RangeItem> Ranges { get; } = [];
    [ObservableProperty] public partial string File { get; set; }
    partial void OnFileChanged(string value) { Player.Stop(); _ = Load(); }
    [ObservableProperty] public partial Waveform? Waveform { get; set; }
    [ObservableProperty] public partial string Message { get; set; } = "Reading audio…";
    [ObservableProperty] public partial bool HasRanges { get; set; }
    public string Subtitle => SeveralFiles
        ? $"The same ranges apply to all {Files.Count} files. Drag across the waveform to add a range."
        : "Drag across the waveform to add a range. Each range becomes its own file.";

    public async Task Load()
    {
        Waveform = null;
        Message = "Reading audio…";
        try
        {
            var file = File;
            if (!loaded.TryGetValue(file, out var waveform)) loaded[file] = waveform = await LocalPress.Core.Waveform.Load(ffmpeg, file);
            if (file == File) { Waveform = waveform; Message = ""; }
        }
        catch (Exception e) { Message = e.Message; }
        HasRanges = Ranges.Count > 0;
    }

    public void Add(double start, double end)
    {
        if (Waveform is null) return;
        (start, end) = (Math.Clamp(Math.Min(start, end), 0, Waveform.Duration), Math.Clamp(Math.Max(start, end), 0, Waveform.Duration));
        if (end - start < 0.2) return;
        start = Math.Round(start, 1);
        end = Math.Round(end, 1);
        var items = Ranges.Append(new RangeItem(new ClipRange(start, end), Remove)).OrderBy(r => r.Range.Start).ToList();
        Ranges.Clear();
        foreach (var item in items) Ranges.Add(item);
        HasRanges = true;
    }

    void Remove(RangeItem item)
    {
        Ranges.Remove(item);
        HasRanges = Ranges.Count > 0;
    }

    [RelayCommand]
    void Clear() { Ranges.Clear(); HasRanges = false; }

    [RelayCommand]
    Task PlayRange(RangeItem item) => Play(item.Range.Start);

    public async Task Play(double at)
    {
        if (Player.Source == File) { Player.Seek(at); if (!Player.Playing) await Player.Toggle(File, "", ""); }
        else await Player.Toggle(File, System.IO.Path.GetFileName(File), "", at);
    }

    [RelayCommand]
    async Task TogglePlay() => await Player.Toggle(File, System.IO.Path.GetFileName(File), "");
}

public sealed partial class SettingsModel(Settings settings, MediaStore store, IDialogs dialogs, Engine? engine = null) : DialogModel
{
    /// The link downloader (yt-dlp) needs updating when sites change, often more often than LocalPress is released.
    [ObservableProperty] public partial string DownloaderStatus { get; set; } = engine is null ? "The converter engine is missing." : "Checking…";
    [ObservableProperty, NotifyCanExecuteChangedFor(nameof(UpdateDownloaderCommand))] public partial bool DownloaderBusy { get; set; }
    bool CanUpdateDownloader => engine is not null && !DownloaderBusy;

    /// Show the version in use; called when the window opens.
    public async Task LoadDownloader()
    {
        if (engine is null) return;
        try
        {
            var (version, updated) = await engine.DownloaderVersion();
            DownloaderStatus = updated ? $"Version {version} (updated)" : $"Version {version} (included with LocalPress)";
        }
        catch (Exception e) when (e is PressException or IOException or System.ComponentModel.Win32Exception) { DownloaderStatus = e.Message; }
    }

    [RelayCommand(CanExecute = nameof(CanUpdateDownloader))]
    async Task UpdateDownloader()
    {
        DownloaderBusy = true;
        DownloaderStatus = "Checking for a newer version…";
        try
        {
            var (version, changed) = await engine!.UpdateDownloader((stage, _) => Dispatcher.UIThread.Post(() => DownloaderStatus = stage));
            DownloaderStatus = changed ? $"Updated to version {version}." : $"Version {version} is the newest.";
        }
        catch (Exception e) when (e is PressException or IOException or System.ComponentModel.Win32Exception) { DownloaderStatus = "Could not update: " + e.Message; }
        finally { DownloaderBusy = false; }
    }

    public Settings Settings { get; } = settings;
    public string WorkspaceFolder => store.Root;
    public string AppleMusicFolder => Settings.AppleMusicWatchFolder() ?? "Not found";
    public bool AppleMusicChosen => Settings.AppleMusicFolder is not null;
    public string SpotifyFolder => Settings.SpotifyFolder;
    public string ConvertFolder => Settings.ConvertFolder;
    public ObservableCollection<ConversionPreset> Presets { get; } = new(settings.Presets);
    public bool NoPresets => Presets.Count == 0;
    public bool SkipDuplicates { get => Settings.SkipDuplicates; set => Settings.SkipDuplicates = value; }
    public bool OpenSpotify { get => Settings.OpenSpotify; set => Settings.OpenSpotify = value; }

    [RelayCommand]
    async Task ChooseAppleMusic()
    {
        if (await dialogs.OpenFolder("Choose Apple Music’s Automatically Add folder", Settings.AppleMusicWatchFolder()) is { } folder)
        {
            Settings.AppleMusicFolder = folder;
            OnPropertyChanged(nameof(AppleMusicFolder));
            OnPropertyChanged(nameof(AppleMusicChosen));
        }
    }

    [RelayCommand]
    void FindAppleMusic()
    {
        Settings.AppleMusicFolder = null;
        OnPropertyChanged(nameof(AppleMusicFolder));
        OnPropertyChanged(nameof(AppleMusicChosen));
    }

    [RelayCommand]
    async Task ChooseSpotify()
    {
        if (await dialogs.OpenFolder("Choose the Spotify folder", Settings.SpotifyFolder) is { } folder) { Settings.SpotifyFolder = folder; OnPropertyChanged(nameof(SpotifyFolder)); }
    }

    [RelayCommand]
    async Task ChooseConvert()
    {
        if (await dialogs.OpenFolder("Save conversions to", Settings.ConvertFolder) is { } folder) { Settings.ConvertFolder = folder; OnPropertyChanged(nameof(ConvertFolder)); }
    }

    [RelayCommand]
    void ShowWorkspace() { Directory.CreateDirectory(store.Root); dialogs.Reveal(store.Root); }

    [RelayCommand]
    void ShowPrepared() { Directory.CreateDirectory(store.Prepared); dialogs.Reveal(store.Prepared); }

    [RelayCommand]
    void DeletePreset(ConversionPreset preset)
    {
        Settings.Presets.RemoveAll(p => p.Id == preset.Id);
        Presets.Remove(preset);
        OnPropertyChanged(nameof(NoPresets));
    }
}
