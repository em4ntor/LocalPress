// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// Collections and the Tracks menu tools.
public sealed partial class MainViewModel
{
    [RelayCommand]
    async Task CreateCollection()
    {
        if (Dialogs is null || selection.Count == 0) return;
        var tracks = Selected;
        var common = tracks.Select(t => Project.Value(Field.Album, t)).Where(v => v.Length > 0).Distinct().ToList();
        var dialog = new GroupModel(common.Count == 1 ? common[0] : "", tracks.Count == 1 ? ReleaseKind.Single : ReleaseKind.Album);
        if (!await Dialogs.Show(dialog)) return;
        var ids = selection.ToHashSet();
        var release = new Release { Name = dialog.Name.Trim(), Kind = dialog.Kind };
        if (dialog.SetAlbum) release.Shared[Field.Album] = release.Name;
        Edit(p =>
        {
            p.Releases.Add(release);
            p.InitializeDefaults(release.Id, p.Tracks.Where(t => ids.Contains(t.Id)).ToList(), includeAlbum: dialog.SetAlbum);
            p.AddTracks(ids, release);
            if (dialog.Number) p.Number(ids);
        });
        Navigate(Page.Library, new Scope(ScopeKind.Release, release.Id));
        SelectIds(ids);
        Status = $"Created {release.Name}. Its values apply to every track that hasn’t its own.";
    }

    /// Offered after a folder is added: its tracks as one album, in disc and track order.
    async Task SetUpCollection(List<Track> tracks, string folder)
    {
        int Position(Track t, Field f) => int.TryParse(Project.Value(f, t).Split('/')[0], out var n) ? n : f == Field.Disc ? 1 : int.MaxValue;
        string? Common(Field f) => tracks.Select(t => Project.Value(f, t)).Where(v => v.Length > 0).Distinct().ToList() is [var one] ? one : null;
        var ordered = tracks.OrderBy(t => Position(t, Field.Disc)).ThenBy(t => Position(t, Field.Track)).ToList();
        var dialog = new FolderReleaseModel(Store, Dialogs!, ordered.Select(t => (t.Id, Project.Title(t), Project.Value(Field.Track, t))).ToList(),
            Common(Field.Album) ?? folder, Common(Field.AlbumArtist) ?? Common(Field.Artist) ?? "", ordered.Select(Project.Cover).FirstOrDefault(c => c is not null), folder);
        if (!await Dialogs!.Show(dialog)) return;
        var order = dialog.Rows.Select(r => r.Id).ToList();
        var ids = order.ToHashSet();
        var release = new Release { Name = dialog.Name.Trim(), Kind = dialog.Kind, Cover = dialog.Cover };
        release.Shared[Field.Album] = release.Name;
        if (dialog.Artist.Trim().Length > 0) release.Shared[Field.AlbumArtist] = dialog.Artist.Trim();
        Edit(p =>
        {
            // Put the tracks in the chosen order where they already sit in the project.
            var slots = p.Tracks.Select((t, i) => (t, i)).Where(x => ids.Contains(x.t.Id)).Select(x => x.i).ToList();
            var byId = p.Tracks.Where(t => ids.Contains(t.Id)).ToDictionary(t => t.Id);
            for (var i = 0; i < slots.Count; i++) p.Tracks[slots[i]] = byId[order[i]];
            p.Releases.Add(release);
            p.InitializeDefaults(release.Id, order.Select(id => byId[id]).ToList(), includeCover: dialog.Cover is not null);
            p.AddTracks(ids, release);
            if (dialog.Number) p.Number(ids);
        });
        Navigate(Page.Library, new Scope(ScopeKind.Release, release.Id));
        Status = $"Set up {release.Name} with {Formatting.Quantity(ids.Count, "track")}";
    }

    [RelayCommand]
    async Task AddToCollection(Release? release)
    {
        if (Dialogs is null || release is null || selection.Count == 0) return;
        var ids = selection.ToHashSet();
        var dialog = new AssignModel(Store, Project, release, ids);
        if (!await Dialogs.Show(dialog)) return;
        Edit(p => p.AddTracks(ids, p.Releases.First(r => r.Id == release.Id), dialog.Album, dialog.Artist, dialog.Cover));
        Navigate(Page.Library, new Scope(ScopeKind.Release, release.Id));
        SelectIds(ids);
        EditingDefaults = false;
        Status = $"Added {Formatting.Quantity(ids.Count, "track")} to {release.Name}";
    }

    [RelayCommand]
    void Ungroup()
    {
        var ids = selection.Count > 0 ? selection.ToHashSet() : ActiveRelease is { } r ? Project.Members(r).Select(t => t.Id).ToHashSet() : [];
        if (ids.Count == 0) return;
        Edit(p => { foreach (var t in p.Tracks.Where(t => ids.Contains(t.Id))) t.ReleaseId = null; });
        Status = $"Ungrouped {Formatting.Quantity(ids.Count, "track")}";
    }

