// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
#pragma warning disable CS0618 // Bitmap.Save(string) is fine for a development snapshot
using Avalonia;
using Avalonia.Controls;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using LocalPress.Core;

namespace LocalPress.App;

/// Development aid, Debug builds only: LOCALPRESS_SNAPSHOT=folder renders the main views and dialogs to PNGs,
/// so the interface can be checked on a machine without Windows. It only reads the workspace; nothing is saved.
static class DebugSnapshot
{
    public static void Attach(MainWindow window, MainViewModel model)
    {
        if (Environment.GetEnvironmentVariable("LOCALPRESS_SNAPSHOT") is not { Length: > 0 } folder) return;
        Directory.CreateDirectory(folder);
        if (Environment.GetEnvironmentVariable("LOCALPRESS_THEME") == "Light") Application.Current!.RequestedThemeVariant = Avalonia.Styling.ThemeVariant.Light;
        window.Opened += async (_, _) =>
        {
            await Task.Delay(2500);
            await Capture(window, Path.Combine(folder, "01-grid.png"));
            if (model.Visible.Count > 0) window.Select([model.Visible[0]]);
            model.UpdateSelection(model.Visible.Take(1));
            await Capture(window, Path.Combine(folder, "02-grid-selected.png"));
            model.Grid = false;
            window.Select(model.Visible.ToList());
            model.UpdateSelection(model.Visible);
            await Capture(window, Path.Combine(folder, "03-list-all-selected.png"));
            if (model.Navigation.FirstOrDefault(n => n.Scope?.Kind == ScopeKind.Release) is { } release)
            {
                model.SelectedNav = release;
                await Capture(window, Path.Combine(folder, "04-collection.png"));
            }
            model.Grid = true;
            model.SelectedNav = model.Navigation.First(n => n.Page == Page.Convert);
            await Capture(window, Path.Combine(folder, "05-convert.png"));
            model.SelectedNav = model.Navigation.First(n => n.Page == Page.PastConversions);
            await Capture(window, Path.Combine(folder, "06-past.png"));
            model.SelectedNav = model.Navigation.First(n => n.Page == Page.History);
            await Capture(window, Path.Combine(folder, "07-history.png"));
            model.SelectedNav = model.Navigation.First(n => n.Scope == Scope.All);

            var project = model.CurrentProject!;
            var tracks = project.Tracks;
            if (tracks.Count == 0) return;
            await Dialog(window, new SendWindow { DataContext = new SendModel(window, project, tracks, model.Settings, Destination.AppleMusic) }, Path.Combine(folder, "08-send-apple-music.png"));
            await Dialog(window, new SendWindow { DataContext = new SendModel(window, project, tracks, model.Settings, Destination.Spotify) }, Path.Combine(folder, "09-send-spotify.png"));
            await Dialog(window, new GroupWindow { DataContext = new GroupModel("Album", ReleaseKind.Album) }, Path.Combine(folder, "10-group.png"));
            await Dialog(window, new FilenameTagsWindow { DataContext = new FilenameTagsModel(project, tracks, FilenamePattern.Artist) }, Path.Combine(folder, "11-filename-tags.png"));
            await Dialog(window, new LookupWindow { DataContext = new LookupModel(model.Store, project, tracks[0], new Settings()) }, Path.Combine(folder, "12-lookup.png"), 6000);
            if (tracks.Count > 1)
                await Dialog(window, new CompareWindow { DataContext = new CompareModel(model.Store, project, tracks[0], tracks[1], model.Player) }, Path.Combine(folder, "13-compare.png"));
            if (project.Releases.FirstOrDefault() is { } r && tracks.FirstOrDefault(t => t.ReleaseId != r.Id) is { } outside)
                await Dialog(window, new AssignWindow { DataContext = new AssignModel(model.Store, project, r, new HashSet<Guid> { outside.Id }) }, Path.Combine(folder, "14-assign.png"));
            await Dialog(window, new FolderReleaseWindow { DataContext = new FolderReleaseModel(model.Store, window, tracks.Select(t => (t.Id, project.Title(t), project.Value(Field.Track, t))).ToList(), "Album", "Artist", project.Cover(tracks[0]), "Folder") }, Path.Combine(folder, "15-folder.png"));
            if (model.Engine?.FFmpeg is { } ffmpeg)
                await Dialog(window, new TrimWindow { DataContext = new TrimModel([tracks[0].Source], ffmpeg, [new ClipRange(0.5, 1.5)], model.Player) }, Path.Combine(folder, "16-trim.png"), 2500);
            await Dialog(window, new SettingsWindow { DataContext = await Loaded(new SettingsModel(model.Settings, model.Store, window, model.Engine)) }, Path.Combine(folder, "17-settings.png"));
            await Dialog(window, new PromptWindow { DataContext = new PromptModel("New Project", "Projects keep separate tracks and collections.", "Name", "New Project", "Create") }, Path.Combine(folder, "18-prompt.png"));
            File.WriteAllText(Path.Combine(folder, "done"), "");
        };
    }

    static async Task<SettingsModel> Loaded(SettingsModel settings) { await settings.LoadDownloader(); return settings; }

    static async Task Dialog(Window owner, Window dialog, string path, int wait = 0)
    {
        dialog.Show(owner);
        await Task.Delay(wait);
        await Capture(dialog, path);
        dialog.Close();
    }

    static async Task Capture(Window window, string path)
    {
        await Task.Delay(800);
        await Dispatcher.UIThread.InvokeAsync(() =>
        {
            var size = new PixelSize((int)window.Bounds.Width, (int)window.Bounds.Height);
            using var bitmap = new RenderTargetBitmap(size);
            bitmap.Render(window);
            bitmap.Save(path);
        });
    }
}
#endif
