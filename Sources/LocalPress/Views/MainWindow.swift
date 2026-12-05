import SwiftUI
import AppKit
import LocalPressCore

struct MainWindow: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @StateObject private var draft = ConversionDraft()
    @Environment(\.undoManager) private var undoManager
    @State private var columns = NavigationSplitViewVisibility.all

    private var showsInspector: Binding<Bool> {
        Binding(get: { model.inspector && model.conversionPage == nil && !model.project.tracks.isEmpty },
                set: { if model.conversionPage == nil { model.inspector = $0 } })
    }

    private var title: String {
        guard let page = model.conversionPage else { return model.heading }
        return page.rawValue
    }
    private var subtitle: String {
        switch model.conversionPage {
        case nil: return model.project.tracks.isEmpty ? model.project.name : model.subtitle
        case .convert?: return model.project.name
        case .queue?: return quantity(model.conversions.pending, "conversion")
        case .history?: return quantity(model.conversions.jobs.filter(\.isPast).count, "conversion")
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(queue: model.conversions)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 300)
        } detail: {
            Group {
                if let page = model.conversionPage {
                    ConversionPageView(page: page, queue: model.conversions, draft: draft)
                } else {
                    LibraryView()
                }
            }
            // Fill the column so the player bar stays at the bottom when a page is short (e.g. an empty queue).
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) { PlayerBar() }
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .searchable(text: $model.search, placement: .toolbar, prompt: "Search")
            .modifier(SearchFocus(trigger: model.searchFocus))
            .toolbar {
                if model.conversionPage == nil {
                    LibraryToolbar(model: model)
                } else if model.conversionPage != .convert {
                    ToolbarItem(placement: .primaryAction) {
                        Button { model.conversionPage = .convert } label: { Label("New Conversion", systemImage: "plus") }
                            .help("New conversion")
                    }
                }
            }
            .inspector(isPresented: showsInspector) {
                InspectorView()
                    .inspectorColumnWidth(min: 280, ideal: 320, max: 420)
            }
        }
        .disabled(model.busy)
        .onChange(of: model.conversionFiles) {
            for url in model.conversionFiles where !draft.files.contains(url) { draft.files.append(url) }
            model.conversionFiles = []
        }
        .onAppear { model.undoManager = undoManager }
        .onChange(of: undoManager) { model.undoManager = undoManager }
        .onChange(of: model.library.current) { player.stop() }
        .onChange(of: model.search) { if !model.search.isEmpty { model.conversionPage = nil } }
        .onChange(of: player.failure) {
            if let message = player.failure { player.failure = nil; model.report([message]) }
        }
        .onChange(of: model.conversions.pending, initial: true) { _, pending in
            NSApp.dockTile.badgeLabel = pending > 0 ? String(pending) : nil
        }
        .sheet(item: $model.sheet) { sheet in
            SheetRouter(sheet: sheet).environmentObject(model).environmentObject(player)
        }
    }
}
