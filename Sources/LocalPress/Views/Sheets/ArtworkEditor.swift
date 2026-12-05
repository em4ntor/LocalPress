import SwiftUI
import ImageIO
import LocalPressCore

struct ArtworkEditor: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    let url: URL
    @State private var image: CGImage?
    @State private var original: Data?
    @State private var fullSize = false
    @State private var crop = false
    @State private var zoom = 1.0
    @State private var x = 0.5
    @State private var y = 0.5
    @State private var dragOrigin: CGPoint?
    @State private var error = ""

    private let side: CGFloat = 300

    static func cropRect(_ image: CGImage, zoom: Double, x: Double, y: Double) -> CGRect {
        let side = floor(Double(min(image.width, image.height)) / zoom)
        return CGRect(x: floor((Double(image.width) - side) * x), y: floor((Double(image.height) - side) * y),
                      width: side, height: side)
    }

    var body: some View {
        SheetScaffold(title: "Edit Artwork", subtitle: dimensions, symbol: "photo", width: 560) {
            canvas
        } footer: {
            Button("View Full Size…") { fullSize = true }.disabled(image == nil)
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Apply Artwork") { apply() }.keyboardShortcut(.defaultAction).disabled(image == nil)
        }
        .task(id: url) { await load(url) }
        .sheet(isPresented: $fullSize) {
            let shown = crop ? image.flatMap { $0.cropping(to: Self.cropRect($0, zoom: zoom, x: x, y: y)) } : image
            SheetScaffold(title: "Full Size", subtitle: shown.map { "\($0.width) × \($0.height) pixels" }, width: 720) {
                ScrollView([.horizontal, .vertical]) {
                    if let shown { Image(decorative: shown, scale: 1).fixedSize() }
                }
                .frame(height: 460)
                .background(.black.opacity(0.85))
            } footer: {
                Spacer()
                Button("Done") { fullSize = false }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private var canvas: some View {
        VStack(spacing: 16) {
            if let image {
                editor(image)
            } else if error.isEmpty {
                ProgressView().frame(width: side, height: side)
            }
            if !error.isEmpty { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func editor(_ image: CGImage) -> some View {
        let rect: CGRect = Self.cropRect(image, zoom: zoom, x: x, y: y)
        let shown: CGImage? = crop ? image.cropping(to: rect) : image
        HStack(alignment: .bottom, spacing: 20) {
            AlbumThumbnail(image: shown, large: true)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.2), radius: 10, y: 4)
                .contentShape(Rectangle())
                .gesture(dragGesture(image, rect))
                .help(crop ? "Drag to reposition" : "")
                .accessibilityElement()
                .accessibilityLabel("Artwork crop")
                .accessibilityAdjustableAction { direction in
                    guard crop else { return }
                    x = min(1, max(0, x + (direction == .increment ? 0.1 : -0.1)))
                }
            VStack(spacing: 14) {
                thumbnail(shown, 96, "Grid")
                thumbnail(shown, 32, "List")
            }
        }
        Form {
            Section {
                Toggle("Crop to square", isOn: $crop.animation())
                if crop {
                    Slider(value: $zoom, in: 1...4) { Text("Zoom") }
                }
            } footer: {
                if crop { Text("Drag the artwork to move the crop.") }
            }
        }
        .sheetForm(height: Self.formHeight(rows: crop ? 2 : 1, extra: crop ? 22 : 0))
    }

    private func dragGesture(_ image: CGImage, _ rect: CGRect) -> some Gesture {
        DragGesture().onChanged { value in
            guard crop else { return }
            let origin = dragOrigin ?? CGPoint(x: x, y: y)
            dragOrigin = origin
            let scale = rect.width / side
            let spanX = max(1, Double(image.width) - rect.width), spanY = max(1, Double(image.height) - rect.height)
            x = min(1, max(0, origin.x - value.translation.width * scale / spanX))
            y = min(1, max(0, origin.y - value.translation.height * scale / spanY))
        }
        .onEnded { _ in dragOrigin = nil }
    }

    private var dimensions: String {
        guard let image else { return url.lastPathComponent }
        if crop { let r = Self.cropRect(image, zoom: zoom, x: x, y: y); return "\(Int(r.width)) × \(Int(r.height)) pixels (cropped)" }
        return "\(image.width) × \(image.height) pixels"
    }

    private func thumbnail(_ image: CGImage?, _ size: CGFloat, _ label: String) -> some View {
        VStack(spacing: 4) {
            AlbumThumbnail(image: image, large: size > 40).frame(width: size, height: size)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func load(_ url: URL) async {
        do {
            let (data, bitmap) = try await Task.detached {
                let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard length <= 32 * 1024 * 1024 else { throw PressError("Choose artwork under 32 MB.") }
                let data = try Data(contentsOf: url)
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let w = properties[kCGImagePropertyPixelWidth] as? Int,
                      let h = properties[kCGImagePropertyPixelHeight] as? Int, max(w, h) <= 16000,
                      let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(w, h),
                        kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
                else { throw PressError("Choose a readable image up to 16,000 pixels per side.") }
                return (data, bitmap)
            }.value
            original = data; image = bitmap
            crop = bitmap.width != bitmap.height
        } catch { self.error = error.localizedDescription }
    }

    private func apply() {
        guard let image, let original else { return }
        do {
            var data = original
            if crop {
                guard let result = image.cropping(to: Self.cropRect(image, zoom: zoom, x: x, y: y)),
                      let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
                else { throw PressError("Could not create the cropped image.") }
                data = png
            }
            let key = try model.media.storeImage(data)
            model.setCover(key, ids: model.selection, release: model.editingRelease ? model.activeRelease?.id : nil)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
