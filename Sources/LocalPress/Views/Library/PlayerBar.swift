import SwiftUI
import LocalPressCore

/// Preview transport and workspace status, styled after the Music mini player.
struct PlayerBar: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer

    private var current: Track? { player.track ?? model.selected.first ?? model.visible.first }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                transport
                display.frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                volume
            }
            .padding(.horizontal, 16)
            .frame(height: 58)
        }
        .background(.bar)
    }

    private var transport: some View {
        HStack(spacing: 14) {
            Button { step(-1) } label: { Image(systemName: "backward.fill") }
                .help("Previous track")
            Button {
                if let track = model.selected.count == 1 ? model.selected.first : current { player.toggle(track) }
            } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 20))
                    .frame(width: 24)
                    .contentTransition(.symbolEffect(.replace))
            }
            .help(player.playing ? "Pause" : "Play")
            Button { step(1) } label: { Image(systemName: "forward.fill") }
                .help("Next track")
        }
        .font(.system(size: 14))
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .disabled(model.visible.isEmpty && player.track == nil)
    }

    private var display: some View {
        HStack(spacing: 10) {
            Group {
                if model.export != nil {
                    Image(systemName: model.export?.toMusic == true ? "music.note" : "square.and.arrow.up")
                        .font(.system(size: 16, weight: .medium)).foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                } else if let track = player.track {
                    CoverView(url: model.project.cover(for: track).map(model.media.coverURL))
                } else {
                    PressMark()
                }
            }
            .frame(width: 38, height: 38)

            VStack(spacing: 3) {
                if let export = model.export {
                    Text(export.cancelling ? "Stopping after this track…"
                         : (export.toMusic ? "Sending to Music · " : "Exporting · ") + "\(min(export.completed + 1, export.total)) of \(export.total)")
                        .font(.callout.weight(.medium)).lineLimit(1)
                    HStack(spacing: 8) {
                        ProgressView(value: export.fraction).progressViewStyle(.linear).controlSize(.small)
                        Text(export.current).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .frame(maxWidth: 180, alignment: .leading)
                    }
                } else if let track = player.track {
                    Text(model.project.title(track)).font(.callout.weight(.medium)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(timeLabel(player.position)).frame(width: 36, alignment: .trailing)
                        Slider(value: Binding(get: { player.position }, set: player.seek), in: 0...max(player.duration, 1))
                            .controlSize(.mini)
                            .accessibilityLabel("Playback position")
                        Text("-" + timeLabel(max(0, player.duration - player.position))).frame(width: 40, alignment: .leading)
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                } else {
                    Text(model.busy ? "Working…" : "LocalPress").font(.callout.weight(.medium))
                    Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            if model.export != nil {
                Button("Stop") { model.cancelExport() }
                    .controlSize(.small)
                    .disabled(model.export?.cancelling == true)
                    .help("Stop after the track being prepared finishes. Finished files are kept.")
            } else if model.busy {
                ProgressView().controlSize(.small)
            } else if player.track != nil {
                Button { player.stop() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help("Stop preview")
            } else {
                Color.clear.frame(width: 16)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .modifier(PlayerDisplaySurface())
        .help(player.track == nil ? model.status : "")
    }

    private var volume: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
            Slider(value: $player.volume, in: 0...1).controlSize(.mini).frame(width: 80)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func step(_ direction: Int) {
        let tracks = model.visible
        guard !tracks.isEmpty else { return }
        let i = tracks.firstIndex { $0.id == current?.id } ?? 0
        let next = tracks[(i + direction + tracks.count) % tracks.count]
        if next.id == player.track?.id { player.seek(0) } else { player.toggle(next) }
    }
}

/// The "LCD" behind the now-playing display: glass on macOS 26, an inset well before.
private struct PlayerDisplaySurface: ViewModifier {
    func body(content: Content) -> some View {
        if Content.usesLiquidGlass {
            content.floatingSurface(.rounded(10))
        } else {
            content
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5) }
        }
    }
}
