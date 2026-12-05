import Foundation
import AVFoundation
import Accelerate
import LocalPressCore

/// Peak levels for drawing an audio file, normalized to 0...1.
struct Waveform: Sendable {
    let peaks: [Float]
    let duration: Double

    /// Reads any format AVFoundation can decode (MP3, AAC, ALAC, FLAC, WAV, AIFF, CAF).
    static func load(_ url: URL, buckets: Int = 900) throws -> Waveform {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) }
        catch { throw PressError("“\(url.lastPathComponent)” can’t be previewed. Its format is converted, but not drawn.") }
        let total = file.length
        let rate = file.processingFormat.sampleRate
        guard total > 0, rate > 0 else { throw PressError("“\(url.lastPathComponent)” contains no audio.") }
        let channels = Int(file.processingFormat.channelCount)
        let perBucket = max(1, Int((Double(total) / Double(buckets)).rounded(.up)))
        let chunk = AVAudioFrameCount(perBucket * 64)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else {
            throw PressError("Not enough memory to read the audio.")
        }
        var peaks = [Float](repeating: 0, count: buckets)
        var frame = 0
        while file.framePosition < total {
            let remaining = AVAudioFrameCount(min(Int64(chunk), total - file.framePosition))
            try file.read(into: buffer, frameCount: remaining)
            let count = Int(buffer.frameLength)
            guard count > 0, let data = buffer.floatChannelData else { break }
            var offset = 0
            while offset < count {
                let bucket = min(buckets - 1, (frame + offset) / perBucket)
                let length = min(count - offset, (bucket + 1) * perBucket - (frame + offset))
                guard length > 0 else { break }
                for channel in 0..<channels {
                    var peak: Float = 0
                    vDSP_maxmgv(data[channel] + offset, 1, &peak, vDSP_Length(length))
                    peaks[bucket] = max(peaks[bucket], peak)
                }
                offset += length
            }
            frame += count
        }
        let used = min(buckets, max(1, (frame + perBucket - 1) / perBucket))
        let loudest = peaks.prefix(used).max() ?? 0
        let normalized = loudest > 0 ? peaks.prefix(used).map { $0 / loudest } : Array(peaks.prefix(used))
        return Waveform(peaks: normalized, duration: Double(total) / rate)
    }
}

extension ClipRange {
    /// Text that `ClipRange.parse` reads back, to a tenth of a second.
    static func format(_ seconds: Double) -> String {
        let tenths = Int((max(0, seconds) * 10).rounded())
        let minutes = tenths / 600
        let rest = Double(tenths % 600) / 10
        return String(format: "%d:%04.1f", minutes, rest)
    }
    static func text(_ ranges: [ClipRange]) -> String {
        ranges.sorted { $0.start < $1.start }.map { format($0.start) + "-" + format($0.end) }.joined(separator: ", ")
    }
    var length: Double { end - start }
}
