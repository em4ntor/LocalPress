import SwiftUI
import AppKit

struct ExportFormat: Decodable {
    let name: String
    let qualities: [String]
}

@MainActor
final class Conversion: ObservableObject {
    @Published var formats: [ExportFormat] = []
    @Published var status = ""
    @Published var fraction: Double?
    @Published var running = false
    @Published var saved: URL?
    var uploader: String?
    private var process: Process?
    private var scratch: URL?
    private var cancelled = false
    private let engine: URL?

    init(engine: URL? = Bundle.main.resourceURL?.appendingPathComponent("MediaPress")) {
        self.engine = engine
        do {
            guard let engine else { throw CocoaError(.fileNoSuchFile) }
            let data = try Data(contentsOf: engine.appendingPathComponent("presets.json"))
            formats = try JSONDecoder().decode([ExportFormat].self, from: data)
        } catch { status = "Open the packaged LocalPress app to use the media converter." }
    }

    /// Updated copies of the link downloader (yt-dlp). converter.py prefers one here when it is newer than
    /// the bundled copy and imports cleanly, so links keep working between LocalPress releases.
    static let downloaderFolder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalPress/Downloader", isDirectory: true)

    static func environment(engine: URL) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PYTHONHOME"] = engine.appendingPathComponent("runtime").path
        env["SSL_CERT_FILE"] = engine.appendingPathComponent("packages/certifi/cacert.pem").path
        env["PYTHONPATH"] = engine.appendingPathComponent("packages").path
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        env["LOCALPRESS_DOWNLOADER"] = downloaderFolder.path
        return env
    }

    func start(link: String, format: String, quality: String, folder: URL, clip: ClipRange? = nil) async {
        guard !running, let engine else { return }
        saved = nil
        uploader = nil
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: link), url.isFileURL || (["http", "https"].contains(url.scheme?.lowercased()) && url.host != nil) else {
            status = "Enter a full HTTP or HTTPS link."
            return
        }
        let worker = Process()
        worker.executableURL = engine.appendingPathComponent("runtime/bin/python3")
        guard FileManager.default.isExecutableFile(atPath: worker.executableURL!.path) else {
            status = "The bundled converter runtime is missing."
            return
        }
        let work = folder.appendingPathComponent(".localpress-" + UUID().uuidString)
        let pipe = Pipe()
        worker.arguments = ["-B", "-s", engine.appendingPathComponent("converter.py").path, link, format, quality, work.path]
        if let clip, let data = try? JSONEncoder().encode(clip) { worker.arguments?.append(String(decoding: data, as: UTF8.self)) }
        worker.environment = Self.environment(engine: engine)
        worker.standardOutput = pipe
        worker.standardError = pipe
        running = true
        cancelled = false
        fraction = nil
        status = "Reading video link…"
        defer {
            cleanup()
            process = nil
            running = false
        }
        do {
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: false)
            scratch = work
            try worker.run()
            process = worker
            var diagnostic = ""
            var output: URL?
            for try await line in pipe.fileHandleForReading.bytes.lines {
                guard let event = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
                    diagnostic = String(line.prefix(1000))
                    continue
                }
                if let stage = event["stage"] as? String, !cancelled {
                    status = stage + "…"
                    fraction = (event["fraction"] as? Double).map { min(1, max(0, $0)) }
                }
                if let failure = event["error"] as? String { diagnostic = failure }
                if let path = event["file"] as? String { output = URL(fileURLWithPath: path); uploader = event["uploader"] as? String }
            }
            worker.waitUntilExit()
            if let output, FileManager.default.fileExists(atPath: output.path) {
                saved = output
                status = "Saved " + output.lastPathComponent
            } else if cancelled {
                status = "Conversion cancelled."
            } else {
                status = diagnostic.isEmpty ? "Conversion failed (exit \(worker.terminationStatus))." : diagnostic
            }
        } catch {
            cancel()
            status = error.localizedDescription
        }
    }

    func cancel() {
        guard let process, process.isRunning else { return }
        cancelled = true
        let pid = process.processIdentifier
        kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
    }

    func cleanup() {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
        scratch = nil
    }
}

