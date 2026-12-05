import Foundation
import Testing
@testable import LocalPressCore

private func fixture(_ name: String) -> URL { Bundle.module.resourceURL!.appendingPathComponent("Fixtures/" + name) }
private func temporaryStore() -> MediaStore {
    MediaStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
}
private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jXioAAAAASUVORK5CYII=")!

@Test(arguments: ["silence.mp3", "empty_alac.m4a", "no-tags.m4a"])
func tagsArtworkAndPayloadRoundTrip(_ file: String) throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let input = fixture(file)
    var track = try store.inspect(input)
    let originalHash = track.digest
    track.edits = ["TITLE": "Échos / One", "ARTIST": "LocalPress", "TRACKNUMBER": "2/3", "COMMENT": "Keep this",
                   "ALBUMARTIST": "Artist", "GENRE": "Ambient", "DATE": "2026", "COMPILATION": "1", "DISCNUMBER": "1/2",
                   "PRODUCER": "Producer", "FEATUREDARTISTS": "Guest"]
    track.coverOverride = try store.storeImage(png)
    let project = Project(name: "Test")
    let output = try store.prepare(track, in: project, destination: store.prepared)
    var reopened = try store.inspect(output)
    #expect(reopened.original["TITLE"] == "Échos / One")
    #expect(reopened.originalCover == track.coverOverride)
    #expect(output.deletingLastPathComponent().standardizedFileURL.path == store.prepared.standardizedFileURL.path)
    reopened.edits = ["ARTIST": "Second artist", "GENRE": ""]
    reopened.coverOverride = ""
    let second = try store.prepare(reopened, in: project, destination: store.prepared)
    #expect(second != output)
    let result = try store.inspect(second)
    #expect(result.original["COMMENT"] == "Keep this")
    #expect(result.original["GENRE"] == nil)
    #expect(result.originalCover == nil)
    #expect(try MediaStore.hash(input) == originalHash)
    #expect(try MediaStore.packetSignature(input) == MediaStore.packetSignature(second))
}

@Test func inheritanceAndNumberingSurviveReload() throws {
    var library = Library()
    var p = library.projects[0], r = Release(name: "Sessions", kind: .ep)
    r.shared = ["ARTIST": "Shared", "ALBUM": "Sessions"]
    var a = Track(source: fixture("silence.mp3"), digest: "a", duration: 1, bytes: 1, original: ["ARTIST": "Original"])
    a.releaseID = r.id
    var b = a; b.id = UUID(); b.edits = ["ARTIST": "Override", "ALBUM": ""]
    p.releases = [r]; p.tracks = [a,b]
    p.releases[0].shared["ARTIST"] = "Changed"
    p.number([a.id, b.id]); library.projects[0] = p
    let reloaded = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library)).projects[0]
    #expect(reloaded.value(.artist, for: a) == "Changed")
    #expect(reloaded.value(.artist, for: b) == "Override")
    #expect(reloaded.value(.album, for: b).isEmpty)
    #expect(reloaded.tracks.map { reloaded.value(.track, for: $0) } == ["1/2","2/2"])
}

@Test func failedImportKeepsManualCopyAndJournal() throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let t = try store.inspect(fixture("empty_alac.m4a")), p = Project(name: "Test")
    let result = try store.deliver(t, project: p, destination: store.prepared, toMusic: true) { url, _, _ in
        #expect(try store.history().first?.state == .sending)
        #expect(FileManager.default.fileExists(atPath: url.path))
        throw PressError("Automation denied")
    }
    #expect(result.state == .failed)
    #expect(result.detail.contains("denied"))
    #expect(try store.history().first?.file == result.file)
    #expect(try store.inspect(#require(result.file)).digest == t.digest)
}

@Test func changedSourceAndCorruptFileAreRejected() throws {
    let store = temporaryStore(), fm = FileManager.default
    try fm.createDirectory(at: store.root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: store.root) }
    let url = store.root.appendingPathComponent("one.mp3")
    try fm.copyItem(at: fixture("silence.mp3"), to: url)
    let t = try store.inspect(url)
    try Data("invalid".utf8).write(to: url)
    #expect(throws: (any Error).self) { try store.prepare(t, in: Project(name: "Test"), destination: store.prepared) }
    #expect(throws: (any Error).self) { try store.inspect(url) }
    #expect(try fm.contentsOfDirectory(atPath: store.prepared.path).isEmpty)
}

@Test func hundredTracksStayIndependent() async throws {
    let store = temporaryStore(), fm = FileManager.default
    try fm.createDirectory(at: store.root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: store.root) }
    let nested = store.root.appendingPathComponent("Disc 2")
    try fm.createDirectory(at: nested, withIntermediateDirectories: false)
    for index in 1...100 {
        let url = (index > 50 ? nested : store.root).appendingPathComponent("Track " + String(index) + ".mp3")
        try fm.copyItem(at: fixture("silence.mp3"), to: url)

    }
    try Data("bad audio".utf8).write(to: nested.appendingPathComponent("Broken.mp3"))
    let project = await store.ingest([store.root])
    #expect(project.issues.count == 1)
    #expect(project.tracks.count == 100)
    #expect(project.tracks.allSatisfy { $0.releaseID == nil })
    #expect(Set(project.tracks.map(\.digest)).count == 1)
}
