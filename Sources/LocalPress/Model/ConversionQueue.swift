import Foundation
import SwiftUI
import LocalPressCore

struct ConversionJob: Codable, Identifiable {
    enum Stage: String, Codable {
        case queued, converting, cancelling, chooseExisting, adding, sendingToMusic, finished, failed, cancelled
    }

    var isPast: Bool {
        switch stage {
        case .finished, .failed, .cancelled: return true
        default: return false
        }
    }

    var submittedAt: Date? = Date()
    var id = UUID()
    let link: String
    var format: String
    var quality: String
    let folder: URL
    let projectID: UUID
    let projectName: String
    var addToProject: Bool
    var music: Bool?
    var exactFormat: Bool?
    var clip: ClipRange?
    var stage = Stage.queued
    var output: URL?
    var uploader: String?
    var reuseID: UUID?
    var convertAgain = false
    var detail = ""
}

@MainActor
final class ConversionQueue: ObservableObject {
    @Published private(set) var jobs: [ConversionJob] = []
    @Published var notice = ""
    let engine: Conversion
    private unowned let model: Workspace
    private let musicSender: (URL, Track, Project) throws -> String
    private let journal: URL
    private var processing = false
    private var stopped = false

    init(model: Workspace, resource: URL? = Bundle.main.resourceURL?.appendingPathComponent("MediaPress"),
         musicSender: @escaping (URL, Track, Project) throws -> String = MusicDelivery.add) {
        self.musicSender = musicSender
        engine = Conversion(engine: resource)
        self.model = model
        journal = model.media.root.appendingPathComponent("conversions.json")
        if FileManager.default.fileExists(atPath: journal.path) {
            do {
                jobs = try JSONDecoder().decode([ConversionJob].self, from: Data(contentsOf: journal))
                for i in jobs.indices {
                    switch jobs[i].stage {
                    case .cancelling: jobs[i].stage = .cancelled
                    case .converting:
                        jobs[i].stage = .failed
                        jobs[i].detail = "Conversion interrupted. Retry to continue."
                    case .sendingToMusic:
                        jobs[i].stage = .failed
                        jobs[i].detail = "Music handoff interrupted. Check Music and Export history before retrying."
                    case .adding: jobs[i].stage = .queued
                    default: break
                    }
                }
            } catch { notice = "Could not read conversion history. " + error.localizedDescription }
        }
    }

    var pending: Int { jobs.filter { !$0.isPast }.count }

    func enqueue(_ links: [String], format: String, quality: String, folder: URL, add: Bool, music: Bool = false, ranges: [ClipRange] = [], exactFormat: Bool = false) {
        for link in links {
            for clip: ClipRange? in ranges.isEmpty ? [nil] : ranges.map(Optional.some) {
                jobs.append(ConversionJob(link: link, format: format, quality: quality, folder: folder,
                                      projectID: model.project.id, projectName: model.project.name, addToProject: add || music, music: music, exactFormat: exactFormat, clip: clip))
            }
        }
        save()
        resume()
    }

    func resume() {
        guard !processing, !stopped else { return }
        processing = true
        Task {
            defer { processing = false }
            while !stopped, let i = jobs.firstIndex(where: { $0.stage == .queued }) {
                await run(i)
            }
        }
    }

    private func run(_ i: Int) async {
        let job = jobs[i]
        if let file = job.output, !FileManager.default.fileExists(atPath: file.path) {
            jobs[i].output = nil
        }
        if jobs[i].output == nil {
            if !job.convertAgain, URL(string: job.link)?.isFileURL != true, let prior = jobs.last(where: {
                $0.id != job.id && (job.exactFormat != true || ($0.format == job.format && $0.quality == job.quality)) && $0.link == job.link && $0.clip == job.clip && $0.output.map {
                    FileManager.default.fileExists(atPath: $0.path) &&
                    (!job.addToProject || MediaStore.formats.contains($0.pathExtension.lowercased()))
                } == true
            }) {
                jobs[i].reuseID = prior.id
                jobs[i].stage = .chooseExisting
                save()
                return
            }
            jobs[i].stage = .converting
            save()
            await engine.start(link: job.link, format: job.format, quality: job.quality, folder: job.folder, clip: job.clip)
            guard !stopped else { return }
            guard let output = engine.saved else {
                jobs[i].stage = jobs[i].stage == .cancelling ? .cancelled : .failed
                jobs[i].detail = engine.status
                save()
                return
            }
            jobs[i].output = output
            jobs[i].uploader = engine.uploader
        }
        if job.addToProject, let file = jobs[i].output {
            jobs[i].stage = .adding
            save()
            do {
                let track = try await model.addConverted(file, uploader: jobs[i].uploader, projectID: job.projectID)
                model.flush()
                if job.music == true, let project = model.library.projects.first(where: { $0.id == job.projectID }) {
                    let store = model.media
                    if model.receipts.contains(where: { $0.digest == track.digest && $0.state == .imported }) {
                        jobs[i].detail = "Already delivered to Music"
                    } else {
                        guard !model.receipts.contains(where: { $0.digest == track.digest && $0.state == .sending }) else {
                            throw PressError("An earlier handoff needs review in Export history.")
                        }
                        jobs[i].stage = .sendingToMusic
                        save()
                        let send = musicSender
                        let receipt = try await Task.detached {
                            try store.deliver(track, project: project, destination: store.prepared, toMusic: true, send: send)
                        }.value
                        model.receipts.insert(receipt, at: 0)
                        guard receipt.state == .imported else { throw PressError(receipt.detail) }
                        jobs[i].detail = receipt.detail
                    }
                }
            } catch {
                jobs[i].stage = .failed
                jobs[i].detail = error.localizedDescription
                save()
                return
            }
        }
        jobs[i].stage = .finished
        save()
    }

    func existing(for job: ConversionJob) -> ConversionJob? {
        jobs.first { $0.id == job.reuseID }
    }

    func resolve(_ job: ConversionJob, reuse: Bool) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        if reuse, let previous = existing(for: job), let file = previous.output,
           FileManager.default.fileExists(atPath: file.path) {
            jobs[i].output = file
            jobs[i].format = previous.format
            jobs[i].quality = previous.quality
            jobs[i].uploader = previous.uploader
        }
        jobs[i].convertAgain = true
        requeue(i)
    }

    func retry(_ job: ConversionJob, add: Bool = false) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        if add { jobs[i].addToProject = true }
        requeue(i)
    }

    private func requeue(_ i: Int) {
        jobs[i].stage = .queued
        jobs[i].detail = ""
        save()
        resume()
    }

    func cancel(_ job: ConversionJob) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        if jobs[i].stage == .converting {
            jobs[i].stage = .cancelling
            engine.cancel()
        } else {
            jobs[i].stage = .cancelled
        }
        save()
    }

    func stop() {
        stopped = true
        engine.cancel()
        engine.cleanup()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(jobs).write(to: journal, options: .atomic)
        } catch { notice = "Could not save conversion history. " + error.localizedDescription }
    }
}
