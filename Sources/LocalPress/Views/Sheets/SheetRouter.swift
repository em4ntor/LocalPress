import SwiftUI
import LocalPressCore

struct SheetRouter: View {
    @EnvironmentObject var model: Workspace
    let sheet: Sheet

    var body: some View {
        switch sheet {
        case .project, .group, .editRelease: NameSheet(kind: sheet)
        case .filenameTags: FilenameTagsSheet()
        case .musicLibrary: MusicLibrarySheet(query: model.selected.first.map(model.project.title) ?? "")
        case .catalog:
            if let track = model.selected.first {
                CatalogSheet(track: track, title: model.project.title(track), artist: model.project.value(.artist, for: track))
            } else { MissingSelection() }
        case .assignment:
            if let release = model.assignmentRelease { AssignmentSheet(release: release) } else { MissingSelection() }
        case .folderRelease: FolderReleaseSheet(project: model.project, tracks: model.selected, folder: model.folderName)
        case .artwork:
            if let url = model.artworkURL { ArtworkEditor(url: url) } else { MissingSelection() }
        case .compare: DuplicateComparison(tracks: model.selected)
        case .delivery: DeliverySheet()
        case .history: HistorySheet()
        case .report: ReportSheet()
        }
    }
}

private struct MissingSelection: View {
    @Environment(\.dismiss) var dismiss
    var body: some View {
        SheetScaffold(title: "Nothing Selected", width: 360) {
            Text("Select a track and try again.").foregroundStyle(.secondary).padding(20)
        } footer: {
            Spacer(); Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }
}

/// New project, create collection and edit collection share one compact form.
struct NameSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let kind: Sheet
    @State private var name = ""
    @State private var type = ReleaseKind.album
    @State private var setAlbum = true
    @State private var numberTracks = true

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var title: String {
        switch kind {
        case .project: return "New Project"
        case .editRelease: return "Edit Collection"
        default: return "New Collection"
        }
    }
    private var subtitle: String {
        switch kind {
        case .project: return "Projects keep their own tracks, collections and history."
        case .editRelease: return model.activeRelease.map { quantity(model.members(of: $0).count, "track") } ?? ""
        default: return quantity(model.selection.count, "selected track")
        }
    }

    var body: some View {
        SheetScaffold(title: title, subtitle: subtitle,
                      symbol: kind == .project ? "folder.badge.plus" : "rectangle.stack.badge.plus", width: 440) {
            Form {
                TextField("Name", text: $name, prompt: Text(kind == .project ? "Project name" : "Collection name"))
                if kind != .project {
                    Picker("Type", selection: $type) {
                        ForEach(ReleaseKind.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    Toggle("Use name as the shared album tag", isOn: $setAlbum)
                    if kind == .group {
                        Toggle("Number tracks in workspace order", isOn: $numberTracks)
                    }
                }
            }
            .sheetForm(height: Self.formHeight(rows: kind == .project ? 1 : kind == .group ? 4 : 3))
        } footer: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button(kind == .editRelease ? "Save" : "Create") { commit(); dismiss() }
                .keyboardShortcut(.defaultAction)
                .disabled(clean.isEmpty)
        }
        .onAppear {
            if kind == .editRelease, let r = model.activeRelease { name = r.name; type = r.kind }
            else if kind == .group {
                name = model.selected.first.map { model.project.value(.album, for: $0) } ?? ""
                type = model.selection.count == 1 ? .single : .album
            }
        }
    }

    private func commit() {
        switch kind {
        case .project: model.newProject(clean)
        case .group: model.group(name: clean, kind: type, setAlbum: setAlbum, numberTracks: numberTracks)
        default:
            guard let id = model.activeRelease?.id else { return }
            let clean = clean, type = type, setAlbum = setAlbum
            model.edit { p in
                guard let i = p.releases.firstIndex(where: { $0.id == id }) else { return }
                p.releases[i].name = clean; p.releases[i].kind = type
                if setAlbum { p.releases[i].shared["ALBUM"] = clean }
            }
        }
    }
}

struct ReportSheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    var body: some View {
        SheetScaffold(title: "Workspace Report", subtitle: quantity(model.issues.count, "message"),
                      symbol: "exclamationmark.triangle", width: 520) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(model.issues.indices, id: \.self) { i in
                        Text(model.issues[i]).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        if i < model.issues.count - 1 { Divider() }
                    }
                }
                .padding(14)
            }
            .frame(maxHeight: 300)
            .fixedSize(horizontal: false, vertical: true)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 20).padding(.vertical, 10)
        } footer: {
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.issues.joined(separator: "\n"), forType: .string)
            }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }
}
