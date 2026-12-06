import Foundation
import AVFoundation
import TagBridge

/// Spotify has no upload API. Its desktop app shows songs from folders added under Settings › Local Files,
/// and its phone app plays only MP3 local files, so everything sent to Spotify is an MP3.
public enum SpotifyDelivery {
    public static let bundleID = "com.spotify.client"
    public static var defaultFolder: URL {
        FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LocalPress for Spotify", isDirectory: true)
    }
    /// Re-encoding is only needed for AAC and Apple Lossless.
    public static func needsEncoding(_ track: Track) -> Bool { track.source.pathExtension.lowercased() != "mp3" }

    /// FFmpeg arguments for a 320 kbps MP3 with no metadata; tags and artwork are written and verified afterwards.
    /// MP3 tops out at 48 kHz, so higher sample rates are resampled to the nearest family.
    public static func encoderArguments(input: URL, output: URL, sampleRate: Double) -> [String] {
        var args = ["-nostdin", "-hide_banner", "-loglevel", "error", "-i", input.path,
                    "-map", "0:a:0", "-map_metadata", "-1", "-c:a", "libmp3lame", "-b:a", "320k"]
        if sampleRate > 48000 {
            args += ["-ar", sampleRate.truncatingRemainder(dividingBy: 44100) == 0 ? "44100" : "48000"]
        }
        return args + ["-id3v2_version", "3", "-f", "mp3", output.path]
    }

    /// Runs the FFmpeg binary bundled with the converter engine.
    public static func encoder(ffmpeg: URL) -> @Sendable (URL, URL) throws -> Void {
        { input, output in
            let rate = (try? AVAudioFile(forReading: input).fileFormat.sampleRate) ?? 44100
            let task = Process()
            task.executableURL = ffmpeg
            task.arguments = encoderArguments(input: input, output: output, sampleRate: rate)
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            try task.run()
            let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else {
                let message = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw PressError("The MP3 encoder failed. " + message)
            }
        }
    }
}

public extension MediaStore {
    /// Publish a verified MP3 copy for Spotify. MP3 tracks get the usual verified copy. AAC and Apple Lossless
    /// tracks are verified first, then encoded by `encode`, re-tagged from the verified copy and checked again.
    func prepareForSpotify(_ track: Track, in project: Project, destination: URL,
                           encode: (URL, URL) throws -> Void) throws -> URL {
        guard SpotifyDelivery.needsEncoding(track) else { return try prepare(track, in: project, destination: destination) }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let staging = destination.appendingPathComponent(".localpress-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        let verified = try prepare(track, in: project, destination: staging)
        guard let tags = LPReadTags(verified.path) else { throw PressError("The verified copy's tags could not be read.") }
        let cover = LPReadCover(verified.path)
        let encoded = staging.appendingPathComponent("encoded.mp3")
        try encode(verified, encoded)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: encoded.path)

        let mime = cover.map { $0.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg" } ?? "image/jpeg"
        guard LPWriteTags(encoded.path, tags, cover != nil, cover, mime), let written = LPReadTags(encoded.path) else {
            throw PressError("The metadata writer could not tag the MP3 copy.")
        }
        // Every field LocalPress edits must survive the move to ID3; other atoms are carried over where ID3 has a home.
        for field in Field.allCases {
            let expected = tags[field.rawValue] ?? ""
            if !expected.isEmpty && (written[field.rawValue] ?? "") != expected {
                throw PressError("Tag verification failed for \(field.label) in the MP3 copy.")
            }
        }
        if let cover, LPReadCover(encoded.path) != cover { throw PressError("Embedded artwork verification failed in the MP3 copy.") }

        let audio = try AVAudioFile(forReading: encoded)
        guard audio.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatMPEGLayer3, audio.length > 0 else {
            throw PressError("The encoder did not produce MP3 audio.")
        }
        let duration = Double(audio.length) / audio.fileFormat.sampleRate
        guard abs(duration - track.duration) <= 0.25 else {
            throw PressError(String(format: "The MP3 copy runs %.2f s instead of %.2f s.", duration, track.duration))
        }
        return try Self.publish(encoded, title: project.title(track), ext: "mp3", in: destination)
    }
}

public extension MediaStore {
    func deliverToSpotify(_ track: Track, project: Project, destination: URL,
                          encode: (URL, URL) throws -> Void) throws -> Receipt {
        var receipt = Receipt(track: track, project: project, state: .prepared)
        do {
            receipt.file = try prepareForSpotify(track, in: project, destination: destination, encode: encode)
            receipt.detail = SpotifyDelivery.needsEncoding(track)
                ? "Converted to MP3 for Spotify. Tags, artwork and length verified."
                : "Copied to the Spotify folder. Tags, artwork and audio verified."
        } catch {
            receipt.state = .failed
            receipt.detail = error.localizedDescription
        }
        try save(receipt)
        return receipt
    }
}
