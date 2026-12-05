import SwiftUI

struct ConversionPreset: Codable, Identifiable {
    var id = UUID()
    let name: String
    let format: String
    let quality: String
    let folder: URL
    let add: Bool
    var music: Bool?
    var archive: Bool?
}

struct ConversionPresets: View {
    @ObservedObject var draft: ConversionDraft
    let formats: [ExportFormat]
    @AppStorage("savedConversionPresets") private var stored = Data()
    @State private var saving = false
    @State private var name = ""
    @State private var error = ""
    private var presets: [ConversionPreset] {
        (try? JSONDecoder().decode([ConversionPreset].self, from: stored)) ?? []
    }

    var body: some View {
        HStack {
            Menu("Saved presets") {
                ForEach(presets) { preset in
                    Button(preset.name) {
                        draft.format = preset.format
                        draft.quality = preset.quality
                        draft.folder = preset.folder
                        draft.addToProject = preset.add
                        draft.music = preset.music ?? false
                        draft.archive = preset.archive ?? false
                    }.disabled(formats.first { $0.name == preset.format }?.qualities.contains(preset.quality) != true)
                }
                if !presets.isEmpty {
                    Divider()
                    Menu("Remove preset") {
                        ForEach(presets) { p in Button(p.name) { persist(presets.filter { $0.id != p.id }) } }
                    }
                }
            }.disabled(presets.isEmpty).fixedSize()
            Button("Save settings as preset…") { name = ""; saving = true }.disabled(formats.isEmpty)
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        }.sheet(isPresented: $saving) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save conversion preset").font(.title2.bold())
                TextField("Preset name", text: $name)
                Text(draft.format + " · " + draft.quality + (["M4A", "MP3"].contains(draft.format) && draft.addToProject ? " · Add to project" : " · Export only"))
                Text(draft.folder.path).font(.caption)
                HStack {
                    Spacer(); Button("Cancel") { saving = false }
                    Button("Save") {
                        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let preset = ConversionPreset(name: clean, format: draft.format, quality: draft.quality,
                                                      folder: draft.folder, add: ["MP3","M4A"].contains(draft.format) && draft.addToProject, music: draft.music, archive: draft.archive)
                        persist(presets + [preset]); saving = false
                    }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        presets.contains { $0.name.localizedCaseInsensitiveCompare(name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame })
                }
            }.padding(24).frame(width: 390)
        }
    }
    private func persist(_ values: [ConversionPreset]) {
        do { stored = try JSONEncoder().encode(values); error = "" }
        catch { self.error = error.localizedDescription }
    }
}
