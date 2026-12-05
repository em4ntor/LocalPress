import SwiftUI
import LocalPressCore

struct ReviewIssue: Identifiable {
    let title: String
    let tracks: Set<UUID>
    var id: String { title }
}

extension Project {
    func reviewIssues(for delivery: [Track]) -> [ReviewIssue] {
        let selected = Set(delivery.map(\.id))
        var issues = [ReviewIssue]()
        func issue(_ title: String, _ candidates: [Track]) {
            let ids = Set(candidates.map(\.id)).intersection(selected)
            if !ids.isEmpty { issues.append(ReviewIssue(title: title, tracks: ids)) }
        }
        issue("Missing artwork", delivery.filter { cover(for: $0) == nil })
        issue("Missing album artist", delivery.filter { value(.albumArtist, for: $0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
        func parts(_ field: Field, _ track: Track) -> [Int] {
            value(field, for: track).split(separator: "/").compactMap { Int($0) }
        }
        let groups = Dictionary(grouping: tracks) { t in
            if let release = t.releaseID { return release.uuidString }
            let album = value(.album, for: t)
            return album.isEmpty ? t.id.uuidString : album + "\u{0}" + value(.albumArtist, for: t)
        }
        var repeats = [Track](), discs = [Track]()
        for group in groups.values where group.contains(where: { selected.contains($0.id) }) {
            var positions = [String: [Track]]()
            let totals = Set(group.compactMap { parts(.disc, $0).dropFirst().first })
            let numbered = group.contains { !parts(.disc, $0).isEmpty }
            for t in group {
                let disc = parts(.disc, t)
                if totals.count > 1 || (numbered && disc.isEmpty) || (disc.first ?? 1) > (totals.max() ?? Int.max) {
                    discs.append(t)
                }
                if let n = parts(.track, t).first {
                    positions["\(disc.first ?? 1)/\(n)", default: []].append(t)
                }
            }
            repeats += positions.values.filter { $0.count > 1 }.flatMap { $0 }
        }
        issue("Repeated track number on the same disc", repeats)
        issue("Inconsistent disc numbering", discs)
        return issues
    }
}

struct DeliveryReview: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let tracks: [Track]
    var body: some View {
        let issues = model.project.reviewIssues(for: tracks)
        if issues.isEmpty {
            Label("Metadata checks passed", systemImage: "checkmark.circle")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Review before exporting").font(.headline)
                ForEach(issues) { issue in
                    Button {
                        model.conversionPage = nil; model.scope = .all; model.search = ""
                        model.sharedScope = false; model.inspector = true
                        model.selection = issue.tracks
                        dismiss()
                    } label: {
                        HStack { Text(issue.title); Spacer(); Text(quantity(issue.tracks.count, "track")); Image(systemName: "chevron.right") }
                    }.buttonStyle(.link)
                }
            }
        }
    }
}

struct DuplicateComparison: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    @Environment(\.dismiss) var dismiss
    let tracks: [Track]
    @State private var keep: Track?
    var body: some View {
        Text("Compare possible duplicates").font(.title2.bold())
        ScrollView {
            HStack(alignment: .top, spacing: 22) {
                ForEach(tracks.prefix(2)) { t in
                    VStack(alignment: .leading, spacing: 8) {
                        CoverView(url: model.project.cover(for: t).map(model.media.coverURL), large: true).frame(width: 86, height: 86)
                        Text(model.project.title(t)).font(.headline)
                        Text(t.source.path).font(.caption).textSelection(.enabled)
                        Text(t.format + " · " + timeLabel(t.duration) + " · " + ByteCountFormatter.string(fromByteCount: t.bytes, countStyle: .file))
                        Button(player.playing && player.track?.id == t.id ? "Pause" : "Play") { player.toggle(t) }
                        Button("Keep this entry") { keep = t }
                        Divider()
                        ForEach(Field.allCases.filter { field in tracks.contains { !model.project.value(field, for: $0).isEmpty } }) { field in
                            Text(field.label).font(.caption).foregroundStyle(.secondary)
                            Text(model.project.value(field, for: t).orDash).textSelection(.enabled)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.frame(maxHeight: 375)
        HStack { Spacer(); Button("Done") { dismiss() } }
        .onDisappear { player.stop() }
        .confirmationDialog("Remove the other entry from this workspace?", isPresented: Binding(get: { keep != nil }, set: { if !$0 { keep = nil } }), presenting: keep) { kept in
            Button("Keep selected entry and remove the other", role: .destructive) {
                model.keepDuplicate(kept, comparing: tracks)
                dismiss()
            }
        } message: { kept in Text("Keep " + kept.source.lastPathComponent + ". Both source files stay on disk.") }
    }
}
