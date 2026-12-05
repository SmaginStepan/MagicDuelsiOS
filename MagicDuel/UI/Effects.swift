import DuelEngine
import Foundation

/// Element-themed effects drawn in code: explosions where globes burst, the magic that flies to the
/// target (with its trail), and the impact where it hits. Sizes scale with `u`, the field cell size.
final class Effects {
    private enum Kind { case flame, ember, drop, ripple, rock, dust, flash, bolt, smoke, wisp }

    private struct P {
        var kind: Kind
        var x: Float
        var y: Float
        var vx: Float
        var vy: Float
        var life: Float
        var size: Float
        var color: ARGB
        var gravity: Float = 0
        var drag: Float = 0
        var rot: Float = 0
        var vrot: Float = 0
        var x2: Float = 0
        var y2: Float = 0
        var shape: [Float]? = nil
        var t: Float = 0
    }

    private static let IMPACT_SCALE: Float = 1.25
    static let TAIL_POINTS = 10
    static let TAIL_STEP: Float = 0.012

    /// Field cell size in pixels; set by the game screen on layout.
    var u: Float = 100

    private var ps: [P] = []
    private let rnd = KotlinRandom(11)
    private let fill = Paint.fill()
    private let stroke = Paint.stroke()
    private let path = Path()
    private var tailAlong = [Float](repeating: 0, count: Effects.TAIL_POINTS)
    private var travelShape = [Float](repeating: 0, count: 6)
    private var trailDebt: Float = 0

    func clear() { ps.removeAll() }

    private func r(_ a: Float, _ b: Float) -> Float { a + rnd.nextFloat() * (b - a) }

    private func dir() -> Float { r(0, 2 * Float.pi) }

    // ================================================================ colours

    private enum C {
        static let FLAME_HOT: ARGB = 0xFFFFF0B0
        static let FLAME_MID: ARGB = 0xFFFF9A2E
        static let FLAME_COOL: ARGB = 0xFFC8321E
        static let EMBER: ARGB = 0xFFFFC94A
        static let WATER: ARGB = 0xFF6EC3FF
        static let FOAM: ARGB = 0xFFDDF3FF
        static let ROCKS: [ARGB] = [0xFF8B6A45, 0xFF6E5236, 0xFFA07E55, 0xFF7A6148]
        static let DUST: ARGB = 0xFF9A8670
        static let MOTE: ARGB = 0xFF8DE36B
        static let AIR_GLOW: ARGB = 0xFF8FE3FF
        static let LIGHTNING_GLOW: ARGB = 0xFFFFE04A
        static let SHADOW: ARGB = 0xFF4B2A7A
        static let SHADOW_LIGHT: ARGB = 0xFF8452C8
        static let SHADOW_SPARK: ARGB = 0xFFB98CFF
    }

    private func boltGlow(_ e: Element) -> ARGB { e == .lightning ? C.LIGHTNING_GLOW : C.AIR_GLOW }

    /// True for elements whose magic travels as an instant lightning bolt.
    func travelsAsBolt(_ e: Element) -> Bool { e == .air || e == .lightning }

    // ================================================================ spawning

    func explode(_ e: Element, _ x: Float, _ y: Float) { burst(e, x, y, 1, true) }

    func impact(_ e: Element, _ x: Float, _ y: Float, _ strength: Float) { burst(e, x, y, strength * Effects.IMPACT_SCALE, false) }

