import DuelEngine
import Foundation

/// "Finish him!": the victory card's buttons and the fatality that plays over the won duel.
extension GameView {
    // ================================================================ the offer

    /// Only over a beaten mage with its avatar (not the training dummies).
    func canFinish() -> Bool { battle.winner == .player && battle.opponent.kind == .mage && enemyAvatar != nil }

    /// "Finish him!" or "Finish her!".
    func finishLabel() -> String { s(enemyAvatar?.female == true ? "finish_her" : "finish_him") }

    /// How many of your first `FREE_SKIPS` skips are left.
    func freeSkips() -> Int { max(0, GameView.FREE_SKIPS - skipsUsed) }

    /// "Skip (watch ad)": an interstitial ad, then the next duel (at once if no ad is ready).
    func skipTapped() {
        if skipping { return }
        skipping = true
        if freeSkips() > 0 {
            // One of your first FREE_SKIPS: no ad.
            skipsUsed += 1
            save()
            nextBattle()
        } else if let show = showInterstitial {
            show { [weak self] in
                guard let self else { return }
                if self.skipping && self.battle.winner != nil { self.nextBattle() }
            }
        } else {
            nextBattle()
        }
    }

    /// Plays your fatality straight away; with none of your own the shop opens, where they're sold.
    func finishTapped() {
        if let f = defaultFatality() {
            startFatality(f)
        } else {
            openShop(.fatalities)
        }
    }

    /// Starts fatality `f` on the opponent you just beat (the next duel waits until it has played).
    private func startFatality(_ f: Fatality) {
        guard let a = enemyAvatar else { return }
        fatality = f
        fatalityAt = clock
        fatalityCue = 0
        fatalityFrom = enemyFrame(enemyX, a)
        fatalityPlayerFrom = avatarFrame(playerX)
        fatalityStage()
        endSkip.setEmpty()
        endFinish.setEmpty()
        endChoose.setEmpty()
        // Decode its clips and effect now: they're needed in a second or two.
        if let scared = a.fatalityClips[GameView.SCARED_CLIP] { art.prepareSheet(scared, Avatars.FATALITY_ROWS) }
        if let clip = f.ending.clip.flatMap({ a.fatalityClips[$0] }) { art.prepareSheet(clip, Avatars.FATALITY_ROWS) }
        if let effect = f.effect { art.prepareSheet(effect.sheetRes, Avatars.FATALITY_ROWS) }
        art.prepareAvatarCast(avatar, castAnim)
    }

    /// The fatality's sounds and buzz, each once: the shot leaving your hand, then the hit.
    func stepFatality() {
        guard let f = fatality else { return }
        let t = clock - fatalityAt
        if fatalityCue < 1 && t >= GameView.FATALITY_IMPACT - GameView.FATALITY_FLY {
            fatalityCue = 1
            switch f.effect {
            case .flames: sounds.play(.launchFire)
            case .lightning: sounds.play(.launchLightning)
            case .rocks: sounds.play(.launchEarth)
            case .water: sounds.play(.launchWater)
            case .flowers, .sheep, nil: sounds.play(.launch)
            }
        }
        if fatalityCue < 2 && t >= GameView.FATALITY_IMPACT {
            fatalityCue = 2
            switch f.effect {
            case .flames: sounds.play(.hitFire)
            case .lightning: sounds.play(.hitAir)
            case .rocks: sounds.play(.wallBreak)
            case .water: sounds.play(.hitWater)
            case .flowers: sounds.play(.refresh)
            case .sheep, nil: sounds.play(.pop)
            }
            haptics.longPress()
        }
    }

    /// Where the two stand in the fatality: the beaten opponent large and a little right of the middle,
    /// your avatar on the left, both on one ground line, as tall as the screen's width lets them be.
    private func fatalityStage() {
        let eAspect = fatalityFrom.width / fatalityFrom.height
        let pAspect = fatalityPlayerFrom.width / fatalityPlayerFrom.height
        let eScale = enemyAvatar?.scale ?? 1
        let pScale = avatar.scale
        let s = min(height * 0.4, width * 1.04 / (pAspect * pScale + eAspect * eScale))
        let foot = height * 0.64
        let eh = s * eScale
        let ew = eh * eAspect
        let eRight = min(width - 0.02 * width, width * 0.5 + ew * 0.85)
        fatalityEnemy.set(eRight - ew, foot - eh, eRight, foot)
        let ph = s * pScale
        let pw = ph * pAspect
        fatalityPlayer.set(0.01 * width, foot - ph, 0.01 * width + pw, foot)
    }