    [RelayCommand]
    void Number()
    {
        var ids = selection.Count > 0 ? selection.ToHashSet() : Visible.Select(v => v.Id).ToHashSet();
        if (ids.Count == 0) return;
        // Number in the order shown.
        var order = Visible.Where(v => ids.Contains(v.Id)).Select(v => v.Id).ToList();
        Edit(p =>
        {
            var byId = p.Tracks.ToDictionary(t => t.Id);
            var temp = new Project { Name = p.Name, Releases = p.Releases, Tracks = order.Select(id => byId[id]).ToList() };
            temp.Number(ids);
        });
        Status = $"Numbered {Formatting.Quantity(ids.Count, "track")}";
    }

    /// Move a track up or down within its collection; the collection is renumbered.
    [RelayCommand]
    void MoveUp() => Shift(-1);
    [RelayCommand]
    void MoveDown() => Shift(1);

    void Shift(int offset)
    {
        if (Selected is not [var track]) return;
        var peers = Project.Tracks.Where(t => t.ReleaseId == track.ReleaseId).ToList();
        var index = peers.FindIndex(t => t.Id == track.Id);
        if (index + offset < 0 || index + offset >= peers.Count) return;
        var target = peers[index + offset].Id;
        Edit(p =>
        {
            var a = p.Tracks.FindIndex(t => t.Id == track.Id);
            var b = p.Tracks.FindIndex(t => t.Id == target);
            (p.Tracks[a], p.Tracks[b]) = (p.Tracks[b], p.Tracks[a]);
            if (track.ReleaseId is not null) p.Number(peers.Select(t => t.Id).ToHashSet());
        });
        SelectIds([track.Id]);
    }

    [RelayCommand]
    async Task RenameCollection()
    {
        if (Dialogs is null || ActiveRelease is not { } release) return;
        var dialog = new GroupModel(release.Name, release.Kind) { Title = "Edit Collection", Action = "Save", SetAlbum = release.Shared.ContainsKey(Field.Album), ShowNumber = false };
        if (!await Dialogs.Show(dialog)) return;
        Edit(p =>
        {
            var r = p.Releases.First(x => x.Id == release.Id);
            r.Name = dialog.Name.Trim();
            r.Kind = dialog.Kind;
            if (dialog.SetAlbum) r.Shared[Field.Album] = r.Name; else r.Shared.Remove(Field.Album);
        });
    }

    [RelayCommand]
    async Task TagsFromFilenames()
    {
        if (Dialogs is null || selection.Count == 0) return;
        var dialog = new FilenameTagsModel(Project, Selected, Settings.FilenamePattern);
        if (!await Dialogs.Show(dialog)) return;
        Settings.FilenamePattern = dialog.Pattern;
        Settings.Save(Store);
        var patches = Selected.Select(t => (t.Id, Tags: dialog.Pattern.Tags(t.Source))).Where(x => x.Tags is not null).ToDictionary(x => x.Id, x => x.Tags!);
        Edit(p =>
        {
            foreach (var t in p.Tracks.Where(t => patches.ContainsKey(t.Id)))
                foreach (var (field, value) in patches[t.Id]) t.Edits[field] = value;
        });
        Status = $"Read tags from {Formatting.Quantity(patches.Count, "filename")}";
    }

    [RelayCommand]
    async Task LookUp()
    {
        if (Dialogs is null || Selected is not [var track]) return;
        var dialog = new LookupModel(Store, Project, track, Settings);
        if (!await Dialogs.Show(dialog) || dialog.Result is not { } result) return;
        Settings.Save(Store);
        Edit(p =>
        {
            if (p.Tracks.FirstOrDefault(t => t.Id == track.Id) is not { } t) return;
            foreach (var (field, value) in result.Tags) t.Edits[field] = value;
            if (result.Cover is { } key) t.CoverOverride = key;
        });
        Status = "Applied the MusicBrainz match";
    }

    [RelayCommand]
    async Task Compare()
    {
        if (Dialogs is null || Selected is not [var a, var b]) return;
        var dialog = new CompareModel(Store, Project, a, b, Player);
        if (!await Dialogs.Show(dialog) || dialog.Keep is not { } kept) return;
        var removed = kept == a.Id ? b.Id : a.Id;
        Edit(p => p.Tracks.RemoveAll(t => t.Id == removed));
        SelectIds([kept]);
        Status = "Kept one entry. Both files stay on disk; undo with Ctrl+Z.";
    }

    [RelayCommand]
    async Task OpenSettings()
    {
        if (Dialogs is null) return;
        var dialog = new SettingsModel(Settings, Store, Dialogs, Engine);
        _ = dialog.LoadDownloader();
        await Dialogs.Show(dialog);
        Settings.Save(Store);
        OnPropertyChanged(nameof(Presets));
    }

    [RelayCommand]
    void ShowWorkspaceFolder()
    {
        Directory.CreateDirectory(Store.Root);
        Dialogs?.Reveal(Store.Root);
    }

    [RelayCommand]
    void ToggleInspector() => Inspector = !Inspector;
    [RelayCommand]
    void ShowGrid() { Grid = true; Navigate(Page.Library); }
    [RelayCommand]
    void ShowList() { Grid = false; Navigate(Page.Library); }
    [RelayCommand]
    void SetSort(TrackSort sort) => Sort = sort;
    [RelayCommand]
    void EditDefaults() => EditingDefaults = !EditingDefaults;
}