    private func burst(_ e: Element, _ x: Float, _ y: Float, _ s: Float, _ explosion: Bool) {
        func n(_ base: Int) -> Int { max(1, Int((Float(base) * s).rounded())) }
        switch e {
        case .fire:
            flash(x, y, 0.6 * u * s, C.FLAME_MID, 0.22)
            for _ in 0..<n(12) {
                let a = dir(); let sp = r(0.6, 1.8) * u * s
                ps.append(P(kind: .flame, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp - 0.9 * u, life: r(0.45, 0.75),
                            size: r(0.14, 0.24) * u * s, color: C.FLAME_MID, gravity: -2 * u, drag: 2.5))
            }
            for _ in 0..<n(11) {
                let a = dir(); let sp = r(1.2, 2.8) * u * s
                ps.append(P(kind: .ember, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp - 0.5 * u, life: r(0.45, 0.85),
                            size: r(0.025, 0.04) * u, color: C.EMBER, gravity: -0.9 * u, drag: 1.5))
            }
        case .water:
            flash(x, y, 0.4 * u * s, C.FOAM, 0.15)
            for _ in 0..<n(13) {
                let a = r(-Float.pi * 0.92, -Float.pi * 0.08); let sp = r(1.6, 3.4) * u * s
                let life = r(0.4, 0.75)
                let size = r(0.035, 0.065) * u
                ps.append(P(kind: .drop, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, life: life, size: size,
                            color: rnd.nextInt(4) == 0 ? C.FOAM : C.WATER, gravity: 7 * u))
            }
            ps.append(P(kind: .ripple, x: x, y: y + 0.1 * u, vx: 0, vy: 0, life: 0.55, size: 0.95 * u * s, color: C.FOAM))
            ps.append(P(kind: .ripple, x: x, y: y + 0.1 * u, vx: 0, vy: 0, life: 0.8, size: 0.7 * u * s, color: C.WATER))
        case .earth:
            flash(x, y, 0.45 * u * s, C.MOTE, 0.15)
            for _ in 0..<n(3) {
                let px = x + r(-0.2, 0.2) * u
                let py = y + r(-0.1, 0.2) * u
                let vx = r(-0.4, 0.4) * u
                let vy = r(-0.5, -0.1) * u
                let life = r(0.55, 0.85)
                ps.append(P(kind: .dust, x: px, y: py, vx: vx, vy: vy, life: life, size: r(0.22, 0.34) * u * s, color: C.DUST))
            }
            for _ in 0..<n(explosion ? 7 : 6) {
                let a = r(-Float.pi * 0.95, Float.pi * 0.15); let sp = r(1.3, 3) * u * s
                let life = r(0.6, 0.9)
                let size = r(0.1, 0.17) * u * s
                let color = C.ROCKS[rnd.nextInt(C.ROCKS.count)]
                let rot = dir()
                let vrot = r(-9, 9)
                ps.append(P(kind: .rock, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp - 0.6 * u, life: life, size: size,
                            color: color, gravity: 8 * u, rot: rot, vrot: vrot, shape: rockShape()))
            }
            for _ in 0..<n(3) {
                let a = dir(); let sp = r(0.4, 1.1) * u
                ps.append(P(kind: .ember, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp - 0.4 * u, life: r(0.5, 0.9),
                            size: 0.03 * u, color: C.MOTE, gravity: -0.6 * u))
            }
        case .air, .lightning:
            let glow = boltGlow(e)
            flash(x, y, 0.65 * u * s, glow, 0.16)
            for _ in 0..<n(4) {
                let a = dir(); let len = r(0.5, 1.05) * u * s
                ps.append(P(kind: .bolt, x: x, y: y, vx: 0, vy: 0, life: r(0.12, 0.26), size: 0.7, color: glow,
                            x2: x + cos(a) * len, y2: y + sin(a) * len))
            }
            for _ in 0..<n(7) {
                let a = dir(); let sp = r(2, 4) * u * s
                ps.append(P(kind: .ember, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, life: r(0.15, 0.3), size: 0.025 * u,
                            color: glow, drag: 4))
            }
        case .shadow:
            flash(x, y, 0.55 * u * s, C.SHADOW_SPARK, 0.18)
            for i in 0..<n(7) {
                let px = x + r(-0.2, 0.2) * u
                let py = y + r(-0.2, 0.2) * u
                let vx = r(-0.5, 0.5) * u
                let vy = r(-0.7, -0.2) * u
                let life = r(0.6, 0.95)
                ps.append(P(kind: .smoke, x: px, y: py, vx: vx, vy: vy, life: life, size: r(0.2, 0.32) * u * s,
                            color: i % 2 == 0 ? C.SHADOW_LIGHT : C.SHADOW))
            }
            for _ in 0..<n(8) {
                let a = dir(); let sp = r(1, 2.2) * u * s
                ps.append(P(kind: .ember, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, life: r(0.4, 0.7), size: 0.03 * u,
                            color: C.SHADOW_SPARK, drag: 2))
            }
        }
    }