    // ================================================================ the show

    /// The screen darkens, the two take their places, the opponent cowers while you cast; the shot
    /// lands, the effect plays and the opponent meets its ending. Then a tap goes on.
    func drawFatality(_ c: Canvas) {
        guard let f = fatality, let a = enemyAvatar else { return }
        let t = clock - fatalityAt
        let z = smooth01(t / GameView.FATALITY_ZOOM)
        fill.color = withAlpha(BLACK, Int(235 * z))
        c.drawRect(0, 0, width, height, fill)
        let enemy = lerpRect(fatalityFrom, fatalityEnemy, z)
        let player = lerpRect(fatalityPlayerFrom, fatalityPlayer, z)
        let fig = figureIn(a.defeatedRes, enemy)
        let bt = ((t - GameView.FATALITY_IMPACT) / GameView.FATALITY_ENDING).clamped(0, 1)
        let landed = t >= GameView.FATALITY_IMPACT

        // The fatality's light on the ground under the opponent, strongest at the hit.
        if landed {
            let heat = max(0, sin(Float.pi * min(1, bt * 1.25)))
            glow(c, fig.centerX, fig.bottom - fig.height * 0.3, enemy.width * 0.9, withAlpha(f.glow, Int(110 * heat)), withAlpha(f.glow, 0))
        }

        drawFatalityOpponent(c, f, a, enemy, t, bt)
        drawFatalityEffect(c, f, enemy, fig, t)
        drawFatalityCaster(c, player, t)

        // The shot: from your staff to the opponent's chest.
        let fly = (t - GameView.FATALITY_IMPACT + GameView.FATALITY_FLY) / GameView.FATALITY_FLY
        if fly >= 0 && fly <= 1 {
            let sx = player.left + avatar.tipX * player.width
            let sy = player.top + avatar.tipY * player.height
            let tx = fig.centerX
            let ty = fig.top + fig.height * 0.45
            let k = fly * fly * (3 - 2 * fly)
            let x = sx + (tx - sx) * k
            let y = sy + (ty - sy) * k
            if let shot = f.shot {
                c.save()
                c.scale(GameView.FATALITY_SHOT_SCALE, GameView.FATALITY_SHOT_SCALE, x, y)
                drawShot(c, shot, x, y, tx - sx, ty - sy, 0)
                c.restore()
            } else {
                drawSpellOrb(c, x, y, tx - sx, ty - sy, f.glow)
            }
        }
        // The hit: a flash in the fatality's colour where it lands.
        let flash = 1 - (t - GameView.FATALITY_IMPACT) / 0.4
        if landed && flash > 0 {
            let r = enemy.width * (0.35 + 0.4 * (1 - flash))
            c.drawGlow(fig.centerX, fig.top + fig.height * 0.45, r,
                       withAlpha(mix(f.glow, WHITE, 0.75), Int(230 * flash)), withAlpha(f.glow, Int(160 * flash)), 0.45, withAlpha(f.glow, 0))
        }

        if t > GameView.FATALITY_DONE {
            let k = smooth01((t - GameView.FATALITY_DONE) / 0.4)
            label(c, s("tap_continue"), width / 2, height * 0.8, 0.34 * u, Pal.TEXT_DIM, .center, k * (0.6 + 0.4 * sin(clock * 4)))
        }
    }

    /// A round glow from `inner` to `outer`.
    private func glow(_ c: Canvas, _ x: Float, _ y: Float, _ r: Float, _ inner: ARGB, _ outer: ARGB) {
        fill.color = BLACK
        fill.shader = RadialShader(cx: x, cy: y, radius: r, inner: inner, outer: outer)
        c.drawCircle(x, y, r, fill)
        fill.shader = nil
    }

