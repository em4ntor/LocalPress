import Foundation

/// Shows and updates the link downloader (yt-dlp). Sites change often, so the converter can use a newer
/// copy fetched from PyPI (and verified by its SHA-256) without waiting for a LocalPress release.
@MainActor
final class LinkDownloader: ObservableObject {
    @Published var status = "Checking…"
    @Published var busy = false
    private let engine: URL?

    init(engine: URL? = Bundle.main.resourceURL?.appendingPathComponent("MediaPress")) {
        self.engine = engine
    }

    func load() async {
        do {
            let result = try await run("--downloader-version") { _ in }
            let version = result["version"] as? String ?? "unknown"
            status = (result["updated"] as? Bool == true) ? "Version \(version) (updated)" : "Version \(version) (included with LocalPress)"
        } catch { status = error.localizedDescription }
    }

    func update() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        status = "Checking for a newer version…"
        do {
            let result = try await run("--update-downloader") { [weak self] stage in self?.status = stage + "…" }
            let version = result["version"] as? String ?? "unknown"
            status = (result["changed"] as? Bool == true) ? "Updated to version \(version)." : "Version \(version) is the newest."
        } catch { status = "Could not update: " + error.localizedDescription }
    }

    private func run(_ command: String, progress: @escaping (String) -> Void) async throws -> [String: Any] {
        guard let engine, FileManager.default.isExecutableFile(atPath: engine.appendingPathComponent("runtime/bin/python3").path) else {
            throw DownloaderError("Open the packaged LocalPress app to manage the link downloader.")
        }
        let worker = Process()
        let pipe = Pipe()
        worker.executableURL = engine.appendingPathComponent("runtime/bin/python3")
        worker.arguments = ["-B", "-s", engine.appendingPathComponent("converter.py").path, command, Conversion.downloaderFolder.path]
        worker.environment = Conversion.environment(engine: engine)
        worker.standardOutput = pipe
        worker.standardError = FileHandle.nullDevice
        try worker.run()
        var result: [String: Any]?
        var failure: String?
        for try await line in pipe.fileHandleForReading.bytes.lines {
            guard let event = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            if let stage = event["stage"] as? String { progress(stage) }
            if let error = event["error"] as? String { failure = error }
            if event["version"] != nil { result = event }
        }
        worker.waitUntilExit()
        if let failure { throw DownloaderError(failure) }
        guard let result else { throw DownloaderError("The converter stopped unexpectedly (exit \(worker.terminationStatus)).") }
        return result
    }
}

struct DownloaderError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
