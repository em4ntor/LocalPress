// LocalPress for Windows. SPDX-License-Identifier: GPL-3.0-or-later
using System.Collections.ObjectModel;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using LocalPress.Core;

namespace LocalPress.App;

/// The Convert page and its persistent queue.
public sealed partial class MainViewModel
{
    readonly List<ConversionJob> journal = [];
    public ObservableCollection<JobItem> Jobs { get; } = [];
    public ObservableCollection<JobItem> PastJobs { get; } = [];
    public ObservableCollection<string> ConvertFiles { get; } = [];
    public List<string> Formats { get; private set; } = [];
    Dictionary<string, List<string>> qualities = [];
    CancellationTokenSource? converting;
    JobItem? current;
    bool processing;
    bool stopped;

    public IReadOnlyList<AfterConversion> AfterOptions { get; } = Enum.GetValues<AfterConversion>();
    public List<ConversionPreset> Presets => Settings.Presets.ToList();
    public bool HasPresets => Settings.Presets.Count > 0;

    void InitializeConversion()
    {
        var presets = Engine?.Presets() ?? [];
        if (presets.Count == 0)
        {
            presets =
            [
                new("MP3", ["320 kbps", "256 kbps", "192 kbps"]), new("M4A", ["256 kbps AAC", "192 kbps AAC", "Apple Lossless"]),
                new("FLAC", ["Lossless"]), new("WAV", ["24-bit PCM"]),
                new("MP4", ["High quality", "Smaller file", "Copy original streams"]), new("MKV", ["Copy original streams"]),
            ];
        }
        qualities = presets.ToDictionary(p => p.Name, p => p.Qualities);
        Formats = presets.Select(p => p.Name).ToList();
        SelectedFormat = Formats.Contains(Settings.Format) ? Settings.Format : Formats[0];
        SelectedQuality = Settings.Quality is { } q && Qualities.Contains(q) ? q : Qualities.FirstOrDefault();
        ConvertFolder = Settings.ConvertFolder;
        After = Settings.After;
        FlacCopy = Settings.FlacCopy;
        foreach (var job in ConversionJournal.Load(Store)) journal.Add(job);
        RebuildJobs();
        ConvertFiles.CollectionChanged += (_, _) => { OnPropertyChanged(nameof(SourceCount)); OnPropertyChanged(nameof(HasConvertFiles)); };
        if (Engine is not null) _ = Process();
    }

