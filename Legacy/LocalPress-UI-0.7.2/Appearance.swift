import SwiftUI
import ImageIO

extension Color {
    static let press = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.69, green: 0.66, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.31, green: 0.24, blue: 0.75, alpha: 1)
    })
    static let lagoon = Color(red: 0.24, green: 0.71, blue: 0.72)
}

struct StudioSurface: View {
    var body: some View {
        LinearGradient(colors: [.press.opacity(0.09), .clear, .lagoon.opacity(0.06)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .background(Color(nsColor: .windowBackgroundColor))
            .accessibilityHidden(true)
    }
}

struct PressMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [.indigo, .teal], startPoint: .bottomLeading, endPoint: .topTrailing))
            Canvas { ctx, size in
                let u = size.width / 32
                for diameter in [19.0, 14.0, 9.0] {
                    let side = diameter * u
                    let rect = CGRect(x: (size.width-side)/2, y: (size.height-side)/2, width: side, height: side)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)), lineWidth: u * 1.25)
                }
                ctx.fill(Path(ellipseIn: CGRect(x: 14.5*u, y: 14.5*u, width: 3*u, height: 3*u)), with: .color(.white))
            }
        }.aspectRatio(1, contentMode: .fit)
    }
}

struct RecordSleeve: View {
    @Environment(\.colorScheme) var appearance
    var body: some View {
        Canvas { ctx, size in
            let scale = min(size.width / 168, size.height / 106)
            ctx.scaleBy(x: scale, y: scale)
            let vinyl = CGRect(x: 68, y: 5, width: 94, height: 94)
            ctx.fill(Path(ellipseIn: vinyl), with: .color(Color(white: 0.15)))
            for inset in stride(from: 3.0, through: 28, by: 2.8) {
                ctx.stroke(Path(ellipseIn: vinyl.insetBy(dx: inset, dy: inset)), with: .color(.white.opacity(0.13)), lineWidth: 0.6)
            }
            ctx.fill(Path(ellipseIn: vinyl.insetBy(dx: 33, dy: 33)), with: .color(.press))
            ctx.fill(Path(ellipseIn: vinyl.insetBy(dx: 45, dy: 45)), with: .color(.white))
            let cover = CGRect(x: 10, y: 3, width: 100, height: 100)
            ctx.fill(Path(roundedRect: cover, cornerRadius: 3), with: .color(Color(red: 0.79, green: 0.84, blue: 0.98)))
            ctx.clip(to: Path(roundedRect: cover, cornerRadius: 3))
            for i in 0..<8 {
                let d = CGFloat(i) * 11
                let ring = CGRect(x: 26 - d / 2, y: 20 - d / 2, width: 65 + d, height: 65 + d)
                ctx.stroke(Path(ellipseIn: ring), with: .color(.press.opacity(i < 3 ? 0.95 : 0.46)), lineWidth: i < 3 ? 4 : 1.3)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 54, y: 48, width: 9, height: 9)), with: .color(.press))
        }.accessibilityHidden(true)
    }
}

private let thumbnailCache = NSCache<NSString, CGImage>()
struct AlbumThumbnail: View {
    let image: CGImage?
    let large: Bool

    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.press.opacity(0.19), .lagoon.opacity(0.14)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFit()
                } else {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: large ? 42 : 18, weight: .light))
                        .foregroundStyle(.tertiary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: large ? 8 : 5))
            .accessibilityHidden(true)
    }
}

struct CoverView: View {
    let url: URL?
    var large = false
    @State private var image: CGImage?
    var body: some View {
        AlbumThumbnail(image: image, large: large)
        .task(id: url) {
            image = nil
            guard let url else { return }
            let size = large ? 600 : 96
            let key = (url.path + "-\(size)") as NSString
            if let cached = thumbnailCache.object(forKey: key) { image = cached; return }
            let next = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: size,
                        kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
                return thumbnail
            }.value
            if !Task.isCancelled, let next {
                thumbnailCache.setObject(next, forKey: key); image = next
            }
        }
    }
}
func timeLabel(_ seconds: Double) -> String { let s = max(0, Int(seconds)); return String(format: "%d:%02d", s/60, s%60) }

struct SectionLabel: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
}

func quantity(_ count: Int, _ noun: String) -> String { "\(count) " + noun + (count == 1 ? "" : "s") }

extension View {
    func studioPanel() -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary).allowsHitTesting(false) }
    }
}

struct ClearSearchButton: View {
    @Binding var text: String
    var cleared: () -> Void = {}
    var body: some View {
        if !text.isEmpty {
            Button { text = ""; cleared() } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }.buttonStyle(.plain).accessibilityLabel("Clear search").help("Clear search")
        }
    }
}