    /// Short lightning arcs flickering around an air or lightning comet.
    func crackle(_ e: Element, _ x: Float, _ y: Float, _ dir: Float, _ dt: Float, _ rate: Float) {
        if !travelsAsBolt(e) || rnd.nextFloat() >= dt * rate { return }
        let sx = x - dir * r(0.05, 1.1) * u
        let sy = y + r(-0.15, 0.15) * u
        let a = (dir > 0 ? Float.pi : 0) + r(-1.2, 1.2)
        let len = r(0.25, 0.6) * u
        ps.append(P(kind: .bolt, x: sx, y: sy, vx: 0, vy: 0, life: r(0.08, 0.16), size: 0.55, color: boltGlow(e),
                    x2: sx + cos(a) * len, y2: sy + sin(a) * len))
    }

    /// Streaks of wind peeling off an air comet's head.
    func windStreaks(_ e: Element, _ x: Float, _ y: Float, _ dir: Float, _ dt: Float, _ rate: Float) {
        if e != .air || rnd.nextFloat() >= dt * rate { return }
        let px = x - dir * r(0, 0.35) * u
        let py = y + r(-0.28, 0.28) * u
        let vx = -dir * r(0.6, 1.4) * u
        let vy = r(-0.12, 0.12) * u
        let life = r(0.25, 0.45)
        let size = r(0.025, 0.04) * u
        let x2 = -dir * r(0.35, 0.75) * u
        let y2 = r(-0.14, 0.14) * u
        ps.append(P(kind: .wisp, x: px, y: py, vx: vx, vy: vy, life: life, size: size, color: C.AIR_GLOW, x2: x2, y2: y2))
    }

    /// The full lightning bolt lingers and flickers out after it struck.
    func zap(_ e: Element, _ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float) {
        ps.append(P(kind: .bolt, x: x0, y: y0, vx: 0, vy: 0, life: 0.22, size: 1, color: boltGlow(e), x2: x1, y2: y1))
    }

    private func flash(_ x: Float, _ y: Float, _ size: Float, _ color: ARGB, _ life: Float) {
        ps.append(P(kind: .flash, x: x, y: y, vx: 0, vy: 0, life: life, size: size, color: color))
    }

    private func rockShape() -> [Float] {
        let n = 5 + rnd.nextInt(3)
        return (0..<n).map { _ in r(0.65, 1) }
    }

    /// Leaves a trail behind magic of `e` flying at (`x`, `y`) this frame.
    func trail(_ e: Element, _ x: Float, _ y: Float, _ dt: Float) {
        trailDebt += dt * 45
        let count = Int(trailDebt)
        trailDebt -= Float(count)
        for _ in 0..<max(0, count) {
            switch e {
            case .fire:
                if rnd.nextBool() {
                    let vx = r(-0.3, 0.3) * u
                    let vy = r(-0.6, 0) * u
                    ps.append(P(kind: .ember, x: x, y: y, vx: vx, vy: vy, life: r(0.25, 0.45), size: 0.025 * u, color: C.EMBER, gravity: -0.5 * u))
                } else {
                    let vx = r(-0.2, 0.2) * u
                    let vy = r(-0.4, 0) * u
                    let life = r(0.15, 0.25)
                    ps.append(P(kind: .flame, x: x, y: y, vx: vx, vy: vy, life: life, size: r(0.06, 0.09) * u, color: C.FLAME_MID, drag: 2))
                }
            case .water:
                let vx = r(-0.3, 0.3) * u
                let vy = r(-0.2, 0.3) * u
                let life = r(0.25, 0.4)
                ps.append(P(kind: .drop, x: x, y: y, vx: vx, vy: vy, life: life, size: r(0.02, 0.035) * u, color: C.WATER, gravity: 4 * u))
            case .earth:
                // Pebbles chip off the flying rock and drop; now and then a soft puff of dust.
                let kind = rnd.nextInt(3)
                if kind == 0 {
                    let vx = r(-0.4, 0.4) * u
                    let vy = r(-0.6, 0) * u
                    let life = r(0.35, 0.5)
                    let size = r(0.03, 0.05) * u
                    let color = C.ROCKS[rnd.nextInt(C.ROCKS.count)]
                    let rot = dir()
                    let vrot = r(-12, 12)
                    ps.append(P(kind: .rock, x: x, y: y, vx: vx, vy: vy, life: life, size: size, color: color, gravity: 6 * u,
                                rot: rot, vrot: vrot, shape: rockShape()))
                } else if kind == 1 && rnd.nextBool() {
                    let px = x + r(-0.08, 0.08) * u
                    let py = y + r(-0.08, 0.08) * u
                    let vy = r(-0.2, 0) * u
                    let life = r(0.3, 0.45)
                    ps.append(P(kind: .dust, x: px, y: py, vx: 0, vy: vy, life: life, size: r(0.08, 0.13) * u, color: C.DUST))
                }
            case .shadow:
                let vx = r(-0.2, 0.2) * u
                let vy = r(-0.3, 0) * u
                let life = r(0.3, 0.5)
                ps.append(P(kind: .smoke, x: x, y: y, vx: vx, vy: vy, life: life, size: r(0.07, 0.11) * u, color: C.SHADOW_LIGHT))
            case .air, .lightning:
                // Now and then a crackling spark jumps off.
                if rnd.nextInt(3) == 0 {
                    let a = dir(); let sp = r(0.8, 1.8) * u
                    ps.append(P(kind: .ember, x: x, y: y, vx: cos(a) * sp, vy: sin(a) * sp, life: r(0.12, 0.25), size: 0.022 * u,
                                color: boltGlow(e), drag: 5))
                }
            }
        }
    }

