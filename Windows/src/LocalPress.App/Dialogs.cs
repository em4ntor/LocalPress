// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;

namespace LocalPress.App;

/// Base for LocalPress's dialogs: Escape cancels, and the buttons call Cancel or Confirm.
public class DialogWindow : Window
{
    public DialogWindow()
    {
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        CanResize = false;
        SizeToContent = SizeToContent.Height;
        Icon = new WindowIcon(Avalonia.Platform.AssetLoader.Open(new Uri("avares://LocalPress/Assets/LocalPress.ico")));
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(false); };
    }

    protected void Cancel(object? sender, RoutedEventArgs e) => Close(false);
    protected void Confirm(object? sender, RoutedEventArgs e) => Close(true);
}

public partial class SendWindow : DialogWindow { public SendWindow() => InitializeComponent(); }
public partial class PromptWindow : DialogWindow { public PromptWindow() { InitializeComponent(); Opened += (_, _) => Field.Focus(); } }
public partial class GroupWindow : DialogWindow { public GroupWindow() { InitializeComponent(); Opened += (_, _) => NameBox.Focus(); } }
public partial class FolderReleaseWindow : DialogWindow { public FolderReleaseWindow() => InitializeComponent(); }
public partial class AssignWindow : DialogWindow { public AssignWindow() => InitializeComponent(); }
public partial class FilenameTagsWindow : DialogWindow { public FilenameTagsWindow() => InitializeComponent(); }
public partial class CompareWindow : DialogWindow { public CompareWindow() { InitializeComponent(); Closed += (_, _) => (DataContext as CompareModel)?.Player.Stop(); } }
public partial class SettingsWindow : DialogWindow { public SettingsWindow() => InitializeComponent(); }

public partial class LookupWindow : DialogWindow
{
    public LookupWindow()
    {
        InitializeComponent();
        Opened += async (_, _) =>
        {
            if (DataContext is LookupModel model) await model.SearchCommand.ExecuteAsync(null);
        };
    }
}

public partial class TrimWindow : DialogWindow
{
    public TrimWindow()
    {
        InitializeComponent();
        Opened += async (_, _) =>
        {
            if (DataContext is not TrimModel model) return;
            Wave.RangeDrawn += model.Add;
            Wave.Clicked += async at => await model.Play(at);
            await model.Load();
        };
        Closed += (_, _) => (DataContext as TrimModel)?.Player.Stop();
    }
}