    /// Its defeated pose while it zooms in, then its scared clip until the shot lands, then its ending
    /// clip; either drawn in code where it has no clip. The remains fade unless the fatality keeps them.
    private func drawFatalityOpponent(_ c: Canvas, _ f: Fatality, _ a: EnemyAvatar, _ dst: RectF, _ t: Float, _ bt: Float) {
        let gone = f.keepsRemains ? 0 : smooth01((t - GameView.FATALITY_IMPACT - GameView.FATALITY_ENDING) / GameView.FATALITY_FADE)
        if gone >= 1 { return }
        avatarPaint.colorFilter = .none
        avatarPaint.alpha = Int(255 * (1 - gone))
        if t < GameView.FATALITY_ZOOM {
            c.drawBitmap(art.image(a.defeatedRes), nil, dst, avatarPaint)
        } else if t < GameView.FATALITY_IMPACT {
            let st = (t - GameView.FATALITY_ZOOM) / GameView.FATALITY_SCARED
            if let clip = clipSheet(a, GameView.SCARED_CLIP) {
                drawClip(c, clip, st, dst, avatarPaint)
            } else {
                drawCodeScared(c, a.defeatedRes, dst, st)
            }
        } else if let name = f.ending.clip, let clip = clipSheet(a, name) {
            // The ending starts a little later than the scared clip ends: its last frame fades into it.
            let scared = clipSheet(a, GameView.SCARED_CLIP)
            let blend = smooth01((t - GameView.FATALITY_IMPACT) / GameView.FATALITY_BLEND)
            let base = avatarPaint.alpha
            if let scared, blend < 1 {
                avatarPaint.alpha = Int(Float(base) * (1 - blend))
                scared.draw(c, scared.count - 1, dst, avatarPaint)
                avatarPaint.alpha = Int(Float(base) * blend)
            }
            drawClip(c, clip, bt, dst, avatarPaint)
            avatarPaint.alpha = base
        } else {
            switch f.ending {
            case .dust: drawCodeDust(c, a.defeatedRes, dst, bt)
            case .explode: drawCodeExplode(c, a.defeatedRes, dst, bt)
            case .burrow: drawCodeBurrow(c, a.defeatedRes, dst, bt)
            case .happy: drawCodeHappy(c, a.defeatedRes, dst, bt)
            case .sheep: drawVanish(c, a.defeatedRes, dst, bt)
            }
        }
        avatarPaint.alpha = 255
    }

    private func clipSheet(_ a: EnemyAvatar, _ name: String) -> Anim? {
        a.fatalityClips[name].flatMap { art.sheetIfReady($0, Avatars.FATALITY_ROWS) }
    }

    /// The effect in front of the opponent from the moment the shot lands. A loop fades in, plays and
    /// fades out; a one-shot clip plays once and holds its last frame.
    private func drawFatalityEffect(_ c: Canvas, _ f: Fatality, _ enemy: RectF, _ fig: RectF, _ t: Float) {
        guard let e = f.effect else { return }
        let et = t - GameView.FATALITY_IMPACT + 0.05
        if et < 0 { return }
        let out = e.oneShot ? 1 : 1 - smooth01((et - GameView.FATALITY_EFFECT) / 0.5)
        if out <= 0 { return }
        guard let sheet = art.sheetIfReady(e.sheetRes, Avatars.FATALITY_ROWS) else { return }
        let h = enemy.height * e.scale
        let w = h * sheet.aspect
        let bottom = enemy.bottom
        let dst = RectF(fig.centerX - w / 2, bottom - h, fig.centerX + w / 2, bottom)
        let rises = e == .flames
        let fadeIn = e.oneShot ? 1 : smooth01(et / 0.25)
        bitmapPaint.alpha = Int(255 * out * (rises ? 1 : fadeIn))
        c.save()
        if rises { c.clipRect(RectF(dst.left - w, bottom - h * smooth01(et / 0.35), dst.right + w, bottom + h)) }
        if e.oneShot {
            drawClip(c, sheet, et / e.playTime, dst, bitmapPaint)
        } else {
            drawLoop(c, sheet, et / e.playTime, dst, bitmapPaint)
        }
        c.restore()
        bitmapPaint.alpha = 255
    }

    /// A looping clip at `phase` (the fraction is how far in), neighbouring frames blended.
    private func drawLoop(_ c: Canvas, _ anim: Anim, _ phase: Float, _ dst: RectF, _ paint: Paint) {
        let pos = (phase - floor(phase)) * Float(anim.count)
        let f = Int(pos)
        anim.draw(c, f, dst, paint)
        let blend = pos - Float(f)
        if blend > 0.05 {
            let base = paint.alpha
            paint.alpha = Int(Float(base) * blend)
            anim.draw(c, f + 1, dst, paint) // wraps around to the first frame
            paint.alpha = base
        }
    }

