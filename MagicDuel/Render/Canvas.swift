import CoreGraphics
import simd

// The small part of android.graphics the game draws with, so the drawing code ports line for line
// and stays independent of the renderer. All coordinates are screen pixels.

struct RectF {
    var left: Float = 0
    var top: Float = 0
    var right: Float = 0
    var bottom: Float = 0

    init() {}

    init(_ left: Float, _ top: Float, _ right: Float, _ bottom: Float) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
    }

    var width: Float { right - left }
    var height: Float { bottom - top }
    var centerX: Float { (left + right) * 0.5 }
    var centerY: Float { (top + bottom) * 0.5 }
    var isEmpty: Bool { left >= right || top >= bottom }

    mutating func set(_ l: Float, _ t: Float, _ r: Float, _ b: Float) {
        left = l
        top = t
        right = r
        bottom = b
    }

    mutating func setEmpty() { set(0, 0, 0, 0) }

    mutating func inset(_ dx: Float, _ dy: Float) {
        left += dx
        top += dy
        right -= dx
        bottom -= dy
    }

    func insetBy(_ dx: Float, _ dy: Float) -> RectF {
        var r = self
        r.inset(dx, dy)
        return r
    }

    func contains(_ x: Float, _ y: Float) -> Bool {
        left < right && top < bottom && x >= left && x < right && y >= top && y < bottom
    }

    var cgRect: CGRect { CGRect(x: CGFloat(left), y: CGFloat(top), width: CGFloat(width), height: CGFloat(height)) }
}

struct PointF {
    var x: Float = 0
    var y: Float = 0
}

enum TextAlign { case left, center, right }

/// A radial gradient from `inner` at the centre to `outer` at `radius` (clamped beyond it).
struct RadialShader {
    let cx: Float
    let cy: Float
    let radius: Float
    let inner: ARGB
    let outer: ARGB
}

/// The colour filters the game uses on bitmaps.
enum ColorFilter: Equatable {
    case none
    /// PorterDuff SRC_ATOP: blends the colour over the picture by the colour's alpha, keeping its shape.
    case srcAtop(ARGB)
    /// PorterDuff MULTIPLY with an opaque colour (a tint of white art).
    case multiply(ARGB)
    /// Saturation 0.
    case grey
    /// Android's ColorMatrix.setSaturation: 0 greys, 1 leaves the picture as it is.
    case saturation(Float)
    /// Android's LightingColorFilter: each channel times `mul`'s, plus `add`'s (alpha is ignored).
    case lighting(mul: ARGB, add: ARGB)
}

/// Like android.graphics.Paint: a mutable bag of drawing settings. Setting `color` sets the alpha too.
final class Paint {
    var color: ARGB = BLACK
    var alpha: Int {
        get { Int(color >> 24) }
        set { color = withAlpha(color, newValue) }
    }
    var stroke = false
    var strokeWidth: Float = 1
    var roundCap = false
    var shader: RadialShader?
    var colorFilter: ColorFilter = .none
    /// Dash and gap lengths of a dashed line.
    var dash: (on: Float, off: Float)?
    var textSize: Float = 12
    var textAlign: TextAlign = .left
    /// Text shadow: blur radius and downward offset; 0 radius: none.
    var shadowRadius: Float = 0
    var shadowDy: Float = 0

    init() {}

    static func fill() -> Paint { Paint() }

    static func stroke() -> Paint {
        let p = Paint()
        p.stroke = true
        p.roundCap = true
        return p
    }
}

/// An outline built from lines and curves, like android.graphics.Path. Curves are flattened as added.
final class Path {
    struct Contour {
        var points: [SIMD2<Float>]
        var closed: Bool
    }

    private(set) var contours: [Contour] = []

    func reset() { contours.removeAll(keepingCapacity: true) }

    func moveTo(_ x: Float, _ y: Float) { contours.append(Contour(points: [[x, y]], closed: false)) }

    private var last: SIMD2<Float> { contours.last?.points.last ?? .zero }

    private func append(_ p: SIMD2<Float>) {
        if contours.isEmpty { contours.append(Contour(points: [.zero], closed: false)) }
        contours[contours.count - 1].points.append(p)
    }

    func lineTo(_ x: Float, _ y: Float) { append([x, y]) }

    func quadTo(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float) {
        let p0 = last
        let p1 = SIMD2<Float>(x1, y1)
        let p2 = SIMD2<Float>(x2, y2)
        let n = 10
        for i in 1...n {
            let t = Float(i) / Float(n)
            let a = 1 - t
            append(p0 * (a * a) + p1 * (2 * a * t) + p2 * (t * t))
        }
    }

