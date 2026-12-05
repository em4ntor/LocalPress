import Foundation
import Testing
import LocalPressCore
@testable import LocalPress

@MainActor @Test func workspaceChangesUseTheWindowUndoManager() {
    let model = Workspace(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: model.media.root) }
    let manager = UndoManager()
    manager.groupsByEvent = false
    model.undoManager = manager
    let track = Track(source: URL(fileURLWithPath: "/a.mp3"), digest: "a", duration: 1, bytes: 1, original: ["TITLE": "Old"])

    manager.beginUndoGrouping(); model.edit { $0.tracks = [track] }; manager.endUndoGrouping()
    manager.beginUndoGrouping(); model.apply(["TITLE": "New"], shared: false, ids: [track.id], release: nil); manager.endUndoGrouping()
    #expect(model.project.title(model.project.tracks[0]) == "New")
    #expect(manager.undoActionName == "Workspace Change")

    manager.undo()
    #expect(model.project.title(model.project.tracks[0]) == "Old")
    manager.redo()
    #expect(model.project.title(model.project.tracks[0]) == "New")
    // The model's own entry points route through the same manager.
    model.undo(); model.undo()
    #expect(model.project.tracks.isEmpty)
    #expect(!manager.canUndo)
    model.redo()
    #expect(model.project.tracks.count == 1)
    model.flush()
}

@Test func tableHeadersMapToTheMatchingSort() {
    #expect(TrackTable.sort(for: \TrackRow.title, forward: true) == .alphabetical)
    #expect(TrackTable.sort(for: \TrackRow.title, forward: false) == .reverseAlphabetical)
    #expect(TrackTable.sort(for: \TrackRow.duration, forward: true) == .shortest)
    #expect(TrackTable.sort(for: \TrackRow.added, forward: false) == .newest)
    #expect(TrackTable.sort(for: \TrackRow.position, forward: true) == .workspace)
}

@Test func artworkGridArrowStepsStayInBounds() {
    #expect(ArtworkGrid.columns(width: 48 + 150, tile: 150) == 1)
    #expect(ArtworkGrid.columns(width: 48 + 150 * 3 + 22 * 2, tile: 150) == 3)
    #expect(ArtworkGrid.step(from: nil, by: 1, count: 5) == 0)
    #expect(ArtworkGrid.step(from: 4, by: 3, count: 5) == 4)
    #expect(ArtworkGrid.step(from: 1, by: -3, count: 5) == 0)
    #expect(ArtworkGrid.step(from: 0, by: 1, count: 0) == nil)
}

@Test func trimRangesRoundTripThroughText() throws {
    #expect(ClipRange.format(59.96) == "1:00.0")
    #expect(ClipRange.format(5) == "0:05.0")
    let ranges = [ClipRange(start: 30, end: 61.25), ClipRange(start: 5, end: 30)]
    let text = ClipRange.text(ranges)
    #expect(text == "0:05.0-0:30.0, 0:30.0-1:01.3")
    #expect(try ClipRange.parse(text) == [ClipRange(start: 5, end: 30), ClipRange(start: 30, end: 61.3)])
}

@Test func waveformReadsTheFixture() throws {
    let file = try #require(Bundle.module.url(forResource: "silence", withExtension: "mp3", subdirectory: "Fixtures"))
    let waveform = try Waveform.load(file, buckets: 100)
    #expect(waveform.duration > 0.5)
    #expect(!waveform.peaks.isEmpty && waveform.peaks.count <= 100)
    #expect(waveform.peaks.allSatisfy { (0...1).contains($0) })
}

@Test func catalogErrorsAreReadable() {
    #expect(RecordingCatalog.message(for: 503).contains("busy"))
    #expect(RecordingCatalog.message(for: 502).contains("502"))
    #expect(!RecordingCatalog.message(for: 400).contains("HTTP"))
}

@Test func catalogMatchesApplyOnlyChosenFields() {
    let hit = CatalogHit(id: "x", tags: ["TITLE": "Song", "ARTIST": "Band", "ALBUM": "Record", "DATE": "2020"], releaseID: nil, country: "")
    #expect(CatalogSheet.tags(of: hit, fields: [.album, .date]) == ["ALBUM": "Record", "DATE": "2020"])
    #expect(CatalogSheet.tags(of: hit, fields: []).isEmpty)
}

@Test func catalogPreviewMarksEachTagChange() {
    let hit = CatalogHit(id: "x", tags: ["TITLE": "Song", "ARTIST": "Band", "ALBUM": "Record"], releaseID: nil, country: "")
    let changes = CatalogSheet.changes(current: [.title: "song", .artist: "Band"], hit: hit, fields: [.title, .artist, .date, .album])
    let kinds = Dictionary(uniqueKeysWithValues: changes.map { ($0.field, $0.kind) })
    #expect(kinds[.title] == .changed)
    #expect(kinds[.artist] == .same)
    #expect(kinds[.date] == .missing)
    #expect(kinds[.albumArtist] == .skipped)
    #expect(changes.first { $0.field == .album }?.current == "")
}

@Test func musicBrainzUserAgentIncludesTheProjectPage() {
    #expect(RecordingCatalog.userAgent(version: "1.0", homepage: "https://github.com/example/LocalPress") == "LocalPress/1.0 ( https://github.com/example/LocalPress )")
    #expect(RecordingCatalog.userAgent(version: "1.0", homepage: nil).hasPrefix("LocalPress/1.0 ("))
}
