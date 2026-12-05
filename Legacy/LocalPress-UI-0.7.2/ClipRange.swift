import Foundation
import LocalPressCore

struct ClipRange: Codable, Equatable {
    let start: Double
    let end: Double

    static func parse(_ text: String) throws -> [Self] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        func seconds(_ time: Substring) throws -> Double {
            let parts = time.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
            guard (1...3).contains(parts.count) else { throw PressError("Use seconds or minutes:seconds.") }
            var value = 0.0
            for (i, part) in parts.enumerated() {
                guard let number = Double(part), number.isFinite, number >= 0,
                      (i == 0 || number < 60) else { throw PressError("Invalid timestamp: " + time) }
                value = value * 60 + number
            }
            return value
        }
        return try text.split(separator: ",", omittingEmptySubsequences: false).map { range in
            let parts = range.split(separator: "-", omittingEmptySubsequences: false)
            guard parts.count == 2 else { throw PressError("Enter each range as start-end.") }
            let start = try seconds(parts[0]), end = try seconds(parts[1])
            guard end.isFinite, end > start else { throw PressError("Each end must be later than its start.") }
            return ClipRange(start: start, end: end)
        }
    }
}
