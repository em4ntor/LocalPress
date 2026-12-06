import SwiftUI
import AppKit
import LocalPressCore

@main struct LocalPressApp: App {
    @StateObject private var model = Workspace()
    @StateObject private var player = PreviewPlayer()

    var body: some Scene {
        Window("LocalPress", id: "workspace") {
            MainWindow()
                .environmentObject(model)
                .environmentObject(player)
                .frame(minWidth: 960, minHeight: 600)
                .task { await model.load() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.conversions.stop(); model.flush()
                }
        }
        .defaultSize(width: 1280, height: 800)
        .commands { AppCommands(model: model, player: player) }

        Settings {
            SettingsView().environmentObject(model)
        }
    }
}

struct AppCommands: Commands {
    @ObservedObject var model: Workspace
    @ObservedObject var player: PreviewPlayer

    /// The artwork every selected track shows, when they all show the same one.
    private var sharedCover: String? {
        let keys = Set(model.selected.map { model.project.cover(for: $0) ?? "" })
        guard keys.count == 1, let key = keys.first, !key.isEmpty else { return nil }
        return key
    }

    var body: some Commands {
        SidebarCommands()
        CommandGroup(replacing: .newItem) {
            Button("New Project…") { model.sheet = .project }.keyboardShortcut("n").disabled(model.busy)
            Divider()
            Button("Add Files…") { model.chooseFiles() }.keyboardShortcut("o").disabled(model.busy)
            Button("Convert Links or Files…") { model.conversionPage = .convert }
                .keyboardShortcut("l").disabled(model.busy || model.sheet != nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save Workspace") { model.save(immediately: true) }.keyboardShortcut("s").disabled(model.busy)
            Button("Export Prepared Files…") { model.destination = .folder; model.sheet = .delivery }
                .keyboardShortcut("e").disabled(model.busy || model.targets.isEmpty || model.export != nil)
            Button("Send to Spotify…") { model.destination = .spotify; model.sheet = .delivery }
                .disabled(model.busy || model.targets.isEmpty || model.export != nil)
            Divider()
            Button("Export History") { model.sheet = .history }.keyboardShortcut("y", modifiers: [.command, .shift])
        }
        CommandGroup(before: .sidebar) {
            Picker("View", selection: Binding(get: { model.grid }, set: { model.grid = $0; model.conversionPage = nil })) {
                Text("as Artwork").tag(true)
                Text("as List").tag(false)
            }
            .pickerStyle(.inline)
            Menu("Sort By") {
                Picker("Sort By", selection: $model.sort) {
                    ForEach(TrackSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.inline)
            }
            Divider()
        }
        CommandGroup(after: .sidebar) {
            Button(model.inspector ? "Hide Inspector" : "Show Inspector") {
                model.conversionPage = nil; model.inspector.toggle()
            }.keyboardShortcut("i")
            Button("Search Workspace") { model.conversionPage = nil; model.searchFocus += 1 }.keyboardShortcut("f")
            Divider()
        }
        CommandMenu("Tracks") {
            Button("Tags from Filenames…") { model.sheet = .filenameTags }.disabled(model.selected.isEmpty || model.busy)
            Button("Look Up Metadata…") { model.sheet = .catalog }.disabled(model.selected.count != 1 || model.busy)
            Button("Edit Music Library Entry…") { model.sheet = .musicLibrary }.disabled(model.busy)
            Divider()
            Button("Edit Artwork…") {
                if let key = sharedCover { model.importCover(model.media.coverURL(key)) }
            }.disabled(model.busy || sharedCover == nil)
            Button("Trim or Convert…") {
                model.conversionFiles = model.selected.map(\.source)
                model.conversionPage = .convert
            }.disabled(model.busy || model.selected.isEmpty)
            Divider()
            Button("Create Collection from Selection…") { model.sheet = .group }
                .keyboardShortcut("g").disabled(model.busy || model.selection.isEmpty)
            Button("Ungroup Selection") { model.moveTo(nil) }
                .keyboardShortcut("g", modifiers: [.command, .shift]).disabled(model.busy || model.selection.isEmpty)
            Button("Number Sequentially") { model.number() }.disabled(model.busy || model.selection.isEmpty)
            Button("Compare Two Tracks…") { model.sheet = .compare }.disabled(model.selected.count != 2 || model.busy)
            Divider()
            Button("Send or Export…") { model.sheet = .delivery }
                .keyboardShortcut(.return).disabled(model.conversionPage != nil || model.busy || model.targets.isEmpty || model.export != nil)
        }
        CommandMenu("Controls") {
            Button(player.playing ? "Pause" : "Play") {
                if let track = player.track ?? model.selected.first ?? model.visible.first { player.toggle(track) }
            }.disabled(model.visible.isEmpty && player.track == nil)
            Button("Stop") { player.stop() }.disabled(player.track == nil)
            Divider()
            Button("Volume Up") { player.volume = min(1, player.volume + 0.1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("Volume Down") { player.volume = max(0, player.volume - 0.1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
    }
}
