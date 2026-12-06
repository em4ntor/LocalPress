import SwiftUI
import AppKit
import LocalPressCore
import UniformTypeIdentifiers

enum Scope: Hashable {
    case all, unsorted, duplicates, kind(ReleaseKind), release(UUID)
}
enum Sheet: String, Identifiable {
    case group, project, delivery, history, report, editRelease, assignment, folderRelease, artwork, compare, filenameTags, catalog, musicLibrary
    var id: Self { self }
}
enum Destination: String, CaseIterable {
    case music = "Apple Music", spotify = "Spotify", folder = "Folder", both = "Folder and Music"
    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .spotify: return "headphones"
        case .folder: return "folder"
        case .both: return "square.and.arrow.down.on.square"
        }
    }
    var toMusic: Bool { self == .music || self == .both }
    /// Shown while a Send or Export runs.
    var progressLabel: String {
        switch self {
        case .music, .both: return "Sending to Music"
        case .spotify: return "Sending to Spotify"
        case .folder: return "Exporting"
        }
    }

    /// The folder Spotify is told to watch under Settings › Local Files.
    static var spotifyFolder: URL {
        get { UserDefaults.standard.string(forKey: "spotifyFolder").map { URL(fileURLWithPath: $0, isDirectory: true) } ?? SpotifyDelivery.defaultFolder }
        set { UserDefaults.standard.set(newValue.path, forKey: "spotifyFolder") }
    }
    /// The FFmpeg binary inside the bundled converter engine.
    static var ffmpeg: URL? {
        guard let binaries = Bundle.main.resourceURL?.appendingPathComponent("MediaPress/packages/imageio_ffmpeg/binaries"),
              let names = try? FileManager.default.contentsOfDirectory(atPath: binaries.path) else { return nil }
        return names.filter { $0.hasPrefix("ffmpeg-") }.sorted().first.map { binaries.appendingPathComponent($0) }
    }
}
enum TrackSort: String, CaseIterable {
    case workspace = "Workspace Order"
    case newest = "Date Added · Newest First"
    case oldest = "Date Added · Oldest First"
    case alphabetical = "Title · A to Z"
    case reverseAlphabetical = "Title · Z to A"
    case shortest = "Length · Shortest First"
    case longest = "Length · Longest First"
}

