import SwiftUI
import LocalPressCore

struct LibraryView: View {
    @EnvironmentObject var model: Workspace
    @State private var dropping = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                model.ingest(files); return !files.isEmpty
            } isTargeted: { dropping = $0 }
            .dropHighlight(dropping)
    }

    @ViewBuilder private var content: some View {
        if model.project.tracks.isEmpty {
            ContentUnavailableView {
                Label("Add Your First Tracks", systemImage: "music.note.list")
            } description: {
                Text("Drop audio files or a folder here, or convert a media link.\nMP3, AAC and Apple Lossless can be edited directly.")
            } actions: {
                HStack {
                    Button("Choose Files…") { model.chooseFiles() }
                    Button("Convert a Link…") { model.conversionPage = .convert }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            }
        } else if model.visible.isEmpty {
            if !model.search.isEmpty {
                ContentUnavailableView.search(text: model.search)
            } else {
                ContentUnavailableView(emptyTitle, systemImage: emptySymbol, description: Text(emptyDetail))
            }
        } else if model.grid {
            ArtworkGrid()
        } else {
            TrackTable()
        }
    }

    private var emptyTitle: String {
        switch model.scope {
        case .duplicates: return "No Possible Duplicates"
        case .unsorted: return "Everything Is Grouped"
        case .kind(let kind): return "No " + kind.plural
        default: return "No Tracks"
        }
    }
    private var emptySymbol: String {
        switch model.scope {
        case .duplicates: return "checkmark.circle"
        case .unsorted: return "tray"
        case .kind(let kind): return kind.symbol
        default: return "music.note"
        }
    }
    private var emptyDetail: String {
        switch model.scope {
        case .duplicates: return "Tracks with matching audio, paths, or titles and artists appear here."
        case .unsorted: return "Tracks that don’t belong to a collection appear here."
        case .kind: return "Select tracks and choose Create Collection to group them."
        default: return ""
        }
    }
}

struct LibraryToolbar: ToolbarContent {
    @ObservedObject var model: Workspace

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Menu {
                Button("Add Files or Folder…", systemImage: "doc.badge.plus") { model.chooseFiles() }
                Button("Convert Links or Files…", systemImage: "arrow.triangle.2.circlepath") { model.conversionPage = .convert }
            } label: {
                Label("Import", systemImage: "plus")
            } primaryAction: {
                model.chooseFiles()
            }
            .help("Add files · hold for more import options")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if model.scope == .duplicates {
                Button { model.sheet = .compare } label: {
                    Label("Compare", systemImage: "rectangle.split.2x1")
                }
                .help("Compare two selected tracks")
                .disabled(model.selected.count != 2)
            } else {
                Button { model.sheet = .group } label: {
                    Label("New Collection", systemImage: "rectangle.stack.badge.plus")
                }
                .help("Create a collection from the selection")
                .disabled(model.selection.isEmpty)
            }
            Picker("View", selection: $model.grid) {
                Label("Artwork", systemImage: "square.grid.2x2").tag(true)
                Label("List", systemImage: "list.bullet").tag(false)
            }
            .pickerStyle(.segmented)
            .help("Show as artwork or list")
            Menu {
                Picker("Sort By", selection: $model.sort) {
                    ForEach(TrackSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .help("Sort · " + model.sort.rawValue)
            Button { model.sheet = .delivery } label: {
                Label("Send or Export", systemImage: "square.and.arrow.up")
            }
            .help("Send tracks to Apple Music or save tagged copies to a folder")
            .disabled(model.targets.isEmpty || model.busy || model.export != nil)
            Button { model.inspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help(model.inspector ? "Hide Inspector" : "Show Inspector")
            .disabled(model.project.tracks.isEmpty)
        }
    }
}

struct SearchFocus: ViewModifier {
    let trigger: Int
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .searchFocused($focused)
                .onChange(of: trigger) { focused = true }
        } else {
            content
        }
    }
}
