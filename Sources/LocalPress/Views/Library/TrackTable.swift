import SwiftUI
import LocalPressCore

struct TrackRow: Identifiable {
    let track: Track
    let position: Int
    let title: String
    let artist: String
    let album: String
    let collection: String
    let duration: Double
    let added: Date
    let cover: URL?
    let duplicate: Bool
    var id: UUID { track.id }
}

struct TrackTable: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @SceneStorage("TrackTableColumns") private var columns = TableColumnCustomization<TrackRow>()

    private var rows: [TrackRow] {
        let p = model.project
        let collections = Dictionary(uniqueKeysWithValues: p.releases.map { ($0.id, $0.name) })
        return model.visible.enumerated().map { index, track in
            TrackRow(track: track, position: index + 1, title: p.title(track), artist: p.value(.artist, for: track),
                     album: p.value(.album, for: track), collection: track.releaseID.flatMap { collections[$0] } ?? "",
                     duration: track.duration, added: track.dateAdded ?? .distantPast,
                     cover: p.cover(for: track).map(model.media.coverURL), duplicate: model.duplicateIDs.contains(track.id))
        }
    }

    /// Bridges the table's column headers and the workspace sort, so the View › Sort By menu stays in sync.
    private var sortOrder: Binding<[KeyPathComparator<TrackRow>]> {
        Binding(get: {
            switch model.sort {
            case .workspace: return [KeyPathComparator(\TrackRow.position)]
            case .alphabetical: return [KeyPathComparator(\TrackRow.title)]
            case .reverseAlphabetical: return [KeyPathComparator(\TrackRow.title, order: .reverse)]
            case .shortest: return [KeyPathComparator(\TrackRow.duration)]
            case .longest: return [KeyPathComparator(\TrackRow.duration, order: .reverse)]
            case .oldest: return [KeyPathComparator(\TrackRow.added)]
            case .newest: return [KeyPathComparator(\TrackRow.added, order: .reverse)]
            }
        }, set: { order in
            guard let first = order.first else { model.sort = .workspace; return }
            let forward = first.order == .forward
            model.sort = TrackTable.sort(for: first.keyPath, forward: forward)
        })
    }

    static func sort(for keyPath: PartialKeyPath<TrackRow>, forward: Bool) -> TrackSort {
        if keyPath == \TrackRow.title { return forward ? .alphabetical : .reverseAlphabetical }
        if keyPath == \TrackRow.duration { return forward ? .shortest : .longest }
        if keyPath == \TrackRow.added { return forward ? .oldest : .newest }
        return .workspace
    }

    var body: some View {
        let rows = rows
        Table(of: TrackRow.self, selection: $model.selection, sortOrder: sortOrder, columnCustomization: $columns) {
            TableColumn("#", value: \.position) { row in
                Group {
                    if player.track?.id == row.id {
                        Image(systemName: player.playing ? "speaker.wave.2.fill" : "speaker.fill")
                            .foregroundStyle(.tint)
                    } else {
                        Text("\(row.position)").foregroundStyle(.secondary)
                    }
                }
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 24, ideal: 30, max: 46)
            .customizationID("position")

            TableColumn("Title", value: \.title) { row in
                HStack(spacing: 8) {
                    CoverView(url: row.cover).frame(width: 22, height: 22)
                    Text(row.title).lineLimit(1)
                    if row.duplicate {
                        Image(systemName: "square.on.square")
                            .font(.caption).foregroundStyle(.orange)
                            .help("Possible duplicate")
                    }
                }
            }
            .width(min: 120, ideal: 180)
            .customizationID("title")

            TableColumn("Artist") { row in Text(row.artist).foregroundStyle(row.artist.isEmpty ? .tertiary : .primary) }
                .width(min: 60, ideal: 110)
                .customizationID("artist")

            TableColumn("Album") { row in Text(row.album).foregroundStyle(row.album.isEmpty ? .tertiary : .primary) }
                .width(min: 60, ideal: 110)
                .customizationID("album")

            TableColumn("Collection") { row in Text(row.collection).foregroundStyle(.secondary) }
                .width(min: 70, ideal: 120)
                .customizationID("collection")
                .defaultVisibility(.hidden)

            TableColumn("Time", value: \.duration) { row in
                Text(timeLabel(row.duration)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 40, ideal: 46, max: 70)
            .customizationID("time")

            TableColumn("Kind") { row in Text(row.track.format).foregroundStyle(.secondary) }
                .width(min: 36, ideal: 44, max: 60)
                .customizationID("kind")
                .defaultVisibility(.hidden)

            TableColumn("Date Added", value: \.added) { row in
                Group {
                    if row.added == .distantPast { Text("—") }
                    else { Text(row.added, format: .dateTime.day().month(.abbreviated).year()) }
                }
                .foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 88)
            .customizationID("added")
        } rows: {
            ForEach(rows) { row in
                TableRow(row)
                    .draggable(row.id.uuidString)
                    .dropDestination(for: String.self) { items in
                        guard let first = items.first, let id = UUID(uuidString: first) else { return }
                        model.reorder(id, before: row.id)
                    }
            }
        }
        .alternatingRowBackgrounds(.enabled)
        .contextMenu(forSelectionType: UUID.self) { ids in
            TrackMenu(ids: ids)
        } primaryAction: { ids in
            if let track = model.project.tracks.first(where: { ids.contains($0.id) }) { player.toggle(track) }
        }
        .onDeleteCommand { if !model.selection.isEmpty { model.remove() } }
        .onKeyPress(.space) {
            guard let track = model.selected.first ?? player.track else { return .ignored }
            player.toggle(track); return .handled
        }
    }
}

/// Context menu shared by the table and the artwork grid.
struct TrackMenu: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    let ids: Set<UUID>

    var body: some View {
        if !ids.isEmpty {
            let tracks = model.project.tracks.filter { ids.contains($0.id) }
            if tracks.count == 1, let track = tracks.first {
                Button(player.isPlaying(track) ? "Pause Preview" : "Play Preview") { player.toggle(track) }
                Divider()
            }
            Button(tracks.count == 1 ? "Send or Export Track…" : "Send or Export \(tracks.count) Tracks…") {
                model.selection = ids; model.sheet = .delivery
            }
            Divider()
            Button("Create Collection…") { model.selection = ids; model.sheet = .group }
            Menu("Move to Collection") {
                ForEach(model.project.releases) { r in Button(r.name) { model.selection = ids; model.moveTo(r.id) } }
                if !model.project.releases.isEmpty { Divider() }
                Button("Ungroup") { model.selection = ids; model.moveTo(nil) }
            }
            Button("Number Sequentially") { model.selection = ids; model.number() }
            if tracks.count == 1, let track = tracks.first {
                Button("Move Up") { model.shift(track.id, by: -1) }
                Button("Move Down") { model.shift(track.id, by: 1) }
            }
            Divider()
            Button("Tags from Filenames…") { model.selection = ids; model.sheet = .filenameTags }
            if tracks.count == 1 {
                Button("Look Up Metadata…") { model.selection = ids; model.sheet = .catalog }
            }
            Button("Trim or Convert…") {
                model.selection = ids
                model.conversionFiles = tracks.map(\.source)
                model.conversionPage = .convert
            }
            Divider()
            Button("Show in Finder") { model.reveal(tracks.map(\.source)) }
            if tracks.count == 1, let track = tracks.first {
                Button("Locate Original File…") { model.relink(track) }
            }
            Divider()
            Button("Remove from Workspace", role: .destructive) { model.selection = ids; model.remove() }
        }
    }
}
