// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;

namespace LocalPress.Core;

/// Apple Music for Windows (and iTunes before it) has no scripting interface, but it imports any file placed in the
/// "Automatically Add to …" folder inside its Media folder, then moves it into the library. Files it can't import
/// land in a "Not Added" folder beside it.
public static class AppleMusic
{
    /// Folder names Apple's apps use for the watch folder, newest first.
    public static readonly string[] WatchFolderNames = ["Automatically Add to Apple Music", "Automatically Add to Music", "Automatically Add to iTunes"];

    /// The watch folder under the user's Music folder, looking where Apple Music and iTunes create their Media folders
    /// (Music\Apple Music, Music\iTunes\iTunes Media) and then anywhere up to three levels down.
    public static string? FindWatchFolder(string? music = null)
    {
        music ??= Environment.GetFolderPath(Environment.SpecialFolder.MyMusic);
        if (string.IsNullOrEmpty(music) || !Directory.Exists(music)) return null;
        var likely = new[]
        {
            Path.Combine(music, "Apple Music", "Media"), Path.Combine(music, "Apple Music"),
            Path.Combine(music, "iTunes", "iTunes Media"), Path.Combine(music, "Music", "Media.localized"), Path.Combine(music, "Music", "Media"),
        };
        foreach (var media in likely)
            foreach (var name in WatchFolderNames)
                if (Directory.Exists(Path.Combine(media, name))) return Path.Combine(media, name);
        try
        {
            var options = new EnumerationOptions { RecurseSubdirectories = true, MaxRecursionDepth = 3, IgnoreInaccessible = true };
            return Directory.EnumerateDirectories(music, "Automatically Add to *", options).Order().FirstOrDefault();
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    public static bool IsWatchFolder(string folder) =>
        Path.GetFileName(Path.TrimEndingDirectorySeparator(folder)).StartsWith("Automatically Add to", StringComparison.OrdinalIgnoreCase);

    /// Apple Music only empties its watch folder while it is running.
    public static bool IsRunning()
    {
        foreach (var name in new[] { "AppleMusic", "iTunes", "Music" })
        {
            var processes = Process.GetProcessesByName(name);
            var found = processes.Length > 0;
            foreach (var process in processes) process.Dispose();
            if (found) return true;
        }
        return false;
    }

    /// Move a verified copy into the watch folder in one step, so Apple Music never sees a half-written file:
    /// it is copied beside the watch folder first (same drive), then renamed into it.
    public static string Hand(string prepared, string watchFolder)
    {
        if (!Directory.Exists(watchFolder))
            throw new PressException("Apple Music’s Automatically Add folder wasn’t found. Choose it in Settings: it’s inside the Media folder shown in Apple Music › Settings › Files.");
        var parent = Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(watchFolder)) ?? watchFolder;
        var incoming = Path.Combine(parent, ".localpress-" + Guid.NewGuid().ToString("N") + ".partial");
        File.Copy(prepared, incoming);
        try
        {
            var ext = Path.GetExtension(prepared);
            return MediaStore.Publish(incoming, Path.GetFileNameWithoutExtension(prepared), ext, watchFolder);
        }
        finally
        {
            if (File.Exists(incoming)) File.Delete(incoming);
        }
    }

    /// Files already in "Not Added", so a later check can tell which ones are new.
    public static HashSet<string> Rejected(string watchFolder)
    {
        var folder = Path.Combine(watchFolder, "Not Added");
        return Directory.Exists(folder) ? Directory.EnumerateFiles(folder, "*", SearchOption.AllDirectories).ToHashSet() : [];
    }

    /// Wait briefly for Apple Music to take the file. Returns Imported when it left the watch folder, Failed when a
    /// new file appeared in "Not Added", and Waiting otherwise (Apple Music closed or still busy).
    public static async Task<(DeliveryState State, string Detail)> Watch(string handed, IReadOnlySet<string> rejectedBefore, TimeSpan timeout, CancellationToken cancel = default)
    {
        var folder = Path.GetDirectoryName(handed)!;
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline && !cancel.IsCancellationRequested)
        {
            if (!File.Exists(handed) && Rejected(folder).Except(rejectedBefore).Any())
                return (DeliveryState.Failed, "Apple Music couldn’t add the file and moved it to the “Not Added” folder.");
            if (!File.Exists(handed)) return (DeliveryState.Imported, "Apple Music added the verified copy to its library.");
            try { await Task.Delay(500, cancel); } catch (TaskCanceledException) { break; }
        }
        return (DeliveryState.Waiting, IsRunning()
            ? "Handed to Apple Music. It hasn’t picked the file up yet; check Apple Music before sending it again."
            : "Waiting in Apple Music’s Automatically Add folder. Open Apple Music to import it.");
    }
}
