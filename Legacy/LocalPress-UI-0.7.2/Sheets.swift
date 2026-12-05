import SwiftUI
import LocalPressCore

struct Sheets: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let sheet: Sheet
    @State private var name = ""
    @State private var kind = ReleaseKind.album
    @State private var setAlbum = true
    @State private var numberTracks = true
    @AppStorage("skipIdenticalFiles") private var skip = true
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            switch sheet {
            case .group, .project, .editRelease: editor
            case .filenameTags: FilenameTagsView()
            case .musicLibrary:
                MusicLibraryView(query: model.selected.first.map(model.project.title) ?? "")
            case .catalog:
                if let track = model.selected.first {
                    CatalogView(track: track, title: model.project.title(track), artist: model.project.value(.artist, for: track))
                }
            case .assignment:
                if let release = model.assignmentRelease { AssignmentPreview(release: release) }
            case .folderRelease: FolderReleaseView(project: model.project, tracks: model.selected, folder: model.folderName)
            case .artwork:
                if let url = model.artworkURL { ArtworkEditor(url: url) }
            case .compare: DuplicateComparison(tracks: model.selected)
            case .delivery: delivery
            case .history: history
            case .report:
                Text("Workspace report").font(.title2.bold())
                ScrollView { VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.issues.indices, id: \.self) { i in Text(model.issues[i]).textSelection(.enabled) }
                }.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 320)
                closeRow
            }
        }.padding(24).frame(width: [.history, .assignment, .folderRelease, .compare, .catalog, .musicLibrary, .filenameTags].contains(sheet) ? 640 : 465)
        .onAppear {
            if sheet == .editRelease, let r = model.activeRelease { name = r.name; kind = r.kind }
            else if sheet == .group { name = model.selected.first.map { model.project.value(.album, for: $0) } ?? ""; kind = model.selection.count == 1 ? .single : .album }
        }
    }
    var editor: some View {
        Group {
            Text(sheet == .project ? "New project" : sheet == .editRelease ? "Edit collection" : "Create collection").font(.title2.bold())
            TextField(sheet == .project ? "Project name" : "Collection name", text: $name)
            if sheet != .project {
                Picker("Collection type", selection: $kind) { ForEach(ReleaseKind.allCases) { Text($0.rawValue).tag($0) } }
                Toggle("Use this name for the shared album tag", isOn: $setAlbum)
                if sheet == .group {
                    Toggle("Number tracks in workspace order", isOn: $numberTracks)
                    Text(quantity(model.selection.count, "track") + " selected").foregroundStyle(.secondary)
                }
            }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(sheet == .editRelease ? "Save" : "Create") {
                    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if sheet == .project { model.newProject(clean) }
                    else if sheet == .group { model.group(name: clean, kind: kind, setAlbum: setAlbum, numberTracks: numberTracks) }
                    else if let id = model.activeRelease?.id {
                        model.edit { p in
                            guard let i = p.releases.firstIndex(where: { $0.id == id }) else { return }
                            p.releases[i].name = clean; p.releases[i].kind = kind
                            if setAlbum { p.releases[i].shared["ALBUM"] = clean }
                        }
                    }
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
    var delivery: some View {
        let tracks = model.targets
        let custom = tracks.contains { t in Field.allCases.contains { $0.isMusicCustom && !model.project.value($0, for: t).isEmpty } }
        let errors = tracks.flatMap { t in model.media.validate(t, in: model.project).map { model.project.title(t) + " · " + $0 } }
        return Group {
            Label("Send to Music or export", systemImage: "square.and.arrow.up").font(.title2.bold())
            Text(quantity(tracks.count, "track") + (model.selection.isEmpty ? " in this view" : " selected"))
                .foregroundStyle(.secondary)
            if !tracks.isEmpty {
                Text(tracks.prefix(3).map(model.project.title).joined(separator: " · ") + (tracks.count > 3 ? " …" : ""))
                    .font(.callout).lineLimit(2)
            }
            Picker("Destination", selection: $model.destination) { ForEach(Destination.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            DeliveryReview(tracks: tracks)
            Toggle("Skip byte-identical duplicates", isOn: $skip)
            Divider()
            Label("Original files stay in place", systemImage: "lock")
            Label("Tags, artwork changes and encoded audio are verified", systemImage: "checkmark.seal")
            if model.destination != .folder { Text("Music may ask for Automation access. Keep the prepared files if Music references them in place.").font(.callout).foregroundStyle(.secondary) }
            if custom { Text("Featured artists and producers use custom tags. Music may omit these fields from its display.").font(.callout).foregroundStyle(.secondary) }
            if !errors.isEmpty { Text(errors.prefix(3).joined(separator: "\n")).foregroundStyle(.red).font(.callout) }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(model.destination == .music ? "Send to Music" : model.destination == .both ? "Export and send to Music…" : "Export to folder…") { model.deliver(skip: skip) }
                    .keyboardShortcut(.defaultAction).disabled(!errors.isEmpty || tracks.isEmpty)
            }
        }
    }
    var history: some View {
        let items = model.receipts.filter { $0.projectID == model.project.id }
        return Group {
            Text("Export history").font(.title2.bold())
            if items.isEmpty { ContentUnavailableView("No exports yet", systemImage: "shippingbox", description: Text("Prepared files and Music import results appear here.")) }
            else {
                List(items) { item in
                    HStack(alignment: .top) {
                        Image(systemName: item.state == .failed || item.state == .sending ? "exclamationmark.circle" : "checkmark.circle").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.headline)
                            Text(item.state.rawValue + " · " + item.date.formatted()).font(.caption).foregroundStyle(.secondary)
                            Text(item.detail).font(.callout).textSelection(.enabled)
                        }
                        Spacer()
                        if let file = item.file {
                            Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Image(systemName: "folder") }.help("Show prepared file in Finder")
                        }
                    }.padding(.vertical, 5)
                }.frame(height: 300)
                let latest = Dictionary(grouping: items, by: \.trackID).compactMapValues { $0.first }
                let failed = Set(latest.values.filter { $0.state == .failed }.map(\.trackID))
                    .intersection(model.project.tracks.map(\.id))
                if !failed.isEmpty { Button("Select failed tracks for review") {
                    model.scope = .all; model.search = ""; model.selection = failed; dismiss()
                } }
            }
            closeRow
        }
    }
    var closeRow: some View { HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) } }
}
