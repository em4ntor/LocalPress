import SwiftUI
import LocalPressCore

private enum SidebarDestination: Hashable {
    case library(Scope)
    case conversion(ConversionPage)
}

struct Sidebar: View {
    @EnvironmentObject var model: Workspace
    @ObservedObject var queue: ConversionQueue
    @AppStorage("conversionSidebarExpanded") private var expanded = true

    private var selection: Binding<SidebarDestination?> {
        Binding(get: {
            model.conversionPage.map(SidebarDestination.conversion) ?? .library(model.scope)
        }, set: { next in
            switch next {
            case .library(let scope):
                model.conversionPage = nil
                model.scope = scope
                model.sharedScope = model.activeRelease != nil
            case .conversion(let page): model.conversionPage = page
            case nil: break
            }
        })
    }

    private func item(_ scope: Scope, _ title: String, _ icon: String, count: Int = 0) -> some View {
        Label(title, systemImage: icon)
            .badge(count)
            .tag(SidebarDestination.library(scope))
    }

    var body: some View {
        VStack(spacing: 0) {
            List(selection: selection) {
                Section("Library") {
                    item(.all, "All tracks", "music.note.list", count: model.project.tracks.count)
                    item(.unsorted, "Ungrouped", "tray")
                    item(.duplicates, "Possible duplicates", "square.on.square", count: model.duplicateIDs.count)
                }
                Section("Conversion", isExpanded: $expanded) {
                    ForEach(ConversionPage.allCases, id: \.self) { page in
                        Label(page.rawValue, systemImage: page.icon)
                            .badge(page == .queue ? queue.pending : 0)
                            .tag(SidebarDestination.conversion(page))
                    }
                }
                Section("Collection types") {
                    ForEach([ReleaseKind.single, .album, .ep, .mixtape] + [.compilation, .live, .custom].filter { kind in model.project.releases.contains { $0.kind == kind } }) { kind in
                        item(.kind(kind), kind.plural, kind.symbol)
                    }
                }
                if !model.project.releases.isEmpty {
                    Section("Collections") {
                        ForEach(model.project.releases) { item(.release($0.id), $0.name, "square.stack") }
                    }
                }
            }.listStyle(.sidebar)
            .onChange(of: model.conversionPage) { if model.conversionPage != nil { expanded = true } }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Button { model.sheet = .history } label: { Label("Export history", systemImage: "clock.arrow.circlepath") }.buttonStyle(.plain)
                Menu {
                    ForEach(model.library.projects) { p in Button(p.name) { model.switchProject(p.id) } }
                    Divider()
                    Button("New project…") { model.sheet = .project }
                } label: { Label(model.project.name, systemImage: "folder.fill") }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
    }
}

extension ReleaseKind {
    var symbol: String {
        switch self {
        case .single: return "music.note"
        case .album: return "opticaldisc"
        case .ep: return "square.2.layers.3d"
        case .mixtape: return "hifispeaker"
        case .compilation, .custom: return "square.stack"
        case .live: return "waveform"
        }
    }
}

struct TrackList: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SectionLabel("Track").frame(maxWidth: .infinity, alignment: .leading)
                SectionLabel("Album").frame(width: 100, alignment: .leading)
                Image(systemName: "clock").foregroundStyle(.secondary).frame(width: 43)
            }.padding(.horizontal, 18).frame(height: 30).background(.bar)
            Divider()
            List(selection: $model.selection) {
                ForEach(model.visible) { track in
                    HStack(spacing: 10) {
                        CoverView(url: model.project.cover(for: track).map(model.media.coverURL)).frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(model.project.title(track)).fontWeight(.medium).lineLimit(1)
                                if model.duplicateIDs.contains(track.id) {
                                    Image(systemName: "square.on.square").font(.caption2).foregroundStyle(.secondary).help("Possible duplicate")
                                }
                            }
                            Text(model.project.value(.artist, for: track).orDash).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text(model.project.value(.album, for: track).orDash).foregroundStyle(.secondary).lineLimit(1).frame(width: 100, alignment: .leading)
                        Text(timeLabel(track.duration)).monospacedDigit().foregroundStyle(.secondary).frame(width: 43, alignment: .trailing)
                    }.padding(.vertical, 4).tag(track.id)
                    .draggable(track.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard let s = items.first, let id = UUID(uuidString: s) else { return false }
                        model.reorder(id, before: track.id); return true
                    }
                }
            }.listStyle(.inset(alternatesRowBackgrounds: true))
            .contextMenu(forSelectionType: UUID.self) { ids in
                if !ids.isEmpty {
                    Button("Number sequentially") { model.selection = ids; model.number() }
                    Button("Create collection…") { model.selection = ids; model.sheet = .group }
                    Menu("Move to collection") {
                        ForEach(model.project.releases) { r in Button(r.name) { model.selection = ids; model.moveTo(r.id) } }
                        Divider(); Button("Ungroup") { model.selection = ids; model.moveTo(nil) }
                    }
                    if ids.count == 1, let track = model.project.tracks.first(where: { ids.contains($0.id) }) {
                        Button("Move up") { model.shift(track.id, by: -1) }
                        Button("Move down") { model.shift(track.id, by: 1) }
                        Button("Locate original file…") { model.relink(track) }
                    }
                    Divider()
                    Button("Remove from workspace") { model.selection = ids; model.remove() }
                }
            } primaryAction: { ids in
                if let t = model.project.tracks.first(where: { ids.contains($0.id) }) { player.toggle(t) }
            }
            .onDeleteCommand { if !model.selection.isEmpty { model.remove() } }
        }
    }
}