@MainActor
final class Workspace: ObservableObject {
    @Published var library = Library()
    @Published var scope = Scope.all { didSet { selection.removeAll() } }
    @Published var conversionFiles = [URL]()
    @Published var conversionPage: ConversionPage?
    @Published var selection = Set<UUID>()
    @Published var search = "" { didSet { selection.formIntersection(visible.map(\.id)) } }
    var assignmentRelease: Release?
    var folderName = ""
    var artworkURL: URL?
    @Published var sheet: Sheet?
    @Published var status = "Opening workspace…"
    @Published var busy = true
    @Published var issues: [String] = []
    @Published var receipts: [Receipt] = []
    @Published var inspector = true
    @Published var destination = Destination.music
    @Published var duplicateIDs = Set<UUID>()
    @Published var sharedScope = false
    @Published var sort = TrackSort.workspace
    @Published var grid = UserDefaults.standard.object(forKey: "artworkView") as? Bool ?? true {
        didSet { UserDefaults.standard.set(grid, forKey: "artworkView") }
    }
    @Published var searchFocus = 0
    /// A running Send or Export. The window stays usable; it works from a snapshot of the tracks.
    @Published var export: ExportProgress?
    lazy var conversions = ConversionQueue(model: self)
    let media: MediaStore
    private let io = DispatchQueue(label: "localpress.workspace", qos: .utility)
    private var undoStack: [Library] = []
    private var redoStack: [Library] = []
    private var loaded = false
    private var pendingSave: DispatchWorkItem?
    private var index: Int { library.projects.firstIndex { $0.id == library.current } ?? 0 }
    var project: Project { library.projects[index] }
    var selected: [Track] { project.tracks.filter { selection.contains($0.id) } }
    var targets: [Track] { selection.isEmpty ? visible : selected }
    var activeRelease: Release? {
        if case let .release(id) = scope { return project.releases.first { $0.id == id } }
        return nil
    }
    var editingRelease: Bool { sharedScope && activeRelease != nil }
    var heading: String {
        switch scope {
        case .all: return "All Tracks"
        case .duplicates: return "Possible Duplicates"
        case .unsorted: return "Ungrouped"
        case .kind(let kind): return kind.plural
        case .release: return activeRelease?.name ?? "Collection"
        }
    }
    var subtitle: String {
        let tracks = visible
        let collections = Set(tracks.compactMap(\.releaseID)).count
        let seconds = tracks.reduce(0) { $0 + $1.duration }
        var parts = [quantity(tracks.count, "track")]
        if collections > 0 { parts.append(quantity(collections, "collection")) }
        if seconds >= 60 { parts.append(durationLabel(seconds)) }
        return parts.joined(separator: " · ")
    }
    var ungroupedCount: Int { project.tracks.filter { $0.releaseID == nil }.count }
    func members(of release: Release) -> [Track] { project.tracks.filter { $0.releaseID == release.id } }
    var visible: [Track] {
        let p = project
        let releaseIDs: Set<UUID>
        if case let .kind(kind) = scope { releaseIDs = Set(p.releases.filter { $0.kind == kind }.map(\.id)) }
        else { releaseIDs = [] }
        let matches = p.tracks.filter { track in
            switch scope {
            case .unsorted where track.releaseID != nil: return false
            case .duplicates where !duplicateIDs.contains(track.id): return false
            case .release(let id) where track.releaseID != id: return false
            case .kind where !releaseIDs.contains(track.releaseID ?? track.id): return false
            default: break
            }
            return search.isEmpty || [p.title(track), p.value(.artist, for: track), p.value(.album, for: track), track.source.lastPathComponent]
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
        guard sort != .workspace else { return matches }
        return matches.sorted { left, right in
            switch sort {
            case .workspace: return false
            case .oldest, .newest:
                let a = left.dateAdded ?? .distantPast
                let b = right.dateAdded ?? .distantPast
                return sort == .oldest ? a < b : a > b
            case .alphabetical, .reverseAlphabetical:
                let order = p.title(left).localizedStandardCompare(p.title(right))
                return order == (sort == .alphabetical ? .orderedAscending : .orderedDescending)
            case .shortest, .longest:
                return sort == .shortest ? left.duration < right.duration : left.duration > right.duration
            }
        }
    }
    var canUndo: Bool { !undoStack.isEmpty && !busy }
    var canRedo: Bool { !redoStack.isEmpty && !busy }
    init(root: URL? = nil) {
        let folder = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalPress", isDirectory: true)
        media = MediaStore(root: folder)
    }
    func load() async {
        guard !loaded else { return }
        loaded = true
        let store = media
        do {
            let result = try await Task.detached {
                let url = store.root.appendingPathComponent("workspace.json")
                var model = try FileManager.default.fileExists(atPath: url.path)
                    ? JSONDecoder().decode(Library.self, from: Data(contentsOf: url)) : Library()
                guard !model.projects.isEmpty else { throw PressError("Workspace contains no projects.") }
                for i in model.projects.indices { model.projects[i].initializeSavedCollections() }
                return try (model, store.history())
            }.value
            library = result.0
            receipts = result.1
            busy = false
            status = "Workspace ready"
            conversions.resume()
            rebuildDuplicates()
        } catch {
            issues = ["Could not open the saved workspace. Your files are in \(media.root.path).", error.localizedDescription]
            status = "Workspace could not be opened"
            sheet = .report
        }
    }
    func save(immediately: Bool = false) {
        let value = library, root = media.root
        pendingSave?.cancel()
        let write = DispatchWorkItem {
            do {
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                try JSONEncoder().encode(value).write(to: root.appendingPathComponent("workspace.json"), options: .atomic)
            } catch {
                Task { @MainActor in self.report(["Could not save workspace: " + error.localizedDescription]) }
            }
        }
        pendingSave = write
        if immediately { io.async(execute: write) }
        else { io.asyncAfter(deadline: .now() + 0.25, execute: write) }
    }
    func flush() {
        guard pendingSave != nil else { return }
        save(immediately: true)
        io.sync {}
    }
    func rebuildDuplicates() {
        let p = project
        var seen = [String: UUID](), flagged = Set<UUID>()
        for track in p.tracks {
            var keys = ["hash:" + track.digest, "path:" + track.source.path]
            let artist = p.value(.artist, for: track), title = p.value(.title, for: track)
            if !artist.isEmpty && !title.isEmpty {
                keys.append("tags:" + artist.lowercased() + "\u{0}" + title.lowercased())
            }
            for key in keys {
                if let previous = seen[key] { flagged.insert(previous); flagged.insert(track.id) }
                else { seen[key] = track.id }
            }
        }
        duplicateIDs = flagged
    }
    /// The window's undo manager. Workspace changes register here so the standard Edit menu
    /// undoes typing while a field is being edited, and workspace changes otherwise.
    weak var undoManager: UndoManager? {
        didSet { undoManager?.levelsOfUndo = Self.undoLimit }
    }
    private static let undoLimit = 40
    private func checkpoint() {
        undoStack.append(library)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        registerSystemUndo()
    }
    private func registerSystemUndo() {
        guard let manager = undoManager else { return }
        manager.registerUndo(withTarget: self) { workspace in
            // AppKit performs undo and redo on the main thread.
            MainActor.assumeIsolated {
                if workspace.undoManager?.isUndoing == true { workspace.stepBack() } else { workspace.stepForward() }
            }
        }
        manager.setActionName("Workspace Change")
    }
    func edit(_ action: (inout Project) -> Void) {
        checkpoint()
        let i = index
        action(&library.projects[i])
        normalize()
        save()
    }
    func undo() {
        if let manager = undoManager { if manager.canUndo { manager.undo() } } else if canUndo { stepBack() }
    }
    func redo() {
        if let manager = undoManager { if manager.canRedo { manager.redo() } } else if canRedo { stepForward() }
    }
    private func stepBack() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(library); library = previous; normalize(); save()
        registerSystemUndo()
    }
    private func stepForward() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(library); library = next; normalize(); save()
        registerSystemUndo()
    }
    private func normalize() {
        if case .release = scope, activeRelease == nil { scope = .all }
        rebuildDuplicates()
        selection.formIntersection(visible.map(\.id))
    }
    func switchProject(_ id: UUID) {
        library.current = id; scope = .all; search = ""; sharedScope = false; normalize(); save()
    }
    func newProject(_ name: String) {
        checkpoint()
        let project = Project(name: name)
        library.projects.append(project)
        switchProject(project.id)
    }
    func report(_ messages: [String]) { issues = messages; sheet = .report }
    func chooseFiles() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio, .movie, .folder]
        panel.prompt = "Add to workspace"
        if panel.runModal() == .OK { ingest(panel.urls) }
    }
    func ingest(_ urls: [URL]) {
        guard !busy, !urls.isEmpty else { return }
        busy = true; status = "Reading audio files…"
        let store = media
        Task {
            let result = await store.ingest(urls) { completed, total in
                await MainActor.run { self.status = "Reading \(completed) of \(total) files…" }
            }
            scope = .all; search = ""
            if !result.tracks.isEmpty {
                let added = Date()
                edit { project in
                    project.tracks += result.tracks.map { track in
                        var track = track
                        track.dateAdded = added
                        return track
                    }
                }
                selection = Set(result.tracks.map(\.id))
            }
            busy = false
            status = result.tracks.isEmpty ? "No supported tracks added" : "Added " + quantity(result.tracks.count, "track")
            if !result.conversionFiles.isEmpty {
                conversionFiles = result.conversionFiles
                conversionPage = .convert
                status = "Ready to convert " + quantity(result.conversionFiles.count, "file")
                if !result.issues.isEmpty { report(result.issues) }
            } else if urls.count == 1, let folder = urls.first,
               (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true, !result.tracks.isEmpty {
                folderName = folder.lastPathComponent
                issues = result.issues
                sheet = .folderRelease
            } else if !result.issues.isEmpty { report(result.issues) }
        }
    }

    @discardableResult func addConverted(_ file: URL, uploader: String?, projectID: UUID) async throws -> Track {
        let store = media
        var track = try await Task.detached { try store.inspect(file) }.value
        track.sourceUploader = uploader
        while busy { try await Task.sleep(for: .milliseconds(100)) }
        guard let i = library.projects.firstIndex(where: { $0.id == projectID }) else {
            throw PressError("The destination project no longer exists. The exported file is available in Finder.")
        }
        let existing = library.projects[i].tracks.first { $0.source == track.source && $0.digest == track.digest }
        if existing == nil {
            checkpoint()
            library.projects[i].tracks.append(track)
            save(immediately: true)
        }
        if projectID == library.current && sheet == nil {
            scope = .all
            search = ""
            sharedScope = false
            inspector = true
            rebuildDuplicates()
            selection = [existing?.id ?? track.id]
        }
        status = "Added " + file.lastPathComponent + " to " + library.projects[i].name
        return existing ?? track
    }

    func apply(_ patch: [String: String], shared: Bool) {
        apply(patch, shared: shared, ids: selection, release: activeRelease?.id)
    }
    /// Applies to captured targets, so a field committed after the selection changed edits what the user was editing.
    func apply(_ patch: [String: String], shared: Bool, ids: Set<UUID>, release: UUID?) {
        guard !patch.isEmpty else { return }
        edit { project in
            if shared, let i = project.releases.firstIndex(where: { $0.id == release }) {
                project.releases[i].shared.merge(patch) { _, new in new }
            } else {
                for i in project.tracks.indices where ids.contains(project.tracks[i].id) {
                    project.tracks[i].edits.merge(patch) { _, new in new }
                }
            }
        }
    }
    func setCover(_ key: String?, ids: Set<UUID>, release: UUID?) {
        edit { project in
            if let release, let i = project.releases.firstIndex(where: { $0.id == release }) { project.releases[i].cover = key }
            else {
                for i in project.tracks.indices where ids.contains(project.tracks[i].id) { project.tracks[i].coverOverride = key }
            }
        }
    }
    func importCover(_ url: URL) {
        artworkURL = url
        sheet = .artwork
    }
    func group(name: String, kind: ReleaseKind, setAlbum: Bool, numberTracks: Bool) {
        let ids = selection
        var release = Release(name: name, kind: kind)
        if setAlbum { release.shared["ALBUM"] = name }
        edit { p in
            p.releases.append(release)
            p.initializeDefaults(for: release.id, from: p.tracks.filter { ids.contains($0.id) }, includeAlbum: setAlbum)
            p.addTracks(ids, to: release)
            if numberTracks { p.number(ids) }
            p.pruneReleases()
        }
        scope = .release(release.id); selection = ids; sharedScope = true
    }
    func createImportedRelease(name: String, kind: ReleaseKind, artist: String, cover: String?, order: [UUID], number: Bool) {
        let ids = Set(order)
        let tracks = Dictionary(uniqueKeysWithValues: project.tracks.filter { ids.contains($0.id) }.map { ($0.id, $0) })
        guard !order.isEmpty, tracks.count == order.count else { return }
        var release = Release(name: name.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind)
        release.shared["ALBUM"] = release.name
        if !artist.isEmpty { release.shared["ALBUMARTIST"] = artist }
        release.cover = cover
        edit { p in
            let positions = p.tracks.indices.filter { ids.contains(p.tracks[$0].id) }
            for (index, track) in zip(positions, order.compactMap { tracks[$0] }) { p.tracks[index] = track }
            p.releases.append(release)
            p.initializeDefaults(for: release.id, from: order.compactMap { tracks[$0] }, includeCover: cover != nil)
            p.addTracks(ids, to: release)
            if number { p.number(ids) }
        }
        scope = .release(release.id); selection = ids; sharedScope = true
    }

    func keepDuplicate(_ kept: Track, comparing pair: [Track]) {
        guard pair.count == 2, pair.contains(where: { $0.id == kept.id }),
              let other = pair.first(where: { $0.id != kept.id }) else { return }
        edit { p in p.tracks.removeAll { $0.id == other.id }; p.pruneReleases() }
    }

    func addSelection(to release: Release, album: Bool, artist: Bool, cover: Bool) {
        let ids = selection
        guard !ids.isEmpty, project.releases.contains(where: { $0.id == release.id }) else { return }
        edit { $0.addTracks(ids, to: release, applyAlbum: album, applyArtist: artist, applyCover: cover) }
        scope = .release(release.id)
        search = ""
        sharedScope = false
        selection = ids
        status = "Added " + quantity(ids.count, "track") + " to " + release.name
    }

    func moveTo(_ release: UUID?) {
        let ids = selection
        edit { p in
            for i in p.tracks.indices where ids.contains(p.tracks[i].id) { p.tracks[i].releaseID = release }
            p.pruneReleases()
        }
    }
    func remove() {
        let ids = selection
        edit { p in p.tracks.removeAll { ids.contains($0.id) }; p.pruneReleases() }
    }
    /// Drag tracks onto a collection in the sidebar.
    func add(_ ids: Set<UUID>, to release: Release) {
        guard !ids.isEmpty, project.releases.contains(where: { $0.id == release.id }) else { return }
        edit { $0.addTracks(ids, to: release) }
        status = "Added " + quantity(ids.count, "track") + " to " + release.name
    }
    func open(_ release: Release, shared: Bool = true) {
        conversionPage = nil
        scope = .release(release.id)
        sharedScope = shared
    }
    func ungroup(_ release: Release) {
        let ids = Set(members(of: release).map(\.id))
        edit { p in
            for i in p.tracks.indices where ids.contains(p.tracks[i].id) { p.tracks[i].releaseID = nil }
            p.pruneReleases()
        }
    }
    func reveal(_ urls: [URL]) {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        if existing.isEmpty { report(["The file is no longer at its original location."]) }
        else { NSWorkspace.shared.activateFileViewerSelecting(existing) }
    }
    func number() { let ids = selection; edit { $0.number(ids) } }
    func shift(_ id: UUID, by offset: Int) {
        guard let t = project.tracks.first(where: { $0.id == id }) else { return }
        let peers = project.tracks.filter { $0.releaseID == t.releaseID }
        guard let old = peers.firstIndex(where: { $0.id == id }), peers.indices.contains(old + offset) else { return }
        let target = peers[old + offset].id
        edit { p in
            guard let a = p.tracks.firstIndex(where: { $0.id == id }), let b = p.tracks.firstIndex(where: { $0.id == target }) else { return }
            p.tracks.swapAt(a, b)
            if t.releaseID != nil { p.number(Set(peers.map(\.id))) }
        }
    }
    func reorder(_ id: UUID, before target: UUID) {
        guard id != target else { return }
        edit { p in
            guard let from = p.tracks.firstIndex(where: { $0.id == id }),
                  let to = p.tracks.firstIndex(where: { $0.id == target }),
                  p.tracks[from].releaseID == p.tracks[to].releaseID else { return }
            let track = p.tracks.remove(at: from)
            p.tracks.insert(track, at: to > from ? to - 1 : to)
            if let release = track.releaseID { p.number(Set(p.tracks.filter { $0.releaseID == release }.map(\.id))) }
        }
    }
    func relink(_ track: Track) {
        let panel = NSOpenPanel()
        panel.prompt = "Locate original"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let hash = try await Task.detached { try MediaStore.hash(url) }.value
                guard hash == track.digest else { throw PressError("The selected file differs from the original recording.") }
                edit { p in if let i = p.tracks.firstIndex(where: { $0.id == track.id }) { p.tracks[i].source = url } }
            } catch { report([error.localizedDescription]) }
        }
    }
    func cancelExport() {
        guard export != nil else { return }
        export?.cancelling = true
        status = "Stopping after the current track…"
    }

    func deliver(skip: Bool) {
        let tracks = targets, p = project, store = media, target = destination, toMusic = target.toMusic
        guard !busy, export == nil, !tracks.isEmpty else { return }
        var folder = store.prepared
        let ffmpeg = Destination.ffmpeg
        if target == .spotify {
            if ffmpeg == nil && tracks.contains(where: SpotifyDelivery.needsEncoding) {
                report(["The converter engine is missing, so AAC and Apple Lossless tracks can't be turned into MP3 for Spotify."])
                return
            }
            folder = Destination.spotifyFolder
        } else if target != .music {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true; panel.canChooseFiles = false
            panel.canCreateDirectories = true; panel.prompt = "Use folder"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            folder = url
        }
        let output = folder
        sheet = nil
        export = ExportProgress(completed: 0, total: tracks.count, current: "", destination: target)
        // Duplicates are skipped against earlier sends to the same place: Music imports, or files in the Spotify folder.
        var seen = Set(toMusic ? receipts.filter { $0.state == .imported }.map(\.digest)
                       : target == .spotify ? receipts.filter { $0.state == .prepared && $0.file?.deletingLastPathComponent().standardizedFileURL == output.standardizedFileURL && FileManager.default.fileExists(atPath: $0.file!.path) }.map(\.digest)
                       : [])
        Task {
            defer { export = nil }
            for (index, track) in tracks.enumerated() {
                if export?.cancelling == true {
                    status = "Export stopped after \(index) of \(tracks.count)"
                    if index > 0 && sheet == nil { sheet = .history }
                    return
                }
                export?.completed = index
                export?.current = p.title(track)
                status = "Preparing \(index + 1) of \(tracks.count) · \(p.title(track))"
                let duplicate = skip && seen.contains(track.digest)
                do {
                    let receipt = try await Task.detached {
                        if duplicate {
                            let item = Receipt(track: track, project: p, state: .skipped, detail: "Byte-identical source already delivered.")
                            try store.save(item); return item
                        }
                        if target == .spotify {
                            let encode = ffmpeg.map(SpotifyDelivery.encoder) ?? { _, _ in throw PressError("The MP3 encoder is missing.") }
                            return try store.deliverToSpotify(track, project: p, destination: output, encode: encode)
                        }
                        return try store.deliver(track, project: p, destination: output, toMusic: toMusic)
                    }.value
                    receipts.insert(receipt, at: 0)
                    if [.imported, .prepared].contains(receipt.state) { seen.insert(track.digest) }
                } catch {
                    status = "Delivery stopped"; report(["Could not record delivery history: " + error.localizedDescription]); return
                }
            }
            export?.completed = tracks.count
            status = "Export finished"
            if target == .spotify { openSpotify() }
            if sheet == nil { sheet = .history }
        }
    }
}

extension Workspace {
    /// Bring Spotify forward so it rescans its Local Files folders and the new songs appear.
    func openSpotify() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: SpotifyDelivery.bundleID) else {
            status = "Export finished · Spotify isn’t installed, so the MP3s are waiting in the Spotify folder"
            return
        }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct ExportProgress: Equatable {
    var completed: Int
    var total: Int
    var current: String
    var destination: Destination
    var toMusic: Bool { destination.toMusic }
    var cancelling = false
    var fraction: Double { total == 0 ? 0 : Double(completed) / Double(total) }
}
