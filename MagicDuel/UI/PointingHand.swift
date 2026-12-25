/// The tutorial's hand: a white glove in a mage's sleeve, one finger out, tapping the same spot over and
/// over. Drawn in code, so it is sharp at any size (see PointingHand.kt).
enum PointingHand {
    // Drawn pointing straight up, `LENGTH` long, the fingertip at (0, 0).
    private static let LENGTH: Float = 142
    /// One tap, in seconds, and the parts of it at which the finger touches and leaves the spell.
    private static let PERIOD: Float = 1.25
    private static let PRESS_AT: Float = 0.3
    private static let RELEASE_AT: Float = 0.55
    /// How far the finger lifts between taps, and how far the hand leans to the side (degrees).
    private static let LIFT: Float = 26
    private static let TILT: Float = 28

    private static let INK: ARGB = 0xFF231A3A
    private static let GLOVE: ARGB = 0xFFFFF6E6
    private static let SLEEVE: ARGB = 0xFF6B46C1

    private static let fill = Paint.fill()
    private static let line = Paint.stroke()

    /// The pointing finger, the three folded ones and the palm: rectangles with their corner radius.
    private static let parts: [(RectF, Float)] = [
        (RectF(-11, 0, 11, 84), 11),
        (RectF(9, 40, 30, 92), 10.5),
        (RectF(28, 45, 48, 92), 10),
        (RectF(46, 53, 63, 92), 8.5),
        (RectF(-11, 62, 63, 116), 20),
    ]
    private static let thumb = RectF(-12, 52, 9, 100)
    private static let trim = RectF(-9, 108, 61, 121)
    private static let sleeve: Path = {
        let path = Path()
        path.moveTo(-4, 116)
        path.lineTo(56, 116)
        path.lineTo(66, LENGTH)
        path.lineTo(-14, LENGTH)
        path.close()
        return path
    }()

    /// Taps at (`x`, `y`), the hand `size` long and coming from the lower right (`side` 1) or the lower left
    /// (-1); `t` is how long it has been showing, `show` how visible it is (0..1).
    static func draw(_ c: Canvas, _ x: Float, _ y: Float, _ size: Float, _ side: Float, _ t: Float, _ show: Float) {
        let k = size / LENGTH
        let p = t.truncatingRemainder(dividingBy: PERIOD) / PERIOD
        // Comes down on the spell, rests on it for a moment and lifts off again.
        let near = smooth01(p / PRESS_AT) * (1 - smooth01((p - RELEASE_AT) / (1 - RELEASE_AT)))
        let wave = (p - PRESS_AT) / (1 - PRESS_AT)
        if wave > 0 {
            line.color = withAlpha(WHITE, Int(230 * show * (1 - wave)))
            line.strokeWidth = 6 * k
            c.drawCircle(x, y, (10 + 42 * wave) * k, line)
        }
        c.save()
        c.translate(x, y)
        c.scale(k * side, k)
        c.rotate(-TILT)
        c.translate(0, LIFT * (1 - near))
        let alpha = Int(255 * show)
        // The whole outline first, so no line runs where the parts meet: the fills cover the inner lines.
        line.color = withAlpha(INK, alpha)
        line.strokeWidth = 7
        c.drawPath(sleeve, line)
        for (rect, radius) in parts { c.drawRoundRect(rect, radius, line) }
        drawThumb(c, line)
        fill.color = withAlpha(SLEEVE, alpha)
        c.drawPath(sleeve, fill)
        fill.color = withAlpha(GLOVE, alpha)
        for (rect, radius) in parts { c.drawRoundRect(rect, radius, fill) }
        drawThumb(c, fill)
        // Between the folded fingers.
        line.strokeWidth = 3.5
        c.drawLine(10, 56, 10, 78, line)
        c.drawLine(29, 60, 29, 78, line)
        c.drawLine(47, 66, 47, 80, line)
        c.drawRoundRect(trim, 6, line)
        fill.color = withAlpha(GOLD, alpha)
        c.drawRoundRect(trim, 6, fill)
        c.restore()
    }

    private static func drawThumb(_ c: Canvas, _ paint: Paint) {
        c.save()
        c.rotate(-34, 0, 98)
        c.drawRoundRect(thumb, 10, paint)
        c.restore()
    }
}