    /// Your avatar: idle as it steps in, then its cast clip ending on the throw as the shot leaves, then
    /// back to idle.
    private func drawFatalityCaster(_ c: Canvas, _ dst: RectF, _ t: Float) {
        avatarPaint.colorFilter = .none
        avatarPaint.alpha = 255
        let castStart = GameView.FATALITY_IMPACT - GameView.FATALITY_FLY - GameView.FATALITY_CAST
        let clipT = (t - castStart) / GameView.FATALITY_CAST
        let cast = art.avatarCast(avatar, castAnim)
        let idle = art.avatarIdle(avatar)
        guard let cast, clipT > 0 else {
            drawIdle(c, avatar.idleAnimRes, idle, dst, avatarPaint)
            return
        }
        if clipT < 1 {
            drawClip(c, cast, clipT, dst, avatarPaint)
            fadeIdleOver(c, clipT, avatar.idleAnimRes, idle, dst)
        } else {
            // After the throw the last pose fades into the idle one.
            drawIdle(c, avatar.idleAnimRes, idle, dst, avatarPaint)
            let r = (t - castStart - GameView.FATALITY_CAST) / GameView.AVATAR_SETTLE_TIME
            if r < 1 {
                avatarPaint.alpha = Int(255 * (1 - smooth01(r)))
                cast.draw(c, cast.count - 1, dst, avatarPaint)
                avatarPaint.alpha = 255
            }
        }
    }

    // ---------------------------------------------------------------- endings drawn in code

    /// The defeated pose trembling and cowering a little. `st` runs 0 to 1.
    private func drawCodeScared(_ c: Canvas, _ image: String, _ dst: RectF, _ st: Float) {
        let fear = smooth01(st / 0.15)
        let shake = sin(clock * 70) * 0.03 * u * fear
        c.save()
        c.translate(shake, 0)
        c.scale(1, 1 - 0.04 * fear, dst.centerX, dst.bottom)
        c.drawBitmap(art.image(image), nil, dst, avatarPaint)
        c.restore()
    }

    /// The figure greys like stone, then shatters from the head down. `bt` runs 0 to 1.
    private func drawCodeDust(_ c: Canvas, _ image: String, _ dst: RectF, _ bt: Float) {
        let fig = figureIn(image, dst)
        let base = Float(avatarPaint.alpha) / 255
        let stone = smooth01(bt / 0.35)
        let crumble = smooth01((bt - 0.35) / 0.5)
        let cut = fig.top + fig.height * 1.05 * crumble
        if cut < fig.bottom {
            c.save()
            c.clipRect(RectF(dst.left - dst.width, cut, dst.right + dst.width, dst.bottom + dst.height))
            avatarPaint.colorFilter = .saturation(1 - stone)
            c.drawBitmap(art.image(image), nil, dst, avatarPaint)
            avatarPaint.colorFilter = .none
            c.restore()
        }
        for i in 0..<30 {
            let start = 0.35 + 0.5 * hash01(i, 120)
            let life = (bt - start) / 0.4
            if life < 0 || life > 1 { continue }
            let x0 = fig.left + fig.width * hash01(i, 121)
            let y0 = fig.top + fig.height * (start - 0.35) / 0.5
            let vx = (hash01(i, 122) - 0.5) * fig.width * 0.8
            let x = x0 + vx * life
            let y = y0 - fig.height * 0.15 * life + fig.height * 0.6 * life * life
            let r = (0.05 + 0.06 * hash01(i, 123)) * u
            fill.color = withAlpha(i % 3 == 0 ? 0xFF9A9A9A : 0xFF6E6E70, Int(240 * (1 - life * life) * base))
            c.save()
            c.rotate(life * 360 * (hash01(i, 124) - 0.5), x, y)
            c.drawRect(x - r, y - r * 0.7, x + r, y + r * 0.7, fill)
            c.restore()
        }
    }

