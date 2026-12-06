// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// Send or Export: Apple Music, Spotify or a folder.
public sealed partial class MainViewModel
{
    CancellationTokenSource? sending;
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Sending), nameof(CanUndo), nameof(CanRedo))] public partial double? Progress { get; set; }
    public bool Sending => Progress is not null;
    [ObservableProperty] public partial string ProgressLabel { get; set; } = "";
    [ObservableProperty] public partial bool Stopping { get; set; }
    public string SendLabel => selection.Count switch { 0 => "Send All…", 1 => "Send 1 Track…", var n => $"Send {n} Tracks…" };

    bool CanSend() => !Sending && Targets.Count > 0;

    [RelayCommand]
    Task SendToAppleMusic() => Send(Destination.AppleMusic);
    [RelayCommand]
    Task SendToSpotify() => Send(Destination.Spotify);
    [RelayCommand]
    Task ExportToFolder() => Send(Destination.Folder);

    [RelayCommand(CanExecute = nameof(CanSend))]
    async Task Send(Destination? preset)
    {
        if (Dialogs is null) return;
        var tracks = Targets.ToList();
        if (tracks.Count == 0) return;
        var project = Project;
        var sheet = new SendModel(Dialogs, project, tracks, Settings, preset ?? Settings.Destination);
        sheet.SelectIssue += ids => { Navigate(Page.Library, Scope.All); SelectIds(ids); };
        if (!await Dialogs.Show(sheet)) return;
        var destination = sheet.Destination;
        Settings.Destination = destination;
        Settings.SkipDuplicates = sheet.SkipDuplicates;
        Settings.OpenSpotify = sheet.OpenSpotify;
        string folder;
        switch (destination)
        {
            case Destination.Spotify:
                Settings.SpotifyFolder = sheet.SpotifyFolder;
                folder = sheet.SpotifyFolder;
                if (sheet.Converting > 0 && Engine?.FFmpeg is null)
                {
                    Status = "The converter engine is missing, so AAC and Apple Lossless tracks can’t be turned into MP3 for Spotify.";
                    return;
                }
                break;
            case Destination.AppleMusic:
                if (sheet.AppleMusicFolder is not { } watch) { Status = "Choose Apple Music’s Automatically Add folder first."; return; }
                Settings.AppleMusicFolder = watch;
                folder = watch;
                break;
            default:
                if (await Dialogs.OpenFolder("Export to folder") is not { } chosen) return;
                folder = chosen;
                break;
        }
        Settings.Save(Store);
        await Deliver(tracks, project, destination, folder, sheet.SkipDuplicates);
        if (destination == Destination.Spotify && sheet.OpenSpotify && History.Any(h => h.Receipt.Destination == "Spotify" && h.Done) && !Spotify.Open())
            Status += " · Spotify isn’t installed, so the MP3s are waiting in the Spotify folder";
    }

    /// Deliver `tracks` one at a time. The window stays usable; the tracks were captured when the Send started.
    async Task Deliver(IReadOnlyList<Track> tracks, Project project, Destination destination, string folder, bool skip)
    {
        var encoder = Engine?.FFmpeg is { } ffmpeg ? Spotify.Encoder(ffmpeg) : null;
        var full = Path.GetFullPath(folder).TrimEnd(Path.DirectorySeparatorChar);
        // Duplicates are skipped against earlier sends to the same place: Apple Music imports, or files still in the folder.
        var seen = !skip ? [] : History.Select(h => h.Receipt).Where(r => destination == Destination.AppleMusic
                ? r.Destination == Destination.AppleMusic.Name() && r.State is DeliveryState.Imported or DeliveryState.Waiting
                : r.State == DeliveryState.Exported && r.File is { } f && File.Exists(f)
                  && string.Equals(Path.GetDirectoryName(Path.GetFullPath(f)), full, StringComparison.OrdinalIgnoreCase))
            .Select(r => r.Digest).ToHashSet();
        sending = new CancellationTokenSource();
        Progress = 0;
        SendCommand.NotifyCanExecuteChanged();
        int done = 0, failed = 0, skipped = 0, waiting = 0;
        foreach (var track in tracks)
        {
            if (sending.IsCancellationRequested) break;
            var title = project.Title(track);
            ProgressLabel = $"{destination.Progress()} · {done + 1} of {tracks.Count}";
            Status = $"{destination.Progress()} · {done + 1} of {tracks.Count} · {title}";
            Receipt receipt;
            if (skip && seen.Contains(track.Digest))
            {
                receipt = new Receipt { TrackId = track.Id, ProjectId = project.Id, Title = title, Digest = track.Digest, Destination = destination.Name(),
                    State = DeliveryState.Skipped, Detail = "Byte-identical source already delivered there." };
                Store.Save(receipt);
                skipped++;
            }
            else
            {
                receipt = await Task.Run(() => Store.Deliver(track, project, destination, folder, encoder, TimeSpan.FromSeconds(8)));
                if (receipt.State is DeliveryState.Exported or DeliveryState.Imported or DeliveryState.Waiting) seen.Add(track.Digest);
            }
            History.Insert(0, new ReceiptItem(receipt));
            if (receipt.State == DeliveryState.Failed) failed++;
            if (receipt.State == DeliveryState.Waiting) waiting++;
            done++;
            Progress = (double)done / tracks.Count;
        }
        var stopped = done < tracks.Count;
        Progress = null;
        Stopping = false;
        SendCommand.NotifyCanExecuteChanged();
        var summary = new List<string> { stopped ? $"Stopped after {done} of {tracks.Count}" : $"{destination.Progress().Replace("Sending", "Sent").Replace("Exporting", "Exported")} {Formatting.Quantity(done - failed - skipped, "track")}" };
        if (skipped > 0) summary.Add($"{skipped} already there");
        if (failed > 0) summary.Add($"{failed} need attention");
        if (waiting > 0) summary.Add(AppleMusic.IsRunning() ? $"{waiting} still being imported by Apple Music" : "open Apple Music to finish importing");
        Status = string.Join(" · ", summary);
        if (failed > 0 || destination == Destination.Folder) Navigate(Page.History);
    }

    [RelayCommand]
    void StopSending()
    {
        sending?.Cancel();
        Stopping = true;
        Status = "Stopping after the current track…";
    }

    [RelayCommand]
    void Reveal(ReceiptItem item)
    {
        if (item.Receipt.File is { } file && File.Exists(file)) Dialogs?.Reveal(file);
    }
}
