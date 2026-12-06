// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace LocalPress.Core;

public sealed record Preset(string Name, List<string> Qualities);

/// The converter engine shipped beside the app: converter.py, an embeddable Python and the pinned packages
/// (yt-dlp, imageio-ffmpeg with its FFmpeg build, mutagen). It is the same converter the Mac app uses.
public sealed class Engine(string directory)
{
    public string Directory { get; } = directory;

    /// `Engine` beside the executable, or LOCALPRESS_ENGINE for development.
    public static Engine? Locate()
    {
        var candidates = new[] { Environment.GetEnvironmentVariable("LOCALPRESS_ENGINE"), Path.Combine(AppContext.BaseDirectory, "Engine") };
        return candidates.Where(c => !string.IsNullOrEmpty(c) && File.Exists(Path.Combine(c!, "converter.py")))
            .Select(c => new Engine(c!)).FirstOrDefault();
    }

    /// The embeddable Python on Windows; a full runtime folder (as on the Mac) for development.
    public string Python
    {
        get
        {
            foreach (var candidate in new[] { "python/python.exe", "runtime/bin/python3" })
            {
                var path = Path.Combine(Directory, candidate);
                if (File.Exists(path)) return path;
            }
            throw new PressException("The converter's Python runtime is missing.");
        }
    }

    public string? FFmpeg
    {
        get
        {
            var binaries = Path.Combine(Directory, "packages", "imageio_ffmpeg", "binaries");
            if (!System.IO.Directory.Exists(binaries)) return null;
            return System.IO.Directory.EnumerateFiles(binaries, "ffmpeg-*").Order().FirstOrDefault();
        }
    }

    public List<Preset> Presets()
    {
        var file = Path.Combine(Directory, "presets.json");
        return File.Exists(file) ? JsonSerializer.Deserialize<List<Preset>>(File.ReadAllText(file), new JsonSerializerOptions(JsonSerializerDefaults.Web)) ?? [] : [];
    }

    /// Run one conversion. `progress` gets the stage and a 0-1 fraction when known. Returns the file and uploader.
    public async Task<(string File, string? Uploader)> Convert(string source, string format, string quality, string folder,
        Action<string, double?> progress, CancellationToken cancel, ClipRange? clip = null)
    {
        System.IO.Directory.CreateDirectory(folder);
        var work = Path.Combine(folder, ".localpress-" + Guid.NewGuid().ToString("N"));
        System.IO.Directory.CreateDirectory(work);
        try
        {
            var link = File.Exists(source) ? new Uri(Path.GetFullPath(source)).AbsoluteUri : source;
            var args = new List<string> { link, format, quality, work };
            if (clip is not null) args.Add(JsonSerializer.Serialize(new { start = clip.Start, end = clip.End }));
            var (data, stderr, exitCode) = await Run(args, progress, cancel);
            string? file = null, uploader = null, error = null;
            foreach (var item in data)
            {
                if (item["error"] is { } e) error = e.GetValue<string>();
                if (item["file"] is { } f) { file = f.GetValue<string>(); uploader = item["uploader"]?.GetValue<string>(); }
            }
            if (error is not null) throw new PressException(error);
            if (exitCode != 0 || file is null)
                throw new PressException("The converter stopped unexpectedly. " + stderr);
            return (file, uploader);
        }
        finally
        {
            try { System.IO.Directory.Delete(work, recursive: true); } catch (IOException) { }
        }
    }

    /// Where an updated copy of the link downloader (yt-dlp) lives. The converter prefers it over the bundled
    /// copy when it is newer and imports cleanly, so links keep working between LocalPress releases.
    public string? DownloaderFolder { get; set; }

    /// The link downloader version in use, and whether it is an update rather than the bundled copy.
    public async Task<(string Version, bool Updated)> DownloaderVersion(CancellationToken cancel = default)
    {
        var result = await Downloader("--downloader-version", (_, _) => { }, cancel);
        return (result["version"]!.GetValue<string>(), result["updated"]?.GetValue<bool>() ?? false);
    }

    /// Fetch the newest yt-dlp from PyPI (verified by its SHA-256) into DownloaderFolder.
    /// Returns the version now in use and whether anything changed.
    public async Task<(string Version, bool Changed)> UpdateDownloader(Action<string, double?> progress, CancellationToken cancel = default)
    {
        var result = await Downloader("--update-downloader", progress, cancel);
        return (result["version"]!.GetValue<string>(), result["changed"]?.GetValue<bool>() ?? false);
    }

    async Task<JsonObject> Downloader(string command, Action<string, double?> progress, CancellationToken cancel)
    {
        var folder = DownloaderFolder ?? throw new PressException("No folder is set for link downloader updates.");
        var (data, stderr, _) = await Run([command, folder], progress, cancel);
        if (data.LastOrDefault(d => d["error"] is not null)?["error"] is { } error) throw new PressException(error.GetValue<string>());
        return data.LastOrDefault(d => d["version"] is not null)
            ?? throw new PressException("The converter stopped unexpectedly. " + stderr);
    }

    /// Run converter.py with `args`, passing stage lines to `progress` and collecting every JSON line it prints.
    async Task<(List<JsonObject> Data, string Stderr, int ExitCode)> Run(IEnumerable<string> args, Action<string, double?> progress, CancellationToken cancel)
    {
        var info = new ProcessStartInfo(Python)
        {
            RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true,
            StandardOutputEncoding = System.Text.Encoding.UTF8,
        };
        foreach (var arg in new[] { "-B", "-s", "-u", Path.Combine(Directory, "converter.py") }.Concat(args))
            info.ArgumentList.Add(arg);
        info.Environment["PYTHONPATH"] = Path.Combine(Directory, "packages");
        info.Environment["PYTHONUTF8"] = "1";
        info.Environment["PYTHONIOENCODING"] = "utf-8";
        if (DownloaderFolder is not null) info.Environment["LOCALPRESS_DOWNLOADER"] = DownloaderFolder;
        var certificates = Path.Combine(Directory, "packages", "certifi", "cacert.pem");
        if (File.Exists(certificates)) info.Environment["SSL_CERT_FILE"] = certificates;
        var runtime = Path.Combine(Directory, "runtime");
        if (System.IO.Directory.Exists(runtime)) info.Environment["PYTHONHOME"] = runtime;

        using var process = Process.Start(info) ?? throw new PressException("The converter could not start.");
        using var registration = cancel.Register(() => { try { process.Kill(entireProcessTree: true); } catch (InvalidOperationException) { } });
        var stderr = process.StandardError.ReadToEndAsync(cancel);
        var data = new List<JsonObject>();
        while (await process.StandardOutput.ReadLineAsync(cancel) is { } line)
        {
            JsonObject? item;
            try { item = JsonNode.Parse(line) as JsonObject; } catch (JsonException) { continue; }
            if (item is null) continue;
            data.Add(item);
            if (item["stage"] is { } s) progress(s.GetValue<string>(), item["fraction"]?.GetValueKind() == JsonValueKind.Number ? item["fraction"]!.GetValue<double>() : null);
        }
        await process.WaitForExitAsync(cancel);
        cancel.ThrowIfCancellationRequested();
        return (data, (await stderr).Trim(), process.ExitCode);
    }
}
