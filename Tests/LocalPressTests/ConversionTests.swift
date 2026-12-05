import Foundation
import Testing
@testable import LocalPress

@MainActor
@Test func reuseExportKeepsItsProjectAndSelectsItsTrack() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = Workspace(root: root)
    let project = model.project
    let fixture = try #require(Bundle.module.url(forResource: "silence", withExtension: "mp3", subdirectory: "Fixtures"))
    let link = "https://example.test/song"
    var prior = ConversionJob(link: link, format: "MP3", quality: "320 kbps", folder: root,
                              projectID: project.id, projectName: project.name, addToProject: false)
    prior.stage = .finished
    prior.output = fixture
    prior.uploader = "Channel"
    try JSONEncoder().encode([prior]).write(to: root.appendingPathComponent("conversions.json"))
    model.save(immediately: true)
    model.flush()
    await model.load()
    let queue = model.conversions
    queue.enqueue([link], format: "MP3", quality: "320 kbps", folder: root, add: true)
    try await waitFor(.chooseExisting, in: queue)
    model.newProject("Other project")
    queue.resolve(try #require(queue.jobs.last), reuse: true)
    try await waitFor(.finished, in: queue)
    #expect(model.project.tracks.isEmpty)
    model.switchProject(project.id)
    let track = try #require(model.project.tracks.first)
    #expect(track.sourceUploader == "Channel")
    model.inspector = false
    queue.enqueue([link], format: "M4A", quality: "192 kbps AAC", folder: root, add: true)
    try await waitFor(.chooseExisting, in: queue)
    queue.resolve(try #require(queue.jobs.last), reuse: true)
    try await waitFor(.finished, in: queue)
    #expect(model.project.tracks.count == 1)
    #expect(model.selection == [track.id])
    #expect(model.inspector)
    model.flush()
}

@MainActor private func waitFor(_ stage: ConversionJob.Stage, in queue: ConversionQueue) async throws {
    for _ in 0..<150 {
        if queue.jobs.last?.stage == stage { return }
        try await Task.sleep(for: .milliseconds(20))
    }
    throw NSError(domain: "Queue did not reach " + stage.rawValue, code: 1)
}

// Run against a local HTTP fixture with embedded title, artist, album and art.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LOCALPRESS_FIXTURE_URL"] != nil))
@MainActor func bundledConverterImportsTaggedAudio() async throws {
    let env = ProcessInfo.processInfo.environment
    let link = try #require(env["LOCALPRESS_FIXTURE_URL"])
    let resource = URL(fileURLWithPath: try #require(env["LOCALPRESS_ENGINE"]))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let model = Workspace(root: root)
    await model.load()
    let queue = ConversionQueue(model: model, resource: resource) { file, track, project in
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(project.title(track) == "Fixture title")
        return "Test URL-to-Music handoff confirmed"
    }
    queue.enqueue([link], format: "M4A", quality: "192 kbps AAC", folder: root, add: true, music: true)
    for _ in 0..<300 {
        if queue.jobs.last?.stage == .finished || queue.jobs.last?.stage == .failed { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    #expect(queue.jobs.last?.stage == .finished, "\(queue.jobs.last?.detail ?? queue.engine.status)")
    let track = try #require(model.selected.first)
    #expect(model.project.title(track) == "Fixture title")
    #expect(model.project.value(.artist, for: track) == "Fixture artist")
    #expect(model.project.value(.album, for: track) == "Fixture album")
    #expect(model.receipts.first?.state == .imported)
    #expect(track.originalCover != nil)
    #expect(model.inspector)
    model.flush()
}

@Test func filenameAndClipParsing() throws {
    let file = URL(fileURLWithPath: "/local/02 - A - B - Live.mp3")
    #expect(FilenamePattern.numberedArtist.tags(file) == ["TRACKNUMBER":"2", "ARTIST":"A", "TITLE":"B - Live"])
    #expect(try ClipRange.parse("0:05-0:15, 1:00-1:03.5") == [ClipRange(start: 5, end: 15), ClipRange(start: 60, end: 63.5)])
    #expect(throws: (any Error).self) { try ClipRange.parse("0:75-0:02") }
    let response = Data(#"{"recordings":[{"id":"record","title":"Song","artist-credit":[{"name":"Artist"}],"releases":[{"id":"5b3fc42e-571f-4ea4-9364-48b7c127065f","title":"Release","artist-credit":[{"name":"Band"}]}]}]}"#.utf8)
    let match = try #require(RecordingCatalog.hits(response).first)
    #expect(match.tags == ["TITLE":"Song", "ALBUM":"Release", "ARTIST":"Artist", "ALBUMARTIST":"Band"])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LOCALPRESS_ENGINE"] != nil))
@MainActor func splitLocalAudioAndDeliverToMusic() async throws {
    let engine = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["LOCALPRESS_ENGINE"]))
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples/Press Check.mp3")
    let model = Workspace(root: root); await model.load()
    let queue = ConversionQueue(model: model, resource: engine) { file, _, _ in
        #expect(FileManager.default.fileExists(atPath: file.path))
        return "Test Music handoff confirmed"
    }
    let ranges = [ClipRange(start: 0, end: 0.3), ClipRange(start: 0.35, end: 0.8)]
    queue.enqueue([fixture.absoluteString], format: "M4A", quality: "Apple Lossless", folder: root, add: true, music: true, ranges: ranges)
    queue.enqueue([fixture.absoluteString], format: "FLAC", quality: "Lossless", folder: root, add: false, ranges: ranges, exactFormat: true)
    for _ in 0..<600 {
        if queue.jobs.allSatisfy(\.isPast) { break }
        try await Task.sleep(for: .milliseconds(100))
    }
    #expect(queue.jobs.allSatisfy { $0.stage == .finished }, "\(queue.jobs.map(\.detail))")
    #expect(model.project.tracks.count == 2)
    #expect(model.receipts.filter { $0.state == .imported }.count == 2)
    #expect(queue.jobs.compactMap(\.output).filter { $0.pathExtension == "flac" }.count == 2)
    model.flush()
}
