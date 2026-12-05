import DuelEngine
import Foundation

/// A busy animated duel scene with everything the duel screen draws, for choosing the renderer by
/// frame rate: a full field of globes, comets and flying magic with their particles, both avatars,
/// the spell grid, panels and texts.
final class BenchScene {
    private let art: Art
    private let effects = Effects()
    private let fill = Paint.fill()
    private let stroke = Paint.stroke()
    private let dashed = Paint.stroke()
    private let text = Paint()
    private let bitmapPaint = Paint()
    private let elements: [Element] = [.fire, .water, .earth, .air]
    private var clock: Float = 0
    private var nextBurst: Float = 0
    private var bursts = 0
    private var tail = [Float](repeating: 0, count: Effects.TAIL_POINTS * 2)

    private var w: Float = 0
    private var h: Float = 0
    private var u: Float = 1
    private var fu: Float = 1

    init(_ images: Images) {
        art = Art(images)
        art.preload(elements)
        art.prepareSheet(Avatars.MAGE.idleAnimRes!, Avatars.IDLE_ROWS)
        art.prepareSheet(EnemyAvatars.all[0].castRes)
        dashed.roundCap = false
    }

    private func layout(_ w: Float, _ h: Float) {
        self.w = w
        self.h = h
        u = min(w / 9.75, h / 18.35)
        fu = u * 1.25
        effects.u = fu
        dashed.dash = (0.12 * u, 0.14 * u)
        text.shadowRadius = 0.08 * u
        text.shadowDy = 0.03 * u
    }

    private var fieldLeft: Float { (w - 6.25 * u) / 2 }
    private var fieldTop: Float { 4.4 * u }
    private func cellX(_ c: Float) -> Float { fieldLeft + (c + 0.5) * fu }
    private func cellY(_ r: Float) -> Float { fieldTop + (r + 0.5) * fu }

    func step(_ dt: Float, _ width: Float, _ height: Float) {
        if width != w || height != h { layout(width, height) }
        clock += dt
        nextBurst -= dt
        if nextBurst <= 0 {
            // A match: three globes burst and their magic flies.
            nextBurst = 0.35
            bursts += 1
            let e = elements[bursts % elements.count]
            for k in 0..<3 { effects.explode(e, cellX(Float(k + 1)), cellY(Float(bursts % 5))) }
            effects.impact(elements[(bursts + 1) % elements.count], w * 0.8, 2.2 * u, 1)
        }
        for lane in 0..<4 {
            let e = elements[lane]
            let x = cometX(lane)
            effects.trail(e, x - 0.3 * fu, cellY(Float(lane)), dt * 0.6)
            effects.crackle(e, x, cellY(Float(lane)), 1, dt, 9)
            effects.windStreaks(e, x, cellY(Float(lane)), 1, dt, 18)
        }
        effects.update(dt)
    }

    private func cometX(_ lane: Int) -> Float {
        (clock * 0.6 + Float(lane) * 0.27).truncatingRemainder(dividingBy: 1) * w
    }

    private func label(_ c: Canvas, _ s: String, _ x: Float, _ y: Float, _ size: Float, _ color: ARGB, _ align: TextAlign) {
        text.textSize = size
        text.color = color
        text.textAlign = align
        c.drawText(s, x, y, text)
    }

