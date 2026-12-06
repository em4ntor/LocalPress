// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Diagnostics;
using System.Text.Json;

namespace LocalPress.Core;

/// What happens to an MP3 or M4A once it is converted.
public enum AfterConversion { ExportOnly, AddToProject, AppleMusic, Spotify }

public static class AfterConversions
{
    public static string Name(this AfterConversion after) => after switch
    {
        AfterConversion.ExportOnly => "Export File",
        AfterConversion.AddToProject => "Edit in Project",
        AfterConversion.AppleMusic => "Send to Apple Music",
        _ => "Send to Spotify",
    };

    public static string Detail(this AfterConversion after) => after switch
    {
        AfterConversion.ExportOnly => "Save the converted file to the folder above.",
        AfterConversion.AddToProject => "Add the result to this project for tag and artwork review.",
        AfterConversion.AppleMusic => "Add to the project, prepare a verified copy and hand it to Apple Music.",
        _ => "Add to the project and put a verified MP3 in your Spotify folder.",
    };
}

public enum JobStage { Queued, Converting, Cancelling, ChooseExisting, Adding, Sending, Finished, Failed, Cancelled }

public sealed class ConversionJob
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public DateTime Submitted { get; init; } = DateTime.Now;
    public required string Link { get; init; }
    public required string Format { get; set; }
    public required string Quality { get; set; }
    public required string Folder { get; init; }
    public Guid ProjectId { get; init; }
    public string ProjectName { get; init; } = "";
    public AfterConversion After { get; set; }
    /// Set for the FLAC copy, so a converted MP3 of the same link isn't offered in its place.
    public bool ExactFormat { get; init; }
    public ClipRange? Clip { get; init; }
    public JobStage Stage { get; set; }
    public string? Output { get; set; }
    public string? Uploader { get; set; }
    public Guid? ReuseId { get; set; }
    public bool ConvertAgain { get; set; }
    public string Detail { get; set; } = "";

    public bool IsPast => Stage is JobStage.Finished or JobStage.Failed or JobStage.Cancelled;
    public bool IsLocal => File.Exists(Link);
    public string Name => IsLocal ? Path.GetFileName(Link) : Link;

    /// Restore a journal written by a session that quit mid-way.
    public void Recover()
    {
        switch (Stage)
        {
            case JobStage.Cancelling: Stage = JobStage.Cancelled; break;
            case JobStage.Converting: Stage = JobStage.Failed; Detail = "Conversion interrupted. Retry to continue."; break;
            case JobStage.Sending: Stage = JobStage.Failed; Detail = "The handoff was interrupted. Check Export History before retrying."; break;
            case JobStage.Adding: Stage = JobStage.Queued; break;
        }
    }

    /// An earlier result of the same link and range that can be used instead of downloading it again.
    public ConversionJob? Reusable(IEnumerable<ConversionJob> jobs) => ConvertAgain || IsLocal ? null : jobs.LastOrDefault(j =>
        j.Id != Id && j.Link == Link && j.Clip == Clip && (!ExactFormat || (j.Format == Format && j.Quality == Quality))
        && j.Output is { } file && File.Exists(file)
        && (After == AfterConversion.ExportOnly || Tags.Formats.Contains(Path.GetExtension(file).ToLowerInvariant())));
}

public sealed class ConversionPreset
{
    public Guid Id { get; init; } = Guid.NewGuid();
    public required string Name { get; init; }
    public required string Format { get; init; }
    public required string Quality { get; init; }
    public required string Folder { get; init; }
    public AfterConversion After { get; init; }
    public bool FlacCopy { get; init; }

    public string Summary
    {
        get
        {
            var after = Format is "MP3" or "M4A" ? After.Name() : "Export File";
            return string.Join(" · ", Format, Quality, after) + (FlacCopy ? " · FLAC copy" : "");
        }
    }
}

/// The conversion journal, kept beside the workspace so the queue survives a restart.
public static class ConversionJournal
{
    public static string FileIn(MediaStore store) => Path.Combine(store.Root, "conversions.json");

    public static List<ConversionJob> Load(MediaStore store)
    {
        try
        {
            var jobs = JsonSerializer.Deserialize<List<ConversionJob>>(File.ReadAllBytes(FileIn(store)), MediaStore.Json) ?? [];
            foreach (var job in jobs) job.Recover();
            return jobs;
        }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { return []; }
    }

    public static void Save(MediaStore store, IEnumerable<ConversionJob> jobs)
    {
        Directory.CreateDirectory(store.Root);
        MediaStore.AtomicWrite(FileIn(store), JsonSerializer.SerializeToUtf8Bytes(jobs.ToList(), MediaStore.Json));
    }
}

/// Peak levels for drawing a recording, normalized to 0-1.
public sealed record Waveform(float[] Peaks, double Duration)
{
    /// Decode any format FFmpeg reads to 16-bit mono at 8 kHz and keep the loudest sample of each bucket.
    public static async Task<Waveform> Load(string ffmpeg, string file, int buckets = 900, CancellationToken cancel = default)
    {
        const int rate = 8000;
        var info = new ProcessStartInfo(ffmpeg) { RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true };
        foreach (var arg in new[] { "-nostdin", "-hide_banner", "-loglevel", "error", "-i", file, "-map", "0:a:0", "-ac", "1", "-ar", $"{rate}", "-f", "s16le", "-" })
            info.ArgumentList.Add(arg);
        using var process = Process.Start(info) ?? throw new PressException("FFmpeg could not start.");
        using var registration = cancel.Register(() => { try { process.Kill(); } catch (InvalidOperationException) { } });
        var errors = process.StandardError.ReadToEndAsync(cancel);
        using var memory = new MemoryStream();
        await process.StandardOutput.BaseStream.CopyToAsync(memory, cancel);
        await process.WaitForExitAsync(cancel);
        var bytes = memory.GetBuffer().AsSpan(0, (int)memory.Length);
        var count = bytes.Length / 2;
        if (process.ExitCode != 0 || count == 0)
            throw new PressException($"“{Path.GetFileName(file)}” can’t be drawn. " + (await errors).Trim());
        var perBucket = Math.Max(1, (int)Math.Ceiling(count / (double)buckets));
        var used = Math.Min(buckets, (count + perBucket - 1) / perBucket);
        var peaks = new float[used];
        for (var i = 0; i < count; i++)
        {
            var sample = Math.Abs((int)BitConverter.ToInt16(bytes.Slice(i * 2, 2))) / 32768f;
            var bucket = Math.Min(used - 1, i / perBucket);
            if (sample > peaks[bucket]) peaks[bucket] = sample;
        }
        var loudest = peaks.Max();
        if (loudest > 0) for (var i = 0; i < peaks.Length; i++) peaks[i] /= loudest;
        return new Waveform(peaks, count / (double)rate);
    }
}
