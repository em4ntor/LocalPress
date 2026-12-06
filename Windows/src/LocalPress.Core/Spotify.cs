// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;

namespace LocalPress.Core;

/// Spotify has no upload API. Its desktop app shows songs from folders added under Settings › Local Files.
public static class Spotify
{
    public static string DefaultFolder => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.MyMusic), "LocalPress for Spotify");

    public static bool NeedsEncoding(Track track) => !Path.GetExtension(track.Source).Equals(".mp3", StringComparison.OrdinalIgnoreCase);

    /// FFmpeg arguments for a 320 kbps MP3 with no metadata; tags and artwork are written and verified afterwards.
    /// MP3 tops out at 48 kHz, so higher sample rates are resampled to the nearest family.
    public static List<string> EncoderArguments(string input, string output, int sampleRate)
    {
        var args = new List<string> { "-nostdin", "-hide_banner", "-loglevel", "error", "-i", input,
            "-map", "0:a:0", "-map_metadata", "-1", "-c:a", "libmp3lame", "-b:a", "320k" };
        if (sampleRate > 48000) args.AddRange(["-ar", sampleRate % 44100 == 0 ? "44100" : "48000"]);
        args.AddRange(["-id3v2_version", "3", "-f", "mp3", output]);
        return args;
    }

    public static Action<string, string> Encoder(string ffmpeg) => (input, output) =>
    {
        int rate;
        using (var file = TagLib.File.Create(input)) rate = file.Properties.AudioSampleRate;
        var info = new ProcessStartInfo(ffmpeg) { RedirectStandardError = true, RedirectStandardOutput = true, CreateNoWindow = true };
        foreach (var arg in EncoderArguments(input, output, rate)) info.ArgumentList.Add(arg);
        using var process = Process.Start(info) ?? throw new PressException("The MP3 encoder could not start.");
        var errors = process.StandardError.ReadToEndAsync();
        process.StandardOutput.ReadToEnd();
        process.WaitForExit();
        if (process.ExitCode != 0) throw new PressException("The MP3 encoder failed. " + errors.Result.Trim());
    };

    /// Opening Spotify makes it rescan its Local Files folders. The spotify: scheme works for both the
    /// Microsoft Store and the downloaded installer. Returns false when Spotify isn't installed.
    public static bool Open()
    {
        try
        {
            if (OperatingSystem.IsMacOS()) Process.Start("open", ["-b", "com.spotify.client"])?.WaitForExit();
            else Process.Start(new ProcessStartInfo("spotify:") { UseShellExecute = true });
            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }
}