    func cubicTo(_ x1: Float, _ y1: Float, _ x2: Float, _ y2: Float, _ x3: Float, _ y3: Float) {
        let p0 = last
        let p1 = SIMD2<Float>(x1, y1)
        let p2 = SIMD2<Float>(x2, y2)
        let p3 = SIMD2<Float>(x3, y3)
        let n = 14
        for i in 1...n {
            let t = Float(i) / Float(n)
            let a = 1 - t
            var p = p0 * (a * a * a)
            p += p1 * (3 * a * a * t)
            p += p2 * (3 * a * t * t)
            p += p3 * (t * t * t)
            append(p)
        }
    }

    /// An arc of the ellipse in `oval`, from `start` degrees over `sweep` degrees (clockwise on screen),
    /// joined to the current point by a line.
    func arcTo(_ oval: RectF, _ start: Float, _ sweep: Float) {
        let n = max(4, Int(abs(sweep) / 10))
        let cx = oval.centerX
        let cy = oval.centerY
        let rx = oval.width / 2
        let ry = oval.height / 2
        for i in 0...n {
            let a = (start + sweep * Float(i) / Float(n)) * .pi / 180
            append([cx + rx * cos(a), cy + ry * sin(a)])
        }
    }

    func close() {
        if !contours.isEmpty { contours[contours.count - 1].closed = true }
    }
}

/// A decoded image. The renderer that loaded it fills in the form it draws from.
final class Bitmap {
    let width: Int
    let height: Int
    var cgImage: CGImage?
    var texture: AnyObject?

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

protocol Canvas: AnyObject {
    var width: Float { get }
    var height: Float { get }

    func save()
    func restore()
    func translate(_ dx: Float, _ dy: Float)
    func rotate(_ degrees: Float)
    func scale(_ sx: Float, _ sy: Float)
    /// Only used without rotation.
    func clipRect(_ r: RectF)

    func drawRect(_ r: RectF, _ p: Paint)
    func drawRoundRect(_ r: RectF, _ rr: Float, _ p: Paint)
    func drawCircle(_ cx: Float, _ cy: Float, _ radius: Float, _ p: Paint)
    func drawOval(_ r: RectF, _ p: Paint)
    func drawLine(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ p: Paint)
    func drawPath(_ path: Path, _ p: Paint)
    /// Draws the `src` part of `bitmap` (all of it if nil) scaled into `dst`.
    func drawBitmap(_ bitmap: Bitmap, _ src: RectF?, _ dst: RectF, _ p: Paint)
    /// Draws `bitmap` into the square `dst` turned by `rotation` degrees about its centre, but only
    /// inside the pie slice of radius `reach` that starts at the top and sweeps `sweep` degrees
    /// clockwise (the slice itself doesn't turn).
    func drawBitmapPie(_ bitmap: Bitmap, _ dst: RectF, rotation: Float, reach: Float, sweep: Float, _ p: Paint)
    func drawText(_ s: String, _ x: Float, _ y: Float, _ p: Paint)
    /// A round glow of three colours: `inner` at the centre, `middle` at `stop` of the radius, `outer`
    /// at the edge.
    func drawGlow(_ cx: Float, _ cy: Float, _ radius: Float, _ inner: ARGB, _ middle: ARGB, _ stop: Float, _ outer: ARGB)
    /// A full-width vertical gradient over `r`.
    func drawVerticalGradient(_ r: RectF, _ top: ARGB, _ bottom: ARGB)
}

extension Canvas {
    func rotate(_ degrees: Float, _ px: Float, _ py: Float) {
        translate(px, py)
        rotate(degrees)
        translate(-px, -py)
    }

    func scale(_ sx: Float, _ sy: Float, _ px: Float, _ py: Float) {
        translate(px, py)
        scale(sx, sy)
        translate(-px, -py)
    }

    /// As in Android; the game only uses equal radii.
    func drawRoundRect(_ r: RectF, _ rx: Float, _ ry: Float, _ p: Paint) { drawRoundRect(r, rx, p) }

    func drawRect(_ l: Float, _ t: Float, _ r: Float, _ b: Float, _ p: Paint) { drawRect(RectF(l, t, r, b), p) }
    func drawOval(_ l: Float, _ t: Float, _ r: Float, _ b: Float, _ p: Paint) { drawOval(RectF(l, t, r, b), p) }
}
