// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;

namespace LocalPress.App;

public partial class MainWindow : Window, IDialogs
{
    bool syncing;

    public MainWindow()
    {
        InitializeComponent();
        GridList.SelectionChanged += (_, _) => SelectionChanged(GridList);
        RowList.SelectionChanged += (_, _) => SelectionChanged(RowList);
        AddHandler(DragDrop.DropEvent, OnDrop);
        AddHandler(DragDrop.DragOverEvent, (_, e) => e.DragEffects = e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None);
        AddHandler(KeyDownEvent, OnKey, RoutingStrategies.Tunnel);
        // Windows 11 style: content runs under the caption buttons, and the top row works as the title bar.
        if (OperatingSystem.IsWindows())
        {
            ExtendClientAreaToDecorationsHint = true;
            ExtendClientAreaTitleBarHeightHint = TitleBar.Height;
            CaptionSpace.Width = 150;
        }
        TitleBar.PointerPressed += TitleBarPressed;
    }

    void TitleBarPressed(object? sender, PointerPressedEventArgs e)
    {
        // Only the empty parts of the title bar move the window; the menu and search keep their clicks.
        if (!IsExtendedIntoWindowDecorations || e.Source is not (Grid or Panel or StackPanel or TextBlock or Image)) return;
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        if (e.ClickCount == 2) WindowState = WindowState == WindowState.Maximized ? WindowState.Normal : WindowState.Maximized;
        else BeginMoveDrag(e);
    }

