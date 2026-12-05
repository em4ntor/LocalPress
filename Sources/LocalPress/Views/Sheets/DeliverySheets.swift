import SwiftUI
import AppKit
import LocalPressCore

struct DeliverySheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @AppStorage("skipIdenticalFiles") private var skip = true

    var body: some View {
        let tracks = model.targets
        let custom = tracks.contains { t in Field.allCases.contains { $0.isMusicCustom && !model.project.value($0, for: t).isEmpty } }
        let errors = tracks.flatMap { t in model.media.validate(t, in: model.project).map { model.project.title(t) + " · " + $0 } }
        let issues = model.project.reviewIssues(for: tracks)

        SheetScaffold(title: tracks.count == 1 ? "Send or Export Track" : "Send or Export \(tracks.count) Tracks",
                      subtitle: summary(tracks), symbol: "square.and.arrow.up", width: 520) {
            Form {
                Section {
                    Picker("Destination", selection: $model.destination) {
                        ForEach(Destination.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    .pickerStyle(.radioGroup)
                    if model.destination != .folder {
                        Toggle("Skip byte-identical duplicates", isOn: $skip)
                    }
                } footer: {
                    Text(model.destination == .music
                         ? "Verified copies are kept in LocalPress so Music can reference them in place."
                         : "You’ll choose the folder next. Existing files are never overwritten.")
                }

                Section("Review") {
                    if issues.isEmpty {
                        Label("Metadata checks passed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    ForEach(issues) { issue in
                        Button {
                            model.conversionPage = nil; model.scope = .all; model.search = ""
                            model.sharedScope = false; model.inspector = true
                            model.selection = issue.tracks
                            dismiss()
                        } label: {
                            HStack {
                                Label(issue.title, systemImage: issue.symbol).foregroundStyle(.primary)
                                Spacer()
                                Text(quantity(issue.tracks.count, "track")).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Select these tracks to fix them")
                    }
                    ForEach(errors.prefix(4), id: \.self) { error in
                        Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }

                Section {
                    Label("Original files stay in place", systemImage: "lock.fill")
                    Label("Tags, artwork and encoded audio are verified on every copy", systemImage: "checkmark.seal.fill")
                    if model.destination != .folder {
                        Label("Music may ask for Automation access the first time", systemImage: "hand.raised.fill")
                    }
                    if custom {
                        Label("Featured artists and producers use custom tags that Music may not display", systemImage: "info.circle.fill")
                    }
                }
                .foregroundStyle(.secondary)
                .font(.callout)
            }
            .sheetForm(height: formHeight(review: max(1, issues.count) + min(4, errors.count), custom: custom))
        } footer: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button(model.destination == .music ? "Send to Music" : model.destination == .both ? "Export and Send…" : "Export…") {
                model.deliver(skip: skip)
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!errors.isEmpty || tracks.isEmpty || model.export != nil)
        }
    }

    /// Destination section plus one row per review line and note; long reviews scroll.
    private func formHeight(review: Int, custom: Bool) -> CGFloat {
        var rows = review + 2
        if model.destination != .folder { rows += 2 }   // skip toggle and the Music note
        if custom { rows += 1 }
        return min(540, 222 + 38 * CGFloat(rows))
    }

    private func summary(_ tracks: [Track]) -> String {
        let names = tracks.prefix(3).map(model.project.title).joined(separator: ", ")
        let more = tracks.count > 3 ? " and \(tracks.count - 3) more" : ""
        return (model.selection.isEmpty ? "Everything in " + model.heading + ": " : "") + names + more
    }
}

struct HistorySheet: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss

    var body: some View {
        let items = model.receipts.filter { $0.projectID == model.project.id }
        let latest = Dictionary(grouping: items, by: \.trackID).compactMapValues { $0.first }
        let failed = Set(latest.values.filter { $0.state == .failed }.map(\.trackID)).intersection(model.project.tracks.map(\.id))

        SheetScaffold(title: "Export History", subtitle: model.project.name, symbol: "clock.arrow.circlepath", width: 640) {
            Group {
                if items.isEmpty {
                    ContentUnavailableView("No Exports Yet", systemImage: "shippingbox",
                                           description: Text("Prepared files and Music import results appear here."))
                } else {
                    List(items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: symbol(item.state))
                                .font(.title3).foregroundStyle(color(item.state))
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                                    StatusBadge(text: item.state.rawValue, color: color(item.state))
                                    Spacer()
                                    Text(item.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Text(item.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            if let file = item.file {
                                Button { model.reveal([file]) } label: { Image(systemName: "magnifyingglass.circle") }
                                    .buttonStyle(.borderless)
                                    .font(.title3)
                                    .help("Show prepared file in Finder")
                                    .accessibilityLabel("Show in Finder")
                            }
                        }
                        .padding(.vertical, 4)
                        .contextMenu {
                            if let file = item.file {
                                Button("Show in Finder") { model.reveal([file]) }
                                Button("Copy Path") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(file.path, forType: .string)
                                }
                            }
                        }
                    }
                    .listStyle(.inset(alternatesRowBackgrounds: true))
                }
            }
            .frame(height: 360)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5) }
            .padding(.horizontal, 20).padding(.vertical, 10)
        } footer: {
            if !failed.isEmpty {
                Button("Select Failed Tracks") {
                    model.conversionPage = nil; model.scope = .all; model.search = ""; model.selection = failed; dismiss()
                }
            }
            Spacer()
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }

    private func symbol(_ state: DeliveryState) -> String {
        switch state {
        case .imported: return "checkmark.circle.fill"
        case .prepared: return "arrow.down.doc.fill"
        case .sending: return "exclamationmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .skipped: return "minus.circle.fill"
        }
    }
    private func color(_ state: DeliveryState) -> Color {
        switch state {
        case .imported, .prepared: return .green
        case .sending: return .orange
        case .failed: return .red
        case .skipped: return .secondary
        }
    }
}
