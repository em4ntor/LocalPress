import Foundation
import AVFoundation
import LocalPressCore

// MARK: - Formatting

func timeLabel(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

func durationLabel(_ seconds: Double) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : [.minute]
    formatter.unitsStyle = .full
    return formatter.string(from: seconds) ?? timeLabel(seconds)
}

func quantity(_ count: Int, _ noun: String) -> String { "\(count) " + noun + (count == 1 ? "" : "s") }

extension String { var orDash: String { isEmpty ? "—" : self } }

extension ReleaseKind {
    var plural: String {
        switch self {
        case .ep: return "EPs"
        case .live: return "Live Recordings"
        case .custom: return "Collections"
        default: return rawValue + "s"
        }
    }
    var symbol: String {
        switch self {
        case .single: return "music.note"
        case .album: return "opticaldisc"
        case .ep: return "square.2.layers.3d"
        case .mixtape: return "hifispeaker"
        case .compilation, .custom: return "square.stack"
        case .live: return "music.mic"
        }
    }
}

extension Field {
    /// Compact labels for the inspector's two-column form. `label` stays the descriptive name.
    var shortLabel: String {
        switch self {
        case .albumArtist: return "Album Artist"
        case .date: return "Year"
        case .track: return "Track"
        case .disc: return "Disc"
        case .featured: return "Featuring"
        case .comments: return "Comments"
        case .compilation: return "Compilation"
        case .sortTitle: return "Sort Title"
        case .sortArtist: return "Sort Artist"
        case .sortAlbum: return "Sort Album"
        default: return label
        }
    }
    var hint: String {
        switch self {
        case .track: return "1/12"
        case .disc: return "1/2"
        case .date: return "2024"
        case .compilation: return "0 or 1"
        case .bpm: return "120"
        default: return ""
        }
    }
    var multiline: Bool { self == .lyrics || self == .comments }
}

// MARK: - Preview player

@MainActor final class PreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var track: Track?
    @Published var playing = false
    @Published var position = 0.0
    @Published var volume: Double = UserDefaults.standard.object(forKey: "previewVolume") as? Double ?? 0.8 {
        didSet { audio?.volume = Float(volume); UserDefaults.standard.set(volume, forKey: "previewVolume") }
    }
    @Published var failure: String?
    private var audio: AVAudioPlayer?
    private var timer: Timer?
    var duration: Double { audio?.duration ?? track?.duration ?? 0 }

    func isPlaying(_ track: Track) -> Bool { playing && self.track?.id == track.id }

    func toggle(_ next: Track) {
        do {
            if track?.id != next.id {
                stop(); audio = try AVAudioPlayer(contentsOf: next.source); audio?.delegate = self
                audio?.volume = Float(volume); track = next
            }
            if playing { audio?.pause(); pauseTimer() }
            else {
                guard audio?.play() == true else { throw PressError("Audio preview could not start.") }
                playing = true
                timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.position = self?.audio?.currentTime ?? 0 }
                }
            }
        } catch { stop(); failure = error.localizedDescription }
    }
    func seek(_ value: Double) { audio?.currentTime = value; position = value }
    func stop() { audio?.stop(); pauseTimer(); audio = nil; track = nil; position = 0 }
    private func pauseTimer() { playing = false; timer?.invalidate(); timer = nil }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in guard self.audio === player else { return }; self.pauseTimer(); self.seek(0) }
    }
}

// MARK: - Delivery review

struct ReviewIssue: Identifiable {
    let title: String
    let tracks: Set<UUID>
    var id: String { title }
    var symbol: String {
        switch title {
        case "Missing artwork": return "photo"
        case "Missing album artist": return "person.crop.square"
        default: return "number"
        }
    }
}

extension Project {
    func reviewIssues(for delivery: [Track]) -> [ReviewIssue] {
        let selected = Set(delivery.map(\.id))
        var issues = [ReviewIssue]()
        func issue(_ title: String, _ candidates: [Track]) {
            let ids = Set(candidates.map(\.id)).intersection(selected)
            if !ids.isEmpty { issues.append(ReviewIssue(title: title, tracks: ids)) }
        }
        issue("Missing artwork", delivery.filter { cover(for: $0) == nil })
        issue("Missing album artist", delivery.filter { value(.albumArtist, for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        func parts(_ field: Field, _ track: Track) -> [Int] {
            value(field, for: track).split(separator: "/").compactMap { Int($0) }
        }
        let groups = Dictionary(grouping: tracks) { t in
            if let release = t.releaseID { return release.uuidString }
            let album = value(.album, for: t)
            return album.isEmpty ? t.id.uuidString : album + "\u{0}" + value(.albumArtist, for: t)
        }
        var repeats = [Track](), discs = [Track]()
        for group in groups.values where group.contains(where: { selected.contains($0.id) }) {
            var positions = [String: [Track]]()
            let totals = Set(group.compactMap { parts(.disc, $0).dropFirst().first })
            let numbered = group.contains { !parts(.disc, $0).isEmpty }
            for t in group {
                let disc = parts(.disc, t)
                if totals.count > 1 || (numbered && disc.isEmpty) || (disc.first ?? 1) > (totals.max() ?? Int.max) {
                    discs.append(t)
                }
                if let n = parts(.track, t).first {
                    positions["\(disc.first ?? 1)/\(n)", default: []].append(t)
                }
            }
            repeats += positions.values.filter { $0.count > 1 }.flatMap { $0 }
        }
        issue("Repeated track number on the same disc", repeats)
        issue("Inconsistent disc numbering", discs)
        return issues
    }
}

// MARK: - Filename tags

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

// MARK: - MusicBrainz lookup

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

    /// Waits between attempts when MusicBrainz is throttling (about 11 seconds in all).
    static let retryDelays: [Double] = [1, 2, 3, 5]

    static func fetch(_ url: URL, onRetry: (@MainActor (Int) -> Void)? = nil) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        request.setValue(userAgent(version: version, homepage: Bundle.main.infoDictionary?["LocalPressHomepage"] as? String),
                         forHTTPHeaderField: "User-Agent")
        // MusicBrainz answers 503 with Retry-After when it is busy or rate limiting; wait and try again.
        for attempt in 0...retryDelays.count {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return data }
            guard status == 503 || status == 429, attempt < retryDelays.count else { throw PressError(message(for: status)) }
            let asked = Double((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0
            await onRetry?(attempt + 1)
            try await Task.sleep(for: .seconds(min(8, max(retryDelays[attempt], asked))))
        }
        throw PressError(message(for: 503))
    }

    /// MusicBrainz asks clients to identify themselves with a way to contact the maintainer.
    static func userAgent(version: String, homepage: String?) -> String {
        guard let homepage, !homepage.isEmpty else { return "LocalPress/\(version) (macOS music metadata editor)" }
        return "LocalPress/\(version) ( \(homepage) )"
    }

    static func message(for status: Int) -> String {
        switch status {
        case 503, 429: return "MusicBrainz is busy right now. Wait a moment and search again."
        case 404: return "MusicBrainz couldn’t find that item."
        case 500...599: return "MusicBrainz is having problems (error \(status)). Try again later."
        default: return "MusicBrainz returned an unexpected response (error \(status))."
        }
    }
}

// MARK: - Existing Music library entries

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