    /// The figure swells and reddens, then bursts into a splatter of drops with a fading mist.
    private func drawCodeExplode(_ c: Canvas, _ image: String, _ dst: RectF, _ bt: Float) {
        let fig = figureIn(image, dst)
        let base = Float(avatarPaint.alpha) / 255
        let red: ARGB = 0xFFD8434A
        let pop: Float = 0.32
        if bt < pop {
            let k = bt / pop
            let m = ARGB(Int(255 * (1 - 0.35 * k)))
            avatarPaint.colorFilter = .lighting(mul: 0xFFFF0000 | (m << 8) | m, add: 0xFF000000 | (ARGB(Int(80 * k)) << 16))
            c.save()
            c.translate(sin(clock * 80) * 0.05 * u * k, 0)
            c.scale(1 + 0.08 * k, 1 + 0.08 * k, fig.centerX, fig.bottom)
            c.drawBitmap(art.image(image), nil, dst, avatarPaint)
            c.restore()
            avatarPaint.colorFilter = .none
            return
        }
        let life = (bt - pop) / (1 - pop)
        // The mist: soft red puffs that spread and fade.
        for i in 0..<8 {
            let a = Float(i) * (2 * Float.pi / 8) + hash01(i, 130)
            let d = fig.width * 0.45 * smooth01(life / 0.4)
            let x = fig.centerX + cos(a) * d
            let y = fig.centerY + sin(a) * d * 0.7 + fig.height * 0.2 * life
            fill.color = withAlpha(0xFFE07A80, Int(150 * (1 - life) * base))
            c.drawCircle(x, y, fig.width * (0.18 + 0.12 * life), fill)
        }
        // The drops: thrown out, then falling.
        for i in 0..<34 {
            let a = (hash01(i, 131) * 2 - 1) * Float.pi
            let v = fig.width * (0.5 + 0.9 * hash01(i, 132))
            let x = fig.centerX + cos(a) * v * life
            let y = fig.centerY + sin(a) * v * life * 0.8 + fig.height * 1.2 * life * life
            if y > fig.bottom + 0.1 * u { continue }
            fill.color = withAlpha(i % 4 == 0 ? 0xFF8E1E28 : red, Int(255 * (1 - life * 0.6) * base))
            c.drawCircle(x, y, (0.05 + 0.07 * hash01(i, 133)) * u * (1 - 0.4 * life), fill)
        }
    }

    /// A dark pool opens, the figure sinks into it with a splash, and the pool closes.
    private func drawCodeBurrow(_ c: Canvas, _ image: String, _ dst: RectF, _ bt: Float) {
        let fig = figureIn(image, dst)
        let base = Float(avatarPaint.alpha) / 255
        let dark: ARGB = 0xFF1E2A2E
        let open = smooth01(bt / 0.25) * (1 - smooth01((bt - 0.8) / 0.2))
        let pw = fig.width * 1.3 * open
        if pw > 0 {
            let pool = RectF(fig.centerX - pw / 2, fig.bottom - 0.14 * u, fig.centerX + pw / 2, fig.bottom + 0.14 * u)
            fill.color = withAlpha(dark, Int(230 * base))
            c.drawOval(pool, fill)
            stroke.strokeWidth = 0.04 * u
            stroke.color = withAlpha(0xFF4C6066, Int(200 * base))
            c.drawOval(pool, stroke)
        }
        let sink = smooth01((bt - 0.2) / 0.55)
        if sink < 1 {
            c.save()
            c.clipRect(RectF(dst.left - dst.width, dst.top - dst.height, dst.right + dst.width, fig.bottom))
            c.translate(sin(clock * 40) * 0.03 * u * (1 - sink), fig.height * 1.05 * sink * sink)
            c.drawBitmap(art.image(image), nil, dst, avatarPaint)
            c.restore()
        }
        let splash = (bt - 0.62) / 0.3
        if splash >= 0 && splash <= 1 {
            for i in 0..<14 {
                let a = Float.pi * (0.15 + 0.7 * hash01(i, 140))
                let v = fig.width * (0.3 + 0.4 * hash01(i, 141))
                let x = fig.centerX - cos(a) * v * splash
                let y = fig.bottom - sin(a) * v * splash * 1.6 + fig.height * 0.9 * splash * splash
                fill.color = withAlpha(0xFF3A4C52, Int(230 * (1 - splash) * base))
                c.drawCircle(x, y, (0.05 + 0.04 * hash01(i, 142)) * u, fill)
            }
        }
    }

