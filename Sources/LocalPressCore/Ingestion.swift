import Foundation

public struct IngestionResult: Sendable {
    public var conversionFiles: [URL] = []
    public var tracks: [Track] = []
    public var issues: [String] = []
}

public extension MediaStore {
    func ingest(_ urls: [URL], progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async -> IngestionResult {
        var files: [URL] = [], result = IngestionResult()
        let convertible: Set<String> = ["flac", "wav", "aiff", "aif", "caf", "ogg", "opus", "wma", "aac", "mp4", "mov", "mkv", "webm", "m4v"]
        func collect(_ file: URL, explicit: Bool) {
            if convertible.contains(file.pathExtension.lowercased()) { result.conversionFiles.append(file) }
            else if explicit || MediaStore.formats.contains(file.pathExtension.lowercased()) { files.append(file) }
        }
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { file, error in
                        result.issues.append(file.lastPathComponent + ": " + error.localizedDescription); return true
                    })
                let found = enumerator?.compactMap { $0 as? URL } ?? []
                for file in found.sorted(by: { $0.path.localizedStandardCompare($1.path) == .orderedAscending })
                    where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    collect(file, explicit: false)
                }
            } else { collect(url, explicit: true) }
        }
        for start in stride(from: 0, to: files.count, by: 4) {
            let batch = files[start..<min(start + 4, files.count)]
            let read = await withTaskGroup(of: (Int, Result<Track, Error>).self) { group in
                for (offset, url) in batch.enumerated() {
                    group.addTask { (offset, Result { try self.inspect(url) }) }
                }
                var items: [(Int, Result<Track, Error>)] = []
                for await item in group { items.append(item) }
                return items.sorted { $0.0 < $1.0 }
            }
            for (offset, value) in read {
                switch value {
                case .success(let track): result.tracks.append(track)
                case .failure(let error): result.issues.append(files[start + offset].lastPathComponent + ": " + error.localizedDescription)
                }
            }
            await progress(start + batch.count, files.count)
        }
        return result
    }
}
