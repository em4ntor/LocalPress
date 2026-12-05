import SwiftUI

enum ConversionPage: String, CaseIterable {
    case convert = "Convert", queue = "Queue", history = "Past Conversions"
    var icon: String {
        switch self {
        case .convert: return "arrow.triangle.2.circlepath"
        case .queue: return "list.bullet.rectangle"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

final class ConversionDraft: ObservableObject {
    @Published var input = ""
    @Published var files = [URL]()
    @Published var ranges = ""
    @Published var music = false
    @Published var archive = false
    @Published var addToProject = true
    @Published var format = "MP3"
    @Published var quality = "320 kbps"
    @Published var folder = ConversionDraft.defaultFolder

    static var defaultFolder: URL {
        if let path = UserDefaults.standard.string(forKey: "defaultConversionFolder"), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    func apply(_ preset: ConversionPreset) {
        format = preset.format
        quality = preset.quality
        folder = preset.folder
        addToProject = preset.add
        music = preset.music ?? false
        archive = preset.archive ?? false
    }
}

struct ConversionPreset: Codable, Identifiable {
    var id = UUID()
    let name: String
    let format: String
    let quality: String
    let folder: URL
    let add: Bool
    var music: Bool?
    var archive: Bool?

    var summary: String {
        let after = !["M4A", "MP3"].contains(format) || !add ? "Export only" : music == true ? "Send to Music" : "Edit in project"
        return [format, quality, after].joined(separator: " · ") + (archive == true ? " · FLAC copy" : "")
    }

    static let storageKey = "savedConversionPresets"
    static func decode(_ data: Data) -> [ConversionPreset] {
        (try? JSONDecoder().decode([ConversionPreset].self, from: data)) ?? []
    }
    static func encode(_ presets: [ConversionPreset]) -> Data {
        (try? JSONEncoder().encode(presets)) ?? Data()
    }
}
