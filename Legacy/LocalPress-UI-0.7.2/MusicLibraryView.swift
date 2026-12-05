import SwiftUI
import LocalPressCore

struct MusicEntry: Decodable, Identifiable {
    let id: String
    let tags: [String: String]
}

enum ExistingMusicLibrary {
    static func run(resource: String, arguments: [String]) async throws -> Data {
        guard let script = Bundle.main.resourceURL?.appendingPathComponent(resource) else { throw PressError("Music integration is unavailable.") }
        return try await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            let language = resource.hasSuffix(".js") ? "JavaScript" : "AppleScript"
            process.arguments = ["-l", language, script.path] + arguments
            process.standardOutput = pipe; process.standardError = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw PressError(String(decoding: data, as: UTF8.self)) }
            return data
        }.value
    }

    static func entries(_ args: [String: Any]) async throws -> [MusicEntry] {
        let input = try JSONSerialization.data(withJSONObject: args)
        let result = try await run(resource: "MusicLibrary.js", arguments: [String(decoding: input, as: UTF8.self)])
        return try JSONDecoder().decode([MusicEntry].self, from: result)
    }
}

struct MusicLibraryView: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @State var query: String
    @State private var entries = [MusicEntry]()
    @State private var selected: String?
    @State private var edits = [String: String]()
    @State private var cover = false
    @State private var message = ""
    @State private var busy = false
    private let fields: [Field] = [.title, .artist, .album, .albumArtist, .genre]
    var body: some View {
        Group {
        Text("Edit an existing Music entry").font(.title2.bold())
        HStack {
            TextField("Search your Music library by title", text: $query)
            ClearSearchButton(text: $query)
            Button("Search") { Task { await search() } }.disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        List(entries, selection: $selected) { e in
            Text([e.tags["TITLE"], e.tags["ARTIST"], e.tags["ALBUM"]].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).tag(e.id)
        }.frame(height: 105)
        .onChange(of: selected) { edits = entries.first { $0.id == selected }?.tags ?? [:]; cover = false }
        if let original = entries.first(where: { $0.id == selected }) {
            Grid(alignment: .leading) {
                GridRow { Text("Field"); Text("In Music"); Text("Proposed") }.font(.headline)
                ForEach(fields) { field in
                    GridRow {
                        Text(field.label)
                        Text((original.tags[field.rawValue] ?? "").orDash).lineLimit(1)
                        TextField(field.label, text: Binding(get: { edits[field.rawValue] ?? "" }, set: { edits[field.rawValue] = $0 }))
                    }
                }
            }
            if model.selected.count == 1, let track = model.selected.first {
                Button("Use selected LocalPress track’s tags") {
                    for field in fields { edits[field.rawValue] = model.project.value(field, for: track) }
                }
                if model.project.cover(for: track) != nil { Toggle("Replace Music artwork with the selected track’s cover", isOn: $cover) }
            }
            Button("Save changes to Music") { Task { await save(original) } }
                .disabled(edits == original.tags && !cover).buttonStyle(.borderedProminent)
        }
        if !message.isEmpty { Text(message).font(.caption).textSelection(.enabled) }
        }.disabled(busy)
        HStack { if busy { ProgressView().controlSize(.small) }; Spacer(); Button("Done") { dismiss() }.disabled(busy) }
            .interactiveDismissDisabled(busy)
    }
    private func search() async {
        guard !busy else { return }
        busy = true; defer { busy = false }; message = ""; selected = nil; entries = []
        do {
            entries = try await ExistingMusicLibrary.entries(["action": "search", "query": query])
            if entries.isEmpty { message = "No local file tracks matched." }
        } catch { message = error.localizedDescription }
    }
    private func save(_ original: MusicEntry) async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        let artwork = cover ? model.selected.first.flatMap { model.project.cover(for: $0) }.map(model.media.coverURL) : nil
        do {
            let result = try await ExistingMusicLibrary.entries(["action": "save", "id": original.id, "before": original.tags, "tags": edits])
            if let saved = result.first, let i = entries.firstIndex(where: { $0.id == saved.id }) {
                entries[i] = saved; edits = saved.tags
            }
            if let artwork {
                _ = try await ExistingMusicLibrary.run(resource: "MusicArtwork.applescript", arguments: [original.id, artwork.path, artwork.pathExtension.lowercased()])
            }
            cover = false; message = "Music confirmed the update."
        } catch { message = "Check the entry before retrying. " + error.localizedDescription }
    }
}
