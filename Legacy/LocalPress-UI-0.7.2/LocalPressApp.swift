import SwiftUI
import AppKit
import LocalPressCore

@main struct LocalPressApp: App {
    @StateObject private var model = Workspace()
    @StateObject private var player = PreviewPlayer()
    var body: some Scene {
        Window("LocalPress", id: "workspace") {
            WorkspaceView().environmentObject(model).environmentObject(player)
                .frame(minWidth: 900, minHeight: 580)
                .tint(.press)
                .task { await model.load() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.conversions.stop(); model.flush() }
        }
        .defaultSize(width: 1230, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Project…") { model.sheet = .project }.keyboardShortcut("n").disabled(model.busy)
                Button("Convert Links…") { model.conversionPage = .convert }.keyboardShortcut("l").disabled(model.busy || model.sheet != nil)
                Button("Add Files…") { model.chooseFiles() }.keyboardShortcut("o").disabled(model.busy)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Workspace") { model.save(immediately: true) }.keyboardShortcut("s").disabled(model.busy)
                Button("Export Prepared Files…") { model.destination = .folder; model.sheet = .delivery }.keyboardShortcut("e").disabled(model.busy || model.targets.isEmpty)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Workspace Change") { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo)
                Button("Redo Workspace Change") { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo)
            }
            CommandMenu("Tracks") {
                Button("Tags from filenames…") { model.sheet = .filenameTags }.disabled(model.selected.isEmpty || model.busy)
                Button("Look up metadata…") { model.sheet = .catalog }.disabled(model.selected.count != 1 || model.busy)
                Button("Edit Music library entry…") { model.sheet = .musicLibrary }.disabled(model.busy)
                Divider()
                Button("Create Collection from Selection…") { model.sheet = .group }.keyboardShortcut("g").disabled(model.busy || model.selection.isEmpty)
                Button("Ungroup Selection") { model.moveTo(nil) }.keyboardShortcut("g", modifiers: [.command, .shift]).disabled(model.busy || model.selection.isEmpty)
                Button("Number Selection") { model.number() }.disabled(model.busy || model.selection.isEmpty)
                Divider()
                Button("Send or Export…") { model.sheet = .delivery }.keyboardShortcut(.return).disabled(model.conversionPage != nil || model.busy || model.targets.isEmpty)
            }
            CommandGroup(after: .toolbar) {
                Button("Search Workspace") { model.conversionPage = nil; model.searchFocus += 1 }.keyboardShortcut("f")
                Button("Show Inspector") { model.conversionPage = nil; model.inspector.toggle() }.keyboardShortcut("i")
            }
        }
    }
}

struct WorkspaceView: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @FocusState private var searchField: Bool
    @StateObject private var draft = ConversionDraft()
    @State private var hovering = false
    var body: some View {
        NavigationSplitView {
            Sidebar(queue: model.conversions)
                .navigationSplitViewColumnWidth(min: 180, ideal: 215, max: 280)
        } detail: {
            if let page = model.conversionPage {
                ConversionView(page: page, queue: model.conversions, draft: draft)
            } else {
                libraryDetail
            }
        }
        .navigationSplitViewStyle(.balanced)
        .disabled(model.busy)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                PressMark().frame(width: 26).accessibilityHidden(true)
            }
            ToolbarItemGroup {
                if model.conversionPage == nil {
                    Menu {
                        Button("Add local files or folder…") { model.chooseFiles() }
                        Button("Convert links or files…") { model.conversionPage = .convert }
                    } label: { Label("Import", systemImage: "plus") }
                    .help("Import tracks")
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search workspace", text: $model.search).textFieldStyle(.plain).focused($searchField)
                        ClearSearchButton(text: $model.search) { searchField = true }
                    }.padding(.horizontal, 8).padding(.vertical, 5).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6)).frame(width: 175)
                    Button { model.inspector.toggle() } label: { Label("Inspector", systemImage: "sidebar.right") }
                }
            }
        }
        .toolbarBackground(.visible, for: .windowToolbar)
        .onChange(of: model.conversionFiles) {
            for url in model.conversionFiles where !draft.files.contains(url) { draft.files.append(url) }
            model.conversionFiles = []
        }
        .onChange(of: model.searchFocus) { searchField = true }
        .onChange(of: model.library.current) { player.stop() }
        .sheet(item: $model.sheet) { sheet in Sheets(sheet: sheet).environmentObject(model).tint(.press) }
    }
    private var libraryDetail: some View {
        VStack(spacing: 0) {
            HSplitView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionLabel(model.project.name)
                            Text(model.heading).font(.system(size: 28, weight: .bold))
                            Text(quantity(model.visible.count, "track") + " · " + quantity(Set(model.visible.compactMap(\.releaseID)).count, "collection"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { model.sheet = .delivery } label: {
                            Label("Send or export…", systemImage: "square.and.arrow.up")
                        }.buttonStyle(.borderedProminent).controlSize(.large)
                            .disabled(model.targets.isEmpty || model.busy)
                            .help("Send tracks to Apple Music or save tagged files to a folder")
                    }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
                    HStack {
                        if model.scope == .duplicates {
                            Button("Compare two tracks") { model.sheet = .compare }
                                .disabled(model.selected.count != 2)
                        } else {
                            Button { model.sheet = .group } label: { Label("Create collection…", systemImage: "square.stack.3d.up") }
                                .disabled(model.selection.isEmpty)
                        }
                        Spacer()
                        Menu {
                            ForEach(TrackSort.allCases, id: \.self) { option in
                                Button { model.sort = option } label: {
                                    if model.sort == option {
                                        Label(option.rawValue, systemImage: "checkmark")
                                    } else {
                                        Text(option.rawValue)
                                    }
                                }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                        }.fixedSize().help(model.sort.rawValue)
                        Picker("View", selection: $model.grid) {
                            Image(systemName: "square.grid.2x2").tag(true).help("Artwork view").accessibilityLabel("Artwork view")
                            Image(systemName: "list.bullet").tag(false).help("Track list").accessibilityLabel("Track list")
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 74)
                    }.padding(.horizontal, 20).padding(.bottom, 12)
                    Divider()
                    if model.visible.isEmpty {
                        Spacer()
                        VStack(spacing: 12) {
                            if model.project.tracks.isEmpty {
                                RecordSleeve().frame(width: 154, height: 99).padding(.bottom, 6)
                                Text("Add your first tracks").font(.title2.weight(.semibold))
                                Text("Drop audio files here or convert a media link.").foregroundStyle(.secondary)
                                HStack(spacing: 10) {
                                    Button("Choose files…") { model.chooseFiles() }
                                    Button("Convert a link") { model.conversionPage = .convert }.buttonStyle(.borderedProminent)
                                }.controlSize(.large)
                                Text("MP3  ·  AAC / M4A  ·  Apple Lossless").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.tertiary)
                                Text("No matching tracks").font(.headline)
                            }
                        }.frame(maxWidth: .infinity)
                        Spacer()
                    } else if model.grid { ArtworkGrid() } else { TrackList() }
                }.frame(minWidth: 408, maxWidth: .infinity, maxHeight: .infinity)
                .background(StudioSurface())
                .overlay { if hovering { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.press, lineWidth: 2).allowsHitTesting(false) } }
                .dropDestination(for: URL.self) { urls, _ in model.ingest(urls); return !urls.isEmpty } isTargeted: { hovering = $0 }
                if model.inspector && !model.project.tracks.isEmpty { Inspector().frame(minWidth: 255, idealWidth: 285, maxWidth: 355) }
            }
            Divider()
            Transport().frame(height: 61).background(.bar)
        }
    }
}
