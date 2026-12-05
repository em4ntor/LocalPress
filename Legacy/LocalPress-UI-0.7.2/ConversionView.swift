import SwiftUI
import AppKit

enum ConversionPage: String, CaseIterable {
    case convert = "Convert", queue = "Conversion queue", history = "Past conversions"
    var icon: String {
        switch self {
        case .convert: return "arrow.triangle.2.circlepath"
        case .queue: return "list.bullet.rectangle"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

final class ConversionDraft: ObservableObject {
    @Published var input = ""
    @Published var files = [URL]()
    @Published var ranges = ""
    @Published var music = false
    @Published var archive = false
    @Published var addToProject = true
    @Published var format = "MP3"
    @Published var quality = "320 kbps"
    @Published var folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
}

struct ConversionView: View {
    let page: ConversionPage
    @ObservedObject var queue: ConversionQueue
    @ObservedObject var draft: ConversionDraft
    @EnvironmentObject private var model: Workspace
    @State private var error = ""
    private var qualities: [String] { queue.engine.formats.first { $0.name == draft.format }?.qualities ?? [] }
    private var links: [String] { draft.input.split(whereSeparator: \.isWhitespace).map(String.init) }
    private var jobs: [ConversionJob] {
        page == .history ? queue.jobs.reversed().filter(\.isPast) : queue.jobs.filter { !$0.isPast }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 14) {
                    Image(systemName: page.icon).font(.system(size: 23, weight: .medium))
                        .foregroundStyle(Color.press).frame(width: 54, height: 54)
                        .background(Color.press.opacity(0.11), in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(page.rawValue).font(.largeTitle.weight(.semibold))
                        Text(page == .convert ? model.project.name : quantity(jobs.count, "conversion"))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if page != .convert {
                        Button { model.conversionPage = .convert } label: { Label("Convert", systemImage: "plus") }
                    }
                }
                if !queue.notice.isEmpty { Text(queue.notice).foregroundStyle(.secondary) }
                if page == .convert {
                    composer
                } else if jobs.isEmpty {
                    ContentUnavailableView {
                        Label(page == .history ? "No past conversions" : "Queue is empty", systemImage: page.icon)
                    } description: {
                        Text(page == .history ? "Completed, failed and cancelled conversions appear here." : "Add a media link to start a conversion.")
                    } actions: {
                        Button(page == .queue && !queue.jobs.isEmpty ? "View past conversions" : "Convert a link") {
                            model.conversionPage = page == .queue && !queue.jobs.isEmpty ? .history : .convert
                        }
                    }.frame(maxWidth: .infinity, minHeight: 260).studioPanel()
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(jobs) { job in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: ["MP4", "MKV"].contains(job.format) ? "film" : "waveform")
                                    .foregroundStyle(Color.press).frame(width: 36, height: 36)
                                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 9))
                                ConversionRow(job: job, queue: queue)
                                Spacer()
                                if let date = job.submittedAt { Text(date, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary) }
                            }.padding(16).studioPanel()
                        }
                    }
                }
            }.padding(32).frame(maxWidth: 880).frame(maxWidth: .infinity)
        }.background(StudioSurface())
    }

    private enum Destination: String, CaseIterable {
        case exportOnly = "Export file", projectOnly = "Edit in project", music = "Send to Music"
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Media sources", systemImage: "link").font(.headline)
                    Spacer()
                    Button("Choose local files…") {
                        let panel = NSOpenPanel()
                        panel.allowsMultipleSelection = true
                        if panel.runModal() == .OK { appendFiles(panel.urls) }
                    }
                }
                if !draft.files.isEmpty {
                    HStack {
                        Text(draft.files.map(\.lastPathComponent).joined(separator: ", ")).lineLimit(2)
                        Spacer(); Button("Clear files") { draft.files = [] }
                    }
                }
                TextField("Paste one or more HTTP or HTTPS links", text: $draft.input, axis: .vertical)
                    .lineLimit(3...6).textFieldStyle(.plain).padding(12)
                    .background(.background, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary) }
            }
            Divider()
            DisclosureGroup("Trim or split audio") {
                TextField("Ranges, e.g. 0:05-0:30, 0:30-1:00", text: $draft.ranges)
                    .textFieldStyle(.roundedBorder).disabled(["MP4", "MKV"].contains(draft.format))
            }
            ConversionPresets(draft: draft, formats: queue.engine.formats)
            HStack(spacing: 24) {
                Picker("Format", selection: Binding(get: { draft.format }, set: { name in
                    draft.format = name
                    draft.quality = queue.engine.formats.first { $0.name == name }?.qualities.first ?? ""
                })) {
                    ForEach(queue.engine.formats, id: \.name) { Text($0.name).tag($0.name) }
                }
                Picker("Quality", selection: $draft.quality) {
                    ForEach(qualities, id: \.self) { Text($0).tag($0) }
                }
            }
            HStack {
                Label(draft.folder.path, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Choose folder…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.directoryURL = draft.folder
                    if panel.runModal() == .OK, let url = panel.url { draft.folder = url }
                }
            }
            if draft.format != "FLAC" && !["MP4", "MKV"].contains(draft.format) {
                Toggle("Also export a FLAC copy", isOn: $draft.archive)
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
            if qualities.isEmpty { Text(queue.engine.status) }
            Divider()
            let supported = ["MP3", "M4A"].contains(draft.format)
            if supported {
                Picker("After conversion", selection: Binding(get: {
                    draft.addToProject ? (draft.music ? Destination.music : .projectOnly) : .exportOnly
                }, set: { target in
                    draft.addToProject = target != .exportOnly
                    draft.music = target == .music
                })) {
                    ForEach(Destination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            HStack {
                Spacer()
                let add = supported && draft.addToProject
                Button(add && draft.music ? "Convert and send to Music" : add ? "Convert and add to project" : "Convert") { submit(add: add) }
                    .controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled((links.isEmpty && draft.files.isEmpty) || qualities.isEmpty)
            }
        }.padding(24).studioPanel()
        .dropDestination(for: URL.self) { urls, _ in
            appendFiles(urls.filter(\.isFileURL))
            return urls.contains(where: \.isFileURL)
        }
    }
    private func appendFiles(_ urls: [URL]) {
        for url in urls where !draft.files.contains(url) { draft.files.append(url) }
    }
    private func submit(add: Bool) {
        for link in links {
            guard let url = URLComponents(string: link), ["http", "https"].contains(url.scheme?.lowercased()),
                  let host = url.host, !host.isEmpty else {
                error = "Enter a full HTTP or HTTPS link for “" + link + "”."
                return
            }
        }
        let sources = links + draft.files.map(\.absoluteString)
        do {
            let audio = !["MP4", "MKV"].contains(draft.format)
            let ranges = audio ? try ClipRange.parse(draft.ranges) : []
            queue.enqueue(sources, format: draft.format, quality: draft.quality, folder: draft.folder,
                          add: add, music: add && draft.music, ranges: ranges)
            if audio && draft.archive && draft.format != "FLAC" {
                queue.enqueue(sources, format: "FLAC", quality: "Lossless", folder: draft.folder, add: false, ranges: ranges, exactFormat: true)
            }
        } catch { self.error = error.localizedDescription; return }
        draft.files = []
        error = ""
        draft.input = ""
        model.conversionPage = .queue
    }
}

private struct ConversionRow: View {
    @EnvironmentObject private var model: Workspace
    let job: ConversionJob
    @ObservedObject var queue: ConversionQueue
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(job.output?.lastPathComponent ?? job.link).lineLimit(1).truncationMode(.middle).help(job.link)
            Text(job.format + " · " + job.quality + (job.addToProject ? " · " + job.projectName : ""))
                .font(.caption).foregroundStyle(.secondary)
            if let clip = job.clip { Text(timeLabel(clip.start) + " – " + timeLabel(clip.end)).font(.caption) }
            switch job.stage {
            case .queued:
                HStack { Text("Queued"); cancel }
            case .converting:
                ConversionProgress(engine: queue.engine)
                cancel
            case .cancelling: Text("Cancelling…")
            case .sendingToMusic: Text("Delivering to Music…")
            case .adding: Text("Adding to " + job.projectName + "…")
            case .chooseExisting:
                if let file = queue.existing(for: job)?.output {
                    Text("Previously exported · " + file.lastPathComponent).help(file.path)
                }
                HStack {
                    Button("Use existing file") { queue.resolve(job, reuse: true) }
                    Button("Convert again") { queue.resolve(job, reuse: false) }
                    cancel
                }
            case .failed, .cancelled:
                Text(job.stage == .cancelled ? "Cancelled" : job.detail).textSelection(.enabled)
                HStack {
                    Button("Retry") { queue.retry(job) }
                    reveal
                }
            case .finished:
                Text(job.detail.isEmpty ? (job.addToProject ? "Added to " + job.projectName : "Exported") : job.detail)
                HStack {
                    reveal
                    if job.addToProject, let project = model.library.projects.first(where: { $0.id == job.projectID }),
                       let file = job.output, let track = project.tracks.first(where: { $0.source == file.standardizedFileURL.resolvingSymlinksInPath() }) {
                        Button("Show in library") {
                            model.switchProject(project.id)
                            model.inspector = true
                            model.selection = [track.id]
                            model.conversionPage = nil
                        }
                    }
                    if !job.addToProject, let file = job.output, ["mp3","m4a"].contains(file.pathExtension.lowercased()) {
                        Button("Add to " + job.projectName) { queue.retry(job, add: true) }
                    }
                }
            }
        }.font(.callout).controlSize(.small)
    }
    private var cancel: some View { Button("Cancel") { queue.cancel(job) } }
    @ViewBuilder private var reveal: some View {
        if let file = job.output {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
        }
    }
}

private struct ConversionProgress: View {
    @ObservedObject var engine: Conversion
    var body: some View {
        HStack { Text(engine.status); ProgressView(value: engine.fraction).frame(width: 90) }
    }
}
