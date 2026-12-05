import Foundation

public enum Field: String, CaseIterable, Identifiable, Codable, Sendable {
    case title = "TITLE", artist = "ARTIST", album = "ALBUM", albumArtist = "ALBUMARTIST"
    case genre = "GENRE", date = "DATE", track = "TRACKNUMBER", disc = "DISCNUMBER"
    case composer = "COMPOSER", producer = "PRODUCER", featured = "FEATUREDARTISTS"
    case comments = "COMMENT", lyrics = "LYRICS", compilation = "COMPILATION", bpm = "BPM"
    case copyright = "COPYRIGHT", sortTitle = "TITLESORT", sortArtist = "ARTISTSORT", sortAlbum = "ALBUMSORT"
    public var id: Self { self }
    public var label: String {
        switch self {
        case .title: return "Title"
        case .albumArtist: return "Album artist"
        case .date: return "Release year or date"
        case .track: return "Track number / total"
        case .disc: return "Disc number / total"
        case .featured: return "Featured artists"
        case .sortTitle: return "Sort title"
        case .sortArtist: return "Sort artist"
        case .sortAlbum: return "Sort album"
        case .compilation: return "Compilation (0 or 1)"
        case .bpm: return "BPM"
        default: return String(describing: self).capitalized
        }
    }
    public static let essential: [Field] = [.title, .artist, .album, .albumArtist, .genre, .date]
    public var isMusicCustom: Bool { self == .featured || self == .producer }
}

public enum ReleaseKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case single = "Single", album = "Album", ep = "EP", mixtape = "Mixtape"
    case compilation = "Compilation", live = "Live recording", custom = "Collection"
    public var id: Self { self }
}

public struct Track: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var source: URL
    public var digest: String
    public var duration: Double
    public var bytes: Int64
    public var original: [String: String]
    public var edits: [String: String] = [:]
    public var dateAdded: Date? = Date()
    public var sourceUploader: String?
    public var originalCover: String?
    // nil inherits, an empty string explicitly clears the image.
    public var coverOverride: String?
    public var releaseID: UUID?
    public var format: String { source.pathExtension.uppercased() }
    public init(source: URL, digest: String, duration: Double, bytes: Int64,
                original: [String: String], originalCover: String? = nil) {
        self.source = source
        self.digest = digest
        self.duration = duration
        self.bytes = bytes
        self.original = original
        self.originalCover = originalCover
    }
}

public struct Release: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var kind: ReleaseKind
    public var shared: [String: String] = [:]
    public var cover: String?
    public var defaultsInitialized: Bool?
    public init(name: String, kind: ReleaseKind) { self.name = name; self.kind = kind }
}

public struct Project: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    public var tracks: [Track] = []
    public var releases: [Release] = []
    public init(name: String) { self.name = name }
    public func release(for track: Track) -> Release? {
        guard let id = track.releaseID else { return nil }
        return releases.first { $0.id == id }
    }
    public func value(_ field: Field, for track: Track) -> String {
        track.edits[field.rawValue] ?? release(for: track)?.shared[field.rawValue] ?? track.original[field.rawValue] ?? ""
    }
    public func title(_ track: Track) -> String {
        let value = value(.title, for: track)
        return value.isEmpty ? track.source.deletingPathExtension().lastPathComponent : value
    }
    public func cover(for track: Track) -> String? {
        let key = track.coverOverride ?? release(for: track)?.cover ?? track.originalCover
        return key == "" ? nil : key
    }
    // Seed collection defaults once. Subsequent track edits, including explicitly
    // clearing a value, belong only to that track.
    public mutating func initializeDefaults(for id: UUID, from members: [Track],
                                            includeAlbum: Bool = true, includeCover: Bool = true) {
        guard let i = releases.firstIndex(where: { $0.id == id }),
              releases[i].defaultsInitialized != true else { return }
        var collection = releases[i]
        let fields: [Field] = [.artist, .albumArtist, .genre, .date, .copyright] + (includeAlbum ? [.album] : [])
        for field in fields where collection.shared[field.rawValue] == nil {
            let values = Set(members.map { value(field, for: $0) }.filter { !$0.isEmpty })
            if values.count == 1 { collection.shared[field.rawValue] = values.first }
        }
        if includeCover && collection.cover == nil {
            collection.cover = members.lazy.compactMap { [self] in cover(for: $0) }.first
        }
        collection.defaultsInitialized = true
        releases[i] = collection
    }

    public mutating func initializeSavedCollections() {
        let groups = Dictionary(grouping: tracks, by: \.releaseID)
        for collection in releases where collection.defaultsInitialized != true {
            // Old workspaces have no provenance for track overrides. Keep them
            // intact and infer missing defaults from embedded source tags only.
            let originals = (groups[collection.id] ?? []).map { member in
                var source = member
                source.edits = [:]
                source.coverOverride = nil
                return source
            }
            initializeDefaults(for: collection.id, from: originals)
        }
    }

    public mutating func addTracks(_ ids: Set<UUID>, to release: Release, applyAlbum: Bool = true,
                                   applyArtist: Bool = true, applyCover: Bool = true) {
        guard !ids.isEmpty, releases.contains(where: { $0.id == release.id }) else { return }
        initializeDefaults(for: release.id, from: tracks.filter { $0.releaseID == release.id })
        for i in tracks.indices where ids.contains(tracks[i].id) {
            let before = tracks[i]
            if !applyAlbum { tracks[i].edits[Field.album.rawValue] = value(.album, for: before) }
            if !applyArtist { tracks[i].edits[Field.albumArtist.rawValue] = value(.albumArtist, for: before) }
            if !applyCover { tracks[i].coverOverride = cover(for: before) ?? "" }
            tracks[i].releaseID = release.id
        }
        pruneReleases()
    }

    public mutating func pruneReleases() {
        let used = Set(tracks.compactMap(\.releaseID))
        releases.removeAll { !used.contains($0.id) }
    }
    public mutating func number(_ selected: Set<UUID>) {
        let indices = tracks.indices.filter { selected.contains(tracks[$0].id) }
        let discs = Dictionary(grouping: indices) { value(.disc, for: tracks[$0]).components(separatedBy: "/")[0] }
        for group in discs.values {
            for (index, position) in group.enumerated() {
                tracks[position].edits[Field.track.rawValue] = "\(index + 1)/\(group.count)"
            }
        }
    }
    public func patch(for track: Track) -> [String: String] {
        let changed = (release(for: track)?.shared ?? [:]).merging(track.edits) { _, local in local }
        return changed.filter { (track.original[$0.key] ?? "") != $0.value }
    }
}

public struct Library: Codable, Sendable {
    public var projects: [Project]
    public var current: UUID
    public init() {
        let project = Project(name: "My workspace")
        projects = [project]
        current = project.id
    }
}

public struct PressError: LocalizedError {
    public var errorDescription: String? { message }
    private let message: String
    public init(_ message: String) { self.message = message }
}
