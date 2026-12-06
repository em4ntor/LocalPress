// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// The workspace window: projects, collections, the track list, the inspector, sending and converting.
public sealed partial class MainViewModel : ObservableObject
{
    public MediaStore Store { get; }
    public Engine? Engine { get; }
    public Player Player { get; }
    public IDialogs? Dialogs { get; set; }
    public Settings Settings { get; }
    Library library;
    /// Set when the workspace file couldn't be read: it is then never overwritten.
    readonly bool readOnly;
    readonly List<Library> undoStack = [];
    readonly List<Library> redoStack = [];
    const int UndoLimit = 40;
    HashSet<Guid> selection = [];
    HashSet<Guid> duplicates = [];

    public ObservableCollection<Project> Projects { get; } = [];
    public ObservableCollection<NavItem> Navigation { get; } = [];
    public ObservableCollection<TrackItem> Visible { get; } = [];
    public ObservableCollection<FieldEditor> Editors { get; }
    public ObservableCollection<FieldEditor> MoreEditors { get; }
    public ObservableCollection<ReceiptItem> History { get; } = [];
    public ObservableCollection<Release> Releases { get; } = [];
    public IReadOnlyList<TrackSort> Sorts { get; } = Enum.GetValues<TrackSort>();

    public MainViewModel(MediaStore store, Engine? engine)
    {
        Store = store;
        Engine = engine;
        Settings = Settings.Load(store);
        Player = new Player(Path.Combine(store.Root, "Preview"), () => Engine?.FFmpeg) { Volume = Settings.Volume };
        Player.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(Player.Failure) && Player.Failure is { } failure) Status = failure;
            if (e.PropertyName == nameof(Player.Playing)) OnPropertyChanged(nameof(PlayLabel));
        };
        Editors = new(new[] { Field.Title, Field.Artist, Field.Album, Field.AlbumArtist, Field.Genre, Field.Date, Field.Track, Field.Disc }
            .Select(f => new FieldEditor(f, Commit)));
        MoreEditors = new(Fields.All.Except(Editors.Select(e => e.Field)).Select(f => new FieldEditor(f, Commit)));
        try
        {
            library = store.LoadLibrary();
            foreach (var receipt in store.History()) History.Add(new ReceiptItem(receipt));
            Status = library.Project.Tracks.Count == 0 ? "Add music to get started" : "Workspace ready";
        }
        catch (Exception e)
        {
            library = Library.Empty();
            readOnly = true;
            Status = "The workspace could not be read, so changes won’t be saved: " + e.Message;
        }
        Grid = Settings.Grid;
        ThumbSize = Settings.ThumbSize;
        sort = Settings.Sort;
        Inspector = Settings.Inspector;
        InitializeConversion();
        Refresh();
    }

    Project Project => library.Project;

    // MARK: Navigation

    [ObservableProperty, NotifyPropertyChangedFor(nameof(IsLibrary), nameof(IsConvert), nameof(IsJobs), nameof(IsHistory), nameof(ShowInspector), nameof(Heading), nameof(Subheading), nameof(JobList), nameof(IsPastPage), nameof(JobsEmpty))]
    public partial Page Page { get; set; }
    public bool IsPastPage => Page == Page.PastConversions;
    public bool IsLibrary => Page == Page.Library;
    public bool IsConvert => Page == Page.Convert;
    public bool IsJobs => Page is Page.Queue or Page.PastConversions;
    public bool IsHistory => Page == Page.History;

    [ObservableProperty] public partial Scope Scope { get; set; } = Scope.All;
    partial void OnScopeChanged(Scope value)
    {
        EditingDefaults = value.Kind == ScopeKind.Release;
        selection.Clear();
        Filter();
    }

    [ObservableProperty] public partial NavItem? SelectedNav { get; set; }
    partial void OnSelectedNavChanged(NavItem? value)
    {
        if (value is null || value.IsHeader) return;
        Page = value.Page;
        if (value.Scope is { } scope && scope != Scope) Scope = scope;
    }

    void Navigate(Page page, Scope? scope = null)
    {
        if (scope is not null) Scope = scope;
        Page = page;
        SelectedNav = Navigation.FirstOrDefault(n => !n.IsHeader && n.Page == page && (page != Page.Library || n.Scope == Scope));
    }

    public Release? ActiveRelease => Scope.Release is { } id ? Project.Releases.FirstOrDefault(r => r.Id == id) : null;
    public bool InRelease => ActiveRelease is not null;
    public string ReleaseKindName => ActiveRelease?.Kind.Name() ?? "";
    public Bitmap? ReleaseCover => Covers.Load(Store, ActiveRelease?.Cover, 256);

    /// In a collection, the inspector edits the collection's shared values instead of the selected tracks.
    [ObservableProperty, NotifyPropertyChangedFor(nameof(InspectorTitle), nameof(HasInspectorContent))]
    public partial bool EditingDefaults { get; set; }
    partial void OnEditingDefaultsChanged(bool value) => LoadInspector();

    public string Heading => Page switch
    {
        Page.Convert => "Convert",
        Page.Queue => "Queue",
        Page.PastConversions => "Past Conversions",
        Page.History => "Export History",
        _ => Scope.Kind switch
        {
            ScopeKind.Ungrouped => "Ungrouped",
            ScopeKind.Duplicates => "Possible Duplicates",
            ScopeKind.Kind => Scope.ReleaseKind!.Value.Plural(),
            ScopeKind.Release => ActiveRelease?.Name ?? "Collection",
            _ => "All Tracks",
        },
    };

    public string Subheading
    {
        get
        {
            if (Page != Page.Library) return Page switch
            {
                Page.Convert => "Links and local media become new MP3, M4A, FLAC, WAV or video files. Originals stay untouched.",
                Page.Queue => Jobs.Count == 0 ? "Nothing is converting." : Formatting.Quantity(Jobs.Count, "conversion") + " waiting or running",
                Page.PastConversions => "Finished, failed and cancelled conversions.",
                _ => "Every copy LocalPress has sent or exported, newest first.",
            };
            var tracks = Visible.Select(v => v.Track).ToList();
            var parts = new List<string> { Formatting.Quantity(tracks.Count, "track") };
            var collections = tracks.Select(t => t.ReleaseId).OfType<Guid>().Distinct().Count();
            if (collections > 0 && Scope.Kind != ScopeKind.Release) parts.Add(Formatting.Quantity(collections, "collection"));
            var seconds = tracks.Sum(t => t.Duration);
            if (seconds >= 60) parts.Add(Formatting.Duration(seconds));
            return string.Join(" · ", parts);
        }
    }

    void BuildNavigation()
    {
        var keep = SelectedNav;
        var items = new List<NavItem>
        {
            new() { Title = "Library", IsHeader = true },
            new() { Title = "All Tracks", Icon = Icons.Music, Scope = Scope.All, Count = Project.Tracks.Count.ToString() },
            new() { Title = "Ungrouped", Icon = Icons.Ungrouped, Scope = new(ScopeKind.Ungrouped), Count = Project.Tracks.Count(t => t.ReleaseId is null).ToString() },
        };
        if (duplicates.Count > 0)
            items.Add(new() { Title = "Possible Duplicates", Icon = Icons.Duplicate, Scope = new(ScopeKind.Duplicates), Count = duplicates.Count.ToString() });
        if (Project.Releases.Count > 0)
        {
            items.Add(new() { Title = "Collections", IsHeader = true });
            foreach (var kind in ReleaseKinds.All.Where(k => Project.Releases.Any(r => r.Kind == k)))
            {
                items.Add(new() { Title = kind.Plural(), Icon = Icons.Kind(kind), Scope = new(ScopeKind.Kind, ReleaseKind: kind), Count = Project.Releases.Count(r => r.Kind == kind).ToString() });
                foreach (var release in Project.Releases.Where(r => r.Kind == kind).OrderBy(r => r.Name, StringComparer.CurrentCultureIgnoreCase))
                    items.Add(new() { Title = release.Name, Scope = new(ScopeKind.Release, release.Id), Count = Project.Members(release).Count().ToString() });
            }
        }
        items.Add(new() { Title = "Convert", IsHeader = true });
        items.Add(new() { Title = "Convert", Icon = Icons.Convert, Page = Page.Convert });
        items.Add(new() { Title = "Queue", Icon = Icons.Queue, Page = Page.Queue, Count = Jobs.Count == 0 ? "" : Jobs.Count.ToString() });
        items.Add(new() { Title = "Past Conversions", Icon = Icons.Clock, Page = Page.PastConversions });
        items.Add(new() { Title = "Sent", IsHeader = true });
        items.Add(new() { Title = "Export History", Icon = Icons.History, Page = Page.History });
        Navigation.Clear();
        foreach (var item in items) Navigation.Add(item);
        SelectedNav = Navigation.FirstOrDefault(n => !n.IsHeader && n.Page == Page && (Page != Page.Library || n.Scope == Scope))
                      ?? (keep is null ? Navigation[1] : null);
    }

    // MARK: Projects

    [ObservableProperty] public partial Project? CurrentProject { get; set; }
    partial void OnCurrentProjectChanged(Project? value)
    {
        if (value is null || value.Id == library.Current) return;
        library.Current = value.Id;
        Player.Stop();
        Search = "";
        Scope = Scope.All;
        Save();
        Refresh();
        Navigate(Page.Library, Scope.All);
        Status = "Opened " + value.Name;
    }

    [RelayCommand]
    async Task NewProject()
    {
        if (Dialogs is null) return;
        var prompt = new PromptModel("New Project", "Projects keep separate tracks and collections.", "Name", "New Project", "Create");
        if (!await Dialogs.Show(prompt)) return;
        Checkpoint();
        var project = new Project { Name = prompt.Text.Trim() };
        library.Projects.Add(project);
        library.Current = project.Id;
        Scope = Scope.All;
        Save();
        Refresh();
        Navigate(Page.Library, Scope.All);
    }

    [RelayCommand]
    async Task RenameProject()
    {
        if (Dialogs is null) return;
        var prompt = new PromptModel("Rename Project", "", "Name", Project.Name, "Rename");
        if (!await Dialogs.Show(prompt)) return;
        Edit(p => p.Name = prompt.Text.Trim());
    }

    // MARK: Library state

    [ObservableProperty] public partial string Status { get; set; } = "";
    [ObservableProperty] public partial string Search { get; set; } = "";
    partial void OnSearchChanged(string value) => Filter();

    [ObservableProperty, NotifyPropertyChangedFor(nameof(IsList))] public partial bool Grid { get; set; }
    public bool IsList => !Grid;
    partial void OnGridChanged(bool value) { Settings.Grid = value; Settings.Save(Store); }
    [ObservableProperty] public partial double ThumbSize { get; set; }
    partial void OnThumbSizeChanged(double value) => Settings.ThumbSize = value;
    TrackSort sort;
    public TrackSort Sort
    {
        get => sort;
        set
        {
            if (!SetProperty(ref sort, value)) return;
            Settings.Sort = value;
            Settings.Save(Store);
            Filter();
        }
    }
    [ObservableProperty, NotifyPropertyChangedFor(nameof(ShowInspector))] public partial bool Inspector { get; set; }
    partial void OnInspectorChanged(bool value) { Settings.Inspector = value; Settings.Save(Store); }
    public bool ShowInspector => Inspector && IsLibrary;
    public bool IsEmpty => Project.Tracks.Count == 0;
    public bool NothingMatches => !IsEmpty && Visible.Count == 0;

    /// Rebuild everything that depends on the workspace after a change.
    void Refresh()
    {
        if (Projects.Select(p => p.Id).SequenceEqual(library.Projects.Select(p => p.Id)) is false || Projects.Any(p => !library.Projects.Contains(p)))
        {
            Projects.Clear();
            foreach (var p in library.Projects) Projects.Add(p);
        }
        CurrentProject = Project;
        if (Scope.Release is { } id && Project.Releases.All(r => r.Id != id)) Scope = Scope.All;
        if (Scope.Kind == ScopeKind.Kind && Project.Releases.All(r => r.Kind != Scope.ReleaseKind)) Scope = Scope.All;
        duplicates = Review.Duplicates(Project);
        if (Scope.Kind == ScopeKind.Duplicates && duplicates.Count == 0) Scope = Scope.All;
        Releases.Clear();
        foreach (var release in Project.Releases.OrderBy(r => r.Name, StringComparer.CurrentCultureIgnoreCase)) Releases.Add(release);
        BuildNavigation();
        Filter();
        OnPropertyChanged(nameof(CanUndo));
        OnPropertyChanged(nameof(CanRedo));
        OnPropertyChanged(nameof(IsEmpty));
    }

    void Filter()
    {
        var search = Search.Trim();
        var kindReleases = Scope.Kind == ScopeKind.Kind ? Project.Releases.Where(r => r.Kind == Scope.ReleaseKind).Select(r => r.Id).ToHashSet() : [];
        var tracks = Project.Tracks.Where(t => Scope.Kind switch
        {
            ScopeKind.Ungrouped => t.ReleaseId is null,
            ScopeKind.Duplicates => duplicates.Contains(t.Id),
            ScopeKind.Release => t.ReleaseId == Scope.Release,
            ScopeKind.Kind => t.ReleaseId is { } r && kindReleases.Contains(r),
            _ => true,
        });
        var items = tracks.Sorted(Sort, Project).Select(t => new TrackItem(t, Project, Store, duplicates.Contains(t.Id)))
            .Where(i => i.Matches(search)).ToList();
        Visible.Clear();
        foreach (var item in items) Visible.Add(item);
        selection.IntersectWith(items.Select(i => i.Id));
        Dialogs?.Select(Visible.Where(v => selection.Contains(v.Id)).ToList());
        OnPropertyChanged(nameof(Heading));
        OnPropertyChanged(nameof(Subheading));
        OnPropertyChanged(nameof(NothingMatches));
        OnPropertyChanged(nameof(ActiveRelease));
        OnPropertyChanged(nameof(InRelease));
        OnPropertyChanged(nameof(ReleaseKindName));
        OnPropertyChanged(nameof(ReleaseCover));
        LoadInspector();
    }

    // MARK: Saving and undo

    void Save()
    {
        if (readOnly) return;
        try { Store.SaveLibrary(library); }
        catch (Exception e) { Status = "Could not save the workspace: " + e.Message; }
    }

    public void Flush()
    {
        StopConversions();
        Player.Stop();
        Settings.Volume = Player.Volume;
        Settings.Save(Store);
        Save();
    }

    void Checkpoint()
    {
        undoStack.Add(library.Copy());
        if (undoStack.Count > UndoLimit) undoStack.RemoveAt(0);
        redoStack.Clear();
    }

    /// Every workspace change goes through here so it can be undone.
    void Edit(Action<Project> change)
    {
        Checkpoint();
        change(Project);
        Project.PruneReleases();
        Save();
        Refresh();
    }

    public bool CanUndo => undoStack.Count > 0 && !Sending;
    public bool CanRedo => redoStack.Count > 0 && !Sending;

    [RelayCommand]
    void Undo()
    {
        if (!CanUndo) return;
        redoStack.Add(library);
        library = undoStack[^1];
        undoStack.RemoveAt(undoStack.Count - 1);
        Save();
        Refresh();
        Status = "Undone";
    }

    [RelayCommand]
    void Redo()
    {
        if (!CanRedo) return;
        undoStack.Add(library);
        library = redoStack[^1];
        redoStack.RemoveAt(redoStack.Count - 1);
        Save();
        Refresh();
        Status = "Redone";
    }

    // MARK: Adding music

    static readonly HashSet<string> Convertible = [".flac", ".wav", ".aif", ".aiff", ".caf", ".ogg", ".opus", ".wma", ".aac", ".mp4", ".mkv", ".mov", ".webm", ".m4v"];

    [RelayCommand]
    async Task AddFiles()
    {
        if (Dialogs is null) return;
        await AddPaths(await Dialogs.OpenFiles("Add music", true, "*.mp3", "*.m4a", "*.flac", "*.wav", "*.aif", "*.aiff", "*.ogg", "*.opus", "*.wma", "*.mp4", "*.mkv", "*.mov", "*.webm"));
    }

    [RelayCommand]
    async Task AddFolder()
    {
        if (Dialogs is null || await Dialogs.OpenFolder("Add a folder of music") is not { } folder) return;
        await AddPaths([folder]);
    }

    [ObservableProperty] public partial bool Busy { get; set; }

    /// Add MP3 and M4A files to the project; other media goes to Convert. A single dropped folder can become a collection.
    public async Task AddPaths(IReadOnlyCollection<string> paths)
    {
        if (Busy || paths.Count == 0) return;
        Busy = true;
        try
        {
            var files = paths.SelectMany(p => Directory.Exists(p)
                ? Directory.EnumerateFiles(p, "*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true }).Order(StringComparer.CurrentCultureIgnoreCase)
                : (IEnumerable<string>)[p]).ToList();
            var audio = files.Where(f => Tags.Formats.Contains(Path.GetExtension(f).ToLowerInvariant())).ToList();
            var media = files.Where(f => Convertible.Contains(Path.GetExtension(f).ToLowerInvariant())).ToList();
            var known = Project.Tracks.ToDictionary(t => (t.Source.ToLowerInvariant(), t.Digest), t => t.Id);
            var problems = new List<string>();
            var added = new List<Track>();
            var already = new List<Guid>();
            var now = DateTime.UtcNow;
            for (var i = 0; i < audio.Count; i++)
            {
                Status = $"Reading {i + 1} of {audio.Count} · {Path.GetFileName(audio[i])}";
                try
                {
                    var file = audio[i];
                    var track = await Task.Run(() => Store.Inspect(file));
                    if (known.TryGetValue((track.Source.ToLowerInvariant(), track.Digest), out var existing)) { already.Add(existing); continue; }
                    track.Added = now;
                    added.Add(track);
                }
                catch (Exception e) { problems.Add($"{Path.GetFileName(audio[i])}: {e.Message}"); }
            }
            if (added.Count > 0)
            {
                Edit(p => p.Tracks.AddRange(added));
                Navigate(Page.Library, Scope.All);
                Search = "";
                SelectIds(added.Select(t => t.Id));
            }
            else if (already.Count > 0) SelectIds(already);
            Status = (added.Count, problems.Count) switch
            {
                (0, 0) when media.Count > 0 => "",
                (0, 0) when already.Count > 0 => "Already in this project",
                (0, 0) => "No supported tracks found",
                (_, 0) => "Added " + Formatting.Quantity(added.Count, "track"),
                _ => $"Added {added.Count}; {problems.Count} could not be read: {problems[0]}",
            };
            if (media.Count > 0)
            {
                foreach (var file in media.Where(f => !ConvertFiles.Contains(f))) ConvertFiles.Add(file);
                Navigate(Page.Convert);
                Status = "Ready to convert " + Formatting.Quantity(ConvertFiles.Count, "file");
            }
            else if (paths.Count == 1 && Directory.Exists(paths.First()) && added.Count > 1 && Dialogs is not null)
            {
                await SetUpCollection(added, Path.GetFileName(Path.TrimEndingDirectorySeparator(paths.First())));
            }
        }
        finally
        {
            Busy = false;
        }
    }

    // MARK: Selection and inspector

    public IReadOnlyList<Track> Selected => Project.Tracks.Where(t => selection.Contains(t.Id)).ToList();
    /// The selection, or everything visible when nothing is selected.
    public IReadOnlyList<Track> Targets => selection.Count > 0 ? Selected : Visible.Select(v => v.Track).ToList();
    public int SelectionCount => selection.Count;
    public bool HasSelection => selection.Count > 0;
    public bool SingleSelection => selection.Count == 1;
    public bool PairSelected => selection.Count == 2;

    public void UpdateSelection(IEnumerable<TrackItem> items)
    {
        var ids = items.Select(i => i.Id).ToHashSet();
        if (ids.SetEquals(selection)) return;
        selection = ids;
        LoadInspector();
    }

    void SelectIds(IEnumerable<Guid> ids)
    {
        selection = ids.ToHashSet();
        Dialogs?.Select(Visible.Where(v => selection.Contains(v.Id)).ToList());
        LoadInspector();
    }

    [RelayCommand]
    void SelectAll() => SelectIds(Visible.Select(v => v.Id));

    [ObservableProperty] public partial string InspectorSubtitle { get; set; } = "";
    [ObservableProperty] public partial Bitmap? SelectionCover { get; set; }
    [ObservableProperty] public partial bool CoverMixed { get; set; }
    [ObservableProperty] public partial bool HasCover { get; set; }
    [ObservableProperty] public partial string FileDetails { get; set; } = "";
    [ObservableProperty] public partial string FilePath { get; set; } = "";
    [ObservableProperty] public partial bool FileMissing { get; set; }
    public string InspectorTitle => EditingDefaults && ActiveRelease is { } r ? r.Name
        : selection.Count switch { 0 => "No Selection", 1 => Project.Title(Selected[0]), var n => $"{n} Tracks" };
    public bool HasInspectorContent => EditingDefaults || selection.Count > 0;

    void LoadInspector()
    {
        var tracks = Selected;
        var release = EditingDefaults ? ActiveRelease : null;
        foreach (var editor in Editors.Concat(MoreEditors))
        {
            if (release is not null)
            {
                var members = Project.Members(release).ToList();
                editor.Load([release.Shared.GetValueOrDefault(editor.Field, "")],
                    members.Select(t => t.Original.GetValueOrDefault(editor.Field, "")).Distinct().Count() == 1 && members.Count > 0
                        ? members[0].Original.GetValueOrDefault(editor.Field, "") : null);
            }
            else editor.Load(tracks.Select(t => Project.Value(editor.Field, t)));
        }
        if (release is not null)
        {
            CoverMixed = false;
            SelectionCover = Covers.Load(Store, release.Cover, 512);
            HasCover = release.Cover is not null;
            InspectorSubtitle = release.Kind.Name() + " · defaults for " + Formatting.Quantity(Project.Members(release).Count(), "track");
            FileDetails = "";
            FilePath = "";
            FileMissing = false;
        }
        else
        {
            var covers = tracks.Select(Project.Cover).Distinct().ToList();
            CoverMixed = covers.Count > 1;
            SelectionCover = covers.Count == 1 ? Covers.Load(Store, covers[0], 512) : null;
            HasCover = covers.Any(c => c is not null);
            InspectorSubtitle = tracks.Count switch
            {
                0 => "Select tracks to edit their tags and artwork.",
                1 => string.Join(" · ", new[] { Project.Value(Field.Artist, tracks[0]), Project.Release(tracks[0])?.Name }.Where(s => !string.IsNullOrEmpty(s))),
                _ => "Changes apply to every selected track.",
            };
            FileDetails = tracks.Count == 1 ? string.Join(" · ", tracks[0].Format, Formatting.Time(tracks[0].Duration), Formatting.Bytes(tracks[0].Bytes))
                : tracks.Count > 1 ? Formatting.Duration(tracks.Sum(t => t.Duration)) + " in all" : "";
            FilePath = tracks.Count == 1 ? tracks[0].Source : "";
            FileMissing = tracks.Count == 1 && !File.Exists(tracks[0].Source);
        }
        OnPropertyChanged(nameof(InspectorTitle));
        OnPropertyChanged(nameof(HasInspectorContent));
        OnPropertyChanged(nameof(SelectionCount));
        OnPropertyChanged(nameof(HasSelection));
        OnPropertyChanged(nameof(SingleSelection));
        OnPropertyChanged(nameof(PairSelected));
        OnPropertyChanged(nameof(SendLabel));
        SendCommand.NotifyCanExecuteChanged();
    }

    /// Called when a field loses focus or Enter is pressed: store the value as an edit (or collection default).
    void Commit(FieldEditor editor)
    {
        var value = editor.Value.Trim();
        var change = new Dictionary<Field, string> { [editor.Field] = value };
        if (Fields.Validate(change).FirstOrDefault() is { } issue) { editor.Issue = issue; return; }
        editor.Issue = null;
        var release = EditingDefaults ? ActiveRelease?.Id : null;
        var ids = selection.ToHashSet();
        if (release is null && ids.Count == 0) return;
        editor.Accept();
        Edit(p =>
        {
            if (release is { } id && p.Releases.FirstOrDefault(r => r.Id == id) is { } r)
            {
                if (value.Length == 0) r.Shared.Remove(editor.Field); else r.Shared[editor.Field] = value;
                if (editor.Field == Field.Album && value.Length > 0) r.Name = value;
                return;
            }
            foreach (var t in p.Tracks.Where(t => ids.Contains(t.Id))) t.Edits[editor.Field] = value;
        });
        Status = release is not null ? $"Updated the collection’s {editor.Field.ShortLabel().ToLowerInvariant()}"
            : $"Updated {editor.Field.ShortLabel().ToLowerInvariant()} on {Formatting.Quantity(ids.Count, "track")}";
    }

    [RelayCommand]
    void RevertEdits()
    {
        var ids = selection.ToHashSet();
        if (ids.Count == 0) return;
        Edit(p =>
        {
            foreach (var t in p.Tracks.Where(t => ids.Contains(t.Id))) { t.Edits.Clear(); t.CoverOverride = null; }
        });
        Status = "Restored the files’ own tags and artwork. Collection defaults still apply.";
    }

    [RelayCommand]
    async Task ChooseArtwork()
    {
        if (Dialogs is null || !HasInspectorContent) return;
        var files = await Dialogs.OpenFiles("Choose artwork", false, "*.jpg", "*.jpeg", "*.png");
        if (files.Count == 0) return;
        try { SetCover(Store.StoreImage(await File.ReadAllBytesAsync(files[0]))); }
        catch (Exception e) { Status = e.Message; }
    }

    [RelayCommand]
    void RemoveArtwork() => SetCover("");

    void SetCover(string key)
    {
        var release = EditingDefaults ? ActiveRelease?.Id : null;
        var ids = selection.ToHashSet();
        Edit(p =>
        {
            if (release is { } id && p.Releases.FirstOrDefault(r => r.Id == id) is { } r) { r.Cover = key.Length == 0 ? null : key; return; }
            foreach (var t in p.Tracks.Where(t => ids.Contains(t.Id))) t.CoverOverride = key;
        });
    }

    [RelayCommand]
    void RemoveSelected()
    {
        var ids = selection.ToHashSet();
        if (ids.Count == 0) return;
        if (Player.Source is { } playing && Project.Tracks.Any(t => ids.Contains(t.Id) && t.Source == playing)) Player.Stop();
        Edit(p => p.Tracks.RemoveAll(t => ids.Contains(t.Id)));
        Status = $"Removed {Formatting.Quantity(ids.Count, "track")} from LocalPress. The files themselves are untouched. Undo with Ctrl+Z.";
    }

    [RelayCommand]
    void RevealSelected()
    {
        if (Selected.FirstOrDefault() is { } track)
        {
            if (File.Exists(track.Source)) Dialogs?.Reveal(track.Source);
            else Status = "The file is no longer at its original location. Use Locate to find it.";
        }
    }

    [RelayCommand]
    async Task Locate()
    {
        if (Dialogs is null || Selected is not [var track]) return;
        var files = await Dialogs.OpenFiles("Locate “" + track.FileName + "”", false, "*" + Path.GetExtension(track.Source));
        if (files.Count == 0) return;
        var hash = await Task.Run(() => MediaStore.Hash(files[0]));
        if (hash != track.Digest) { Status = "That file differs from the original recording."; return; }
        Edit(p => { if (p.Tracks.FirstOrDefault(t => t.Id == track.Id) is { } t) t.Source = Path.GetFullPath(files[0]); });
        Status = "Found " + Path.GetFileName(files[0]);
    }

    // MARK: Playback

    public string PlayLabel => Player.Playing ? "Pause" : "Play";

    [RelayCommand]
    async Task Play(TrackItem? item)
    {
        var track = item?.Track ?? (Player.Source is { } s ? Project.Tracks.FirstOrDefault(t => t.Source == s) : null) ?? Selected.FirstOrDefault() ?? Visible.FirstOrDefault()?.Track;
        if (track is null) return;
        await Player.Toggle(track.Source, Project.Title(track), Project.Value(Field.Artist, track));
    }

    [RelayCommand]
    void StopPlayback() => Player.Stop();

    [RelayCommand]
    void VolumeUp() => Player.Volume = Math.Min(1, Player.Volume + 0.1);
    [RelayCommand]
    void VolumeDown() => Player.Volume = Math.Max(0, Player.Volume - 0.1);
}
