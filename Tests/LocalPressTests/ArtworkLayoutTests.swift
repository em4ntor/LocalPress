import AppKit
import SwiftUI
import Testing
@testable import LocalPress

@MainActor
@Test func oversizedCoversStayInsideThumbnails() throws {
    for size in [CGSize(width: 3600, height: 360), CGSize(width: 360, height: 3600),
                 CGSize(width: 3000, height: 3000)] {
        let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                             bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        let cover = try #require(context.makeImage())
        for side: CGFloat in [32, 80, 105, 155] {
            // A width-only proposal models the adaptive release grid.
            let tile = AlbumThumbnail(image: cover, large: side > 32)
                .frame(width: side).padding(8).background(Color.black)
            let rendered = try #require(ImageRenderer(content: tile).cgImage)
            #expect(rendered.width == Int(side) + 16)
            #expect(rendered.height == Int(side) + 16)
            let pixels = NSBitmapImageRep(cgImage: rendered)
            var red = CGRect.null
            for y in 0..<pixels.pixelsHigh {
                for x in 0..<pixels.pixelsWide {
                    guard let color = pixels.colorAt(x: x, y: y),
                          color.redComponent > 0.9, color.greenComponent < 0.1 else { continue }
                    red = red.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            let slot = CGRect(x: 8, y: 8, width: side, height: side)
            #expect(!red.isNull && slot.contains(red))
            let scale = side / max(size.width, size.height)
            #expect(abs(red.width - size.width * scale) <= 2)
            #expect(abs(red.height - size.height * scale) <= 2)
        }
    }
}
