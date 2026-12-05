import SwiftUI
import UniformTypeIdentifiers
import LocalPressCore

struct InspectorView: View {
    @EnvironmentObject var model: Workspace
    @AppStorage("inspectorAdvancedExpanded") private var advanced = false
    @State private var droppingArt = false

    private var editable: Bool { model.editingRelease || !model.selection.isEmpty }
    private var shared: Bool { model.editingRelease }
    private var coverKeys: Set<String> {
        if shared { return [model.activeRelease?.cover ?? ""] }
        return Set(model.selected.map { model.project.cover(for: $0) ?? "" })
    }
    /// Changes when the edited targets change, so fields reload their text.
    private var targetKey: String {
        shared ? "collection-" + (model.activeRelease?.id.uuidString ?? "")
            : model.selection.map(\.uuidString).sorted().joined(separator: ",")
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.activeRelease != nil {
                Picker("Edit", selection: $model.sharedScope) {
                    Text("Tracks").tag(false)
                    Text("Collection").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 4)
            }
            if editable {
                form
            } else {
                ContentUnavailableView("No Selection", systemImage: "music.note",
                                       description: Text("Select tracks to edit their tags and cover artwork."))
                    .frame(maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { tools }
    }

    // MARK: Form

    private var form: some View {
        Form {
            Section { header }
            if !shared {
                Section {
                    collectionMenu
                }
            }
            Section {
                ForEach(Field.essential) { field in fieldRow(field) }
            } header: {
                Text(shared ? "Shared Details" : "Details")
            } footer: {
                if shared {
                    Text("Shared values apply to every track in the collection that doesn’t override them.")
                }
            }
            Section("More Tags", isExpanded: $advanced) {
                ForEach(Field.allCases.filter { !Field.essential.contains($0) }) { field in fieldRow(field) }
            }
            if !shared, model.selected.count == 1, let track = model.selected.first {
                fileSection(track)
            }
        }
        .formStyle(.grouped)
        .id(targetKey)
    }

    private var header: some View {
        VStack(spacing: 12) {
            let key = coverKeys.count == 1 ? coverKeys.first.flatMap { $0.isEmpty ? nil : $0 } : nil
            ZStack {
                CoverView(url: key.map(model.media.coverURL), large: true)
                    .frame(width: 180, height: 180)
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    .opacity(coverKeys.count > 1 ? 0.5 : 1)
                if coverKeys.count > 1 {
                    Text("Mixed Artwork").font(.callout.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule())
                }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                model.importCover(url); return true
            } isTargeted: { droppingArt = $0 }
            .dropHighlight(droppingArt, cornerRadius: 9)
            .help("Drop a JPEG or PNG to replace the artwork")

            VStack(spacing: 2) {
                Text(headline).font(.headline).multilineTextAlignment(.center).lineLimit(2)
                Text(subheadline).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }

            HStack(spacing: 8) {
                Button("Choose Image…") {
                    if let url = choosePanel(types: [.jpeg, .png], prompt: "Use Artwork").first { model.importCover(url) }
                }
                Menu("Artwork") {
                    if let key, !key.isEmpty {
                        Button("Edit Artwork…") { model.importCover(model.media.coverURL(key)) }
                        Button("Show in Finder") { model.reveal([model.media.coverURL(key)]) }
                        Divider()
                    }
                    Button("Use Collection or Original Artwork") { changeCover(nil) }
                    Button("Remove Artwork", role: .destructive) { changeCover("") }
                }
                .fixedSize()
                if shared {
                    Button { model.sheet = .editRelease } label: { Image(systemName: "pencil") }
                        .help("Rename collection or change its type")
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var headline: String {
        if shared { return model.activeRelease?.name ?? "Collection" }
        if model.selected.count == 1, let track = model.selected.first { return model.project.title(track) }
        return quantity(model.selection.count, "Track") + " Selected"
    }
    private var subheadline: String {
        if shared, let release = model.activeRelease {
            return release.kind.rawValue + " · " + quantity(model.members(of: release).count, "track")
        }
        if model.selected.count == 1, let track = model.selected.first {
            return [model.project.value(.artist, for: track), model.project.release(for: track)?.name ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " — ")
        }
        let total = model.selected.reduce(0) { $0 + $1.duration }
        return timeLabel(total)
    }

    private var collectionMenu: some View {
        let current = Set(model.selected.map(\.releaseID))
        let name: String = {
            guard current.count == 1, let only = current.first else { return "Multiple" }
            return only.flatMap { id in model.project.releases.first { $0.id == id }?.name } ?? "None"
        }()
        return LabeledContent("Collection") {
            Menu(name) { collectionMenuItems(hasCollection: current.contains { $0 != nil }) }
            .fixedSize()
            .help("Create a collection with the selected tracks, or preview what joining an existing one changes.")
        }
    }

    @ViewBuilder private func collectionMenuItems(hasCollection: Bool) -> some View {
        Button("New Collection…", systemImage: "plus") { model.sheet = .group }
        ForEach(ReleaseKind.allCases) { kind in
            let releases: [Release] = model.project.releases.filter { $0.kind == kind }
            if !releases.isEmpty {
                Section(kind.plural) {
                    ForEach(releases) { release in
                        Button(release.name) { model.assignmentRelease = release; model.sheet = .assignment }
                    }
                }
            }
        }
        if hasCollection {
            Divider()
            Button("Remove from Collection") { model.moveTo(nil) }
        }
    }

    private func fileSection(_ track: Track) -> some View {
        Section("File") {
            LabeledContent("Name") {
                Text(track.source.lastPathComponent).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
            }
            LabeledContent("Kind", value: track.format)
            LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: track.bytes, countStyle: .file))
            LabeledContent("Duration", value: timeLabel(track.duration))
            if let added = track.dateAdded {
                LabeledContent("Added", value: added.formatted(date: .abbreviated, time: .shortened))
            }
            if let uploader = track.sourceUploader {
                LabeledContent("Uploader") { Text(uploader).textSelection(.enabled) }
            }
            HStack {
                Button("Show in Finder") { model.reveal([track.source]) }
                Button("Locate Original…") { model.relink(track) }
            }
            .controlSize(.small)
        }
    }

    // MARK: Fields

    private func fieldRow(_ field: Field) -> some View {
        let values = shared ? Set([model.activeRelease?.shared[field.rawValue] ?? ""])
            : Set(model.selected.map { model.project.value(field, for: $0) })
        var inheritance = MetadataField.Inheritance.none
        if !shared, model.selected.count == 1, let track = model.selected.first,
           let collection = model.project.release(for: track) {
            if track.edits[field.rawValue] != nil, collection.shared[field.rawValue] != nil { inheritance = .overridden }
            else if track.edits[field.rawValue] == nil, collection.shared[field.rawValue] != nil { inheritance = .inherited }
        }
        return MetadataField(field: field, shared: shared, value: values.count == 1 ? values.first ?? "" : "",
                             mixed: values.count > 1, inheritance: inheritance)
    }

    private func changeCover(_ key: String?) {
        model.setCover(key, ids: model.selection, release: shared ? model.activeRelease?.id : nil)
    }

    // MARK: Tools

    private var tools: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Menu {
                    Button("Tags from Filenames…") { model.sheet = .filenameTags }
                    Button("Look Up Metadata…") { model.sheet = .catalog }.disabled(model.selected.count != 1)
                    Button("Trim or Convert Selected Files…") {
                        model.conversionFiles = model.selected.map(\.source)
                        model.conversionPage = .convert
                    }
                    Divider()
                    Button("Edit Existing Music Library Entry…") { model.sheet = .musicLibrary }
                } label: {
                    Label("Track Tools", systemImage: "wrench.and.screwdriver")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(model.editingRelease || model.selection.isEmpty)
                Spacer()
                if !model.selection.isEmpty, !shared {
                    Button { model.sheet = .delivery } label: { Label("Send or Export", systemImage: "square.and.arrow.up") }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Send or export the selection")
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .background(.bar)
    }
}

/// A tag field that edits locally and commits on Return or when focus leaves,
/// so each edit is one undo step and lands on the tracks that were selected while typing.
struct MetadataField: View {
    enum Inheritance { case none, inherited, overridden }
    @EnvironmentObject var model: Workspace
    let field: Field
    let shared: Bool
    let value: String
    let mixed: Bool
    let inheritance: Inheritance
    @State private var text = ""
    @State private var target: (ids: Set<UUID>, release: UUID?)?
    @FocusState private var focused: Bool

    private var original: String { mixed ? "" : value }

    var body: some View {
        TextField(text: $text, prompt: Text(mixed ? "Mixed values" : field.hint), axis: field.multiline ? .vertical : .horizontal) {
            HStack(spacing: 4) {
                Text(field.shortLabel)
                switch inheritance {
                case .inherited:
                    Image(systemName: "link").font(.caption2).foregroundStyle(.tertiary)
                        .help("From collection")
                case .overridden:
                    Image(systemName: "pencil.circle.fill").font(.caption2).foregroundStyle(.tint)
                        .help("Track-specific value. Control-click the field to use the collection value.")
                case .none: EmptyView()
                }
            }
        }
        .lineLimit(field.multiline ? 1...6 : 1...1)
        .focused($focused)
        .accessibilityLabel(field.label)
        .help(field.label)
        .onAppear { text = original }
        .onChange(of: original) { if !focused { text = original } }
        .onChange(of: focused) { _, now in
            if now { target = (shared ? [] : model.selection, model.activeRelease?.id) } else { commit() }
        }
        .onSubmit { commit() }
        .onDisappear { commit() }
        .contextMenu {
            Button("Clear Field") { text = ""; target = target ?? current; commit(force: true) }
            Button(shared ? "Remove Shared Value" : inheritance == .none ? "Restore Original Value" : "Use Collection Value") {
                restore()
            }
        }
    }

    private var current: (ids: Set<UUID>, release: UUID?) { (shared ? [] : model.selection, model.activeRelease?.id) }

    private func commit(force: Bool = false) {
        guard let target, force || text != original else { return }
        model.apply([field.rawValue: text], shared: shared, ids: target.ids, release: target.release)
        if !focused { self.target = nil }
    }

    private func restore() {
        let ids = model.selection, release = model.activeRelease?.id, key = field.rawValue, shared = shared
        model.edit { p in
            if shared, let i = p.releases.firstIndex(where: { $0.id == release }) { p.releases[i].shared[key] = nil }
            else { for i in p.tracks.indices where ids.contains(p.tracks[i].id) { p.tracks[i].edits[key] = nil } }
        }
    }
}
