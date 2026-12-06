// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Markup.Xaml;

namespace LocalPress.App;

public partial class App : Application
{
    public override void Initialize() => AvaloniaXamlLoader.Load(this);

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var root = Environment.GetEnvironmentVariable("LOCALPRESS_DATA") is { Length: > 0 } data ? data : Core.MediaStore.DefaultRoot;
            var model = new MainViewModel(new Core.MediaStore(root), Core.Engine.Locate());
            var window = new MainWindow { DataContext = model };
            desktop.MainWindow = window;
#if DEBUG
            DebugSnapshot.Attach(window, model);
#endif
            // Files passed on the command line (Open with, or dropped on the .exe) are added once the window is up.
            if (desktop.Args is { Length: > 0 } args) desktop.MainWindow.Opened += async (_, _) => await model.AddPaths(args);
            desktop.ShutdownRequested += (_, _) => model.Flush();
        }
        base.OnFrameworkInitializationCompleted();
    }
}
