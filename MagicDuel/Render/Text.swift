import CoreText
import UIKit

/// The game's one text face (a bold serif) and its measuring and drawing, shared by the renderers.
enum Text {
    private static var fonts: [Int: CTFont] = [:]
    private static var widths: [String: Float] = [:]

    static func font(_ size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: .bold)
        guard let serif = base.fontDescriptor.withDesign(.serif) else { return base }
        return UIFont(descriptor: serif, size: size)
    }

    static func line(_ s: String, _ size: CGFloat, _ color: CGColor) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font(size),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attributes))
    }

    /// The pixel size text is rasterised at before it is scaled to `size`: steps of 4, so animated
    /// sizes don't fill the cache.
    static func rasterSize(_ size: Float) -> Int { max(8, Int((size / 4).rounded(.up)) * 4) }

    /// The advance width of `s` at text size `size`, like Paint.measureText. Main thread only.
    /// Measured at the size it is drawn at: the system serif's letter spacing depends on the size.
    static func measure(_ s: String, _ size: Float) -> Float {
        let raster = rasterSize(size)
        let key = "\(raster) \(s)"
        let width: Float
        if let cached = widths[key] {
            width = cached
        } else {
            let l = line(s, CGFloat(raster), UIColor.white.cgColor)
            width = Float(CTLineGetTypographicBounds(l, nil, nil, nil))
            if widths.count > 2000 { widths.removeAll() }
            widths[key] = width
        }
        return width * size / Float(raster)
    }
}

extension ARGB {
    var cgColor: CGColor {
        CGColor(
            srgbRed: CGFloat((self >> 16) & 0xFF) / 255, green: CGFloat((self >> 8) & 0xFF) / 255,
            blue: CGFloat(self & 0xFF) / 255, alpha: CGFloat(self >> 24) / 255
        )
    }
}
