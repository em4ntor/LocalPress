import Foundation
import Testing
import LocalPressCore

@Test(arguments: [false, true])
func assignmentUsesReleaseMetadata(shared: Bool) throws {
    var project = Project(name: "Studio")
    var release = Release(name: "New EP", kind: .ep)
    let tags = ["ALBUM": "New EP", "ALBUMARTIST": "The band"]
    if shared {
        release.shared = tags
        release.shared["ARTIST"] = "Different performer"
        release.cover = "ep.jpg"
    }
    project.releases = [release]
    var member = Track(source: URL(fileURLWithPath: "/member.mp3"), digest: "1", duration: 1, bytes: 1,
                       original: tags, originalCover: "ep.jpg")
    member.releaseID = release.id
    let song = Track(source: URL(fileURLWithPath: "/song.mp3"), digest: "2", duration: 2, bytes: 2,
                     original: ["TITLE": "Duet", "ARTIST": "Guest"], originalCover: "old.png")
    project.tracks = [member, song]
    project.addTracks([song.id], to: release)
    let saved = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(project))
    let result = saved.tracks[1]
    #expect(result.releaseID == release.id)
    #expect(saved.patch(for: result)["ALBUM"] == "New EP")
    #expect(saved.patch(for: result)["ALBUMARTIST"] == "The band")
    #expect(saved.cover(for: result) == "ep.jpg")
    #expect(saved.value(.artist, for: result) == (shared ? "Different performer" : "Guest"))
    #expect(saved.title(result) == "Duet")
    #expect(saved.tracks[0] == member)
}

@Test func collectionChangesFlowThroughAssignmentUntilOverridden() throws {
    var p = Project(name: "Studio")
    var collection = Release(name: "Record", kind: .album)
    collection.shared = ["ARTIST": "Band", "GENRE": "Rock"]
    collection.cover = "first.jpg"
    var a = Track(source: URL(fileURLWithPath: "/a.mp3"), digest: "a", duration: 1, bytes: 1,
                  original: ["TITLE": "One", "ARTIST": "Imported"], originalCover: "original.jpg")
    var b = a; b.id = UUID(); b.edits = ["ARTIST": "Guest"]; b.coverOverride = ""
    a.edits["TITLE"] = "Solo"
    p.releases = [collection]; p.tracks = [a,b]
    p.addTracks([a.id,b.id], to: collection)
    p.releases[0].shared["ARTIST"] = "New band"
    p.releases[0].shared["GENRE"] = "Jazz"
    p.releases[0].cover = "second.jpg"
    p = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(p))
    #expect(p.value(.artist, for: p.tracks[0]) == "New band")
    #expect(p.value(.artist, for: p.tracks[1]) == "Guest")
    #expect(p.patch(for: p.tracks[0])["GENRE"] == "Jazz")
    #expect(p.cover(for: p.tracks[0]) == "second.jpg")
    #expect(p.cover(for: p.tracks[1]) == nil)
    #expect(p.title(p.tracks[0]) == "Solo")
    p.tracks[1].edits["ARTIST"] = nil
    p.tracks[1].coverOverride = nil
    #expect(p.value(.artist, for: p.tracks[1]) == "New band")
    #expect(p.cover(for: p.tracks[1]) == "second.jpg")
}
