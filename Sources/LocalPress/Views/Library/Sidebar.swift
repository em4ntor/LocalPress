import SwiftUI
import LocalPressCore

private enum SidebarItem: Hashable {
    case library(Scope)
    case conversion(ConversionPage)
}

struct Sidebar: View {
    @EnvironmentObject var model: Workspace
    @ObservedObject var queue: ConversionQueue
    @AppStorage("conversionSidebarExpanded") private var conversionExpanded = true
    @AppStorage("browseSidebarExpanded") private var browseExpanded = true
    @AppStorage("collectionsSidebarExpanded") private var collectionsExpanded = true

    private var selection: Binding<SidebarItem?> {
        Binding(get: {
            model.conversionPage.map(SidebarItem.conversion) ?? .library(model.scope)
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

    private var kinds: [ReleaseKind] {
        [ReleaseKind.single, .album, .ep, .mixtape] + [.compilation, .live, .custom].filter { kind in
            model.project.releases.contains { $0.kind == kind }
        }
    }

    var body: some View {
        List(selection: selection) {
            librarySection
            conversionSection
            browseSection
            if !model.project.releases.isEmpty { collectionsSection }
        }
        .listStyle(.sidebar)
        .onChange(of: model.conversionPage) { if model.conversionPage != nil { conversionExpanded = true } }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    private var librarySection: some View {
        Section("Library") {
            Label("All Tracks", systemImage: "music.note.list")
                .badge(model.project.tracks.count)
                .tag(SidebarItem.library(.all))
            Label("Ungrouped", systemImage: "tray")
                .badge(model.ungroupedCount)
                .tag(SidebarItem.library(.unsorted))
                .dropDestination(for: String.self) { items, _ in
                    let ids = Set(items.compactMap(UUID.init(uuidString:)))
                    guard !ids.isEmpty else { return false }
                    model.selection = ids; model.moveTo(nil); return true
                }
            Label("Possible Duplicates", systemImage: "square.on.square")
                .badge(model.duplicateIDs.count)
                .tag(SidebarItem.library(.duplicates))
        }
    }

    private var conversionSection: some View {
        Section("Conversion", isExpanded: $conversionExpanded) {
            ForEach(ConversionPage.allCases, id: \.self) { page in
                Label(page.rawValue, systemImage: page.icon)
                    .badge(page == .queue ? queue.pending : 0)
                    .tag(SidebarItem.conversion(page))
            }
        }
    }

    private var browseSection: some View {
        Section("Browse", isExpanded: $browseExpanded) {
            ForEach(kinds) { kind in
                let count: Int = model.project.releases.filter { $0.kind == kind }.count
                Label(kind.plural, systemImage: kind.symbol)
                    .badge(count)
                    .tag(SidebarItem.library(.kind(kind)))
            }
        }
    }

    private var collectionsSection: some View {
        Section("Collections", isExpanded: $collectionsExpanded) {
            ForEach(model.project.releases) { release in
                CollectionRow(release: release)
                    .tag(SidebarItem.library(.release(release.id)))
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 6) {
                Menu {
                    Section("Projects") {
                        ForEach(model.library.projects) { project in
                            Toggle(isOn: Binding(get: { project.id == model.library.current },
                                                 set: { if $0 { model.switchProject(project.id) } })) {
                                Text(project.name)
                            }
                        }
                    }
                    Divider()
                    Button("New Project…") { model.sheet = .project }
                } label: {
                    Label(model.project.name, systemImage: "folder")
                        .lineLimit(1)
                }
                .menuStyle(.borderlessButton)
                .help("Switch project")
                Spacer(minLength: 4)
                Button { model.sheet = .history } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .help("Export History")
                .accessibilityLabel("Export History")
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
    }
}

private struct CollectionRow: View {
    @EnvironmentObject var model: Workspace
    let release: Release
    @State private var targeted = false

    var body: some View {
        Label {
            Text(release.name).lineLimit(1)
        } icon: {
            CoverView(url: release.cover.flatMap { $0.isEmpty ? nil : model.media.coverURL($0) })
                .frame(width: 18, height: 18)
        }
        .badge(model.members(of: release).count)
        .dropDestination(for: String.self) { items, _ in
            let ids = Set(items.compactMap(UUID.init(uuidString:)))
            guard !ids.isEmpty else { return false }
            model.add(ids, to: release); return true
        } isTargeted: { targeted = $0 }
        .listRowBackground(targeted ? RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.25)).padding(.horizontal, 8) : nil)
        .contextMenu {
            Button("Edit Collection…") { model.open(release); model.sheet = .editRelease }
            Button("Edit Shared Metadata") { model.open(release); model.inspector = true }
            Button("Send or Export Collection…") {
                model.open(release, shared: false); model.selection = []; model.sheet = .delivery
            }
            Divider()
            Button("Ungroup Collection") { model.ungroup(release) }
        }
    }
}
