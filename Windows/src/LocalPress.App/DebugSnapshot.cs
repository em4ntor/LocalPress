// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
#pragma warning disable CS0618 // Bitmap.Save(string) is fine for a development snapshot
using Avalonia;
using Avalonia.Controls;
using Avalonia.Media.Imaging;
using Avalonia.Threading;

namespace LocalPress.App;

/// Development aid, Debug builds only: LOCALPRESS_SNAPSHOT=folder renders each page, the inspector with a
/// selection, and the Send window to PNGs, so the interface can be checked on a machine without Windows.
static class DebugSnapshot
{
    public static void Attach(MainWindow window, MainViewModel model)
    {
        if (Environment.GetEnvironmentVariable("LOCALPRESS_SNAPSHOT") is not { Length: > 0 } folder) return;
        Directory.CreateDirectory(folder);
        window.Opened += async (_, _) =>
        {
            await Task.Delay(2500);
            await Capture(window, Path.Combine(folder, "1-library.png"));
            var list = window.FindControl<ListBox>("TrackList")!;
            list.SelectedItems!.Add(model.Visible[0]);
            await Capture(window, Path.Combine(folder, "2-one-selected.png"));
            foreach (var item in model.Visible.Skip(1)) list.SelectedItems!.Add(item);
            await Capture(window, Path.Combine(folder, "3-all-selected.png"));
            model.Page = Page.Convert;
            await Capture(window, Path.Combine(folder, "4-convert.png"));
            model.Page = Page.History;
            await Capture(window, Path.Combine(folder, "5-history.png"));
            var send = new SendWindow { DataContext = new SendViewModel(window, model.Visible.Count,
                model.Visible.Count(t => Core.Spotify.NeedsEncoding(t.Track)), Settings.Load(model.Store), []) };
            send.Show(window);
            await Capture(send, Path.Combine(folder, "6-send.png"));
            send.Close();
            model.Page = Page.Library;
        };
    }

    static async Task Capture(Window window, string path)
    {
        await Task.Delay(700);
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
