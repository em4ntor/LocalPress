import SwiftUI
import LocalPressCore

enum FilenamePattern: String, CaseIterable {
    case numberedArtist = "01 - Artist - Title", artist = "Artist - Title", numbered = "01 - Title", title = "Title"
    func tags(_ url: URL) -> [String: String]? {
        let stem = url.deletingPathExtension().lastPathComponent
        var parts = stem.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespaces) }
        var tags: [String: String] = [:]
        if self == .numberedArtist || self == .numbered {
            guard parts.count >= 2, let n = Int(parts.removeFirst()), n > 0 else { return nil }
            tags["TRACKNUMBER"] = String(n)
        }
        if self == .artist || self == .numberedArtist {
            guard parts.count >= 2, !parts[0].isEmpty else { return nil }
            tags["ARTIST"] = parts.removeFirst()
        }
        let title = parts.joined(separator: " - ")
        guard !title.isEmpty else { return nil }
        tags["TITLE"] = title
        return tags
    }
}

struct FilenameTagsView: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @AppStorage("filenameTagPattern") var pattern = FilenamePattern.numberedArtist
    var body: some View {
        Text("Tags from filenames").font(.title2.bold())
        Picker("Filename pattern", selection: $pattern) { ForEach(FilenamePattern.allCases, id: \.self) { Text($0.rawValue) } }
        let rows = model.selected
        let patches = rows.compactMap { track in pattern.tags(track.source).map { (track.id, $0) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows) { t in
                    Text(t.source.lastPathComponent).font(.headline)
                    if let tags = pattern.tags(t.source) {
                        ForEach([Field.track, .artist, .title]) { field in
                            if let value = tags[field.rawValue] {
                                Text(field.label + "  ·  " + model.project.value(field, for: t).orDash + " → " + value)
                            }
                        }
                    } else { Text("Pattern does not match").foregroundStyle(.secondary) }
                    Divider()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 280)
        HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Apply to " + quantity(patches.count, "track")) {
            let values = Dictionary(uniqueKeysWithValues: patches)
            model.edit { project in
                for i in project.tracks.indices {
                    if let patch = values[project.tracks[i].id] { project.tracks[i].edits.merge(patch) { _, new in new } }
                }
            }
            dismiss()
        }.disabled(patches.isEmpty) }
    }
}

struct CatalogHit: Identifiable {
    let id: String
    let tags: [String: String]
    let releaseID: UUID?
    let country: String
}

enum RecordingCatalog {
    static func hits(_ data: Data) throws -> [CatalogHit] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recordings = root["recordings"] as? [[String: Any]] else { throw PressError("Unexpected catalog response.") }
        func artist(_ json: [String: Any]) -> String {
            (json["artist-credit"] as? [[String: Any]] ?? []).map {
                let name = $0["name"] as? String ?? ($0["artist"] as? [String: Any])?["name"] as? String ?? ""
                return name + ($0["joinphrase"] as? String ?? "")
            }.joined()
        }
        var rows = [CatalogHit]()
        for record in recordings {
            guard let title = record["title"] as? String, let id = record["id"] as? String else { continue }
            let releases = record["releases"] as? [[String: Any]] ?? []
            for release in releases.isEmpty ? [[:]] : releases {
                let rid = (release["id"] as? String).flatMap(UUID.init(uuidString:))
                var tags = ["TITLE": title, "ARTIST": artist(record), "ALBUMARTIST": artist(release)]
                tags["ALBUM"] = release["title"] as? String
                tags["DATE"] = release["date"] as? String
                rows.append(CatalogHit(id: id + (rid?.uuidString ?? ""), tags: tags.filter { !$0.value.isEmpty },
                                       releaseID: rid, country: release["country"] as? String ?? ""))
            }
        }
        var seen = Set<String>()
        return rows.filter { seen.insert($0.id).inserted }
    }

    static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("LocalPress/0.6.0 (macOS music metadata editor)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw PressError("The service returned HTTP " + String((response as? HTTPURLResponse)?.statusCode ?? 0) + ".")
        }
        return data
    }
}

struct CatalogView: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let track: Track
    @State var title: String
    @State var artist: String
    @State private var hits = [CatalogHit]()
    @State private var selected: String?
    @State private var message = ""
    @State private var busy = false
    @State private var art = false
    var body: some View {
        Text("Look up metadata").font(.title2.bold())
        HStack { TextField("Recording title", text: $title); ClearSearchButton(text: $title) }
        HStack { TextField("Recording artist", text: $artist); ClearSearchButton(text: $artist) }
        Button("Search MusicBrainz") { Task { await search() } }.disabled(title.isEmpty || busy)
        List(hits, selection: $selected) { hit in
            VStack(alignment: .leading) {
                Text([hit.tags["ARTIST"], hit.tags["TITLE"]].compactMap { $0 }.joined(separator: " — "))
                Text([hit.tags["ALBUM"], hit.tags["ALBUMARTIST"], hit.tags["DATE"], hit.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption)
            }.tag(hit.id)
        }.frame(height: 190)
        Toggle("Include front cover from Cover Art Archive", isOn: $art)
        if busy { ProgressView().controlSize(.small) }
        if !message.isEmpty { Text(message).font(.callout) }
        HStack { Spacer(); Button("Close") { dismiss() }.disabled(busy); Button("Apply selected metadata") {
            if let hit = hits.first(where: { $0.id == selected }) { Task { await apply(hit) } }
        }.disabled(selected == nil || busy) }
        .interactiveDismissDisabled(busy)
    }
    private func search() async {
        busy = true; defer { busy = false }; hits = []; selected = nil; message = ""
        func quote(_ value: String) -> String {
            "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var url = URLComponents(string: "https://musicbrainz.org/ws/2/recording/")!
        let query = "recording:" + quote(title) + (artist.isEmpty ? "" : " AND artist:" + quote(artist))
        url.queryItems = [.init(name: "query", value: query), .init(name: "fmt", value: "json"), .init(name: "limit", value: "12")]
        do {
            hits = try RecordingCatalog.hits(await RecordingCatalog.fetch(url.url!))
            if hits.isEmpty { message = "No matches. Try another title or artist." }
        } catch { message = error.localizedDescription }
    }
    private func apply(_ hit: CatalogHit) async {
        busy = true; defer { busy = false }
        do {
            var key: String?
            if art {
                guard let id = hit.releaseID else { throw PressError("This match has no release cover. Uncheck artwork to apply its tags.") }
                let url = URL(string: "https://coverartarchive.org/release/" + id.uuidString.lowercased() + "/front-500")!
                key = try model.media.storeImage(await RecordingCatalog.fetch(url))
            }
            model.edit { p in
                guard let i = p.tracks.firstIndex(where: { $0.id == track.id }) else { return }
                p.tracks[i].edits.merge(hit.tags) { _, value in value }
                if let key { p.tracks[i].coverOverride = key }
            }
            dismiss()
        } catch { message = error.localizedDescription + " You can apply just the metadata by unchecking artwork." }
    }
}
