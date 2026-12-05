import Foundation

public enum DeliveryState: String, Codable {
    case prepared = "Exported", sending = "Check Music", imported = "Imported", failed = "Needs attention", skipped = "Skipped"
}

public struct Receipt: Codable, Identifiable {
    public var id = UUID()
    public var date = Date()
    public var trackID: UUID
    public var projectID: UUID
    public var title: String
    public var digest: String
    public var state: DeliveryState
    public var detail: String
    public var file: URL?
    public init(track: Track, project: Project, state: DeliveryState, detail: String = "") {
        self.trackID = track.id
        self.projectID = project.id
        self.title = project.title(track)
        self.digest = track.digest
        self.state = state
        self.detail = detail
    }
}

public extension MediaStore {
    var historyDirectory: URL { root.appendingPathComponent("History", isDirectory: true) }
    func save(_ receipt: Receipt) throws {
        try FileManager.default.createDirectory(at: historyDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(receipt).write(to: historyDirectory.appendingPathComponent(receipt.id.uuidString + ".json"), options: .atomic)
    }
    func history() throws -> [Receipt] {
        guard FileManager.default.fileExists(atPath: historyDirectory.path) else { return [] }
        let files = try FileManager.default.contentsOfDirectory(at: historyDirectory, includingPropertiesForKeys: nil)
        return try files.filter { $0.pathExtension == "json" }
            .map { try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: $0)) }.sorted { $0.date > $1.date }
    }
    func deliver(_ track: Track, project: Project, destination: URL, toMusic: Bool,
                 send: (URL, Track, Project) throws -> String = MusicDelivery.add) throws -> Receipt {
        var receipt = Receipt(track: track, project: project, state: .prepared)
        do {
            let file = try prepare(track, in: project, destination: destination)
            receipt.file = file
            if toMusic {
                receipt.state = .sending
                receipt.detail = "Import was started. Check Music before retrying."
                try save(receipt)
                let summary = try send(file, track, project)
                receipt.state = .imported
                receipt.detail = summary
            } else {
                receipt.detail = "Verified tags and encoded audio."
            }
        } catch {
            receipt.state = .failed
            receipt.detail = error.localizedDescription
        }
        try save(receipt)
        return receipt
    }
}

public enum MusicDelivery {
    // Fixed AppleScript. Paths and metadata are separate argv values.
    static let script = """
    on run argv
        set sourceFile to (POSIX file (item 1 of argv)) as alias
        tell application id "com.apple.Music"
            set addedTrack to add sourceFile
            if class of addedTrack is list then set addedTrack to item 1 of addedTrack
            try
                set discrepancies to {}
                if (item 2 of argv) is not "" and (name of addedTrack) is not (item 2 of argv) then set end of discrepancies to "title"
                if (artist of addedTrack as text) is not (item 3 of argv) then set end of discrepancies to "artist"
                if (album of addedTrack as text) is not (item 4 of argv) then set end of discrepancies to "album"
                if (album artist of addedTrack as text) is not (item 5 of argv) then set end of discrepancies to "album artist"
                if (item 6 of argv) is "1" and (count of artworks of addedTrack) is 0 then set end of discrepancies to "artwork"
                if (count of discrepancies) is 0 then return "Music confirmed the title, artist, album, album artist and expected artwork presence."
                set AppleScript's text item delimiters to ", "
                return "Imported. Review in Music: " & (discrepancies as text)
            on error
                return "Imported. Music could not confirm the resulting metadata."
            end try
        end tell
    end run
    """

    public static func add(_ file: URL, track: Track, project: Project) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", script, "--", file.path, project.value(.title, for: track),
                          project.value(.artist, for: track), project.value(.album, for: track),
                          project.value(.albumArtist, for: track), project.cover(for: track) == nil ? "0" : "1"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        let message = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard task.terminationStatus == 0 else {
            if message.contains("-1743") || message.localizedCaseInsensitiveContains("not authorized") {
                throw PressError("Music access was denied. Enable LocalPress in System Settings › Privacy & Security › Automation, or drag the prepared file into Music.")
            }
            throw PressError("Music did not confirm the import. Check the library before retrying. The prepared file is available in History. " + message)
        }
        return message
    }
}