    // ================================================================ update and draw

    func update(_ dt: Float) {
        var alive = 0
        for i in ps.indices {
            var p = ps[i]
            p.t += dt
            if p.t >= p.life { continue }
            if p.drag > 0 {
                let k = max(0, 1 - p.drag * dt)
                p.vx *= k
                p.vy *= k
            }
            p.vy += p.gravity * dt
            p.x += p.vx * dt
            p.y += p.vy * dt
            p.rot += p.vrot * dt
            ps[alive] = p
            alive += 1
        }
        ps.removeLast(ps.count - alive)
    }

    func draw(_ c: Canvas) {
        for p in ps {
            let k = p.t / p.life
            switch p.kind {
            case .flame:
                let col = k < 0.4 ? mix(C.FLAME_HOT, C.FLAME_MID, k / 0.4) : mix(C.FLAME_MID, C.FLAME_COOL, (k - 0.4) / 0.6)
                let a = 1 - k
                let rad = p.size * (1.15 - 0.7 * k)
                fill.color = withAlpha(col, Int(90 * a))
                c.drawCircle(p.x, p.y, rad * 1.7, fill)
                fill.color = withAlpha(col, Int(230 * a))
                c.drawCircle(p.x, p.y, rad, fill)
            case .ember:
                let flicker = 0.65 + 0.35 * sin(p.t * 38 + p.size * 1000)
                let a = (1 - k) * flicker
                fill.color = withAlpha(p.color, Int(80 * a))
                c.drawCircle(p.x, p.y, p.size * 2.6, fill)
                fill.color = withAlpha(mix(p.color, WHITE, 0.4), Int(255 * a))
                c.drawCircle(p.x, p.y, p.size, fill)
            case .drop:
                let a = 1 - k * k
                stroke.color = withAlpha(p.color, Int(230 * a))
                stroke.strokeWidth = p.size * 2
                c.drawLine(p.x, p.y, p.x - p.vx * 0.03, p.y - p.vy * 0.03, stroke)
                fill.color = withAlpha(WHITE, Int(200 * a))
                c.drawCircle(p.x, p.y, p.size * 0.5, fill)
            case .ripple:
                let rad = p.size * (0.25 + 0.75 * easeOut(k))
                stroke.color = withAlpha(p.color, Int(200 * (1 - k)))
                stroke.strokeWidth = 0.045 * u * (1 - k) + 0.01 * u
                c.drawOval(p.x - rad, p.y - rad * 0.38, p.x + rad, p.y + rad * 0.38, stroke)
            case .rock:
                if let shape = p.shape {
                    drawRock(c, p.x, p.y, p.size, p.rot, shape, p.color, k > 0.75 ? (1 - k) / 0.25 : 1)
                }
            case .dust:
                fill.color = withAlpha(p.color, Int(85 * (1 - k)))
                c.drawCircle(p.x, p.y, p.size * (0.6 + 0.9 * k), fill)
            case .smoke:
                fill.color = withAlpha(p.color, Int(170 * (1 - k)))
                c.drawCircle(p.x, p.y, p.size * (0.6 + 1.1 * k), fill)
            case .flash:
                let a = (1 - k) * (1 - k)
                let rad = p.size * (0.6 + 0.6 * k)
                fill.color = withAlpha(p.color, Int(120 * a))
                c.drawCircle(p.x, p.y, rad, fill)
                fill.color = withAlpha(WHITE, Int(200 * a))
                c.drawCircle(p.x, p.y, rad * 0.4, fill)
            case .bolt:
                let a = (1 - k) * (rnd.nextInt(5) == 0 ? 0.35 : 1)
                drawBoltLine(c, p.x, p.y, p.x2, p.y2, p.color, a, p.size)
            case .wisp:
                // A curved streak of wind that stretches out behind the comet as it fades.
                let a = min(1, k / 0.15) * (1 - k)
                let ex = p.x + p.x2 * (0.6 + 0.4 * k)
                path.reset()
                path.moveTo(p.x, p.y)
                path.quadTo((p.x + ex) / 2, p.y + p.y2, ex, p.y + p.y2 * 0.3)
                stroke.color = withAlpha(p.color, Int(90 * a))
                stroke.strokeWidth = p.size * 2.4
                c.drawPath(path, stroke)
                stroke.color = withAlpha(mix(p.color, WHITE, 0.6), Int(210 * a))
                stroke.strokeWidth = p.size * (1 - 0.5 * k)
                c.drawPath(path, stroke)
            }
        }
    }

