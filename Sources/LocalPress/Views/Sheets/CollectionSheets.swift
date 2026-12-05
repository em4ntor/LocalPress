import SwiftUI
import LocalPressCore

/// Previews what joining an existing collection changes, field by field.
struct AssignmentSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let release: Release
    @State private var album = true
    @State private var artist = true
    @State private var cover = true
    @State private var previewTrack: UUID?

    var body: some View {
        let current = model.project
        let tracks = model.selected
        let track = tracks.first { $0.id == previewTrack } ?? tracks.first
        let proposed: Project = {
            var copy = current
            copy.addTracks(model.selection, to: release, applyAlbum: album, applyArtist: artist, applyCover: cover)
            return copy
        }()

        SheetScaffold(title: "Add to “\(release.name)”",
                      subtitle: tracks.count > 1 ? "Changes apply to all \(tracks.count) selected tracks." : track.map(current.title) ?? "",
                      symbol: "rectangle.stack.badge.plus", width: 600) {
            if let track, let after = proposed.tracks.first(where: { $0.id == track.id }) {
                Form {
                    if tracks.count > 1 {
                        Picker("Preview", selection: Binding(get: { track.id }, set: { previewTrack = $0 })) {
                            ForEach(tracks) { Text(current.title($0)).tag($0.id) }
                        }
                    }
                    Section {
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                            GridRow {
                                Text("Apply").gridColumnAlignment(.leading)
                                Text("Current")
                                Text("")
                                Text("After Adding")
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Divider().gridCellUnsizedAxes(.horizontal)
                            row(Toggle("Album", isOn: $album), current.value(.album, for: track), proposed.value(.album, for: after))
                            row(Text("Artist").padding(.leading, 20), current.value(.artist, for: track), proposed.value(.artist, for: after))
                            row(Toggle("Album Artist", isOn: $artist), current.value(.albumArtist, for: track), proposed.value(.albumArtist, for: after))
                            GridRow {
                                Toggle("Artwork", isOn: $cover)
                                CoverView(url: current.cover(for: track).map(model.media.coverURL), large: true).frame(width: 64, height: 64)
                                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                                CoverView(url: proposed.cover(for: after).map(model.media.coverURL), large: true).frame(width: 64, height: 64)
                            }
                        }
                    } footer: {
                        Text("Track-specific edits always take priority over collection defaults.")
                    }
                }
                .sheetForm(height: Self.formHeight(rows: tracks.count > 1 ? 1 : 0, sections: tracks.count > 1 ? 2 : 1, extra: 300))
            }
        } footer: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Add to Collection") {
                model.addSelection(to: release, album: album, artist: artist, cover: cover)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private func row<Label: View>(_ label: Label, _ before: String, _ after: String) -> some View {
        GridRow {
            label
            Text(before.orDash).foregroundStyle(.secondary).lineLimit(1)
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            Text(after.orDash).fontWeight(before == after ? .regular : .semibold).lineLimit(1)
        }
    }
}

/// Shown after dropping a folder: suggests a collection from the folder's tags.
struct FolderReleaseSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @State private var order: [Track]
    @State private var name: String
    @State private var artist: String
    @State private var kind: ReleaseKind
    @State private var art: String?
    @State private var error = ""
    @State private var number = true
    @State private var selectedRow: UUID?

    init(project: Project, tracks: [Track], folder: String) {
        func common(_ field: Field) -> String? {
            let values = Set(tracks.map { project.value(field, for: $0) }.filter { !$0.isEmpty })
            return values.count == 1 ? values.first : nil
        }
        func position(_ t: Track, _ field: Field) -> Int {
            Int(project.value(field, for: t).components(separatedBy: "/")[0]) ?? (field == .disc ? 1 : Int.max)
        }
        _order = State(initialValue: tracks.sorted {
            (position($0, .disc), position($0, .track)) < (position($1, .disc), position($1, .track))
        })
        _name = State(initialValue: common(.album) ?? folder)
        _artist = State(initialValue: common(.albumArtist) ?? common(.artist) ?? "")
        _kind = State(initialValue: tracks.count == 1 ? .single : .album)
        _art = State(initialValue: tracks.compactMap { project.cover(for: $0) }.first)
    }

    var body: some View {
        SheetScaffold(title: "Set Up Collection", subtitle: "Imported " + quantity(order.count, "track") + " from “\(model.folderName)”.",
                      symbol: "folder.badge.gearshape", width: 620) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 6) {
                        CoverView(url: art.map(model.media.coverURL), large: true).frame(width: 112, height: 112)
                        HStack(spacing: 4) {
                            Button("Choose…") { chooseArt() }
                            if art != nil {
                                Button { art = nil } label: { Image(systemName: "xmark") }
                                    .help("Keep individual covers")
                            }
                        }
                        .controlSize(.small)
                    }
                    Form {
                        TextField("Name", text: $name)
                        TextField("Album Artist", text: $artist)
                        Picker("Type", selection: $kind) {
                            ForEach(ReleaseKind.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                        }
                        Toggle("Number tracks in this order for each disc", isOn: $number)
                    }
                    .formStyle(.columns)
                }
                List(selection: $selectedRow) {
                    ForEach(Array(order.enumerated()), id: \.element.id) { i, t in
                        HStack {
                            Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
                            CoverView(url: model.project.cover(for: t).map(model.media.coverURL)).frame(width: 20, height: 20)
                            Text(model.project.title(t)).lineLimit(1)
                            Spacer()
                            Text(timeLabel(t.duration)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .tag(t.id)
                    }
                    .onMove { order.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .frame(height: 190)
                HStack {
                    Text("Drag to reorder, or").foregroundStyle(.secondary)
                    Button("Move Up") { move(-1) }.disabled(!canMove(-1))
                    Button("Move Down") { move(1) }.disabled(!canMove(1))
                }
                .font(.callout).controlSize(.small)
                if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                if !model.issues.isEmpty {
                    DisclosureGroup("Import Issues (\(model.issues.count))") {
                        ScrollView { Text(model.issues.joined(separator: "\n")).font(.callout).textSelection(.enabled) }
                            .frame(maxHeight: 72)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        } footer: {
            Spacer()
            Button("Keep Tracks Ungrouped") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Create Collection") {
                model.createImportedRelease(name: name, kind: kind, artist: artist, cover: art, order: order.map(\.id), number: number)
                dismiss()
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .keyboardShortcut(.defaultAction)
        }
    }

    private func canMove(_ offset: Int) -> Bool {
        guard let id = selectedRow, let i = order.firstIndex(where: { $0.id == id }) else { return false }
        return order.indices.contains(i + offset)
    }
    private func move(_ offset: Int) {
        guard let id = selectedRow, let i = order.firstIndex(where: { $0.id == id }), order.indices.contains(i + offset) else { return }
        order.swapAt(i, i + offset)
    }
    private func chooseArt() {
        guard let url = choosePanel(types: [.png, .jpeg], prompt: "Use Artwork").first else { return }
        do { art = try model.media.storeImage(Data(contentsOf: url)); error = "" }
        catch { self.error = error.localizedDescription }
    }
}