    MainViewModel? Model => DataContext as MainViewModel;

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        if (Model is { } model) model.Dialogs = this;
    }

    void SelectionChanged(ListBox source)
    {
        if (syncing || Model is not { } model) return;
        var items = source.SelectedItems?.OfType<TrackItem>().ToList() ?? [];
        model.UpdateSelection(items);
        // Keep the other view in step so switching views keeps the selection.
        syncing = true;
        var other = source == GridList ? RowList : GridList;
        other.SelectedItems?.Clear();
        foreach (var item in items) other.SelectedItems?.Add(item);
        syncing = false;
    }

    public void Select(IReadOnlyCollection<TrackItem> items)
    {
        syncing = true;
        foreach (var list in new[] { GridList, RowList })
        {
            list.SelectedItems?.Clear();
            foreach (var item in items) list.SelectedItems?.Add(item);
        }
        syncing = false;
        if (items.FirstOrDefault() is { } first) (Model?.Grid == true ? GridList : RowList).ScrollIntoView(first);
    }

    async void OnDrop(object? sender, DragEventArgs e)
    {
        var paths = e.DataTransfer.TryGetFiles()?.Select(f => f.TryGetLocalPath()).OfType<string>().ToList() ?? [];
        if (paths.Count > 0 && Model is { } model) await model.AddPaths(paths);
    }

    /// Space plays and Delete removes, unless a text field has the keyboard.
    void OnKey(object? sender, KeyEventArgs e)
    {
        if (Model is not { } model || FocusManager?.GetFocusedElement() is TextBox) return;
        if (e.Key == Key.Space && e.KeyModifiers == KeyModifiers.None && model.IsLibrary)
        {
            model.PlayCommand.Execute(null);
            e.Handled = true;
        }
        else if (e.Key == Key.Delete && model.IsLibrary && model.HasSelection)
        {
            model.RemoveSelectedCommand.Execute(null);
            e.Handled = true;
        }
        else if (e.Key == Key.Z && e.KeyModifiers == KeyModifiers.Control) { model.UndoCommand.Execute(null); e.Handled = true; }
        else if ((e.Key == Key.Y && e.KeyModifiers == KeyModifiers.Control) || (e.Key == Key.Z && e.KeyModifiers == (KeyModifiers.Control | KeyModifiers.Shift)))
        {
            model.RedoCommand.Execute(null);
            e.Handled = true;
        }
        else if (e.Key == Key.F && e.KeyModifiers == KeyModifiers.Control) { FocusSearch(); e.Handled = true; }
        else if (e.Key == Key.A && e.KeyModifiers == KeyModifiers.Control && model.IsLibrary) { model.SelectAllCommand.Execute(null); e.Handled = true; }
    }

    void FieldLostFocus(object? sender, RoutedEventArgs e) => ((sender as Control)?.DataContext as FieldEditor)?.Commit();

    void FieldKeyDown(object? sender, KeyEventArgs e)
    {
        if ((sender as Control)?.DataContext is not FieldEditor editor) return;
        if (e.Key == Key.Enter && (!editor.Multiline || e.KeyModifiers == KeyModifiers.Control)) { editor.Commit(); e.Handled = true; }
        else if (e.Key == Key.Escape) { editor.Value = editor.Mixed ? "" : editor.Value; Focus(); }
    }

    async void TrackDoubleTapped(object? sender, TappedEventArgs e)
    {
        if ((sender as Control)?.DataContext is TrackItem item && Model is { } model) await model.PlayCommand.ExecuteAsync(item);
    }

    void FocusSearch()
    {
        if (Model is { } model && !model.IsLibrary) model.SelectedNav = model.Navigation.FirstOrDefault(n => n.Scope == Scope.All);
        SearchBox.Focus();
        SearchBox.SelectAll();
    }

    void FocusSearchClick(object? sender, RoutedEventArgs e) => FocusSearch();
    void Exit(object? sender, RoutedEventArgs e) => Close();

    public async Task<IReadOnlyList<string>> OpenFiles(string title, bool multiple, params string[] patterns)
    {
        var options = new FilePickerOpenOptions { Title = title, AllowMultiple = multiple };
        if (patterns.Length > 0) options.FileTypeFilter = [new FilePickerFileType(title) { Patterns = patterns }, FilePickerFileTypes.All];
        var files = await StorageProvider.OpenFilePickerAsync(options);
        return files.Select(f => f.TryGetLocalPath()).OfType<string>().ToList();
    }

    public async Task<string?> OpenFolder(string title, string? start = null)
    {
        var options = new FolderPickerOpenOptions { Title = title };
        if (start is not null && Directory.Exists(start)) options.SuggestedStartLocation = await StorageProvider.TryGetFolderFromPathAsync(start);
        var folders = await StorageProvider.OpenFolderPickerAsync(options);
        return folders.FirstOrDefault()?.TryGetLocalPath();
    }

    /// Show the window that belongs to a dialog model and wait for it to close.
    public async Task<bool> Show(DialogModel dialog)
    {
        Window window = dialog switch
        {
            SendModel => new SendWindow(),
            PromptModel => new PromptWindow(),
            GroupModel => new GroupWindow(),
            FolderReleaseModel => new FolderReleaseWindow(),
            AssignModel => new AssignWindow(),
            FilenameTagsModel => new FilenameTagsWindow(),
            LookupModel => new LookupWindow(),
            CompareModel => new CompareWindow(),
            TrimModel => new TrimWindow(),
            SettingsModel => new SettingsWindow(),
            _ => throw new ArgumentException("No window for " + dialog.GetType().Name),
        };
        window.DataContext = dialog;
        void Close(bool result) => window.Close(result);
        dialog.CloseRequested += Close;
        try { return await window.ShowDialog<bool>(this); }
        finally { dialog.CloseRequested -= Close; }
    }

    /// Open Explorer (or Finder while developing on a Mac) with the item selected.
    public void Reveal(string path)
    {
        if (OperatingSystem.IsWindows())
        {
            var info = new ProcessStartInfo("explorer.exe") { UseShellExecute = false };
            info.ArgumentList.Add(Directory.Exists(path) ? path : "/select," + path);
            Process.Start(info);
        }
        else if (OperatingSystem.IsMacOS()) Process.Start("open", ["-R", path]);
        else Process.Start("xdg-open", [Path.GetDirectoryName(path) ?? path]);
    }
}