    [ObservableProperty, NotifyPropertyChangedFor(nameof(SourceCount))] public partial string ConvertLinks { get; set; } = "";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(Qualities), nameof(IsVideo), nameof(CanFollowUp), nameof(ConvertAction), nameof(AfterDetail), nameof(OffersFlac))]
    public partial string SelectedFormat { get; set; } = "MP3";
    public List<string> Qualities => qualities.GetValueOrDefault(SelectedFormat, []);
    [ObservableProperty] public partial string? SelectedQuality { get; set; }
    [ObservableProperty] public partial string ConvertFolder { get; set; } = "";
    [ObservableProperty, NotifyPropertyChangedFor(nameof(ConvertAction), nameof(AfterDetail))] public partial AfterConversion After { get; set; }
    [ObservableProperty] public partial bool FlacCopy { get; set; }
    [ObservableProperty] public partial string Ranges { get; set; } = "";
    [ObservableProperty] public partial string? ConvertIssue { get; set; }
    public bool EngineMissing => Engine is null;
    public bool IsVideo => SelectedFormat is "MP4" or "MKV";
    public bool OffersFlac => !IsVideo && SelectedFormat != "FLAC";
    /// Only MP3 and M4A results can join a project.
    public bool CanFollowUp => SelectedFormat is "MP3" or "M4A";
    public string AfterDetail => CanFollowUp ? After.Detail() : "FLAC, WAV and video files are saved to the folder above.";
    public bool HasConvertFiles => ConvertFiles.Count > 0;
    public int SourceCount => Links().Count + ConvertFiles.Count;
    public string ConvertAction => !CanFollowUp ? "Convert" : After switch
    {
        AfterConversion.AddToProject => "Convert and Add",
        AfterConversion.AppleMusic => "Convert and Send to Apple Music",
        AfterConversion.Spotify => "Convert and Send to Spotify",
        _ => "Convert",
    };

    partial void OnSelectedFormatChanged(string value)
    {
        SelectedQuality = Qualities.FirstOrDefault();
        Settings.Format = value;
    }

    List<string> Links() => ConvertLinks.Split([' ', '\t', '\r', '\n'], StringSplitOptions.RemoveEmptyEntries).ToList();

    [RelayCommand]
    async Task ChooseConvertFiles()
    {
        if (Dialogs is null) return;
        foreach (var file in await Dialogs.OpenFiles("Choose media to convert", true))
            if (!ConvertFiles.Contains(file)) ConvertFiles.Add(file);
    }

    [RelayCommand]
    void RemoveConvertFile(string file) => ConvertFiles.Remove(file);
    [RelayCommand]
    void ClearConvertFiles() => ConvertFiles.Clear();

    [RelayCommand]
    async Task ChooseConvertFolder()
    {
        if (Dialogs is not null && await Dialogs.OpenFolder("Save conversions to", ConvertFolder) is { } folder) ConvertFolder = folder;
    }

    /// Selected library tracks go to Convert, to trim or re-encode them.
    [RelayCommand]
    void TrimOrConvert()
    {
        foreach (var track in Selected.Where(t => !ConvertFiles.Contains(t.Source))) ConvertFiles.Add(track.Source);
        Navigate(Page.Convert);
    }

    [RelayCommand]
    async Task EditRanges()
    {
        if (Dialogs is null || ConvertFiles.Count == 0 || Engine?.FFmpeg is not { } ffmpeg) return;
        List<ClipRange> existing;
        try { existing = ClipRange.Parse(Ranges); } catch (PressException) { existing = []; }
        var dialog = new TrimModel(ConvertFiles.ToList(), ffmpeg, existing, Player);
        if (await Dialogs.Show(dialog)) Ranges = ClipRange.Text(dialog.Ranges.Select(r => r.Range));
        Player.Stop();
    }

    [RelayCommand]
    async Task SavePreset()
    {
        if (Dialogs is null || SelectedQuality is null) return;
        var preset = CurrentPreset("");
        var prompt = new PromptModel("Save Preset", preset.Summary, "Name", "", "Save", Settings.Presets.Select(p => p.Name));
        if (!await Dialogs.Show(prompt)) return;
        Settings.Presets.Add(CurrentPreset(prompt.Text.Trim()));
        Settings.Save(Store);
        OnPropertyChanged(nameof(Presets));
        OnPropertyChanged(nameof(HasPresets));
    }

    ConversionPreset CurrentPreset(string name) => new()
    {
        Name = name, Format = SelectedFormat, Quality = SelectedQuality ?? "", Folder = ConvertFolder,
        After = CanFollowUp ? After : AfterConversion.ExportOnly, FlacCopy = OffersFlac && FlacCopy,
    };

    [RelayCommand]
    void ApplyPreset(ConversionPreset preset)
    {
        if (!Formats.Contains(preset.Format)) return;
        SelectedFormat = preset.Format;
        if (Qualities.Contains(preset.Quality)) SelectedQuality = preset.Quality;
        ConvertFolder = preset.Folder;
        After = preset.After;
        FlacCopy = preset.FlacCopy;
        Status = "Using “" + preset.Name + "”";
    }

    [RelayCommand]
    void DeletePreset(ConversionPreset preset)
    {
        Settings.Presets.RemoveAll(p => p.Id == preset.Id);
        Settings.Save(Store);
        OnPropertyChanged(nameof(Presets));
        OnPropertyChanged(nameof(HasPresets));
    }

    [RelayCommand]
    void Convert()
    {
        ConvertIssue = null;
        if (Engine is null) return;
        var sources = Links().Concat(ConvertFiles).Distinct().ToList();
        if (sources.Count == 0) { ConvertIssue = "Paste a link or choose a file first."; return; }
        if (SelectedQuality is null) return;
        var bad = Links().FirstOrDefault(l => !(Uri.TryCreate(l, UriKind.Absolute, out var u) && u.Scheme is "http" or "https"));
        if (bad is not null) { ConvertIssue = "Enter full http or https links. “" + bad + "” isn’t one."; return; }
        List<ClipRange> ranges;
        try { ranges = IsVideo ? [] : ClipRange.Parse(Ranges); }
        catch (PressException e) { ConvertIssue = e.Message; return; }
        Settings.ConvertFolder = ConvertFolder;
        Settings.After = After;
        Settings.FlacCopy = FlacCopy;
        Settings.Quality = SelectedQuality;
        Settings.Save(Store);
        var after = CanFollowUp ? After : AfterConversion.ExportOnly;
        void Enqueue(string format, string quality, AfterConversion follow, bool exact)
        {
            foreach (var source in sources)
                foreach (var clip in ranges.Count == 0 ? [null] : ranges.Select(r => (ClipRange?)r))
                    journal.Add(new ConversionJob
                    {
                        Link = source, Format = format, Quality = quality, Folder = ConvertFolder, ProjectId = Project.Id,
                        ProjectName = Project.Name, After = follow, ExactFormat = exact, Clip = clip,
                    });
        }
        Enqueue(SelectedFormat, SelectedQuality, after, false);
        if (OffersFlac && FlacCopy) Enqueue("FLAC", "Lossless", AfterConversion.ExportOnly, true);
        ConvertLinks = "";
        ConvertFiles.Clear();
        Ranges = "";
        SaveJournal();
        RebuildJobs();
        Navigate(Page.Queue);
        _ = Process();
    }

    void SaveJournal()
    {
        try { ConversionJournal.Save(Store, journal); }
        catch (Exception e) { Status = "Could not save the conversion queue. " + e.Message; }
    }

    void RebuildJobs()
    {
        Jobs.Clear();
        PastJobs.Clear();
        foreach (var job in journal.Where(j => !j.IsPast)) Jobs.Add(Item(job));
        foreach (var job in journal.Where(j => j.IsPast).Reverse()) PastJobs.Add(Item(job));
        if (Navigation.FirstOrDefault(n => n.Page == Page.Queue) is { } queue) queue.Count = Jobs.Count == 0 ? "" : Jobs.Count.ToString();
        OnPropertyChanged(nameof(Subheading));
        OnPropertyChanged(nameof(QueueEmpty));
        OnPropertyChanged(nameof(PastEmpty));
        OnPropertyChanged(nameof(JobsEmpty));
    }

    public bool QueueEmpty => Jobs.Count == 0;
    public bool PastEmpty => PastJobs.Count == 0;
    public bool JobsEmpty => Page == Page.Queue ? QueueEmpty : PastEmpty;
    public IEnumerable<JobItem> JobList => Page == Page.Queue ? Jobs : PastJobs;

    JobItem Item(ConversionJob job)
    {
        var item = current?.Job == job ? current : new JobItem(job);
        item.Refresh();
        return item;
    }

    void Update(ConversionJob job)
    {
        SaveJournal();
        var item = Jobs.Concat(PastJobs).FirstOrDefault(i => i.Job == job);
        if (item is null || job.IsPast != PastJobs.Contains(item)) RebuildJobs();
        else item.Refresh();
    }

    /// Work through queued jobs one at a time.
    async Task Process()
    {
        if (processing || stopped || Engine is null) return;
        processing = true;
        try
        {
            while (!stopped && journal.FirstOrDefault(j => j.Stage == JobStage.Queued) is { } job) await Run(job);
        }
        finally
        {
            processing = false;
        }
    }

    async Task Run(ConversionJob job)
    {
        if (job.Output is { } existing && !File.Exists(existing)) job.Output = null;
        if (job.Output is null)
        {
            if (job.Reusable(journal) is { } prior)
            {
                job.ReuseId = prior.Id;
                job.Stage = JobStage.ChooseExisting;
                Update(job);
                return;
            }
            job.Stage = JobStage.Converting;
            current = Jobs.FirstOrDefault(i => i.Job == job) ?? new JobItem(job);
            Update(job);
            converting = new CancellationTokenSource();
            var item = current;
            try
            {
                var (file, uploader) = await Engine!.Convert(job.Link, job.Format, job.Quality, job.Folder, (stage, fraction) => Dispatcher.UIThread.Post(() =>
                {
                    item.Stage = stage + "…";
                    item.Indeterminate = fraction is null;
                    item.Fraction = fraction ?? 0;
                }), converting.Token, job.Clip);
                job.Output = file;
                job.Uploader = uploader;
            }
            catch (Exception e)
            {
                // Quitting mid-conversion leaves the job as Converting; the next launch offers to retry it.
                if (stopped) { SaveJournal(); return; }
                job.Stage = job.Stage == JobStage.Cancelling || e is OperationCanceledException ? JobStage.Cancelled : JobStage.Failed;
                job.Detail = e.Message;
                current = null;
                Update(job);
                return;
            }
            current = null;
        }
        if (job.After != AfterConversion.ExportOnly && job.Output is { } output && Tags.Formats.Contains(Path.GetExtension(output).ToLowerInvariant()))
        {
            job.Stage = JobStage.Adding;
            Update(job);
            try
            {
                var track = await AddConverted(output, job.Uploader, job.ProjectId);
                if (job.After is AfterConversion.AppleMusic or AfterConversion.Spotify)
                {
                    job.Stage = JobStage.Sending;
                    Update(job);
                    var project = library.Projects.First(p => p.Id == job.ProjectId);
                    var destination = job.After == AfterConversion.AppleMusic ? Destination.AppleMusic : Destination.Spotify;
                    var folder = destination == Destination.AppleMusic
                        ? Settings.AppleMusicWatchFolder() ?? throw new PressException("Apple Music’s Automatically Add folder wasn’t found. Choose it in Settings.")
                        : Settings.SpotifyFolder;
                    var encoder = Engine!.FFmpeg is { } ffmpeg ? Spotify.Encoder(ffmpeg) : null;
                    var receipt = await Task.Run(() => Store.Deliver(track, project, destination, folder, encoder, TimeSpan.FromSeconds(8)));
                    History.Insert(0, new ReceiptItem(receipt));
                    if (receipt.State == DeliveryState.Failed) throw new PressException(receipt.Detail);
                    job.Detail = receipt.Detail;
                    if (destination == Destination.Spotify && Settings.OpenSpotify) Spotify.Open();
                }
                else job.Detail = "Added to " + job.ProjectName;
            }
            catch (Exception e)
            {
                job.Stage = JobStage.Failed;
                job.Detail = e.Message;
                Update(job);
                return;
            }
        }
        job.Stage = JobStage.Finished;
        Update(job);
    }

    /// Add a converted file to the project it was converted for and show it.
    async Task<Track> AddConverted(string file, string? uploader, Guid projectId)
    {
        var track = await Task.Run(() => Store.Inspect(file));
        track.Uploader = uploader;
        var project = library.Projects.FirstOrDefault(p => p.Id == projectId)
            ?? throw new PressException("The project it was converted for no longer exists. The file is in its folder.");
        var existing = project.Tracks.FirstOrDefault(t => t.Digest == track.Digest && string.Equals(t.Source, track.Source, StringComparison.OrdinalIgnoreCase));
        if (existing is null)
        {
            Checkpoint();
            project.Tracks.Add(track);
            Save();
            if (project == Project) Refresh();
        }
        Status = "Added " + Path.GetFileName(file) + " to " + project.Name;
        return existing ?? track;
    }

    [RelayCommand]
    void CancelJob(JobItem item)
    {
        var job = item.Job;
        if (job.Stage == JobStage.Converting)
        {
            job.Stage = JobStage.Cancelling;
            converting?.Cancel();
        }
        else if (!job.IsPast) job.Stage = JobStage.Cancelled;
        Update(job);
    }

    [RelayCommand]
    void RetryJob(JobItem item)
    {
        item.Job.Stage = JobStage.Queued;
        item.Job.Detail = "";
        Update(item.Job);
        Navigate(Page.Queue);
        _ = Process();
    }

    /// For a link converted before: use the earlier file, or convert it again.
    [RelayCommand]
    void ReuseJob(JobItem item) => Resolve(item, true);
    [RelayCommand]
    void ConvertAgain(JobItem item) => Resolve(item, false);

    void Resolve(JobItem item, bool reuse)
    {
        var job = item.Job;
        if (reuse && journal.FirstOrDefault(j => j.Id == job.ReuseId) is { Output: { } file } previous && File.Exists(file))
        {
            job.Output = file;
            job.Format = previous.Format;
            job.Quality = previous.Quality;
            job.Uploader = previous.Uploader;
        }
        job.ConvertAgain = true;
        job.Stage = JobStage.Queued;
        Update(job);
        _ = Process();
    }

    [RelayCommand]
    void RevealJob(JobItem item)
    {
        if (item.Job.Output is { } file && File.Exists(file)) Dialogs?.Reveal(file);
    }

    [RelayCommand]
    void ClearPast()
    {
        journal.RemoveAll(j => j.IsPast);
        SaveJournal();
        RebuildJobs();
    }

    void StopConversions()
    {
        stopped = true;
        converting?.Cancel();
    }
}
