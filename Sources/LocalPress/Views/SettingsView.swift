import SwiftUI
import LocalPressCore

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            PresetSettings().tabItem { Label("Presets", systemImage: "slider.horizontal.3") }
        }
        .frame(width: 520)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var model: Workspace
    @AppStorage("skipIdenticalFiles") private var skip = true
    @AppStorage("defaultConversionFolder") private var folder = ""
    @StateObject private var downloader = LinkDownloader()

    var body: some View {
        Form {
            Section("Export") {
                Toggle("Skip byte-identical duplicates when sending to Music", isOn: $skip)
            }
            Section("Conversion") {
                LabeledContent("Default Folder") {
                    HStack(spacing: 6) {
                        let url = ConversionDraft.defaultFolder
                        FileIcon(url: url)
                        Text(url.lastPathComponent)
                        Button("Choose…") {
                            if let picked = choosePanel(directories: true, files: false, prompt: "Use Folder", start: url).first {
                                folder = picked.path
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }
            Section {
                LabeledContent("yt-dlp") {
                    HStack(spacing: 8) {
                        Text(downloader.status).foregroundStyle(.secondary)
                        if downloader.busy { ProgressView().controlSize(.small) }
                        Button("Check for Update") { Task { await downloader.update() } }
                            .controlSize(.small)
                            .disabled(downloader.busy)
                    }
                }
            } header: {
                Text("Link Downloader")
            } footer: {
                Text("Sites change often. If links stop converting, check for a newer downloader.")
            }
            Section {
                LabeledContent("Workspace Data") {
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: model.media.root, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([model.media.root])
                    }
                }
                LabeledContent("Prepared Music Files") {
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: model.media.prepared, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([model.media.prepared])
                    }
                }
            } header: {
                Text("Storage")
            } footer: {
                Text("Keep prepared files available. Music can reference them in place.")
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
        .task { await downloader.load() }
    }
}

private struct PresetSettings: View {
    @AppStorage(ConversionPreset.storageKey) private var stored = Data()
    @State private var selection = Set<UUID>()

    var body: some View {
        let presets = ConversionPreset.decode(stored)
        Form {
            Section {
                if presets.isEmpty {
                    Text("Save conversion settings from the Convert page to reuse them here.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(presets) { preset in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                Text(preset.summary).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                stored = ConversionPreset.encode(presets.filter { $0.id != preset.id })
                            } label: { Image(systemName: "minus.circle.fill") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.red)
                                .help("Remove preset")
                        }
                    }
                }
            } header: {
                Text("Conversion Presets")
            }
        }
        .formStyle(.grouped)
        .frame(height: 380)
    }
}
