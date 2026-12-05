import SwiftUI
import UniformTypeIdentifiers
import LocalPressCore

struct Inspector: View {
    @EnvironmentObject var model: Workspace
    @State private var advanced = false
    private var editable: Bool { model.editingRelease || !model.selection.isEmpty }
    private var keys: Set<String> {
        if model.editingRelease { return [model.activeRelease?.cover ?? ""] }
        return Set(model.selected.map { model.project.cover(for: $0) ?? "" })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Inspector", systemImage: "slider.horizontal.3").font(.headline)
                Spacer()
                Button { model.inspector = false } label: { Image(systemName: "sidebar.right") }.buttonStyle(.borderless).help("Hide inspector")
            }.padding(16)
            Divider()
            if model.activeRelease != nil {
                Picker("Edit scope", selection: $model.sharedScope) {
                    Text("Tracks").tag(false); Text("Collection").tag(true)
                }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).padding(.top, 12)
            }
            if editable {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text(model.editingRelease ? model.activeRelease?.name ?? "Collection" : "\(model.selection.count) selected")
                                .font(.headline)
                            Spacer()
                            if model.editingRelease {
                                Button { model.sheet = .editRelease } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit collection")
                            }
                        }
                        if !model.editingRelease {
                            Menu {
                                Button { model.sheet = .group } label: {
                                    Label("Add new…", systemImage: "plus")
                                }
                                ForEach(ReleaseKind.allCases) { kind in
                                    let releases = model.project.releases.filter { $0.kind == kind }
                                    if !releases.isEmpty {
                                        Section(kind.plural) {
                                            ForEach(releases) { release in
                                                Button(release.name) { model.assignmentRelease = release; model.sheet = .assignment }
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Text("Create or add to an existing collection")
                                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            }
                            .help("Create a collection with the selected tracks, or choose an existing collection to preview its metadata.")
                        }
                        HStack(spacing: 12) {
                            CoverView(url: keys.count == 1 ? keys.first.flatMap { $0.isEmpty ? nil : model.media.coverURL($0) } : nil, large: true)
                                .frame(width: 80, height: 80)
                            VStack(alignment: .leading, spacing: 7) {
                                Text(keys.count > 1 ? "Mixed artwork" : "Cover artwork").font(.callout.weight(.medium))
                                Button("Choose image…") {
                                    let panel = NSOpenPanel(); panel.allowedContentTypes = [.jpeg, .png]
                                    if panel.runModal() == .OK, let url = panel.url { model.importCover(url) }
                                }.controlSize(.small)
                                Menu("Artwork options") {
                                    if keys.count == 1, let key = keys.first, !key.isEmpty {
                                        Button("Edit artwork…") { model.importCover(model.media.coverURL(key)) }
                                    }
                                    Button("Remove artwork") { changeCover("") }
                                    Button("Use collection or original artwork") { changeCover(nil) }
                                }.menuStyle(.borderlessButton).font(.caption).fixedSize()
                            }
                        }
                        .dropDestination(for: URL.self) { urls, _ in
                            guard let url = urls.first else { return false }; model.importCover(url); return true
                        }
                        Divider()
                        if model.editingRelease {
                            Text("Shared fields apply to tracks that inherit them.").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(Field.essential) { field in fieldView(field) }
                        Divider()
                        DisclosureGroup("Advanced metadata", isExpanded: $advanced) {
                            VStack(alignment: .leading, spacing: 13) {
                                ForEach(Field.allCases.filter { !Field.essential.contains($0) }) { field in fieldView(field) }
                            }.padding(.top, 10)
                        }.font(.callout.weight(.medium))
                        if !model.editingRelease, model.selected.count == 1, let t = model.selected.first {
                            Divider()
                            SectionLabel("Source")
                            if let uploader = t.sourceUploader { Text("Uploader · " + uploader).font(.caption).textSelection(.enabled) }
                            Text(t.source.lastPathComponent).lineLimit(2).font(.caption).textSelection(.enabled)
                            Text("\(t.format)  ·  \(ByteCountFormatter.string(fromByteCount: t.bytes, countStyle: .file))  ·  \(timeLabel(t.duration))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(16)
                }
            } else {
                Spacer()
                VStack(spacing: 9) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 28, weight: .light)).foregroundStyle(.tertiary)
                    Text("No tracks selected").font(.headline)
                    Text("Select tracks to edit their tags\nand cover artwork.").font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity)
                Spacer()
            }
            Divider()
            Menu {
                Button("Tags from filenames…") { model.sheet = .filenameTags }
                Button("Look up metadata…") { model.sheet = .catalog }.disabled(model.selected.count != 1)
                Button("Trim or convert selected files…") {
                    model.conversionFiles = model.selected.map(\.source)
                    model.conversionPage = .convert
                }
                Button("Edit existing Music library entry…") { model.sheet = .musicLibrary }
            } label: {
                Label("Track tools", systemImage: "wrench.and.screwdriver")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.disabled(model.editingRelease || model.selection.isEmpty)
                .padding(12)
        }.background(.thinMaterial)
    }
    func changeCover(_ key: String?) {
        model.setCover(key, ids: model.selection, release: model.editingRelease ? model.activeRelease?.id : nil)
    }
    func fieldView(_ field: Field) -> some View {
        let shared = model.editingRelease
        let values = shared ? Set([model.activeRelease?.shared[field.rawValue] ?? ""]) : Set(model.selected.map { model.project.value(field, for: $0) })
        let mixed = values.count > 1
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(field.label).font(.caption.weight(.medium))
                if !shared, model.selected.count == 1, let track = model.selected.first,
                   let collection = model.project.release(for: track) {
                    if track.edits[field.rawValue] != nil {
                        Button("Use collection value") {
                            model.edit { p in
                                if let i = p.tracks.firstIndex(where: { $0.id == track.id }) {
                                    p.tracks[i].edits[field.rawValue] = nil
                                }
                            }
                        }.buttonStyle(.link).font(.caption2)
                    } else if collection.shared[field.rawValue] != nil {
                        Text("From collection").foregroundStyle(.secondary).font(.caption2)
                    }
                }
            }.foregroundStyle(.secondary)
            TextField(mixed ? "Mixed values" : "Empty", text: Binding(get: { mixed ? "" : values.first ?? "" }, set: { value in
                model.apply([field.rawValue: value], shared: shared)
            })).textFieldStyle(.roundedBorder).accessibilityLabel(field.label)
            .contextMenu {
                Button("Clear field") { model.apply([field.rawValue: ""], shared: shared) }
                Button("Use inherited value") {
                    let ids = model.selection, release = model.activeRelease?.id
                    model.edit { p in
                        if shared, let i = p.releases.firstIndex(where: { $0.id == release }) { p.releases[i].shared[field.rawValue] = nil }
                        else { for i in p.tracks.indices where ids.contains(p.tracks[i].id) { p.tracks[i].edits[field.rawValue] = nil } }
                    }
                }
            }
        }
    }
}