    /// Spared: a warm golden light, the figure bobbing with joy, sparkles rising; it stays.
    private func drawCodeHappy(_ c: Canvas, _ image: String, _ dst: RectF, _ bt: Float) {
        let fig = figureIn(image, dst)
        let base = Float(avatarPaint.alpha) / 255
        let gold: ARGB = 0xFFFFD36A
        let calm = smooth01(bt / 0.4)
        glow(c, fig.centerX, fig.centerY, fig.height * 0.75, withAlpha(gold, Int(110 * calm * base)), withAlpha(gold, 0))
        let warm = calm * (0.8 + 0.2 * sin(clock * 2.5))
        let hop = abs(sin(clock * 6)) * 0.08 * u * calm * (1 - smooth01((bt - 0.7) / 0.3))
        let add = 0xFF000000 | (ARGB(Int(60 * warm)) << 16) | (ARGB(Int(45 * warm)) << 8) | ARGB(Int(10 * warm))
        avatarPaint.colorFilter = .lighting(mul: WHITE, add: add)
        c.save()
        c.translate(0, -hop)
        c.drawBitmap(art.image(image), nil, dst, avatarPaint)
        c.restore()
        avatarPaint.colorFilter = .none
        for i in 0..<14 {
            let ph = (clock * (0.35 + 0.2 * hash01(i, 150)) + hash01(i, 151)).truncatingRemainder(dividingBy: 1)
            let x = fig.left + fig.width * (0.05 + 0.9 * hash01(i, 152)) + sin(ph * 7 + Float(i)) * 0.12 * u
            let y = fig.bottom - fig.height * 1.1 * ph
            fill.color = withAlpha(i % 2 == 0 ? gold : 0xFFFF8AD8, Int(220 * (1 - ph) * calm * base))
            c.drawCircle(x, y, (0.04 + 0.03 * hash01(i, 153)) * u, fill)
        }
    }

    /// The sheep: the mage is gone in the effect's puff.
    private func drawVanish(_ c: Canvas, _ image: String, _ dst: RectF, _ bt: Float) {
        let left = 1 - smooth01((bt - 0.04) / 0.12)
        if left <= 0 { return }
        let base = avatarPaint.alpha
        avatarPaint.alpha = Int(Float(base) * left)
        c.drawBitmap(art.image(image), nil, dst, avatarPaint)
        avatarPaint.alpha = base
    }

    /// The figure's own extent inside `dst` when `image` is drawn there (its opaque part).
    private func figureIn(_ image: String, _ dst: RectF) -> RectF {
        let bmp = art.image(image)
        let ob = art.opaqueBounds(image)
        let w = Float(bmp.width)
        let h = Float(bmp.height)
        return RectF(
            dst.left + dst.width * ob.left / w, dst.top + dst.height * ob.top / h,
            dst.left + dst.width * ob.right / w, dst.top + dst.height * ob.bottom / h
        )
    }

    /// The polymorph's shot: a glowing orb with a trail of sparkles, heading (`dx`, `dy`).
    private func drawSpellOrb(_ c: Canvas, _ x: Float, _ y: Float, _ dx: Float, _ dy: Float, _ color: ARGB) {
        let len = max(1, hypot(dx, dy))
        let ux = dx / len
        let uy = dy / len
        let r = 0.42 * u
        for i in 1...6 {
            let back = Float(i) * 0.22 * u
            let jitter = (hash01(i, Int(clock * 20)) - 0.5) * 0.2 * u
            fill.color = withAlpha(mix(color, WHITE, 0.4), 200 - i * 28)
            c.drawCircle(x - ux * back - uy * jitter, y - uy * back + ux * jitter, r * (0.35 - Float(i) * 0.04), fill)
        }
        c.drawGlow(x, y, r * 1.6, withAlpha(WHITE, 240), withAlpha(color, 220), 0.4, withAlpha(color, 0))
    }

    /// The rectangle `k` of the way from `a` to `b`.
    private func lerpRect(_ a: RectF, _ b: RectF, _ k: Float) -> RectF {
        RectF(a.left + (b.left - a.left) * k, a.top + (b.top - a.top) * k,
              a.right + (b.right - a.right) * k, a.bottom + (b.bottom - a.bottom) * k)
    }
}
