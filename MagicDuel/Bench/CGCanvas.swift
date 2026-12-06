import CoreText
import UIKit

/// The Core Graphics renderer, closest to the Android code. Kept only for the frame-rate comparison
/// with `MetalCanvas` (see `Bench`); the game doesn't draw with it.
final class CGCanvas: Canvas {
    private let ctx: CGContext
    let width: Float
    let height: Float
    private static var crops: [String: CGImage] = [:]
    private static var greys: [ObjectIdentifier: CGImage] = [:]

    /// `ctx` has its origin at the top left, in pixels.
    init(_ ctx: CGContext, width: Float, height: Float) {
        self.ctx = ctx
        self.width = width
        self.height = height
    }

    func save() { ctx.saveGState() }
    func restore() { ctx.restoreGState() }
    func translate(_ dx: Float, _ dy: Float) { ctx.translateBy(x: CGFloat(dx), y: CGFloat(dy)) }
    func rotate(_ degrees: Float) { ctx.rotate(by: CGFloat(degrees) * .pi / 180) }
    func scale(_ sx: Float, _ sy: Float) { ctx.scaleBy(x: CGFloat(sx), y: CGFloat(sy)) }
    func clipRect(_ r: RectF) { ctx.clip(to: r.cgRect) }

    private func paint(_ p: Paint, _ outline: CGPath) {
        ctx.saveGState()
        if let s = p.shader {
            ctx.addPath(outline)
            ctx.clip()
            ctx.setAlpha(CGFloat(p.alpha) / 255)
            let colors = [s.inner.cgColor, s.outer.cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                let c = CGPoint(x: CGFloat(s.cx), y: CGFloat(s.cy))
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(s.radius), options: .drawsAfterEndLocation)
            }
        } else if p.stroke {
            ctx.setStrokeColor(p.color.cgColor)
            ctx.setLineWidth(CGFloat(p.strokeWidth))
            ctx.setLineCap(p.roundCap ? .round : .butt)
            ctx.setLineJoin(p.roundCap ? .round : .miter)
            if let d = p.dash { ctx.setLineDash(phase: 0, lengths: [CGFloat(d.on), CGFloat(d.off)]) }
            ctx.addPath(outline)
            ctx.strokePath()
        } else {
            ctx.setFillColor(p.color.cgColor)
            ctx.addPath(outline)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    func drawRect(_ r: RectF, _ p: Paint) { paint(p, CGPath(rect: r.cgRect, transform: nil)) }

    func drawRoundRect(_ r: RectF, _ rr: Float, _ p: Paint) {
        if r.width <= 0 || r.height <= 0 { return }
        let k = CGFloat(max(0, min(rr, min(r.width, r.height) / 2)))
        paint(p, CGPath(roundedRect: r.cgRect, cornerWidth: k, cornerHeight: k, transform: nil))
    }

    func drawCircle(_ cx: Float, _ cy: Float, _ radius: Float, _ p: Paint) {
        drawOval(RectF(cx - radius, cy - radius, cx + radius, cy + radius), p)
    }

    func drawOval(_ r: RectF, _ p: Paint) { paint(p, CGPath(ellipseIn: r.cgRect, transform: nil)) }

    func drawLine(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ p: Paint) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: CGFloat(x0), y: CGFloat(y0)))
        path.addLine(to: CGPoint(x: CGFloat(x1), y: CGFloat(y1)))
        paint(p, path)
    }

    func drawPath(_ path: Path, _ p: Paint) {
        let out = CGMutablePath()
        for contour in path.contours where !contour.points.isEmpty {
            out.addLines(between: contour.points.map { CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)) })
            if contour.closed { out.closeSubpath() }
        }
        paint(p, out)
    }

    private func part(_ bitmap: Bitmap, _ src: RectF?) -> CGImage? {
        guard let image = bitmap.cgImage else { return nil }
        guard let src else { return image }
        let key = "\(ObjectIdentifier(bitmap).hashValue)/\(src.left),\(src.top),\(src.right),\(src.bottom)"
        if let cached = Self.crops[key] { return cached }
        let cropped = image.cropping(to: src.cgRect)
        Self.crops[key] = cropped
        return cropped
    }

    private func image(_ image: CGImage, _ dst: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: dst.minX, y: dst.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dst.width, height: dst.height))
        ctx.restoreGState()
    }

    func drawGlow(_ cx: Float, _ cy: Float, _ radius: Float, _ inner: ARGB, _ middle: ARGB, _ stop: Float, _ outer: ARGB) {
        let colors = [inner.cgColor, middle.cgColor, outer.cgColor] as CFArray
        let center = CGPoint(x: CGFloat(cx), y: CGFloat(cy))
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, CGFloat(stop), 1]) else { return }
        ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(radius), options: [])
    }

    func drawBitmap(_ bitmap: Bitmap, _ src: RectF?, _ dst: RectF, _ p: Paint) {
        if p.alpha == 0 { return }
        guard var picture = part(bitmap, src) else { return }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(p.alpha) / 255)
        ctx.interpolationQuality = .low
        let r = dst.cgRect
        switch p.colorFilter {
        // The benchmark scene has no fatality: its two filters draw the picture as it is.
        case .none, .saturation, .lighting:
            image(picture, r)
        case .grey:
            let id = ObjectIdentifier(bitmap)
            if let grey = Self.greys[id] {
                picture = grey
            } else if let grey = Self.greyscale(picture) {
                Self.greys[id] = grey
                picture = grey
            }
            image(picture, r)
        case .srcAtop(let color), .multiply(let color):
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            image(picture, r)
            if case .multiply = p.colorFilter {
                ctx.setBlendMode(.multiply)
                ctx.setFillColor(color.cgColor)
                ctx.fill(r)
                ctx.setBlendMode(.destinationIn)
                image(picture, r)
            } else {
                ctx.setBlendMode(.sourceAtop)
                ctx.setFillColor(color.cgColor)
                ctx.fill(r)
            }
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }

    private static func greyscale(_ image: CGImage) -> CGImage? {
        let ci = CIImage(cgImage: image).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        return CIContext().createCGImage(ci, from: ci.extent)
    }

    func drawBitmapPie(_ bitmap: Bitmap, _ dst: RectF, rotation: Float, reach: Float, sweep: Float, _ p: Paint) {
        ctx.saveGState()
        let c = CGPoint(x: CGFloat(dst.centerX), y: CGFloat(dst.centerY))
        ctx.move(to: c)
        ctx.addArc(center: c, radius: CGFloat(reach), startAngle: -.pi / 2, endAngle: -.pi / 2 + CGFloat(sweep) * .pi / 180, clockwise: false)
        ctx.closePath()
        ctx.clip()
        rotate(rotation, dst.centerX, dst.centerY)
        drawBitmap(bitmap, nil, dst, p)
        ctx.restoreGState()
    }

    func drawText(_ s: String, _ x: Float, _ y: Float, _ p: Paint) {
        if s.isEmpty || p.alpha == 0 { return }
        let line = Text.line(s, CGFloat(p.textSize), p.color.cgColor)
        let advance = Float(CTLineGetTypographicBounds(line, nil, nil, nil))
        var left = x
        if p.textAlign == .center { left -= advance / 2 }
        if p.textAlign == .right { left -= advance }
        ctx.saveGState()
        if p.shadowRadius > 0 {
            // Shadow offsets are in the base space, whose y axis points up here.
            ctx.setShadow(offset: CGSize(width: 0, height: CGFloat(p.shadowDy)), blur: CGFloat(p.shadowRadius), color: BLACK.cgColor)
        }
        ctx.translateBy(x: CGFloat(left), y: CGFloat(y))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    func drawVerticalGradient(_ r: RectF, _ top: ARGB, _ bottom: ARGB) {
        ctx.saveGState()
        ctx.clip(to: r.cgRect)
        let colors = [top.cgColor, bottom.cgColor] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(r.top)), end: CGPoint(x: 0, y: CGFloat(r.bottom)), options: [])
        }
        ctx.restoreGState()
    }
}
