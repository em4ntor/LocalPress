import SwiftUI
import ImageIO
import LocalPressCore

// MARK: - Duplicate comparison

struct DuplicateComparison: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @Environment(\.dismiss) var dismiss
    let tracks: [Track]
    @State private var keep: Track?

    var body: some View {
        let pair = Array(tracks.prefix(2))
        let fields = Field.allCases.filter { field in pair.contains { !model.project.value(field, for: $0).isEmpty } }
        SheetScaffold(title: "Compare Possible Duplicates", subtitle: "Keep one entry. Both source files stay on disk.",
                      symbol: "rectangle.split.2x1", width: 680) {
            ScrollView {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 9) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        ForEach(pair) { t in header(t) }
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(fields) { field in
                        let values = pair.map { model.project.value(field, for: $0) }
                        GridRow {
                            Text(field.shortLabel).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                                Text(value.orDash)
                                    .fontWeight(Set(values).count > 1 ? .semibold : .regular)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .frame(maxHeight: 420)
        } footer: {
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
        .onDisappear { player.stop() }
        .confirmationDialog("Remove the other entry from this workspace?",
                            isPresented: Binding(get: { keep != nil }, set: { if !$0 { keep = nil } }), presenting: keep) { kept in
            Button("Keep This Entry and Remove the Other", role: .destructive) {
                model.keepDuplicate(kept, comparing: tracks)
                dismiss()
            }
        } message: { kept in
            Text("“\(kept.source.lastPathComponent)” stays. Both source files stay on disk, and you can undo this.")
        }
    }

    private func header(_ t: Track) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(url: model.project.cover(for: t).map(model.media.coverURL), large: true).frame(width: 96, height: 96)
            Text(model.project.title(t)).font(.headline).lineLimit(2)
            Text(t.source.path).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                .textSelection(.enabled).help(t.source.path)
            Text(t.format + " · " + timeLabel(t.duration) + " · " + ByteCountFormatter.string(fromByteCount: t.bytes, countStyle: .file))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button { player.toggle(t) } label: {
                    Label(player.isPlaying(t) ? "Pause" : "Play", systemImage: player.isPlaying(t) ? "pause.fill" : "play.fill")
                }
                Button("Keep This") { keep = t }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Tags from filenames

struct FilenameTagsSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @AppStorage("filenameTagPattern") var pattern = FilenamePattern.numberedArtist

    var body: some View {
        let rows = model.selected
        let patches = rows.compactMap { track in pattern.tags(track.source).map { (track.id, $0) } }
        SheetScaffold(title: "Tags from Filenames", subtitle: "Preview title, artist and track number changes.",
                      symbol: "textformat", width: 640) {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Pattern", selection: $pattern) {
                    ForEach(FilenamePattern.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Table(rows) {
                    TableColumn("File") { t in Text(t.source.lastPathComponent).lineLimit(1).truncationMode(.middle) }
                        .width(min: 140, ideal: 200)
                    TableColumn("#") { t in change(t, .track) }.width(min: 40, ideal: 60)
                    TableColumn("Artist") { t in change(t, .artist) }
                    TableColumn("Title") { t in change(t, .title) }
                }
                .frame(height: 260)
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        } footer: {
            Text(quantity(patches.count, "match") + " of \(rows.count)").foregroundStyle(.secondary)
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Apply to " + quantity(patches.count, "Track")) {
                let values = Dictionary(uniqueKeysWithValues: patches)
                model.edit { project in
                    for i in project.tracks.indices {
                        if let patch = values[project.tracks[i].id] { project.tracks[i].edits.merge(patch) { _, new in new } }
                    }
                }
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(patches.isEmpty)
        }
    }

    @ViewBuilder private func change(_ t: Track, _ field: Field) -> some View {
        if let tags = pattern.tags(t.source) {
            if let value = tags[field.rawValue] {
                let old = model.project.value(field, for: t)
                Text(value).fontWeight(old == value ? .regular : .semibold)
                    .help(old.isEmpty ? "New value" : "Was “\(old)”")
            } else {
                Text(model.project.value(field, for: t).orDash).foregroundStyle(.tertiary)
            }
        } else {
            Text("No match").foregroundStyle(.tertiary)
        }
    }
}

// MARK: - MusicBrainz lookup

struct CatalogSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let track: Track
    @State var title: String
    @State var artist: String
    @State private var hits = [CatalogHit]()
    @State private var selected: String?
    @State private var message = ""
    @State private var busy = false
    /// Which parts of a match to apply, remembered between lookups.
    @AppStorage("catalogFields") private var fieldList = CatalogSheet.defaultFields
    @AppStorage("catalogCover") private var art = false
    @State private var cover = CoverPreview.idle

    /// The selected match's front cover, loaded when the selection changes.
    enum CoverPreview: Equatable { case idle, loading, image(CGImage), missing }

    /// How applying a match would change one tag.
    struct Change: Equatable {
        enum Kind: Equatable { case changed, same, missing, skipped }
        let field: Field, current: String, new: String?, kind: Kind
    }

    static func changes(current: [Field: String], hit: CatalogHit, fields: Set<Field>) -> [Change] {
        importable.map { field in
            let now = current[field] ?? "", new = hit.tags[field.rawValue]
            let kind: Change.Kind = !fields.contains(field) ? .skipped : new == nil ? .missing : new == now ? .same : .changed
            return Change(field: field, current: now, new: new, kind: kind)
        }
    }

    static let importable: [Field] = [.title, .artist, .album, .albumArtist, .date]
    static let defaultFields = importable.map(\.rawValue).joined(separator: ",")

    private var fields: Set<Field> { Set(fieldList.split(separator: ",").compactMap { Field(rawValue: String($0)) }) }
    private func binding(_ field: Field) -> Binding<Bool> {
        Binding(get: { fields.contains(field) }, set: { on in
            var next = fields; if on { next.insert(field) } else { next.remove(field) }
            fieldList = Self.importable.filter(next.contains).map(\.rawValue).joined(separator: ",")
        })
    }
    private var hit: CatalogHit? { hits.first { $0.id == selected } }
    private var applyLabel: String {
        guard hit != nil else { return "Apply" }
        let count = Self.importable.filter { fields.contains($0) && hit?.tags[$0.rawValue] != nil }.count
        switch (count, art) {
        case (0, true): return "Apply Cover"
        case (_, true): return "Apply Cover and " + quantity(count, "Tag")
        default: return "Apply " + quantity(count, "Tag")
        }
    }

    /// The tags of `hit` limited to the chosen fields.
    static func tags(of hit: CatalogHit, fields: Set<Field>) -> [String: String] {
        hit.tags.filter { key, _ in fields.contains { $0.rawValue == key } }
    }

    var body: some View {
        SheetScaffold(title: "Look Up Metadata", subtitle: "Search MusicBrainz and apply a release’s tags.",
                      symbol: "magnifyingglass", width: 800) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Title", text: $title, prompt: Text("Recording title"))
                    TextField("Artist", text: $artist, prompt: Text("Artist (optional)"))
                    Button("Search") { Task { await search() } }
                        .disabled(title.isEmpty || busy)
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await search() } }
                Table(hits, selection: $selected) {
                    TableColumn("Title") { hit in Text(hit.tags["TITLE"] ?? "") }
                    TableColumn("Artist") { hit in Text(hit.tags["ARTIST"] ?? "") }
                    TableColumn("Release") { hit in Text(hit.tags["ALBUM"] ?? "—").foregroundStyle(.secondary) }
                    TableColumn("Date") { hit in Text(hit.tags["DATE"] ?? "").foregroundStyle(.secondary) }.width(min: 60, ideal: 80)
                    TableColumn("Country") { hit in Text(hit.country).foregroundStyle(.secondary) }.width(min: 40, ideal: 50)
                }
                .frame(height: 170)
                .overlay {
                    if busy { ProgressView() }
                    else if hits.isEmpty && message.isEmpty {
                        Text("Search to see matching recordings").foregroundStyle(.tertiary)
                    }
                }
                preview
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)
        } footer: {
            Spacer()
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).disabled(busy)
            Button(applyLabel) {
                if let hit { Task { await apply(hit) } }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(hit == nil || busy || (!art && Self.tags(of: hit!, fields: fields).isEmpty))
        }
        .interactiveDismissDisabled(busy)
        .task(id: hit?.releaseID) { await loadCover(hit?.releaseID) }
    }

    // MARK: Preview

    /// Before-and-after preview of the selected match, with a checkbox for each part.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(hit == nil ? "Preview" : "Preview Changes").font(.headline)
                Spacer()
                Button("All") { fieldList = Self.defaultFields; art = true }
                Button("Tags Only") { fieldList = Self.defaultFields; art = false }
                Button("Cover Only") { fieldList = ""; art = true }
            }
            .controlSize(.small)
            if let hit {
                HStack(alignment: .top, spacing: 22) {
                    coverComparison.fixedSize()
                    tagComparison(hit).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text("Select a match to preview its tags and cover before applying them.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 150)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var coverComparison: some View {
        let key = model.project.cover(for: track)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                labelled("Current") { CoverView(url: key.map(model.media.coverURL), large: true) }
                Image(systemName: "arrow.right").foregroundStyle(art ? .secondary : .quaternary)
                labelled("MusicBrainz") { newCover }
                    .opacity(art ? 1 : 0.45)
            }
            Toggle("Front Cover", isOn: $art)
                .disabled(cover == .missing && !art)
        }
    }

    @ViewBuilder private var newCover: some View {
        switch cover {
        case .image(let image):
            AlbumThumbnail(image: image, large: true)
        case .loading, .idle:
            AlbumThumbnail(image: nil, large: true).overlay { ProgressView().controlSize(.small) }
        case .missing:
            AlbumThumbnail(image: nil, large: true).overlay(alignment: .bottom) {
                Text("No cover").font(.caption2).foregroundStyle(.secondary).padding(.bottom, 6)
            }
        }
    }

    private func labelled(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 4) {
            content().frame(width: 96, height: 96)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func tagComparison(_ hit: CatalogHit) -> some View {
        let current = Dictionary(uniqueKeysWithValues: Self.importable.map { ($0, model.project.value($0, for: track)) })
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            ForEach(Self.changes(current: current, hit: hit, fields: fields), id: \.field) { change in
                GridRow {
                    Toggle(change.field.shortLabel, isOn: binding(change.field))
                        .frame(width: 110, alignment: .leading)
                    Text(change.current.isEmpty ? "—" : change.current)
                        .foregroundStyle(change.kind == .changed ? .secondary : .primary)
                        .strikethrough(change.kind == .changed, color: .secondary)
                        .lineLimit(1).truncationMode(.tail).frame(minWidth: 90, maxWidth: 170, alignment: .leading)
                    Image(systemName: "arrow.right").font(.caption)
                        .foregroundStyle(change.kind == .changed ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    result(change)
                        .lineLimit(1).truncationMode(.tail).frame(minWidth: 90, maxWidth: 170, alignment: .leading)
                }
                .opacity(change.kind == .skipped ? 0.45 : 1)
                .help(change.kind == .skipped ? "Not applied. Check the box to include it." : "")
            }
        }
    }

    @ViewBuilder private func result(_ change: Change) -> some View {
        switch change.kind {
        case .changed: Text(change.new ?? "").fontWeight(.semibold)
        case .same: Text("Unchanged").foregroundStyle(.secondary)
        case .missing: Text("Not in this match").foregroundStyle(.tertiary)
        case .skipped: Text(change.new ?? "—").foregroundStyle(.secondary)
        }
    }

    private func loadCover(_ release: UUID?) async {
        guard let release else { cover = hit == nil ? .idle : .missing; return }
        cover = .loading
        let url = URL(string: "https://coverartarchive.org/release/" + release.uuidString.lowercased() + "/front-250")!
        guard let data = try? await RecordingCatalog.fetch(url), !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            if !Task.isCancelled { cover = .missing }
            return
        }
        cover = .image(image)
    }

    private func search() async {
        guard !title.isEmpty, !busy else { return }
        busy = true; defer { busy = false }; hits = []; selected = nil; message = ""
        func quote(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var url = URLComponents(string: "https://musicbrainz.org/ws/2/recording/")!
        let query = "recording:" + quote(title) + (artist.isEmpty ? "" : " AND artist:" + quote(artist))
        url.queryItems = [.init(name: "query", value: query), .init(name: "fmt", value: "json"), .init(name: "limit", value: "12")]
        do {
            hits = try RecordingCatalog.hits(await RecordingCatalog.fetch(url.url!) { attempt in
                message = "MusicBrainz is busy. Trying again (\(attempt) of \(RecordingCatalog.retryDelays.count))…"
            })
            message = ""
            if hits.isEmpty { message = "No matches. Try another title or artist." }
        } catch { message = error.localizedDescription }
    }

    private func apply(_ hit: CatalogHit) async {
        busy = true; defer { busy = false }
        do {
            var key: String?
            if art {
                guard let id = hit.releaseID else { throw PressError("This match has no release, so it has no cover.") }
                let url = URL(string: "https://coverartarchive.org/release/" + id.uuidString.lowercased() + "/front-500")!
                key = try model.media.storeImage(await RecordingCatalog.fetch(url))
            }
            let trackID = track.id
            model.edit { p in
                guard let i = p.tracks.firstIndex(where: { $0.id == trackID }) else { return }
                p.tracks[i].edits.merge(Self.tags(of: hit, fields: fields)) { _, value in value }
                if let key { p.tracks[i].coverOverride = key }
            }
            dismiss()
        } catch { message = error.localizedDescription + (art ? " To apply just the tags, uncheck Front Cover." : "") }
    }
}