    // ================================================================ the magic in flight

    /// Magic of `e` that left (`x0`, `y0`), `t` seconds into its flight; `tail` holds `TAIL_POINTS`
    /// positions, newest first.
    func drawTravel(_ c: Canvas, _ e: Element, _ x0: Float, _ y0: Float, _ tail: [Float], _ t: Float, _ seed: Int32) {
        let x = tail[0]
        let y = tail[1]
        let f = 1 + 0.07 * sin(t * 45 + Float(seed & 0xff))
        let bits = UInt32(bitPattern: seed)
        switch e {
        case .air, .lightning:
            drawBoltLine(c, x0, y0, x, y, boltGlow(e), 1, 1)
        case .fire:
            drawTail(c, tail, 0.62 * f, 1.15, withAlpha(C.FLAME_MID, 75))
            drawTail(c, tail, 0.36 * f, 0.95, withAlpha(C.FLAME_MID, 220))
            drawTail(c, tail, 0.2 * f, 0.5, C.FLAME_HOT)
            fill.color = withAlpha(WHITE, 230)
            c.drawCircle(x, y, 0.06 * u, fill)
        case .water:
            drawTail(c, tail, 0.5, 0.9, withAlpha(C.WATER, 70))
            drawTail(c, tail, 0.3 * f, 0.75, withAlpha(C.WATER, 235))
            drawTail(c, tail, 0.11, 0.45, withAlpha(C.FOAM, 220))
            fill.color = withAlpha(WHITE, 230)
            c.drawCircle(x - 0.045 * u, y - 0.05 * u, 0.045 * u, fill)
        case .earth:
            // A tumbling rock with a faint green glow of earth magic.
            fill.color = withAlpha(C.MOTE, 40)
            c.drawCircle(x, y, 0.3 * u, fill)
            for i in travelShape.indices { travelShape[i] = 0.7 + 0.3 * (Float((bits >> UInt32(i * 2)) & 3) / 3) }
            drawRock(c, x, y, 0.19 * u, t * 7 + Float(seed & 0xff) / 40, travelShape, C.ROCKS[Int(bits >> 16) % C.ROCKS.count], 1)
        case .shadow:
            drawTail(c, tail, 0.5 * f, 1, withAlpha(C.SHADOW_LIGHT, 120))
            drawTail(c, tail, 0.2, 0.4, withAlpha(C.SHADOW_SPARK, 230))
        }
    }