struct ArtworkGrid: View {
    @EnvironmentObject var model: Workspace
    @State private var anchor: UUID?

    var body: some View {
        let tracks = model.visible
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112, maximum: 165), spacing: 16)],
                      alignment: .leading, spacing: 18) {
                if case .kind = model.scope {
                    let groups = Dictionary(grouping: tracks, by: \.releaseID)
                    let collections = Dictionary(uniqueKeysWithValues: model.project.releases.map { ($0.id, $0) })
                    let orderedIDs = tracks.compactMap(\.releaseID).reduce(into: [UUID]()) { ids, id in
                        if !ids.contains(id) { ids.append(id) }
                    }
                    ForEach(orderedIDs.compactMap { collections[$0] }) { collection in
                        let members = groups[collection.id] ?? []
                        Button {
                            model.scope = .release(collection.id)
                            model.sharedScope = true
                        } label: {
                            tile(collection.name, quantity(members.count, "track"),
                                 cover: collection.cover.flatMap { $0.isEmpty ? nil : $0 }, selected: false)
                        }.buttonStyle(.plain)
                    }
                } else {
                    ForEach(tracks) { track in
                        Button {
                            let modifiers = NSEvent.modifierFlags
                            if modifiers.contains(.shift), let anchor,
                               let a = tracks.firstIndex(where: { $0.id == anchor }),
                               let b = tracks.firstIndex(where: { $0.id == track.id }) {
                                model.selection = Set(tracks[min(a,b)...max(a,b)].map(\.id))
                            } else if modifiers.contains(.command) {
                                if !model.selection.insert(track.id).inserted { model.selection.remove(track.id) }
                                anchor = track.id
                            } else { model.selection = [track.id]; anchor = track.id }
                            model.sharedScope = false
                        } label: {
                            tile(model.project.title(track), model.project.value(.artist, for: track).orDash,
                                 cover: model.project.cover(for: track), selected: model.selection.contains(track.id))
                        }.buttonStyle(.plain)
                        .accessibilityAddTraits(model.selection.contains(track.id) ? .isSelected : [])
                        .contextMenu {
                            Button("Send or export this track…") { model.selection = [track.id]; model.sheet = .delivery }
                            Button("Create collection from selection…") {
                                if !model.selection.contains(track.id) { model.selection = [track.id] }
                                model.sheet = .group
                            }
                        }
                    }
                }
            }.padding(20)
        }
    }

    private func tile(_ name: String, _ detail: String, cover: String?, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            CoverView(url: cover.map(model.media.coverURL), large: true)
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Color.press : .clear, lineWidth: 3) }
            Text(name).fontWeight(.semibold).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.padding(5).background(selected ? Color.press.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
    }
}
extension String { var orDash: String { isEmpty ? "—" : self } }
