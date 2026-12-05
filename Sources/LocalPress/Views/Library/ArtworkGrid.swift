import SwiftUI
import AppKit
import LocalPressCore

struct ArtworkGrid: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @State private var anchor: UUID?
    @AppStorage("artworkTileSize") private var tileSize = 150.0

    var body: some View {
        let tracks = model.visible
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: tileSize, maximum: tileSize * 1.4), spacing: 22, alignment: .top)],
                      alignment: .leading, spacing: 26) {
                if case .kind = model.scope {
                    collections(tracks)
                } else {
                    ForEach(tracks) { track in
                        let selected = model.selection.contains(track.id)
                        ArtworkTile(title: model.project.title(track),
                                    detail: model.project.value(.artist, for: track).orDash,
                                    cover: model.project.cover(for: track).map(model.media.coverURL),
                                    selected: selected,
                                    playing: player.isPlaying(track),
                                    duplicate: model.duplicateIDs.contains(track.id),
                                    play: { player.toggle(track) })
                            .onTapGesture { select(track, in: tracks) }
                            .simultaneousGesture(TapGesture(count: 2).onEnded { player.toggle(track) })
                            .draggable(track.id.uuidString) {
                                CoverView(url: model.project.cover(for: track).map(model.media.coverURL), large: true)
                                    .frame(width: 72, height: 72)
                            }
                            .contextMenu {
                                TrackMenu(ids: selected ? model.selection : [track.id])
                            }
                            .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background {
            Color.clear.contentShape(Rectangle()).onTapGesture { model.selection = [] }
        }
        .overlay(alignment: .bottomTrailing) {
            Slider(value: $tileSize, in: 110...240) {
                Text("Artwork size")
            } minimumValueLabel: {
                Image(systemName: "photo").imageScale(.small)
            } maximumValueLabel: {
                Image(systemName: "photo").imageScale(.medium)
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 130)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.regularMaterial, in: Capsule())
            .padding(12)
            .help("Artwork size")
        }
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand { if !model.selection.isEmpty { model.remove() } }
        .onCommand(#selector(NSResponder.selectAll(_:))) { model.selection = Set(tracks.map(\.id)) }
        .onKeyPress(.space) {
            guard let track = model.selected.first ?? tracks.first else { return .ignored }
            player.toggle(track); return .handled
        }
    }

    @ViewBuilder private func collections(_ tracks: [Track]) -> some View {
        let groups = Dictionary(grouping: tracks, by: \.releaseID)
        let lookup = Dictionary(uniqueKeysWithValues: model.project.releases.map { ($0.id, $0) })
        let ordered = tracks.compactMap(\.releaseID).reduce(into: [UUID]()) { ids, id in
            if !ids.contains(id) { ids.append(id) }
        }
        ForEach(ordered.compactMap { lookup[$0] }) { collection in
            let members = groups[collection.id] ?? []
            ArtworkTile(title: collection.name,
                        detail: [model.project.value(.albumArtist, for: members[0]), quantity(members.count, "track")]
                            .filter { !$0.isEmpty }.joined(separator: " · "),
                        cover: collection.cover.flatMap { $0.isEmpty ? nil : model.media.coverURL($0) },
                        selected: false, playing: false, duplicate: false, play: nil)
                .onTapGesture { model.open(collection) }
                .contextMenu {
                    Button("Open Collection") { model.open(collection) }
                    Button("Edit Collection…") { model.open(collection); model.sheet = .editRelease }
                    Button("Send or Export Collection…") { model.open(collection, shared: false); model.sheet = .delivery }
                    Divider()
                    Button("Ungroup Collection") { model.ungroup(collection) }
                }
        }
    }

    private func select(_ track: Track, in tracks: [Track]) {
        let modifiers = NSEvent.modifierFlags
        if modifiers.contains(.shift), let anchor,
           let a = tracks.firstIndex(where: { $0.id == anchor }),
           let b = tracks.firstIndex(where: { $0.id == track.id }) {
            model.selection = Set(tracks[min(a, b)...max(a, b)].map(\.id))
        } else if modifiers.contains(.command) {
            if !model.selection.insert(track.id).inserted { model.selection.remove(track.id) }
            anchor = track.id
        } else {
            model.selection = [track.id]; anchor = track.id
        }
        model.sharedScope = false
    }
}

private struct ArtworkTile: View {
    let title: String
    let detail: String
    let cover: URL?
    let selected: Bool
    let playing: Bool
    let duplicate: Bool
    let play: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverView(url: cover, large: true)
                .shadow(color: .black.opacity(hovering ? 0.22 : 0.12), radius: hovering ? 7 : 3, y: hovering ? 3 : 1)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let play, hovering || playing {
                        Button(action: play) {
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(.black.opacity(0.55), in: Circle())
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .help(playing ? "Pause preview" : "Play preview")
                        .transition(.opacity)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if duplicate {
                        Image(systemName: "square.on.square.fill")
                            .font(.caption).foregroundStyle(.white)
                            .padding(5).background(.orange, in: Circle())
                            .padding(6)
                            .help("Possible duplicate")
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                Text(detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .animation(.easeOut(duration: 0.12), value: selected)
    }
}
