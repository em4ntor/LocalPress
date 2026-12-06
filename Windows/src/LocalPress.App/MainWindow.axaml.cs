// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Platform.Storage;

namespace LocalPress.App;

public partial class MainWindow : Window, IDialogs
{
    public MainWindow()
    {
        InitializeComponent();
        TrackList.SelectionChanged += (_, _) => Model?.UpdateSelection(TrackList.SelectedItems?.OfType<TrackItem>() ?? []);
        AddHandler(DragDrop.DropEvent, OnDrop);
        AddHandler(DragDrop.DragOverEvent, (_, e) => e.DragEffects = e.DataTransfer.Contains(DataFormat.File) ? DragDropEffects.Copy : DragDropEffects.None);
    }

    MainViewModel? Model => DataContext as MainViewModel;

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        if (Model is { } model) model.Dialogs = this;
    }

    async void OnDrop(object? sender, DragEventArgs e)
    {
        var paths = e.DataTransfer.TryGetFiles()?.Select(f => f.TryGetLocalPath()).OfType<string>().ToList() ?? [];
        if (paths.Count > 0 && Model is { } model) await model.AddPaths(paths);
    }

    public async Task<IReadOnlyList<string>> OpenFiles(string title, bool multiple, params string[] patterns)
    {
        var options = new FilePickerOpenOptions { Title = title, AllowMultiple = multiple };
        if (patterns.Length > 0) options.FileTypeFilter = [new FilePickerFileType(title) { Patterns = patterns }];
        var files = await StorageProvider.OpenFilePickerAsync(options);
        return files.Select(f => f.TryGetLocalPath()).OfType<string>().ToList();
    }

    public async Task<string?> OpenFolder(string title)
    {
        var folders = await StorageProvider.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = title });
        return folders.FirstOrDefault()?.TryGetLocalPath();
    }

    public Task<bool> Send(SendViewModel send) => new SendWindow { DataContext = send }.ShowDialog<bool>(this);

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
