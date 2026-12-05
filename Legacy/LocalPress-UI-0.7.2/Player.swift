import SwiftUI
import AVFoundation
import LocalPressCore

@MainActor final class PreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var track: Track?
    @Published var playing = false
    @Published var position = 0.0
    @Published var volume: Double = 0.8 { didSet { audio?.volume = Float(volume) } }
    @Published var failure: String?
    private var audio: AVAudioPlayer?
    private var timer: Timer?
    var duration: Double { audio?.duration ?? 0 }
    func toggle(_ next: Track) {
        do {
            if track?.id != next.id {
                stop(); audio = try AVAudioPlayer(contentsOf: next.source); audio?.delegate = self
                audio?.volume = Float(volume); track = next
            }
            if playing { audio?.pause(); pauseTimer() }
            else {
                guard audio?.play() == true else { throw PressError("Audio preview could not start.") }
                playing = true
                timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.position = self?.audio?.currentTime ?? 0 }
                }
            }
        } catch { stop(); failure = error.localizedDescription }
    }
    func seek(_ value: Double) { audio?.currentTime = value; position = value }
    func stop() { audio?.stop(); pauseTimer(); audio = nil; track = nil; position = 0 }
    private func pauseTimer() { playing = false; timer?.invalidate(); timer = nil }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in guard self.audio === player else { return }; self.pauseTimer(); self.seek(0) }
    }
}

struct Transport: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var player: PreviewPlayer
    var current: Track? { player.track ?? model.selected.first ?? model.visible.first }
    func step(_ direction: Int) {
        let tracks = model.visible
        guard !tracks.isEmpty else { return }
        let i = tracks.firstIndex { $0.id == current?.id } ?? 0
        let next = tracks[(i + direction + tracks.count) % tracks.count]
        if next.id == player.track?.id { player.seek(0) } else { player.toggle(next) }
    }
    var body: some View {
        HStack(spacing: 12) {
            Button { step(-1) } label: { Image(systemName: "backward.end.fill") }.help("Previous track")
            Button { if let track = model.selected.count == 1 ? model.selected.first : current { player.toggle(track) } } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 30, height: 30).background(Color.press.opacity(0.12), in: Circle()).foregroundStyle(Color.press)
            }.keyboardShortcut(.space, modifiers: []).help("Play or pause")
            Button { step(1) } label: { Image(systemName: "forward.end.fill") }.help("Next track")
            Divider().frame(height: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(player.track.map(model.project.title) ?? (model.busy ? "Working…" : "Audio preview")).font(.callout.weight(.medium)).lineLimit(1)
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if player.track != nil {
                Text(timeLabel(player.position)).font(.caption).monospacedDigit()
                Slider(value: Binding(get: { player.position }, set: player.seek), in: 0...max(player.duration, 1)).frame(minWidth: 45, maxWidth: 130).accessibilityLabel("Seek")
                Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
                Slider(value: $player.volume).frame(width: 50).accessibilityLabel("Volume")
            }
            Spacer()
            if model.busy { ProgressView().controlSize(.small) }
        }.buttonStyle(.borderless).padding(.horizontal, 18)
        .onChange(of: player.failure) {
            if let message = player.failure { player.failure = nil; model.report([message]) }
        }
    }
}
