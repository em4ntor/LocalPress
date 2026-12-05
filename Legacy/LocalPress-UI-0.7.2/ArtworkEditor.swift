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

    static func cropRect(_ image: CGImage, zoom: Double, x: Double, y: Double) -> CGRect {
        let side = floor(Double(min(image.width, image.height)) / zoom)
        return CGRect(x: floor((Double(image.width) - side) * x), y: floor((Double(image.height) - side) * y),
                      width: side, height: side)
    }

    var body: some View {
        Text("Edit artwork").font(.title2.bold())
        if let image {
            let rect = Self.cropRect(image, zoom: zoom, x: x, y: y)
            let preview = crop ? image.cropping(to: rect) : image
            HStack(alignment: .bottom, spacing: 18) {
                AlbumThumbnail(image: preview, large: true).frame(width: 245, height: 245)
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onChanged { value in
                        guard crop else { return }
                        let origin = dragOrigin ?? CGPoint(x: x, y: y)
                        dragOrigin = origin
                        let scale = rect.width / 245
                        x = min(1, max(0, origin.x - value.translation.width * scale / max(1, Double(image.width) - rect.width)))
                        y = min(1, max(0, origin.y - value.translation.height * scale / max(1, Double(image.height) - rect.height)))
                    }.onEnded { _ in dragOrigin = nil })
                VStack { AlbumThumbnail(image: preview, large: false).frame(width: 32, height: 32); Text("Track list").font(.caption) }
            }
            HStack {
                Toggle("Crop to square", isOn: $crop)
                Spacer()
                Button("View full size…") { fullSize = true }
            }
            .sheet(isPresented: $fullSize) {
                VStack(alignment: .leading) {
                    if let preview {
                        Text("\(preview.width) × \(preview.height) pixels").font(.headline)
                        ScrollView([.horizontal, .vertical]) {
                            Image(decorative: preview, scale: 1).fixedSize()
                        }.frame(width: 540, height: 320)
                    }
                    HStack { Spacer(); Button("Done") { fullSize = false }.keyboardShortcut(.defaultAction) }
                }.padding(20)
            }
            if crop {
                Grid(alignment: .leading) {
                    GridRow { Text("Zoom"); Slider(value: $zoom, in: 1...4).accessibilityLabel("Zoom") }
                    GridRow { Text("Horizontal"); Slider(value: $x).accessibilityLabel("Horizontal position") }
                    GridRow { Text("Vertical"); Slider(value: $y).accessibilityLabel("Vertical position") }
                }
            }
        } else if error.isEmpty { ProgressView() }
        if !error.isEmpty { Text(error).foregroundStyle(.red) }
        HStack { Spacer(); Button("Cancel") { dismiss() }; Button("Apply artwork") { apply() }
                .keyboardShortcut(.defaultAction).disabled(image == nil) }
        .task(id: url) { await load(url) }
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
                      let h = properties[kCGImagePropertyPixelHeight] as? Int, max(w,h) <= 16000,
                      let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(w,h),
                        kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
                else { throw PressError("Choose a readable image up to 16,000 pixels per side.") }
                return (data, bitmap)
            }.value
            original = data; image = bitmap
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
