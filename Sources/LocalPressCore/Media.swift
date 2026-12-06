import Foundation
import AVFoundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import TagBridge

public struct MediaStore: Sendable {
    public let root: URL
    public init(root: URL) { self.root = root }
    public var covers: URL { root.appendingPathComponent("Artwork", isDirectory: true) }
    public var prepared: URL { root.appendingPathComponent("Prepared", isDirectory: true) }
    public static let formats = ["mp3", "m4a"]
    public func coverURL(_ key: String) -> URL { covers.appendingPathComponent(key) }

    public static func hash(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var digest = SHA256()
        while let block = try file.read(upToCount: 1024 * 1024), !block.isEmpty { digest.update(data: block) }
        return hex(digest.finalize())
    }
    static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    public func storeImage(_ data: Data) throws -> String {
        guard data.count <= 32 * 1024 * 1024,
              let image = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(image) as String?, ["public.jpeg", "public.png"].contains(type),
              let props = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 16000, height <= 16000,
              CGImageSourceCreateThumbnailAtIndex(image, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) != nil else {
            throw PressError("Choose a readable JPEG or PNG up to 32 MB and 16,000 pixels per side.")
        }
        let key = Self.hex(SHA256.hash(data: data)) + (type == "public.png" ? ".png" : ".jpg")
        let file = coverURL(key)
        try FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) { try data.write(to: file, options: .atomic) }
        return key
    }

    public func inspect(_ source: URL) throws -> Track {
        guard Self.formats.contains(source.pathExtension.lowercased()) else {
            throw PressError("Unsupported format. Choose MP3, AAC in M4A, or Apple Lossless in M4A.")
        }
        let audio = try AVAudioFile(forReading: source)
        let format = audio.fileFormat.streamDescription.pointee.mFormatID
        let permitted: [AudioFormatID] = source.pathExtension.lowercased() == "mp3"
            ? [kAudioFormatMPEGLayer3] : [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatAppleLossless]
        guard permitted.contains(format), audio.length > 0, audio.fileFormat.sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 4096),
              let metadata = LPReadTags(source.path) else { throw PressError("Invalid or unsupported audio stream.") }
        try audio.read(into: buffer)
        guard buffer.frameLength > 0 else { throw PressError("The audio has no readable frames.") }
        let bytes = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        // Other embedded image formats are retained on the original and working copy.
        let cover = LPReadCover(source.path).flatMap { try? storeImage($0) }
        return try Track(source: source.standardizedFileURL.resolvingSymlinksInPath(), digest: Self.hash(source),
                         duration: Double(audio.length) / audio.fileFormat.sampleRate, bytes: Int64(bytes),
                         original: metadata, originalCover: cover)
    }

    public func validate(_ track: Track, in project: Project) -> [String] {
        var issues: [String] = []
        let patch = project.patch(for: track)
        for field in [Field.track, .disc] {
            guard let value = patch[field.rawValue], !value.isEmpty else { continue }
            let parts = value.components(separatedBy: "/")
            if !(1...2).contains(parts.count) || !parts.allSatisfy({ part in Int(part).map { (1...65535).contains($0) && String($0) == part } ?? false }) {
                issues.append("\(field.label) requires a positive number or a pair such as 2/12.")
            }
        }
        if let value = patch["BPM"], !value.isEmpty, !(Int(value).map { (1...65535).contains($0) && String($0) == value } ?? false) {
            issues.append("BPM must be a whole number from 1 to 65535.")
        }
        if let value = patch["COMPILATION"], !["", "0", "1"].contains(value) { issues.append("Compilation must be 0 or 1.") }
        return issues
    }

    /// Publish a unique verified copy. A failed write can only affect our private staging folder.
    public func prepare(_ track: Track, in project: Project, destination: URL) throws -> URL {
        let fm = FileManager.default
        if let issue = validate(track, in: project).first { throw PressError(issue) }
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        if let free = (try fm.attributesOfFileSystem(forPath: destination.path)[.systemFreeSize] as? NSNumber)?.int64Value,
           free < track.bytes + 40 * 1024 * 1024 { throw PressError("There is insufficient free storage for a prepared copy.") }
        let temporary = destination.appendingPathComponent(".localpress-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: temporary) }
        let ext = track.source.pathExtension.lowercased()
        let copy = temporary.appendingPathComponent("working." + ext)
        try fm.copyItem(at: track.source, to: copy)
        guard try Self.hash(copy) == track.digest else { throw PressError("Source changed since ingestion. Add it again to review its current tags.") }
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: copy.path)
        let before = try Self.packetSignature(copy)
        let input = try AVAudioFile(forReading: copy)
        let expectedFormat = input.fileFormat
        let expectedLength = input.length
        let patch = project.patch(for: track)
        let coverKey = project.cover(for: track)
        let changeCover = track.coverOverride != nil || project.release(for: track)?.cover != nil
        let cover = try changeCover ? coverKey.map { try Data(contentsOf: coverURL($0)) } : nil
        guard LPWriteTags(copy.path, patch, changeCover, cover, coverKey?.hasSuffix(".png") == true ? "image/png" : "image/jpeg"),
              let afterTags = LPReadTags(copy.path) else { throw PressError("The metadata writer could not save these edits.") }
        let expected = track.original.merging(patch) { _, new in new }
        for (key, value) in expected where (afterTags[key] ?? "") != value {
            throw PressError("Tag verification failed for \(key).")
        }
        if changeCover && LPReadCover(copy.path) != cover { throw PressError("Embedded artwork verification failed.") }
        guard try Self.packetSignature(copy) == before else { throw PressError("Encoded audio changed during tagging.") }
        let audio = try AVAudioFile(forReading: copy)
        guard audio.fileFormat == expectedFormat, audio.length == expectedLength else {
            throw PressError("Audio format or duration changed during tagging.")
        }
        guard audio.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 8192)
        else { throw PressError("Prepared audio could not be decoded.") }
        var frames: Int64 = 0
        while frames < audio.length {
            let remaining = AVAudioFrameCount(min(Int64(buffer.frameCapacity), audio.length - frames))
            try audio.read(into: buffer, frameCount: remaining)
            guard buffer.frameLength > 0 else { throw PressError("The prepared audio ended before its declared duration.") }
            frames += Int64(buffer.frameLength)
        }
        guard frames > 0 else { throw PressError("The prepared file contains no readable audio.") }
        return try Self.publish(copy, title: project.title(track), ext: ext, in: destination)
    }

    /// Move a finished copy into `destination` under the track's title, never replacing an existing file.
    static func publish(_ file: URL, title: String, ext: String, in destination: URL) throws -> URL {
        let invalid = CharacterSet(charactersIn: "/:\\").union(.controlCharacters)
        let clean = title.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        var name = ""
        for char in clean {
            guard name.utf8.count + String(char).utf8.count <= 160 else { break }
            name.append(char)
        }
        if name.isEmpty { name = "Untitled" }
        for number in 1...10000 {
            let suffix = number == 1 ? "" : " (\(number))"
            let output = destination.appendingPathComponent(name + suffix + "." + ext)
            do { try FileManager.default.moveItem(at: file, to: output); return output }
            catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError { continue }
        }
        throw PressError("Too many files share this name at the destination.")
    }

    // AudioFile reads the encoded data region and excludes ID3 frames and MP4 metadata atoms.
    static func packetSignature(_ url: URL) throws -> SHA256.Digest {
        var handle: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &handle) == noErr, let handle else {
            throw PressError("Cannot open encoded audio for verification.")
        }
        defer { AudioFileClose(handle) }
        var length: UInt64 = 0
        var size = UInt32(MemoryLayout<UInt64>.size)
        guard AudioFileGetProperty(handle, kAudioFilePropertyAudioDataByteCount, &size, &length) == noErr, length > 0
        else { throw PressError("Could not identify encoded audio data.") }
        var digest = SHA256()
        var offset: Int64 = 0
        var bytes = [UInt8](repeating: 0, count: 128 * 1024)
        while offset < length {
            var count = UInt32(min(UInt64(bytes.count), length - UInt64(offset)))
            let status = AudioFileReadBytes(handle, false, offset, &count, &bytes)
            guard (status == noErr || status == kAudioFileEndOfFileError), count > 0 else {
                throw PressError("Encoded audio ended unexpectedly.")
            }
            bytes.withUnsafeBytes { digest.update(bufferPointer: UnsafeRawBufferPointer(rebasing: $0[..<Int(count)])) }
            offset += Int64(count)
        }
        return digest.finalize()
    }
}