    func draw(_ c: Canvas) {
        c.drawVerticalGradient(RectF(0, 0, w, h), 0xFF0B0A24, 0xFF2A1442)
        for i in 0..<70 {
            let k = Float(i) * 0.61803
            fill.color = withAlpha(WHITE, Int(60 + 60 * (0.5 + 0.5 * sin(clock * 2 + k * 20))))
            c.drawCircle((k.truncatingRemainder(dividingBy: 1)) * w, (k * 7.3).truncatingRemainder(dividingBy: 1) * h, 0.03 * u, fill)
        }
        // Panels: names, HP bars, the bot's queue.
        for (y, name, color) in [(0.9 * u, "Novice Cogwin", ARGB(0xFFFF5A6E)), (12.2 * u, "You", ARGB(0xFF39D3B0))] {
            label(c, name, 0.35 * u, y, 0.38 * u, 0xFFEDE7FF, .left)
            label(c, "\(Int(40 + 20 * sin(clock)))", 5.35 * u, y, 0.3 * u, 0xFF9C92C8, .right)
            let bar = RectF(0.35 * u, y + 0.14 * u, 5.35 * u, y + 0.4 * u)
            fill.color = 0xFF2A2045
            c.drawRoundRect(bar, 0.13 * u, 0.13 * u, fill)
            fill.color = color
            c.drawRoundRect(RectF(bar.left, bar.top, bar.left + bar.width * 0.7, bar.bottom), 0.13 * u, 0.13 * u, fill)
            stroke.color = withAlpha(WHITE, 60)
            stroke.strokeWidth = 0.03 * u
            c.drawRoundRect(bar, 0.13 * u, 0.13 * u, stroke)
        }
        for i in 0..<5 {
            let r = RectF(0.35 * u + Float(i) * 0.88 * u, 1.6 * u, 1.09 * u + Float(i) * 0.88 * u, 2.34 * u)
            if i == 0 { art.drawCastRing(c, 0, r.centerX, r.centerY, r.width * 1.45, art.color(.fire), clock.truncatingRemainder(dividingBy: 1), clock) }
            c.drawBitmap(art.button(elements[i % 4]), nil, r, bitmapPaint)
            label(c, "\(i + 1)", r.right - 0.1 * u, r.bottom - 0.08 * u, 0.26 * u, WHITE, .right)
        }
        avatar(c, art.image(EnemyAvatars.all[0].idleRes), EnemyAvatars.all[0].castRes, Avatars.CAST_ROWS, 48, 8.2 * u, 3.6 * u, 3 * u)
        // The lanes and the field.
        dashed.color = withAlpha(WHITE, 34)
        dashed.strokeWidth = 0.035 * u
        for lane in 0..<5 {
            c.drawLine(0.55 * u, cellY(Float(lane)), fieldLeft - 0.2 * u, cellY(Float(lane)), dashed)
            c.drawLine(fieldLeft + 5 * fu + 0.2 * u, cellY(Float(lane)), w - 0.55 * u, cellY(Float(lane)), dashed)
        }
        let panel = RectF(fieldLeft - 0.14 * u, fieldTop - 0.14 * u, fieldLeft + 5 * fu + 0.14 * u, fieldTop + 5 * fu + 0.14 * u)
        fill.color = 0xE6130E2A
        c.drawRoundRect(panel, 0.3 * u, 0.3 * u, fill)
        stroke.color = 0xFF3E3170
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(panel, 0.3 * u, 0.3 * u, stroke)
        for col in 1..<4 {
            let r = RectF(cellX(Float(col)) - 0.39 * u, fieldTop - 1.08 * u, cellX(Float(col)) + 0.39 * u, fieldTop - 0.3 * u)
            c.drawBitmap(art.wallButton(), nil, r, bitmapPaint)
        }
        for row in 0..<5 {
            for col in 0..<5 {
                let x = cellX(Float(col))
                let y = cellY(Float(row))
                let half = 0.45 * fu
                let r = RectF(x - half, y - half, x + half, y + half)
                if col == 4 && row > 1 {
                    c.drawBitmap(art.wallBlock(row, false), nil, r, bitmapPaint)
                } else {
                    let look = row * 5 + col
                    art.drawGlobe(c, elements[(row * 2 + col) % 4], r, Int(clock * 10) + look % 24, look * 7, bitmapPaint)
                }
            }
        }
        // Comets in the lanes.
        for lane in 0..<4 {
            guard let anim = art.projectile(elements[lane], lane * 7) else { continue }
            let hh = 1.35 * fu
            let x = cometX(lane)
            let y = cellY(Float(lane))
            anim.draw(c, Int(clock * 16), RectF(x + hh * 0.75 - hh * anim.aspect, y - hh / 2, x + hh * 0.75, y + hh / 2), bitmapPaint)
        }
        avatar(c, art.avatarIdle(Avatars.MAGE), Avatars.MAGE.idleAnimRes!, Avatars.IDLE_ROWS, 32, 2 * u, 17.8 * u, 4.4 * u)
        // The spell grid.
        let tile = 1.19 * u
        for row in 0..<5 {
            for col in 0..<3 {
                let x = w - 4.2 * u + Float(col) * (tile + 0.15 * u)
                let y = 11.2 * u + 1.8 * u + Float(row) * (tile + 0.05 * u)
                c.drawBitmap(art.button(elements[(row + col) % 4]), nil, RectF(x, y, x + tile, y + tile), bitmapPaint)
            }
        }
        // Flying magic with tails, then the particles.
        for i in 0..<8 {
            let e = elements[i % 4]
            let t = (clock * 1.4 + Float(i) * 0.125).truncatingRemainder(dividingBy: 1)
            for k in 0..<Effects.TAIL_POINTS {
                let s = max(0, t - Float(k) * 0.02)
                tail[k * 2] = w * 0.2 + w * 0.6 * s
                tail[k * 2 + 1] = h * 0.6 - h * 0.45 * s * s + Float(i) * 0.2 * u
            }
            effects.drawTravel(c, e, w * 0.2, h * 0.6, tail, t, Int32(i * 977))
        }
        effects.draw(c)
        label(c, "Level 3", w / 2, h - 0.3 * u, 0.5 * u, GOLD, .center)
    }

    /// A mage with its soft shade and its animation, neighbouring frames blended.
    private func avatar(_ c: Canvas, _ still: Bitmap, _ sheetName: String, _ rows: Int, _ frames: Int, _ x: Float, _ foot: Float, _ height: Float) {
        let width = height * Float(still.width) / Float(still.height)
        let r = RectF(x - width / 2, foot - height, x + width / 2, foot)
        fill.color = BLACK
        fill.shader = RadialShader(cx: x, cy: r.top + height / 2, radius: height * 0.55, inner: withAlpha(BLACK, 170), outer: withAlpha(BLACK, 0))
        c.drawCircle(x, r.top + height / 2, height * 0.55, fill)
        fill.shader = nil
        guard let anim = art.sheetIfReady(sheetName, rows) else {
            c.drawBitmap(still, nil, r, bitmapPaint)
            return
        }
        let pos = (clock / 5).truncatingRemainder(dividingBy: 1) * Float(frames)
        let f = Int(pos)
        anim.draw(c, f, r, bitmapPaint)
        bitmapPaint.alpha = Int(255 * (pos - Float(f)))
        anim.draw(c, f + 1, r, bitmapPaint)
        bitmapPaint.alpha = 255
    }
}
