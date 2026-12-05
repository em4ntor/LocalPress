import SwiftUI
import AppKit
import ImageIO

// MARK: - Artwork

private let thumbnailCache = NSCache<NSString, CGImage>()

/// Square artwork slot. Non-square images are letterboxed inside the slot.
struct AlbumThumbnail: View {
    let image: CGImage?
    let large: Bool

    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [Color(white: 0.56, opacity: 0.22), Color(white: 0.45, opacity: 0.3)],
                                 startPoint: .top, endPoint: .bottom))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                } else {
                    GeometryReader { proxy in
                        Image(systemName: "music.note")
                            .font(.system(size: max(9, proxy.size.width * 0.34), weight: .regular))
                            .foregroundStyle(.secondary.opacity(0.7))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: large ? 6 : 3.5, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct CoverView: View {
    let url: URL?
    var large = false
    @State private var image: CGImage?

    var body: some View {
        AlbumThumbnail(image: image, large: large)
            .overlay {
                RoundedRectangle(cornerRadius: large ? 6 : 3.5, style: .continuous)
                    .strokeBorder(.primary.opacity(0.09), lineWidth: 0.5)
            }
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

/// The app mark, drawn so it stays crisp at any size.
struct PressMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.3, blue: 0.86), Color(red: 0.2, green: 0.62, blue: 0.7)],
                                     startPoint: .bottomLeading, endPoint: .topTrailing))
            Canvas { ctx, size in
                let u = size.width / 32
                for diameter in [19.0, 14.0, 9.0] {
                    let side = diameter * u
                    let rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.9)), lineWidth: u * 1.25)
                }
                ctx.fill(Path(ellipseIn: CGRect(x: 14.5 * u, y: 14.5 * u, width: 3 * u, height: 3 * u)), with: .color(.white))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct FileIcon: View {
    let url: URL
    var size: CGFloat = 16
    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable().interpolation(.high).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Sheets

/// A standard macOS sheet: title block, scrolling content, trailing button row.
struct SheetScaffold<Content: View, Footer: View>: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var width: CGFloat = 500
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.tint)
                        .frame(width: 36, height: 36)
                        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold))
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 4)
            content
            HStack(spacing: 8) { footer }
                .controlSize(.regular)
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 18)
        }
        .frame(width: width)
    }
}

extension View {
    /// Grouped form for a sheet. Forms scroll and don't report a fitting height,
    /// so each sheet passes the height of its rows; anything taller scrolls.
    func sheetForm(height: CGFloat) -> some View {
        formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(height: height)
    }

    /// Height of a grouped form with `rows` standard rows split over `sections` sections.
    static func formHeight(rows: Int, sections: Int = 1, extra: CGFloat = 0) -> CGFloat {
        CGFloat(rows) * 37 + CGFloat(sections) * 22 + 16 + extra
    }

    func dropHighlight(_ active: Bool, cornerRadius: CGFloat = 8) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .padding(3)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: active)
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }
}

func choosePanel(directories: Bool = false, files: Bool = true, multiple: Bool = false,
                 types: [UTType] = [], prompt: String? = nil, start: URL? = nil) -> [URL] {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = directories
    panel.canChooseFiles = files
    panel.canCreateDirectories = directories
    panel.allowsMultipleSelection = multiple
    if !types.isEmpty { panel.allowedContentTypes = types }
    if let prompt { panel.prompt = prompt }
    panel.directoryURL = start
    return panel.runModal() == .OK ? panel.urls : []
}

import UniformTypeIdentifiers

// MARK: - Liquid Glass

/// Floating controls use Liquid Glass when the app is built with the macOS 26 SDK (Xcode 26, Swift 6.2)
/// and runs on macOS 26 or later; otherwise they use the regular material.
enum FloatingShape { case capsule, circle, rounded(CGFloat) }

extension View {
    @ViewBuilder func floatingSurface(_ shape: FloatingShape, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            switch shape {
            case .capsule: glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
            case .circle: glassEffect(interactive ? .regular.interactive() : .regular, in: Circle())
            case .rounded(let radius):
                glassEffect(interactive ? .regular.interactive() : .regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            materialSurface(shape)
        }
        #else
        materialSurface(shape)
        #endif
    }

    @ViewBuilder private func materialSurface(_ shape: FloatingShape) -> some View {
        switch shape {
        case .capsule: background(.regularMaterial, in: Capsule())
        case .circle: background(.ultraThinMaterial, in: Circle())
        case .rounded(let radius): background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    /// A bar pinned under a scroll view. On macOS 26 it's a safe-area bar, so content scrolling beneath it
    /// fades out instead of showing through; earlier systems use a plain inset.
    @ViewBuilder func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        let content = bar()
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0) { content }
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) { content }
        }
        #else
        safeAreaInset(edge: .bottom, spacing: 0) { content }
        #endif
    }

    /// True when this build carries the macOS 26 look.
    static var usesLiquidGlass: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }
}
