import SwiftUI
import AppKit
import LocalPressCore

struct ConversionPageView: View {
    let page: ConversionPage
    @ObservedObject var queue: ConversionQueue
    @ObservedObject var draft: ConversionDraft
    @EnvironmentObject private var model: Workspace

    var body: some View {
        Group {
            if page == .convert {
                ConvertForm(queue: queue, draft: draft)
            } else {
                JobList(page: page, queue: queue)
            }
        }
    }

}

// MARK: - Composer

private enum AfterConversion: String, CaseIterable {
    case exportOnly = "Export File", projectOnly = "Edit in Project", music = "Send to Music"
    var detail: String {
        switch self {
        case .exportOnly: return "Save the converted file to the folder above."
        case .projectOnly: return "Add the result to this project for tag and artwork review."
        case .music: return "Add to the project, prepare a verified copy and import it into Music."
        }
    }
}

private struct ConvertForm: View {
    @ObservedObject var queue: ConversionQueue
    @ObservedObject var draft: ConversionDraft
    @EnvironmentObject private var model: Workspace
    @AppStorage(ConversionPreset.storageKey) private var storedPresets = Data()
    @State private var error = ""
    @State private var dropping = false
    @State private var savingPreset = false
    @State private var trimming = false

    private var qualities: [String] { queue.engine.formats.first { $0.name == draft.format }?.qualities ?? [] }
    private var links: [String] { draft.input.split(whereSeparator: \.isWhitespace).map(String.init) }
    private var video: Bool { ["MP4", "MKV"].contains(draft.format) }
    private var supported: Bool { ["MP3", "M4A"].contains(draft.format) }
    private var presets: [ConversionPreset] { ConversionPreset.decode(storedPresets) }
    private var after: Binding<AfterConversion> {
        Binding(get: { draft.addToProject ? (draft.music ? .music : .projectOnly) : .exportOnly },
                set: { draft.addToProject = $0 != .exportOnly; draft.music = $0 == .music })
    }

