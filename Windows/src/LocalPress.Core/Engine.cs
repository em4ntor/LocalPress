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
            var info = new ProcessStartInfo(Python)
            {
                RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true,
                StandardOutputEncoding = System.Text.Encoding.UTF8,
            };
            foreach (var arg in new[] { "-B", "-s", "-u", Path.Combine(Directory, "converter.py"), link, format, quality, work })
                info.ArgumentList.Add(arg);
            if (clip is not null)
                info.ArgumentList.Add(JsonSerializer.Serialize(new { start = clip.Start, end = clip.End }));
            info.Environment["PYTHONPATH"] = Path.Combine(Directory, "packages");
            info.Environment["PYTHONUTF8"] = "1";
            info.Environment["PYTHONIOENCODING"] = "utf-8";
            var certificates = Path.Combine(Directory, "packages", "certifi", "cacert.pem");
            if (File.Exists(certificates)) info.Environment["SSL_CERT_FILE"] = certificates;
            var runtime = Path.Combine(Directory, "runtime");
            if (System.IO.Directory.Exists(runtime)) info.Environment["PYTHONHOME"] = runtime;

            using var process = Process.Start(info) ?? throw new PressException("The converter could not start.");
            using var registration = cancel.Register(() => { try { process.Kill(entireProcessTree: true); } catch (InvalidOperationException) { } });
            var stderr = process.StandardError.ReadToEndAsync(cancel);
            string? file = null, uploader = null, error = null;
            while (await process.StandardOutput.ReadLineAsync(cancel) is { } line)
            {
                JsonObject? data;
                try { data = JsonNode.Parse(line) as JsonObject; } catch (JsonException) { continue; }
                if (data is null) continue;
                if (data["error"] is { } e) error = e.GetValue<string>();
                if (data["file"] is { } f) { file = f.GetValue<string>(); uploader = data["uploader"]?.GetValue<string>(); }
                if (data["stage"] is { } s) progress(s.GetValue<string>(), data["fraction"]?.GetValueKind() == JsonValueKind.Number ? data["fraction"]!.GetValue<double>() : null);
            }
            await process.WaitForExitAsync(cancel);
            cancel.ThrowIfCancellationRequested();
            if (error is not null) throw new PressException(error);
            if (process.ExitCode != 0 || file is null)
                throw new PressException("The converter stopped unexpectedly. " + (await stderr).Trim());
            return (file, uploader);
        }
        finally
        {
            try { System.IO.Directory.Delete(work, recursive: true); } catch (IOException) { }
        }
    }
}
