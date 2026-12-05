import SwiftUI
import LocalPressCore

struct AssignmentPreview: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let release: Release
    @State private var album = true
    @State private var artist = true
    @State private var cover = true
    @State private var selectedTrack: UUID?

    var body: some View {
        let current = model.project
        let tracks = model.selected
        let track = tracks.first { $0.id == selectedTrack } ?? tracks.first
        let proposed: Project = {
            var copy = current
            copy.addTracks(model.selection, to: release, applyAlbum: album, applyArtist: artist, applyCover: cover)
            return copy
        }()
        Text("Add to " + release.name).font(.title2.bold())
        if let track, let after = proposed.tracks.first(where: { $0.id == track.id }) {
            if tracks.count > 1 {
                Picker("Preview track", selection: Binding(get: { track.id }, set: { selectedTrack = $0 })) {
                    ForEach(tracks) { Text(current.title($0)).tag($0.id) }
                }
                Text("Changes apply to all " + quantity(tracks.count, "track") + ".").font(.caption)
            } else { Text(current.title(track)).foregroundStyle(.secondary) }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 12) {
                GridRow { Color.clear.frame(width: 1, height: 1); Text("Current"); Text("After adding") }.font(.headline)
                GridRow {
                    Toggle("Album", isOn: $album)
                    Text(current.value(.album, for: track).orDash)
                    Text(proposed.value(.album, for: after).orDash)
                }
                GridRow {
                    Text("Artist")
                    Text(current.value(.artist, for: track).orDash)
                    Text(proposed.value(.artist, for: after).orDash)
                }
                GridRow {
                    Toggle("Album artist", isOn: $artist)
                    Text(current.value(.albumArtist, for: track).orDash)
                    Text(proposed.value(.albumArtist, for: after).orDash)
                }
                GridRow {
                    Toggle("Artwork", isOn: $cover)
                    CoverView(url: current.cover(for: track).map(model.media.coverURL)).frame(width: 64, height: 64)
                    CoverView(url: proposed.cover(for: after).map(model.media.coverURL)).frame(width: 64, height: 64)
                }
            }
            Text("Track-specific edits take priority over collection defaults.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Add to collection") {
                model.addSelection(to: release, album: album, artist: artist, cover: cover)
                dismiss()
            }.keyboardShortcut(.defaultAction) }
        }
    }
}

struct FolderReleaseView: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @State private var order: [Track]
    @State private var name: String
    @State private var artist: String
    @State private var kind: ReleaseKind
    @State private var art: String?
    @State private var error = ""
    @State private var number = true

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
        Text("Set up collection").font(.title2.bold())
        HStack {
            CoverView(url: art.map(model.media.coverURL), large: true).frame(width: 72, height: 72)
            VStack {
                TextField("Album name", text: $name)
                TextField("Album artist", text: $artist)
                Picker("Collection type", selection: $kind) { ForEach(ReleaseKind.allCases) { Text($0.rawValue).tag($0) } }
            }
        }
        HStack {
            Button("Choose artwork…") {
                let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg]
                if panel.runModal() == .OK, let url = panel.url {
                    do { art = try model.media.storeImage(Data(contentsOf: url)); error = "" }
                    catch let failure { error = failure.localizedDescription }
                }
            }
            if art != nil { Button("Keep individual covers") { art = nil } }
        }
        Toggle("Number tracks in this order for each disc", isOn: $number)
        List {
            ForEach(Array(order.enumerated()), id: \.element.id) { i, t in
                HStack {
                    Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary)
                    Text(model.project.title(t)); Spacer()
                    Button { order.swapAt(i, i - 1) } label: { Image(systemName: "chevron.up") }.disabled(i == 0).help("Move up")
                    Button { order.swapAt(i, i + 1) } label: { Image(systemName: "chevron.down") }.disabled(i + 1 == order.count).help("Move down")
                }.buttonStyle(.borderless)
            }
        }.frame(height: 156)
        if !error.isEmpty { Text(error).foregroundStyle(.red) }
        if !model.issues.isEmpty {
            DisclosureGroup("Import issues (\(model.issues.count))") {
                ScrollView { Text(model.issues.joined(separator: "\n")) }.frame(maxHeight: 72)
            }
        }
        HStack {
            Spacer(); Button("Keep tracks ungrouped") { dismiss() }
            Button("Create collection") {
                model.createImportedRelease(name: name, kind: kind, artist: artist, cover: art, order: order.map(\.id), number: number)
                dismiss()
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).keyboardShortcut(.defaultAction)
        }
    }
}
