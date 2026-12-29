import ImageIO
import Metal
import UIKit

/// The game's art by name, decoded straight from the Android submodule's folders in the app bundle
/// (drawable-nodpi, and the sheets that Android ships in its asset packs).
final class Images {
    private let files: [String: URL]
    /// Textures for `MetalCanvas`; nil: keep CGImages for `CGCanvas`.
    private let device: MTLDevice?

    init(device: MTLDevice?) {
        self.device = device
        var files: [String: URL] = [:]
        // The extraanims files lie at the bundle's top: their folder is called "anim" too.
        let extra = Bundle.main.urls(forResourcesWithExtension: "webp", subdirectory: nil) ?? []
        let folders = ["drawable-nodpi", "anim"].flatMap { Bundle.main.urls(forResourcesWithExtension: nil, subdirectory: $0) ?? [] }
        for url in extra + folders {
            files[url.deletingPathExtension().lastPathComponent] = url
        }
        self.files = files
    }

    func exists(_ name: String) -> Bool { files[name] != nil }

    private func cgImage(_ name: String) -> CGImage? {
        guard let url = files[name], let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Decodes `name`, or nil if there is no such picture. Safe on any thread.
    func load(_ name: String) -> Bitmap? {
        guard let image = cgImage(name) else { return nil }
        return make(width: image.width, height: image.height) { ctx in
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    /// A picture of this size drawn by `draw` (origin at the bottom left).
    func make(width: Int, height: Int, _ draw: (CGContext) -> Void) -> Bitmap? {
        let bitmap = Bitmap(width: width, height: height)
        if let device {
            guard let texture = Textures.make(device, width: width, height: height, draw) else { return nil }
            bitmap.texture = texture
        } else {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                  ) else { return nil }
            draw(ctx)
            bitmap.cgImage = ctx.makeImage()
        }
        return bitmap
    }

    /// The part of picture `name` that isn't transparent (alpha above 40), in pixels from its top left.
    func opaqueBounds(_ name: String) -> RectF {
        guard let image = cgImage(name) else { return RectF() }
        let w = image.width
        let h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { raw in
            let ctx = CGContext(
                data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h {
            for x in 0..<w where pixels[(y * w + x) * 4 + 3] > 40 {
                x0 = min(x0, x)
                x1 = max(x1, x)
                y0 = min(y0, y)
                y1 = max(y1, y)
            }
        }
        if x1 < 0 { return RectF(0, 0, Float(w), Float(h)) }
        return RectF(Float(x0), Float(y0), Float(x1 + 1), Float(y1 + 1))
    }
}
