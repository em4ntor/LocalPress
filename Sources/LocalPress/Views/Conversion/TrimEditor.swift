import SwiftUI
import AVFoundation
import Combine
import LocalPressCore

/// Drag across a waveform to mark the ranges a conversion keeps. Each range becomes its own file.
struct TrimEditor: View {
    let files: [URL]
    @Binding var text: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var preview: PreviewPlayer

    @State private var file: URL?
    @State private var waveform: Waveform?
    @State private var loadError = ""
    @State private var ranges: [ClipRange] = []
    @State private var selected: Int?
    @State private var playhead = 0.0
    @State private var drag: DragMode?
    @State private var hoverX: CGFloat?
    @State private var audio: AVAudioPlayer?
    @State private var stopAt: Double?
    @State private var note = ""
    @FocusState private var focused: Bool

    private let ticker = Timer.publish(every: 1.0 / 30, on: .main, in: .common).autoconnect()
    private static let minimumLength = 0.2
    private static let edgeGrab: CGFloat = 7

    private enum DragMode {
        case create(anchor: Double)
        case resize(index: Int, start: Bool)
    }

    var body: some View {
        SheetScaffold(title: "Trim or Split", subtitle: subtitle, symbol: "waveform", width: 760) {
            VStack(alignment: .leading, spacing: 12) {
                if files.count > 1 {
                    Picker("Preview", selection: $file) {
                        ForEach(files, id: \.self) { Text($0.lastPathComponent).tag(Optional($0)) }
                    }
                    .fixedSize()
                }
                waveformArea
                    .frame(height: 150)
                transport
                rangeList
                if !note.isEmpty { Label(note, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        } footer: {
            Button("Clear All") { ranges = []; selected = nil }.disabled(ranges.isEmpty)
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Use \(ranges.isEmpty ? "Whole File" : quantity(ranges.count, "Range"))") {
                text = ClipRange.text(ranges); dismiss()
            }
            .keyboardShortcut(.defaultAction)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.space) { togglePlay(); return .handled }
        .onDeleteCommand { deleteSelected() }
        .onAppear {
            focused = true
            if preview.playing, let track = preview.track { preview.toggle(track) }
            do { ranges = try ClipRange.parse(text) }
            catch { note = "The typed ranges couldn’t be read, so they were left out: " + error.localizedDescription }
            file = files.first
        }
        .onDisappear { audio?.stop() }
        .task(id: file) { await load() }
        .onReceive(ticker) { _ in tick() }
    }

    private var subtitle: String {
        "Drag across the waveform to add a range. Drag a range’s edge to adjust it. Ranges apply to every source."
    }

    // MARK: Waveform

    private var waveformArea: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.5))
                if let waveform {
                    Canvas { context, size in draw(waveform, in: context, size: size) }
                        .contentShape(Rectangle())
                        .gesture(dragGesture(width: size.width, duration: waveform.duration))
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let point):
                                hoverX = point.x
                                if edge(at: point.x, width: size.width, duration: waveform.duration) != nil {
                                    NSCursor.resizeLeftRight.set()
                                } else { NSCursor.iBeam.set() }
                            case .ended:
                                hoverX = nil; NSCursor.arrow.set()
                            }
                        }
                } else if !loadError.isEmpty {
                    ContentUnavailableView("No Preview", systemImage: "waveform.slash", description: Text(loadError))
                } else {
                    ProgressView("Reading audio…").controlSize(.small)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let waveform {
                    HStack {
                        Text("0:00")
                        Spacer()
                        if let hoverX { Text(ClipRange.format(time(hoverX, width: size.width, duration: waveform.duration))) }
                        Spacer()
                        Text(timeLabel(waveform.duration))
                    }
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.bottom, 4)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func draw(_ waveform: Waveform, in context: GraphicsContext, size: CGSize) {
        let duration = max(waveform.duration, 0.001)
        func x(_ t: Double) -> CGFloat { CGFloat(t / duration) * size.width }
        let mid = (size.height - 14) / 2
        // Ranges sit behind the waveform.
        for (i, range) in ranges.enumerated() {
            let rect = CGRect(x: x(range.start), y: 0, width: max(1, x(range.end) - x(range.start)), height: size.height)
            context.fill(Path(rect), with: .color(Color.accentColor.opacity(i == selected ? 0.32 : 0.16)))
            if i == selected {
                for edge in [rect.minX, rect.maxX] {
                    context.fill(Path(CGRect(x: edge - 1.5, y: 0, width: 3, height: size.height)), with: .color(.accentColor))
                }
            }
            context.draw(Text("\(i + 1)").font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor),
                         at: CGPoint(x: rect.minX + 9, y: 10))
        }
        // Peaks, mirrored around the centre line. Inside a range they use the accent colour.
        let bars = waveform.peaks.count
        let step = size.width / CGFloat(bars)
        for (i, peak) in waveform.peaks.enumerated() {
            let t = (Double(i) + 0.5) / Double(bars) * duration
            let inside = ranges.contains { $0.start <= t && t <= $0.end }
            let height = max(1, CGFloat(peak) * mid * 0.95)
            let rect = CGRect(x: CGFloat(i) * step, y: mid - height + 1, width: max(1, step - 0.5), height: height * 2)
            context.fill(Path(rect), with: .color(inside ? Color.accentColor : Color.secondary.opacity(0.55)))
        }
        // Playhead.
        context.fill(Path(CGRect(x: x(playhead) - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.primary))
    }

    private func time(_ x: CGFloat, width: CGFloat, duration: Double) -> Double {
        min(duration, max(0, Double(x / max(width, 1)) * duration))
    }

    private func edge(at x: CGFloat, width: CGFloat, duration: Double) -> (index: Int, start: Bool)? {
        let scale = width / CGFloat(max(duration, 0.001))
        let order = selected.map { [$0] + ranges.indices.filter { $0 != selected } } ?? Array(ranges.indices)
        for i in order {
            if abs(CGFloat(ranges[i].start) * scale - x) <= Self.edgeGrab { return (i, true) }
            if abs(CGFloat(ranges[i].end) * scale - x) <= Self.edgeGrab { return (i, false) }
        }
        return nil
    }

    private func dragGesture(width: CGFloat, duration: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let now = time(value.location.x, width: width, duration: duration)
                if drag == nil {
                    if let grab = edge(at: value.startLocation.x, width: width, duration: duration) {
                        drag = .resize(index: grab.index, start: grab.start)
                        selected = grab.index
                    } else if abs(value.translation.width) >= 3 {
                        drag = .create(anchor: time(value.startLocation.x, width: width, duration: duration))
                    } else { return }
                }
                switch drag {
                case .create(let anchor):
                    let range = ClipRange(start: min(anchor, now), end: max(anchor, now))
                    if let i = pendingIndex, ranges.indices.contains(i) {
                        ranges[i] = range
                    } else {
                        ranges.append(range); selected = ranges.count - 1; pendingIndex = selected
                    }
                case .resize(let i, let start):
                    guard ranges.indices.contains(i) else { return }
                    let r = ranges[i]
                    ranges[i] = start ? ClipRange(start: min(now, r.end - Self.minimumLength), end: r.end)
                                      : ClipRange(start: r.start, end: max(now, r.start + Self.minimumLength))
                case nil: break
                }
            }
            .onEnded { value in
                defer { drag = nil; pendingIndex = nil }
                if drag == nil {
                    // A click: select the range under the pointer, or move the playhead.
                    let t = time(value.location.x, width: width, duration: duration)
                    if let hit = ranges.indices.last(where: { ranges[$0].start <= t && t <= ranges[$0].end }) {
                        selected = hit
                    } else {
                        selected = nil
                    }
                    seek(t)
                    return
                }
                if let i = pendingIndex, ranges.indices.contains(i), ranges[i].length < Self.minimumLength {
                    ranges.remove(at: i); selected = nil
                }
            }
    }
    @State private var pendingIndex: Int?

    // MARK: Transport and list

    private var transport: some View {
        HStack(spacing: 10) {
            Button { togglePlay() } label: {
                Label(audio?.isPlaying == true ? "Pause" : selected != nil ? "Play Range" : "Play",
                      systemImage: audio?.isPlaying == true ? "pause.fill" : "play.fill")
            }
            .disabled(waveform == nil)
            Text(ClipRange.format(playhead)).monospacedDigit().foregroundStyle(.secondary)
            Spacer()
            Button("Add Range at Playhead") { addAtPlayhead() }
                .disabled(waveform == nil)
                .help("Add a 30-second range starting at the playhead")
            Button("Split at Playhead") { split() }
                .disabled(waveform == nil)
                .help("Split the selected range in two, or the whole file if nothing is selected")
        }
        .controlSize(.small)
    }

    private var rangeList: some View {
        Group {
            if ranges.isEmpty {
                Text("No ranges yet. The whole file will be converted.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 60)
            } else {
                List(selection: $selected) {
                    ForEach(Array(ranges.enumerated()), id: \.offset) { i, range in
                        HStack {
                            Text("\(i + 1)").font(.callout.weight(.semibold)).foregroundStyle(.tint).frame(width: 20)
                            Text(ClipRange.format(range.start) + " – " + ClipRange.format(range.end)).monospacedDigit()
                            Spacer()
                            Text(String(format: "%.1f s", range.length)).monospacedDigit().foregroundStyle(.secondary)
                            Button { selected = i; deleteSelected() } label: { Image(systemName: "minus.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary)
                                .help("Remove range \(i + 1)")
                        }
                        .tag(i)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .frame(height: min(130, CGFloat(ranges.count) * 26 + 8))
            }
        }
    }

    // MARK: Actions

    private func load() async {
        audio?.stop(); audio = nil; waveform = nil; loadError = ""
        guard let file else { return }
        do {
            waveform = try await Task.detached(priority: .userInitiated) { try Waveform.load(file) }.value
            audio = try? AVAudioPlayer(contentsOf: file)
            audio?.prepareToPlay()
            playhead = min(playhead, waveform?.duration ?? 0)
        } catch { loadError = error.localizedDescription }
    }

    private func togglePlay() {
        guard let audio else { return }
        if audio.isPlaying { audio.pause(); stopAt = nil; return }
        if let i = selected, ranges.indices.contains(i) {
            audio.currentTime = ranges[i].start; stopAt = ranges[i].end
        } else {
            audio.currentTime = playhead; stopAt = nil
        }
        audio.play()
    }

    private func tick() {
        guard let audio, audio.isPlaying else { return }
        playhead = audio.currentTime
        if let stopAt, playhead >= stopAt { audio.pause(); self.stopAt = nil; playhead = stopAt }
    }

    private func seek(_ t: Double) {
        playhead = t
        audio?.currentTime = t
    }

    private func deleteSelected() {
        guard let i = selected, ranges.indices.contains(i) else { return }
        ranges.remove(at: i); selected = nil
    }

    private func addAtPlayhead() {
        guard let duration = waveform?.duration else { return }
        let start = min(playhead, max(0, duration - Self.minimumLength))
        ranges.append(ClipRange(start: start, end: min(duration, start + 30)))
        selected = ranges.count - 1
    }

    private func split() {
        guard let duration = waveform?.duration else { return }
        let target = selected.flatMap { ranges.indices.contains($0) ? $0 : nil }
        let range = target.map { ranges[$0] } ?? ClipRange(start: 0, end: duration)
        guard playhead - range.start >= Self.minimumLength, range.end - playhead >= Self.minimumLength else {
            note = "Move the playhead inside the " + (target == nil ? "file" : "selected range") + " first."
            return
        }
        let parts = [ClipRange(start: range.start, end: playhead), ClipRange(start: playhead, end: range.end)]
        if let target { ranges.replaceSubrange(target...target, with: parts) } else { ranges += parts }
        selected = nil; note = ""
    }
}