    var body: some View {
        Form {
            Section {
                TextField("Links", text: $draft.input, prompt: Text("Paste one or more http or https links"), axis: .vertical)
                    .lineLimit(3...8)
                    .labelsHidden()
                    .font(.body.monospaced())
                ForEach(draft.files, id: \.self) { file in
                    HStack(spacing: 8) {
                        FileIcon(url: file, size: 18)
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { draft.files.removeAll { $0 == file } } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                            .help("Remove " + file.lastPathComponent)
                    }
                }
                HStack {
                    Button("Choose Files…") { appendFiles(choosePanel(multiple: true, prompt: "Add")) }
                    if !draft.files.isEmpty { Button("Clear Files") { draft.files = [] } }
                    Spacer()
                    if !links.isEmpty || !draft.files.isEmpty {
                        Text(quantity(links.count + draft.files.count, "source")).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Sources")
            } footer: {
                Text("Drop local media anywhere on this page. FLAC, WAV, AIFF, Ogg and video files become new copies; originals stay untouched.")
            }

            Section("Output") {
                Picker("Format", selection: Binding(get: { draft.format }, set: { name in
                    draft.format = name
                    draft.quality = queue.engine.formats.first { $0.name == name }?.qualities.first ?? ""
                })) {
                    ForEach(queue.engine.formats, id: \.name) { Text($0.name).tag($0.name) }
                }
                Picker("Quality", selection: $draft.quality) {
                    ForEach(qualities, id: \.self) { Text($0).tag($0) }
                }
                LabeledContent("Save To") {
                    HStack(spacing: 6) {
                        FileIcon(url: draft.folder)
                        Text(draft.folder.lastPathComponent).lineLimit(1)
                        Button("Choose…") {
                            if let url = choosePanel(directories: true, files: false, prompt: "Use Folder", start: draft.folder).first {
                                draft.folder = url
                            }
                        }
                        .controlSize(.small)
                    }
                    .help(draft.folder.path)
                }
                if !video && draft.format != "FLAC" {
                    Toggle("Also export a FLAC copy", isOn: $draft.archive)
                }
                LabeledContent("Trim or split") {
                    HStack(spacing: 6) {
                        TextField("Trim or split", text: $draft.ranges, prompt: Text(video ? "Audio formats only" : "0:05-0:30, 0:30-1:00"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .help("Comma-separated ranges. Each range becomes its own file.")
                        Button { trimming = true } label: { Label("Edit Visually…", systemImage: "waveform") }
                            .controlSize(.small)
                            .disabled(draft.files.isEmpty)
                            .help(draft.files.isEmpty ? "Add a local file to draw its waveform. Links can still be trimmed by typing ranges."
                                  : "Drag across a waveform to choose ranges")
                    }
                    .disabled(video)
                }
            }

            if supported {
                Section {
                    Picker("After Conversion", selection: after) {
                        ForEach(AfterConversion.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                } header: {
                    Text("After Conversion")
                } footer: {
                    Text(after.wrappedValue.detail)
                }
            }

            if !error.isEmpty || qualities.isEmpty || !queue.notice.isEmpty {
                Section {
                    if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                    if qualities.isEmpty { Label(queue.engine.status, systemImage: "info.circle") }
                    if !queue.notice.isEmpty { Label(queue.notice, systemImage: "info.circle") }
                }
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .dropDestination(for: URL.self) { urls, _ in
            appendFiles(urls.filter(\.isFileURL))
            return urls.contains(where: \.isFileURL)
        } isTargeted: { dropping = $0 }
        .dropHighlight(dropping)
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .sheet(isPresented: $trimming) {
            TrimEditor(files: draft.files, text: $draft.ranges)
        }
        .sheet(isPresented: $savingPreset) {
            SavePresetSheet(draft: draft, existing: presets) { storedPresets = ConversionPreset.encode(presets + [$0]) }
        }
    }

    private var actionBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Menu {
                    if presets.isEmpty {
                        Text("No Saved Presets")
                    }
                    ForEach(presets) { preset in
                        Button {
                            draft.apply(preset)
                        } label: {
                            Text(preset.name)
                            Text(preset.summary)
                        }
                        .disabled(queue.engine.formats.first { $0.name == preset.format }?.qualities.contains(preset.quality) != true)
                    }
                    Divider()
                    Button("Save Current Settings as Preset…") { savingPreset = true }.disabled(queue.engine.formats.isEmpty)
                    if !presets.isEmpty {
                        Menu("Remove Preset") {
                            ForEach(presets) { p in
                                Button(p.name) { storedPresets = ConversionPreset.encode(presets.filter { $0.id != p.id }) }
                            }
                        }
                    }
                } label: {
                    Label("Presets", systemImage: "slider.horizontal.3")
                }
                .fixedSize()
                Spacer()
                let add = supported && draft.addToProject
                Button(add && draft.music ? "Convert and Send to Music" : add ? "Convert and Add to Project" : "Convert") {
                    submit(add: add)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled((links.isEmpty && draft.files.isEmpty) || qualities.isEmpty)
            }
            .controlSize(.large)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(.bar)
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
            let ranges = video ? [] : try ClipRange.parse(draft.ranges)
            queue.enqueue(sources, format: draft.format, quality: draft.quality, folder: draft.folder,
                          add: add, music: add && draft.music, ranges: ranges)
            if !video && draft.archive && draft.format != "FLAC" {
                queue.enqueue(sources, format: "FLAC", quality: "Lossless", folder: draft.folder, add: false, ranges: ranges, exactFormat: true)
            }
        } catch { self.error = error.localizedDescription; return }
        draft.files = []
        error = ""
        draft.input = ""
        model.conversionPage = .queue
    }
}

private struct SavePresetSheet: View {
    @ObservedObject var draft: ConversionDraft
    let existing: [ConversionPreset]
    let save: (ConversionPreset) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var preset: ConversionPreset {
        let add = ["MP3", "M4A"].contains(draft.format) && draft.addToProject
        return ConversionPreset(name: clean, format: draft.format, quality: draft.quality, folder: draft.folder,
                                add: add, music: add && draft.music, archive: draft.archive)
    }
    private var duplicate: Bool { existing.contains { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame } }

    var body: some View {
        SheetScaffold(title: "Save Preset", subtitle: preset.summary, symbol: "slider.horizontal.3", width: 420) {
            Form {
                TextField("Name", text: $name, prompt: Text("Music library AAC"))
                LabeledContent("Folder") { Text(draft.folder.path).lineLimit(1).truncationMode(.middle) }
                if duplicate { Text("A preset with this name already exists.").foregroundStyle(.red) }
            }
            .sheetForm(height: Self.formHeight(rows: duplicate ? 3 : 2))
        } footer: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save") { save(preset); dismiss() }
                .keyboardShortcut(.defaultAction)
                .disabled(clean.isEmpty || duplicate)
        }
    }
}

// MARK: - Queue and history

private struct JobList: View {
    let page: ConversionPage
    @ObservedObject var queue: ConversionQueue
    @EnvironmentObject private var model: Workspace

    private var jobs: [ConversionJob] {
        page == .history ? queue.jobs.reversed().filter(\.isPast) : queue.jobs.filter { !$0.isPast }
    }

    var body: some View {
        if jobs.isEmpty {
            ContentUnavailableView {
                Label(page == .history ? "No Past Conversions" : "Queue Is Empty", systemImage: page.icon)
            } description: {
                Text(page == .history ? "Completed, failed and cancelled conversions appear here."
                     : "Conversions you start keep running while you edit and switch projects.")
            } actions: {
                Button(page == .queue && !queue.jobs.isEmpty ? "View Past Conversions" : "Convert a Link…") {
                    model.conversionPage = page == .queue && !queue.jobs.isEmpty ? .history : .convert
                }
            }
        } else {
            List {
                if !queue.notice.isEmpty {
                    Label(queue.notice, systemImage: "info.circle").foregroundStyle(.secondary)
                }
                ForEach(jobs) { job in
                    JobRow(job: job, queue: queue)
                        .padding(.vertical, 6)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

private struct JobRow: View {
    @EnvironmentObject private var model: Workspace
    let job: ConversionJob
    @ObservedObject var queue: ConversionQueue

    private var title: String {
        if let output = job.output { return output.lastPathComponent }
        if let url = URL(string: job.link), url.isFileURL { return url.lastPathComponent }
        return job.link
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.14))
                Image(systemName: ["MP4", "MKV"].contains(job.format) ? "film" : "waveform")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(tint)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle).help(job.link)
                    Spacer(minLength: 8)
                    stateBadge
                }
                Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                status
            }
        }
        .controlSize(.small)
        .contextMenu {
            if let file = job.output { Button("Show in Finder") { model.reveal([file]) } }
            Button("Copy Source") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(job.link, forType: .string)
            }
            if [.failed, .cancelled].contains(job.stage) { Button("Retry") { queue.retry(job) } }
            if !job.isPast && job.stage != .cancelling { Divider(); Button("Cancel") { queue.cancel(job) } }
        }
    }

    private var meta: String {
        var parts = [job.format, job.quality]
        if let clip = job.clip { parts.append(timeLabel(clip.start) + "–" + timeLabel(clip.end)) }
        if job.addToProject { parts.append(job.projectName) }
        if let date = job.submittedAt { parts.append(date.formatted(.dateTime.month(.abbreviated).day().hour().minute())) }
        return parts.joined(separator: " · ")
    }

    private var tint: Color {
        switch job.stage {
        case .failed: return .red
        case .cancelled, .cancelling: return .secondary
        case .finished: return .green
        case .chooseExisting: return .orange
        default: return .accentColor
        }
    }

    @ViewBuilder private var stateBadge: some View {
        switch job.stage {
        case .queued: StatusBadge(text: "Queued", color: .secondary)
        case .converting: StatusBadge(text: "Converting", color: .accentColor)
        case .cancelling: StatusBadge(text: "Cancelling", color: .secondary)
        case .chooseExisting: StatusBadge(text: "Needs Choice", color: .orange)
        case .adding: StatusBadge(text: "Adding", color: .accentColor)
        case .sendingToMusic: StatusBadge(text: "Sending to Music", color: .accentColor)
        case .finished: StatusBadge(text: "Done", color: .green)
        case .failed: StatusBadge(text: "Failed", color: .red)
        case .cancelled: StatusBadge(text: "Cancelled", color: .secondary)
        }
    }

    @ViewBuilder private var status: some View {
        switch job.stage {
        case .queued:
            HStack { Text("Waiting for earlier conversions…").foregroundStyle(.secondary); Spacer(); cancel }
                .font(.callout)
        case .converting:
            HStack(spacing: 10) {
                ConversionProgress(engine: queue.engine)
                cancel
            }
        case .cancelling:
            ProgressView().controlSize(.small)
        case .sendingToMusic, .adding:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(job.stage == .adding ? "Adding to " + job.projectName + "…" : "Delivering to Music…")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .chooseExisting:
            if let file = queue.existing(for: job)?.output {
                Text("This link was exported before as “" + file.lastPathComponent + "”.")
                    .font(.callout).help(file.path)
            }
            HStack {
                Button("Use Existing File") { queue.resolve(job, reuse: true) }.buttonStyle(.borderedProminent)
                Button("Convert Again") { queue.resolve(job, reuse: false) }
                Spacer()
                cancel
            }
        case .failed, .cancelled:
            if job.stage == .failed {
                Text(job.detail).font(.callout).foregroundStyle(.red).textSelection(.enabled).lineLimit(4)
            }
            HStack {
                Button("Retry") { queue.retry(job) }
                reveal
            }
        case .finished:
            Text(job.detail.isEmpty ? (job.addToProject ? "Added to " + job.projectName : "Exported") : job.detail)
                .font(.callout).foregroundStyle(.secondary).lineLimit(3)
            HStack {
                reveal
                if job.addToProject, let project = model.library.projects.first(where: { $0.id == job.projectID }),
                   let file = job.output,
                   let track = project.tracks.first(where: { $0.source == file.standardizedFileURL.resolvingSymlinksInPath() }) {
                    Button("Show in Library") {
                        model.switchProject(project.id)
                        model.inspector = true
                        model.selection = [track.id]
                        model.conversionPage = nil
                    }
                }
                if !job.addToProject, let file = job.output, ["mp3", "m4a"].contains(file.pathExtension.lowercased()) {
                    Button("Add to " + job.projectName) { queue.retry(job, add: true) }
                }
            }
        }
    }

    private var cancel: some View { Button("Cancel") { queue.cancel(job) } }
    @ViewBuilder private var reveal: some View {
        if let file = job.output { Button("Show in Finder") { model.reveal([file]) } }
    }
}

private struct ConversionProgress: View {
    @ObservedObject var engine: Conversion
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ProgressView(value: engine.fraction).progressViewStyle(.linear)
            Text(engine.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