// MARK: - Existing Music entry editor

struct MusicLibrarySheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @State var query: String
    @State private var entries = [MusicEntry]()
    @State private var selected: String?
    @State private var edits = [String: String]()
    @State private var cover = false
    @State private var message = ""
    @State private var busy = false
    private let fields: [Field] = [.title, .artist, .album, .albumArtist, .genre]

    var body: some View {
        SheetScaffold(title: "Edit Music Library Entry",
                      subtitle: "Update tags of a local file track already in Music, by its persistent ID.",
                      symbol: "music.note.house", width: 640) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Search", text: $query, prompt: Text("Search your Music library by title"))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await search() } }
                    Button("Search") { Task { await search() } }
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
                Table(entries, selection: $selected) {
                    TableColumn("Title") { e in Text(e.tags["TITLE"] ?? "") }
                    TableColumn("Artist") { e in Text(e.tags["ARTIST"] ?? "").foregroundStyle(.secondary) }
                    TableColumn("Album") { e in Text(e.tags["ALBUM"] ?? "").foregroundStyle(.secondary) }
                }
                .frame(height: 120)
                .overlay { if busy && entries.isEmpty { ProgressView() } }
                .onChange(of: selected) { edits = entries.first { $0.id == selected }?.tags ?? [:]; cover = false }

                if let original = entries.first(where: { $0.id == selected }) {
                    GroupBox {
                        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow {
                                Text("")
                                Text("In Music")
                                Text("Proposed")
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(fields) { field in
                                GridRow {
                                    Text(field.shortLabel).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                    Text((original.tags[field.rawValue] ?? "").orDash).lineLimit(1)
                                        .frame(width: 200, alignment: .leading)
                                    TextField(field.shortLabel, text: Binding(get: { edits[field.rawValue] ?? "" },
                                                                             set: { edits[field.rawValue] = $0 }))
                                        .labelsHidden().textFieldStyle(.roundedBorder)
                                }
                            }
                        }
                        .padding(6)
                    }
                    HStack {
                        if model.selected.count == 1, let track = model.selected.first {
                            Button("Use Selected Track’s Tags") {
                                for field in fields { edits[field.rawValue] = model.project.value(field, for: track) }
                            }
                            if model.project.cover(for: track) != nil {
                                Toggle("Replace artwork with the selected track’s cover", isOn: $cover)
                            }
                        }
                        Spacer()
                        Button("Save to Music") { Task { await save(original) } }
                            .buttonStyle(.borderedProminent)
                            .disabled(edits == original.tags && !cover)
                    }
                    .controlSize(.small)
                }
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .disabled(busy)
            .padding(.horizontal, 20).padding(.vertical, 10)
        } footer: {
            if busy { ProgressView().controlSize(.small) }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(busy)
        }
        .interactiveDismissDisabled(busy)
    }

    private func search() async {
        guard !busy else { return }
        busy = true; defer { busy = false }; message = ""; selected = nil; entries = []
        do {
            entries = try await ExistingMusicLibrary.entries(["action": "search", "query": query])
            if entries.isEmpty { message = "No local file tracks matched." }
        } catch { message = error.localizedDescription }
    }

    private func save(_ original: MusicEntry) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        let artwork = cover ? model.selected.first.flatMap { model.project.cover(for: $0) }.map(model.media.coverURL) : nil
        do {
            let result = try await ExistingMusicLibrary.entries(["action": "save", "id": original.id, "before": original.tags, "tags": edits])
            if let saved = result.first, let i = entries.firstIndex(where: { $0.id == saved.id }) {
                entries[i] = saved; edits = saved.tags
            }
            if let artwork {
                _ = try await ExistingMusicLibrary.run(resource: "MusicArtwork.applescript",
                                                       arguments: [original.id, artwork.path, artwork.pathExtension.lowercased()])
            }
            cover = false; message = "Music confirmed the update."
        } catch { message = "Check the entry before retrying. " + error.localizedDescription }
    }
}
