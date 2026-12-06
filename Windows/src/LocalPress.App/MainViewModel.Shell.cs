// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// Window chrome state: the status toast and the now-playing artwork.
public sealed partial class MainViewModel
{
    DispatcherTimer? statusTimer;

    /// Status messages appear as a toast that fades after a few seconds.
    [ObservableProperty] public partial bool StatusVisible { get; set; }

    partial void OnStatusChanged(string value)
    {
        StatusVisible = value.Length > 0;
        if (statusTimer is null)
        {
            statusTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(7) };
            statusTimer.Tick += (_, _) => { statusTimer.Stop(); if (!Sending) StatusVisible = false; };
        }
        statusTimer.Stop();
        if (StatusVisible) statusTimer.Start();
    }

    [RelayCommand]
    void DismissStatus() => StatusVisible = false;

    Track? Playing => Player.Source is { } source ? Project.Tracks.FirstOrDefault(t => t.Source == source) : null;
    public Bitmap? NowPlayingCover => Playing is { } track ? Covers.Load(Store, Project.Cover(track), 96) : null;
}
