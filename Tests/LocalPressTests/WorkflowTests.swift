import CoreGraphics
import Foundation
import Testing
import LocalPressCore
@testable import LocalPress

@MainActor @Test func importedReleaseOrderAndDuplicateChoice() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let model = Workspace(root: root)
    model.busy = false
    let a = Track(source: root.appendingPathComponent("one.mp3"), digest: "a", duration: 1, bytes: 1, original: [:])
    var b = a; b.id = UUID()
    var third = a; third.id = UUID()
    model.edit { $0.tracks = [a, third, b] }
    model.createImportedRelease(name: "EP", kind: .ep, artist: "Band", cover: "art", order: [b.id, a.id], number: true)
    let p = model.project
    #expect(p.tracks.map(\.id) == [b.id, third.id, a.id])
    #expect(p.value(.track, for: p.tracks[0]) == "1/2")
    #expect(p.value(.track, for: p.tracks[2]) == "2/2")
    #expect(p.cover(for: p.tracks[2]) == "art")
    #expect(p.tracks[1].releaseID == nil)
    model.keepDuplicate(b, comparing: [a,b])
    #expect(model.project.tracks.map(\.id) == [b.id, third.id])
    model.undo()
    #expect(model.project.tracks.count == 3)
    model.flush()
}

@Test func selectiveAssignmentAndDeliveryReview() {
    var p = Project(name: "Studio")
    var release = Release(name: "New", kind: .album)
    release.shared = ["ALBUM": "New", "ALBUMARTIST": "New artist"]
    release.cover = "new.jpg"
    let a = Track(source: URL(fileURLWithPath: "/a"), digest: "a", duration: 1, bytes: 1,
                  original: ["ALBUM": "Old", "ALBUMARTIST": "Old artist", "TRACKNUMBER": "1", "DISCNUMBER": "1/2"], originalCover: "old.jpg")
    var b = a; b.id = UUID(); b.original["DISCNUMBER"] = "1/3"
    p.tracks = [a,b]; p.releases = [release]
    p.addTracks([a.id,b.id], to: release, applyAlbum: false, applyArtist: true, applyCover: false)
    #expect(p.value(.album, for: p.tracks[0]) == "Old")
    #expect(p.value(.albumArtist, for: p.tracks[0]) == "New artist")
    #expect(p.cover(for: p.tracks[0]) == "old.jpg")
    let issues = p.reviewIssues(for: [p.tracks[0]])
    #expect(issues.count == 2)
    #expect(issues.allSatisfy { $0.tracks == [a.id] })
}

@MainActor @Test func artworkCropAndPresetRoundTrip() throws {
    let context = try #require(CGContext(data: nil, width: 600, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    let image = try #require(context.makeImage())
    #expect(ArtworkEditor.cropRect(image, zoom: 2, x: 1, y: 0.5) == CGRect(x: 500, y: 50, width: 100, height: 100))
    let preset = ConversionPreset(name: "Library", format: "M4A", quality: "256 kbps AAC", folder: URL(fileURLWithPath: "/tmp"), add: true)
    let loaded = try JSONDecoder().decode(ConversionPreset.self, from: JSONEncoder().encode(preset))
    #expect(loaded.format == preset.format && loaded.quality == preset.quality && loaded.folder == preset.folder && loaded.add)
}

@MainActor @Test func importingFolderOffersSetupAfterReadingTracks() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let folder = root.appendingPathComponent("Demo EP")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = try #require(Bundle.module.url(forResource: "silence", withExtension: "mp3", subdirectory: "Fixtures"))
    try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent("01.mp3"))
    let model = Workspace(root: root.appendingPathComponent("workspace"))
    await model.load()
    model.ingest([folder])
    for _ in 0..<100 where model.busy { try await Task.sleep(for: .milliseconds(30)) }
    #expect(model.folderName == "Demo EP")
    #expect(model.sheet == .folderRelease)
    #expect(model.selected.count == 1)
    #expect(model.project.releases.isEmpty)
    model.flush()
}

@MainActor @Test func librarySortWorksInBothDirectionsWithOlderTracks() {
    let model = Workspace()
    var older = Track(source: URL(fileURLWithPath: "/z.mp3"), digest: "z", duration: 200, bytes: 1,
                      original: ["TITLE": "Zulu"])
    older.dateAdded = nil
    let newer = Track(source: URL(fileURLWithPath: "/a.mp3"), digest: "a", duration: 10, bytes: 1,
                      original: ["TITLE": "Alpha"])
    model.library.projects[0].tracks = [older, newer]
    for sort: TrackSort in [.newest, .alphabetical, .shortest] {
        model.sort = sort
        #expect(model.visible.map(\.id) == [newer.id, older.id])
    }
    for sort: TrackSort in [.oldest, .reverseAlphabetical, .longest] {
        model.sort = sort
        #expect(model.visible.map(\.id) == [older.id, newer.id])
    }
    model.search = "Alpha"
    #expect(model.visible.map(\.id) == [newer.id])
}
