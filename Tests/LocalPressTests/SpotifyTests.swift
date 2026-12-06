import Foundation
import Testing
@testable import LocalPressCore

private func fixture(_ name: String) -> URL { Bundle.module.resourceURL!.appendingPathComponent("Fixtures/" + name) }
private func temporaryStore() -> MediaStore {
    MediaStore(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
}
private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jXioAAAAASUVORK5CYII=")!

/// The FFmpeg that Scripts/package.sh installed into the engine cache, if a package build has run.
private let cachedFFmpeg: URL? = {
    let engine = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/engine")
    let fm = FileManager.default
    for cache in (try? fm.contentsOfDirectory(atPath: engine.path)) ?? [] where cache.hasPrefix("packages-") && !cache.hasSuffix(".tmp") {
        let binaries = engine.appendingPathComponent(cache + "/imageio_ffmpeg/binaries")
        if let name = (try? fm.contentsOfDirectory(atPath: binaries.path))?.first(where: { $0.hasPrefix("ffmpeg-") }) {
            return binaries.appendingPathComponent(name)
        }
    }
    return nil
}()

private func editedTrack(_ file: String, in store: MediaStore) throws -> Track {
    var track = try store.inspect(fixture(file))
    track.edits = ["TITLE": "Spotify / Check", "ARTIST": "LocalPress", "ALBUM": "Local Files", "ALBUMARTIST": "LocalPress",
                   "TRACKNUMBER": "2/3", "DATE": "2026", "GENRE": "Ambient", "FEATUREDARTISTS": "Guest"]
    track.coverOverride = try store.storeImage(png)
    return track
}

@Test func spotifyGetsMP3TracksAsVerifiedCopies() throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let track = try editedTrack("silence.mp3", in: store)
    let folder = store.root.appendingPathComponent("Spotify")
    let receipt = try store.deliverToSpotify(track, project: Project(name: "Test"), destination: folder) { _, _ in
        Issue.record("MP3 tracks must not be re-encoded")
    }
    #expect(receipt.state == .prepared)
    let file = try #require(receipt.file)
    #expect(file.lastPathComponent == "Spotify - Check.mp3")
    #expect(try MediaStore.packetSignature(file) == MediaStore.packetSignature(track.source))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Spotify - Check.mp3"])
}

@Test(.enabled(if: cachedFFmpeg != nil), arguments: ["no-tags.m4a", "empty_alac.m4a"])
func spotifyConvertsAACAndLosslessToTaggedMP3(_ file: String) throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let track = try editedTrack(file, in: store)
    let folder = store.root.appendingPathComponent("Spotify")
    let receipt = try store.deliverToSpotify(track, project: Project(name: "Test"), destination: folder,
                                             encode: SpotifyDelivery.encoder(ffmpeg: try #require(cachedFFmpeg)))
    #expect(receipt.state == .prepared, "\(receipt.detail)")
    let output = try #require(receipt.file)
    #expect(output.pathExtension == "mp3")
    let reopened = try store.inspect(output)
    for (key, value) in track.edits { #expect(reopened.original[key] == value, "\(key)") }
    #expect(reopened.originalCover == track.coverOverride)
    #expect(abs(reopened.duration - track.duration) <= 0.25)
    // Only the published MP3 is left: no staging folders or intermediate copies.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [output.lastPathComponent])
    #expect(try MediaStore.hash(fixture(file)) == track.digest)
}

@Test func spotifyRejectsAnEncodeThatChangesTheLength() throws {
    let store = temporaryStore()
    defer { try? FileManager.default.removeItem(at: store.root) }
    let track = try editedTrack("no-tags.m4a", in: store)
    let folder = store.root.appendingPathComponent("Spotify")
    // A 1-second MP3 standing in for a 3.7-second song.
    let receipt = try store.deliverToSpotify(track, project: Project(name: "Test"), destination: folder) { _, output in
        try FileManager.default.copyItem(at: fixture("silence.mp3"), to: output)
    }
    #expect(receipt.state == .failed)
    #expect(receipt.detail.contains("runs"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func spotifyEncoderKeepsMP3SampleRates() {
    let input = URL(fileURLWithPath: "/in.m4a"), output = URL(fileURLWithPath: "/out.mp3")
    let plain = SpotifyDelivery.encoderArguments(input: input, output: output, sampleRate: 44100)
    #expect(!plain.contains("-ar"))
    #expect(plain.suffix(2) == ["mp3", "/out.mp3"])
    let hiRes = SpotifyDelivery.encoderArguments(input: input, output: output, sampleRate: 96000)
    #expect(hiRes.contains("48000"))
    let cd = SpotifyDelivery.encoderArguments(input: input, output: output, sampleRate: 88200)
    #expect(cd.contains("44100"))
}