    /// A comet shape along `tail`: round at the head, `width` cells across, tapering to a point.
    private func drawTail(_ c: Canvas, _ tail: [Float], _ width: Float, _ reach: Float, _ color: ARGB) {
        let hx = tail[0]
        let hy = tail[1]
        let w0 = width * u / 2
        fill.color = color
        let most = reach * u
        var last = 0
        tailAlong[0] = 0
        for i in 1..<Effects.TAIL_POINTS {
            let d = hypot(tail[i * 2] - tail[i * 2 - 2], tail[i * 2 + 1] - tail[i * 2 - 1])
            if d < 0.01 * u { break }
            tailAlong[i] = min(most, tailAlong[i - 1] + d)
            last = i
            if tailAlong[i] >= most { break }
        }
        if last == 0 {
            c.drawCircle(hx, hy, w0, fill)
            return
        }
        // Left edge from head to tip, right edge back to the head, then round over the front.
        path.reset()
        for i in 0...last {
            let w = w0 * (1 - tailAlong[i] / most)
            normalAt(tail, i, last)
            let px = tail[i * 2] + nx * w
            let py = tail[i * 2 + 1] + ny * w
            if i == 0 { path.moveTo(px, py) } else { path.lineTo(px, py) }
        }
        for i in stride(from: last, through: 0, by: -1) {
            let w = w0 * (1 - tailAlong[i] / most)
            normalAt(tail, i, last)
            path.lineTo(tail[i * 2] - nx * w, tail[i * 2 + 1] - ny * w)
        }
        normalAt(tail, 0, last)
        path.arcTo(RectF(hx - w0, hy - w0, hx + w0, hy + w0), atan2(-ny, -nx) * 180 / .pi, 180)
        path.close()
        c.drawPath(path, fill)
    }

    private var nx: Float = 0
    private var ny: Float = 0

    private func normalAt(_ tail: [Float], _ i: Int, _ last: Int) {
        let a = max(0, i - 1)
        let b = min(last, i + 1)
        let tx = tail[a * 2] - tail[b * 2]
        let ty = tail[a * 2 + 1] - tail[b * 2 + 1]
        let len = max(0.0001, hypot(tx, ty))
        nx = -ty / len
        ny = tx / len
    }

    private func rockPath(_ x: Float, _ y: Float, _ size: Float, _ rot: Float, _ shape: [Float]) {
        path.reset()
        for i in shape.indices {
            let ang = rot + Float(i) * 2 * Float.pi / Float(shape.count)
            let px = x + cos(ang) * size * shape[i]
            let py = y + sin(ang) * size * shape[i]
            if i == 0 { path.moveTo(px, py) } else { path.lineTo(px, py) }
        }
        path.close()
    }

    private func drawRock(_ c: Canvas, _ x: Float, _ y: Float, _ size: Float, _ rot: Float, _ shape: [Float], _ color: ARGB, _ alpha: Float) {
        rockPath(x, y, size, rot, shape)
        fill.color = withAlpha(color, Int(255 * alpha))
        c.drawPath(path, fill)
        stroke.color = withAlpha(mix(color, BLACK, 0.55), Int(255 * alpha))
        stroke.strokeWidth = max(1.5, size * 0.16)
        c.drawPath(path, stroke)
        rockPath(x - size * 0.18, y - size * 0.22, size * 0.55, rot, shape)
        fill.color = withAlpha(mix(color, WHITE, 0.35), Int(220 * alpha))
        c.drawPath(path, fill)
    }

    /// A jagged, flickering lightning line: a coloured glow with a white-hot core.
    private func drawBoltLine(_ c: Canvas, _ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ glow: ARGB, _ alpha: Float, _ width: Float) {
        let len = hypot(x1 - x0, y1 - y0)
        if len < 1 { return }
        let segs = max(4, min(14, Int(len / (0.22 * u))))
        let nx = -(y1 - y0) / len
        let ny = (x1 - x0) / len
        let jag = min(0.16 * u, len * 0.12)
        path.reset()
        path.moveTo(x0, y0)
        for i in 1..<segs {
            let t = Float(i) / Float(segs)
            let off = r(-1, 1) * jag * max(sin(t * Float.pi), 0.3)
            path.lineTo(x0 + (x1 - x0) * t + nx * off, y0 + (y1 - y0) * t + ny * off)
        }
        path.lineTo(x1, y1)
        stroke.color = withAlpha(glow, Int(110 * alpha))
        stroke.strokeWidth = 0.14 * u * width
        c.drawPath(path, stroke)
        stroke.color = withAlpha(mix(glow, WHITE, 0.5), Int(200 * alpha))
        stroke.strokeWidth = 0.06 * u * width
        c.drawPath(path, stroke)
        stroke.color = withAlpha(WHITE, Int(255 * alpha))
        stroke.strokeWidth = 0.025 * u * width
        c.drawPath(path, stroke)
    }
}

private extension KotlinRandom {
    func nextBool() -> Bool { nextInt(2) == 1 }
}
