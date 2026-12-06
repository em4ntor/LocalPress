// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using LocalPress.Core;
using NAudio.Wave;

namespace LocalPress.App;

/// Preview playback. FFmpeg (from the converter engine) decodes any format to a cached WAV, which NAudio plays
/// through the Windows audio output, so MP3, AAC and Apple Lossless all preview the same way.
public sealed partial class Player : ObservableObject, IDisposable
{
    readonly Func<string?> ffmpeg;
    readonly string cache;
    WaveOutEvent? output;
    WaveFileReader? reader;
    readonly DispatcherTimer timer;
    bool seeking;

    public Player(string cacheFolder, Func<string?> ffmpeg)
    {
        this.ffmpeg = ffmpeg;
        cache = cacheFolder;
        timer = new DispatcherTimer(TimeSpan.FromMilliseconds(200), DispatcherPriority.Background, (_, _) => Tick());
    }

    [ObservableProperty, NotifyPropertyChangedFor(nameof(HasTrack))] public partial string? Source { get; private set; }
    [ObservableProperty] public partial string Title { get; private set; } = "";
    [ObservableProperty] public partial string Subtitle { get; private set; } = "";
    [ObservableProperty] public partial bool Playing { get; private set; }
    [ObservableProperty] public partial bool Loading { get; private set; }
    [ObservableProperty, NotifyPropertyChangedFor(nameof(PositionText))] public partial double Position { get; set; }
    [ObservableProperty, NotifyPropertyChangedFor(nameof(DurationText))] public partial double Duration { get; private set; }
    [ObservableProperty] public partial double Volume { get; set; } = 0.8;
    [ObservableProperty] public partial string? Failure { get; set; }
    public bool HasTrack => Source is not null;
    public string PositionText => Formatting.Time(Position);
    public string DurationText => Formatting.Time(Duration);

    partial void OnVolumeChanged(double value)
    {
        if (output is not null) output.Volume = (float)Math.Clamp(value, 0, 1);
    }

    partial void OnPositionChanged(double value)
    {
        if (seeking || reader is null) return;
        if (Math.Abs(reader.CurrentTime.TotalSeconds - value) > 0.5) reader.CurrentTime = TimeSpan.FromSeconds(Math.Clamp(value, 0, Duration));
    }

    public bool IsPlaying(string source) => Playing && Source == source;

    /// Play or pause `source`, starting another file when it differs from the current one.
    public async Task Toggle(string source, string title, string subtitle, double start = 0)
    {
        Failure = null;
        if (Source == source && output is not null)
        {
            if (Playing) Pause(); else Resume();
            return;
        }
        Stop();
        if (ffmpeg() is not { } decoder)
        {
            Failure = "Preview needs the converter engine, which isn’t installed beside LocalPress.";
            return;
        }
        Source = source;
        Title = title;
        Subtitle = subtitle;
        Loading = true;
        try
        {
            var wav = await Task.Run(() => Decode(decoder, source));
            if (Source != source) return;
            reader = new WaveFileReader(wav);
            output = new WaveOutEvent { Volume = (float)Volume };
            output.Init(reader);
            output.PlaybackStopped += (_, _) => Dispatcher.UIThread.Post(Finished);
            Duration = reader.TotalTime.TotalSeconds;
            if (start > 0) reader.CurrentTime = TimeSpan.FromSeconds(Math.Min(start, Duration));
            Resume();
        }
        catch (Exception e)
        {
            Stop();
            Failure = e is DllNotFoundException or EntryPointNotFoundException or TypeInitializationException
                ? "Preview plays on Windows." : "Preview could not start. " + e.Message;
        }
        finally
        {
            Loading = false;
        }
    }

    /// Jump to `seconds` in the current file.
    public void Seek(double seconds)
    {
        if (reader is null) return;
        reader.CurrentTime = TimeSpan.FromSeconds(Math.Clamp(seconds, 0, Duration));
        seeking = true;
        Position = reader.CurrentTime.TotalSeconds;
        seeking = false;
    }

    void Resume()
    {
        if (output is null) return;
        if (reader is not null && reader.Position >= reader.Length) reader.Position = 0;
        output.Play();
        Playing = true;
        timer.Start();
    }

    public void Pause()
    {
        output?.Pause();
        Playing = false;
        timer.Stop();
    }

    public void Stop()
    {
        timer.Stop();
        var (o, r) = (output, reader);
        output = null;
        reader = null;
        o?.Dispose();
        r?.Dispose();
        Playing = false;
        Source = null;
        seeking = true;
        Position = 0;
        seeking = false;
        Duration = 0;
    }

    void Finished()
    {
        if (output is null || reader is null || reader.Position < reader.Length) return;
        Playing = false;
        timer.Stop();
        Seek(0);
    }

    void Tick()
    {
        if (reader is null) return;
        seeking = true;
        Position = reader.CurrentTime.TotalSeconds;
        seeking = false;
    }

    /// A 16-bit WAV of `source`, decoded once and kept for the next play. Only the few most recent are kept.
    string Decode(string decoder, string source)
    {
        Directory.CreateDirectory(cache);
        var info = new FileInfo(source);
        var key = Convert.ToHexStringLower(System.Security.Cryptography.SHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(source + "|" + info.Length + "|" + info.LastWriteTimeUtc.Ticks)))[..24];
        var wav = Path.Combine(cache, key + ".wav");
        if (File.Exists(wav)) return wav;
        var partial = wav + ".partial";
        var start = new System.Diagnostics.ProcessStartInfo(decoder) { RedirectStandardError = true, CreateNoWindow = true };
        foreach (var arg in new[] { "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", source, "-map", "0:a:0", "-c:a", "pcm_s16le", "-ar", "44100", "-ac", "2", "-f", "wav", partial })
            start.ArgumentList.Add(arg);
        using (var process = System.Diagnostics.Process.Start(start) ?? throw new PressException("FFmpeg could not start."))
        {
            var errors = process.StandardError.ReadToEnd();
            process.WaitForExit();
            if (process.ExitCode != 0) throw new PressException(errors.Trim());
        }
        File.Move(partial, wav, overwrite: true);
        foreach (var old in new DirectoryInfo(cache).EnumerateFiles("*.wav").OrderByDescending(f => f.LastAccessTimeUtc).Skip(6))
        {
            try { old.Delete(); } catch (IOException) { }
        }
        return wav;
    }

    public void Dispose() => Stop();
}
