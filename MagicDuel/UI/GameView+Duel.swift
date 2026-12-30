import DuelEngine
import Foundation

/// Drawing the duel: panels, avatars, field, shots, effects and the spell grid.
extension GameView {
    func drawStars(_ c: Canvas) {
        for i in 0..<GameView.STAR_COUNT {
            let x = stars[i * 3] * width
            let y = stars[i * 3 + 1] * height
            let k = stars[i * 3 + 2]
            let twinkle = 0.5 + 0.5 * sin(clock * (1 + k * 2) + k * 20)
            fill.color = withAlpha(WHITE, Int(30 + 110 * k * twinkle))
            c.drawCircle(x, y, (0.015 + 0.03 * k) * u, fill)
        }
    }

    /// The Nightmare skulls, ending at `right`; past `MAX_SKULLS` one skull and "×n". Returns their width.
    @discardableResult
    func drawSkulls(_ c: Canvas, _ nightmare: Int, _ right: Float, _ cy: Float, _ size: Float, _ alpha: Float = 1, measureOnly: Bool = false) -> Float {
        if nightmare <= 0 { return 0 }
        let skull = art.image("nightmare_skull")
        let w = size * Float(skull.width) / Float(skull.height)
        let gap = size * 0.08
        let count = nightmare > GameView.MAX_SKULLS ? 1 : nightmare
        let tag = nightmare > GameView.MAX_SKULLS ? "×\(nightmare)" : nil
        let tagW = tag.map { Text.measure($0, size * 0.8) + gap } ?? 0
        let total = Float(count) * w + Float(count - 1) * gap + tagW
        if measureOnly { return total }
        var x = right - total
        bitmapPaint.alpha = Int(255 * alpha)
        for _ in 0..<count {
            c.drawBitmap(skull, nil, RectF(x, cy - size / 2, x + w, cy + size / 2), bitmapPaint)
            x += w + gap
        }
        bitmapPaint.alpha = 255
        if let tag { label(c, tag, right, cy + size * 0.28, size * 0.8, GameView.NIGHTMARE, .right, alpha) }
        return total
    }

    func drawHpBar(_ c: Canvas, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ side: Side, _ color: ARGB) {
        let full = Float(battle.caster(side).maxHp)
        let i = side.rawValue
        let r = h / 2
        let bar = RectF(x, y, x + w, y + h)
        fill.color = Pal.HP_BACK
        c.drawRoundRect(bar, r, r, fill)
        if trailHp[i] > 0 {
            fill.color = Pal.HP_TRAIL
            c.drawRoundRect(RectF(x, y, x + w * (trailHp[i] / full), y + h), r, r, fill)
        }
        if shownHp[i] > 0 {
            fill.color = mix(color, WHITE, flash[i] * 0.5)
            c.drawRoundRect(RectF(x, y, x + w * (shownHp[i] / full), y + h), r, r, fill)
        }
        stroke.color = withAlpha(WHITE, 60)
        stroke.strokeWidth = 0.03 * u
        c.drawRoundRect(bar, r, r, stroke)
    }

    func drawEnemyPanel(_ c: Canvas) {
        let x = left + 0.35 * u
        let w = min(5 * u, enemyX - 1.5 * u - x)
        // Long titles shrink so they never run into the HP number.
        let hpText = "\(Int(shownHp[Side.enemy.rawValue].rounded(.up)))"
        let name = opponentName(battle.opponent)
        let hpWidth = Text.measure(hpText, 0.3 * u)
        let nameWidth = Text.measure(name, 0.38 * u)
        // In a Nightmare its skulls sit just before the HP number, by the bar.
        let skullSize = 0.36 * u
        let skullsRight = x + w - hpWidth - 0.15 * u
        let skullsW = drawSkulls(c, battle.opponent.nightmare, skullsRight, enemyTop + 0.3 * u, skullSize, measureOnly: true)
        drawSkulls(c, battle.opponent.nightmare, skullsRight, enemyTop + 0.3 * u, skullSize)
        let room = w - hpWidth - 0.25 * u - (skullsW > 0 ? skullsW + 0.15 * u : 0)
        let nameSize = nameWidth > room ? 0.38 * u * room / nameWidth : 0.38 * u
        label(c, name, x, enemyTop + 0.42 * u, nameSize, Pal.TEXT, .left)
        label(c, hpText, x + w, enemyTop + 0.42 * u, 0.3 * u, Pal.TEXT_DIM, .right)
        drawHpBar(c, x, enemyTop + 0.56 * u, w, 0.26 * u, .enemy, Pal.ENEMY_HP)
        enemyHpRect.set(x - 0.2 * u, enemyTop, x + w + 0.2 * u, enemyTop + 0.95 * u)

        let chipsTop = enemyTop + 1.08 * u
        if pvpDuel != nil {
            drawPvpOpponentInfo(c, x, w, chipsTop)
            return
        }
        let queue = battle.botQueue
        if queue.isEmpty {
            label(c, s("dummy_info"), x, chipsTop + 0.42 * u, 0.27 * u, Pal.TEXT_DIM, .left)
            return
        }
        let chip = 0.74 * u
        let gap = 0.14 * u
        let rr = 0.14 * u
        // The bot's plan: the first spell is cast next; when it has been cast, the queue slides left.
        let slide = 1 - easeOut(1 - queueShift)
        for (i, move) in queue.enumerated() {
            let cx = x + (Float(i) + slide) * (chip + gap)
            let next = i == 0
            var shot: Shot?
            if case .spell(let s) = move { shot = s }
            let col = shot.map { art.color($0.element) } ?? GameView.WALL_COLOR
            let r = RectF(cx, chipsTop, cx + chip, chipsTop + chip)
            let fadeIn = i == queue.count - 1 ? 1 - queueShift : 1
            // The spell being cast sits in its glyph ring (behind the chips).
            if next && battle.enemy.isCasting {
                art.drawCastRing(c, ringStyle[Side.enemy.rawValue], r.centerX, r.centerY, chip * GameView.CAST_RING_SIZE,
                                 col, battle.enemy.castProgress, clock)
            }
            bitmapPaint.alpha = Int(Float(next ? 255 : 170) * fadeIn)
            c.drawBitmap(shot.map { art.button($0.element) } ?? art.wallButton(), nil, r, bitmapPaint)
            bitmapPaint.alpha = 255
            if next {
                stroke.strokeWidth = 0.06 * u
                stroke.color = col
                c.drawRoundRect(r, rr, rr, stroke)
            }
            // A spell shows its lane; a wall shows the field column it drops into.
            var tag = ""
            if let shot { tag = "\(shot.lane + 1)" }
            if case .wall(let column) = move { tag = "↓\(column + 1)" }
            label(c, tag, cx + chip - 0.1 * u, chipsTop + chip - 0.08 * u, 0.26 * u, WHITE, .right, fadeIn)
        }
    }

    // ---------------------------------------------------------------- avatars

    /// As a cast clip begins, the idle loop fades out over its first `CLIP_IDLE_FADE`.
    func fadeIdleOver(_ c: Canvas, _ clipT: Float, _ idleAnim: String?, _ still: Bitmap, _ dst: RectF) {
        if clipT >= GameView.CLIP_IDLE_FADE { return }
        let base = avatarPaint.alpha
        avatarPaint.alpha = Int(Float(base) * (1 - clipT / GameView.CLIP_IDLE_FADE))
        drawIdle(c, idleAnim, still, dst, avatarPaint)
        avatarPaint.alpha = base
    }

    /// A figure standing idle: its idle loop (frames blended) once decoded, until then its still pose.
    func drawIdle(_ c: Canvas, _ anim: String?, _ still: Bitmap, _ dst: RectF, _ paint: Paint) {
        guard let sheet = anim.flatMap({ art.sheetIfReady($0, Avatars.IDLE_ROWS) }) else {
            c.drawBitmap(still, nil, dst, paint)
            return
        }
        let pos = (clock / Avatars.IDLE_LOOP_TIME).truncatingRemainder(dividingBy: 1) * Float(sheet.count)
        let f = Int(pos)
        sheet.draw(c, f, dst, paint)
        let blend = pos - Float(f)
        if blend > 0.05 {
            let base = paint.alpha
            paint.alpha = Int(Float(base) * blend)
            sheet.draw(c, f + 1, dst, paint) // wraps to the first frame: the loop flows back into it
            paint.alpha = base
        }
    }

    func drawEnemyAvatar(_ c: Canvas) {
        if pvpDuel != nil {
            drawOpponentAvatar(c)
            return
        }
        let lost = battle.winner == .player
        let k = lost ? smooth01(endTimer / 0.8) : 0
        if battle.opponent.kind == .dummy {
            // The sprite: its own hit animation when struck, no extra shaking.
            let frame = dummyHitT >= 0 ? Int(dummyHitT * GameView.DUMMY_HIT_FPS) : -1
            art.drawDummySprite(c, enemyX, enemyFoot, enemyH * GameView.DUMMY_SPRITE_SCALE, frame, flash[1],
                                GameView.DEFEAT_TILT * k, 1 - 0.6 * k, k > 0 ? -1 : clock)
            return
        }
        let x = enemyX + sin(clock * 55) * shake[1] * 0.08 * u
        let e = battle.enemy
        let castColor = castColor(e) ?? (afterglow[1] > 0 ? lastCastColor[1] : nil)
        let cast = e.isCasting ? e.castProgress : afterglow[1]
        guard let sprite = enemyAvatar else {
            art.drawMage(c, x, enemyFoot, enemyH, false, battle.opponent.robeColor, true, castColor, cast, clock, flash[1],
                         GameView.DEFEAT_TILT * k, 1 - 0.6 * k)
            return
        }
        drawEnemySprite(c, sprite, x)
    }

    func enemyFrame(_ x: Float, _ a: EnemyAvatar) -> RectF {
        let img = art.image(a.idleRes)
        let h = enemyH * GameView.ENEMY_AVATAR_SCALE * a.scale
        let w = h * Float(img.width) / Float(img.height)
        return RectF(x - w / 2, enemyFoot - h, x + w / 2, enemyFoot)
    }

    /// A bot's sprite, facing left: its cast ends as the shot leaves, then it settles back into the
    /// idle pose; hits flash and shake it; beaten it sinks into its defeated pose.
    private func drawEnemySprite(_ c: Canvas, _ a: EnemyAvatar, _ x: Float) {
        let e = battle.enemy
        let frame = enemyFrame(x, a)
        let beaten = battle.winner == .player ? smooth01(endTimer / GameView.ENEMY_DEFEAT_FADE) : 0
        let castSheet = e.isCasting && battle.winner == nil ? art.sheetIfReady(a.castRes) : nil
        let clipT = castSheet != nil ? castClipT(e, min(e.shortestCastTime, GameView.BOT_CAST_ANIM_MAX)) : 0
        drawAvatarShade(c, frame, 1 - 0.5 * beaten)
        avatarPaint.alpha = 255
        avatarPaint.colorFilter = flash[1] > 0.01 ? .srcAtop(withAlpha(WHITE, Int(170 * flash[1]))) : .none
        if let anim = clipT > 0 ? castSheet : nil {
            enemyLastCastFrame = drawClip(c, anim, clipT, frame, avatarPaint)
            fadeIdleOver(c, clipT, a.idleAnimRes, art.image(a.idleRes), frame)
            enemyLastCastAnim = anim
            enemyCastEndedAt = -1
        } else {
            if beaten < 1 {
                avatarPaint.alpha = Int(255 * (1 - beaten))
                drawIdle(c, a.idleAnimRes, art.image(a.idleRes), frame, avatarPaint)
            }
            if beaten > 0 {
                avatarPaint.alpha = Int(255 * beaten)
                c.drawBitmap(art.image(a.defeatedRes), nil, frame, avatarPaint)
            }
            avatarPaint.alpha = 255
            if let last = enemyLastCastAnim {
                if enemyCastEndedAt < 0 { enemyCastEndedAt = clock }
                let r = (clock - enemyCastEndedAt) / GameView.AVATAR_SETTLE_TIME
                if r >= 1 || battle.winner != nil {
                    enemyLastCastAnim = nil
                } else {
                    avatarPaint.alpha = Int(255 * (1 - smooth01(r)))
                    last.draw(c, enemyLastCastFrame, frame, avatarPaint)
                    avatarPaint.alpha = 255
                }
            }
        }
        avatarPaint.colorFilter = .none
    }

    /// A soft dark shade behind an avatar, so the figure and its magic stand out.
    func drawAvatarShade(_ c: Canvas, _ frame: RectF, _ strength: Float) {
        let h = frame.height
        fill.shader = RadialShader(cx: frame.centerX, cy: frame.top + h * 0.5, radius: h * 0.55,
                                   inner: withAlpha(BLACK, Int(GameView.AVATAR_SHADE_ALPHA * strength)), outer: withAlpha(BLACK, 0))
        c.drawCircle(frame.centerX, frame.top + h * 0.5, h * 0.55, fill)
        fill.shader = nil
    }

    /// How far a cast clip `length` seconds long is, ending as the cast completes.
    func castClipT(_ caster: Caster, _ length: Float) -> Float {
        let remaining = (1 - caster.castProgress) * caster.castTime
        return (1 - remaining / length).clamped(0, 1)
    }

    /// Draws the point `t` of `anim`, the next frame fading in over the current one. Returns the nearest frame.
    @discardableResult
    func drawClip(_ c: Canvas, _ anim: Anim, _ t: Float, _ dst: RectF, _ paint: Paint) -> Int {
        let pos = t.clamped(0, 1) * Float(anim.count - 1)
        let f = Int(pos)
        anim.draw(c, f, dst, paint)
        let blend = pos - Float(f)
        if blend > 0.05 && f + 1 < anim.count {
            let base = paint.alpha
            paint.alpha = Int(Float(base) * blend)
            anim.draw(c, f + 1, dst, paint)
            paint.alpha = base
        }
        return min(anim.count - 1, f + (blend >= 0.5 ? 1 : 0))
    }

    /// Where your avatar's frame is drawn, standing on `playerFoot` centred on `x`.
    func avatarFrame(_ x: Float) -> RectF {
        let img = art.avatarIdle(avatar)
        let h = playerH * GameView.AVATAR_SCALE * avatar.scale
        let w = h * Float(img.width) / Float(img.height)
        return RectF(x - w / 2, playerFoot - h, x + w / 2, playerFoot)
    }

    /// Your avatar: its cast ends with the throw as the shot leaves; hits flash and shake it; on
    /// defeat it plays its collapse and stays in the defeated pose.
    func drawPlayerAvatar(_ c: Canvas) {
        let lost = battle.winner == .enemy || battle.playerDown
        let defeat = lost ? art.sheetIfReady(avatar.defeatRes) : nil
        let fade = lost ? smooth01(downTimer / 0.8) : 0
        let k = defeat == nil ? fade : 0
        let p = battle.player
        let x = playerX + sin(clock * 55) * shake[0] * 0.08 * u
        playerAvatarRect = avatarFrame(playerX)
        playerAvatarRect.inset(playerAvatarRect.width * 0.2, 0)
        let frame = avatarFrame(x)
        c.save()
        if k > 0 { c.rotate(-GameView.DEFEAT_TILT * k, frame.centerX, frame.bottom) }
        let castSheet = p.isCasting && !lost ? art.avatarCast(avatar, castAnim) : nil
        let clipT = castSheet != nil ? castClipT(p, p.shortestCastTime) : 0
        drawAvatarShade(c, frame, 1 - 0.6 * fade)
        avatarPaint.alpha = Int(255 * (1 - 0.6 * k))
        avatarPaint.colorFilter = flash[0] > 0.01 ? .srcAtop(withAlpha(WHITE, Int(170 * flash[0]))) : .none
        if let defeat {
            drawClip(c, defeat, downTimer / GameView.DEFEAT_ANIM_TIME, frame, avatarPaint)
            lastCastAnim = nil
        } else if let anim = clipT > 0 ? castSheet : nil {
            lastCastFrame = drawClip(c, anim, clipT, frame, avatarPaint)
            fadeIdleOver(c, clipT, avatar.idleAnimRes, art.avatarIdle(avatar), frame)
            lastCastAnim = anim
            castEndedAt = -1
        } else {
            drawIdle(c, avatar.idleAnimRes, art.avatarIdle(avatar), frame, avatarPaint)
            // After the cast (or a cancel) the last pose fades into the idle one.
            if let last = lastCastAnim {
                if castEndedAt < 0 { castEndedAt = clock }
                let r = (clock - castEndedAt) / GameView.AVATAR_SETTLE_TIME
                if r >= 1 || battle.winner != nil {
                    lastCastAnim = nil
                } else {
                    let base = avatarPaint.alpha
                    avatarPaint.alpha = Int(Float(base) * (1 - smooth01(r)))
                    last.draw(c, lastCastFrame, frame, avatarPaint)
                    avatarPaint.alpha = base
                }
            }
        }
        avatarPaint.colorFilter = .none
        c.restore()
    }

    // ---------------------------------------------------------------- the field

    func drawField(_ c: Canvas) {
        let fr = fieldLeft + 5 * fu
        let fb = fieldTop + 5 * fu
        dashed.color = withAlpha(WHITE, 34)
        dashed.strokeWidth = 0.035 * u
        for lane in 0..<Rules.ROWS {
            let y = laneY(lane)
            c.drawLine(left + 0.55 * u, y, fieldLeft - 0.2 * u, y, dashed)
            c.drawLine(fr + 0.2 * u, y, right - 0.55 * u, y, dashed)
            label(c, "\(lane + 1)", left + 0.2 * u, y + 0.1 * u, 0.28 * u, Pal.TEXT_DIM, .center)
            label(c, "\(lane + 1)", right - 0.2 * u, y + 0.1 * u, 0.28 * u, Pal.TEXT_DIM, .center)
        }
        // Telegraph: the lane a caster is aiming at lights up.
        for side in Side.allCases {
            let caster = battle.caster(side)
            guard let element = caster.castElement else { continue }
            let y = laneY(caster.castLane)
            let col = art.color(element)
            let pulse = 0.5 + 0.5 * sin(clock * 10)
            let x0 = side == .player ? left + 0.4 * u : fr + 0.14 * u
            let x1 = side == .player ? fieldLeft - 0.14 * u : right - 0.4 * u
            fill.color = withAlpha(col, Int(25 + 50 * caster.castProgress * pulse))
            c.drawRoundRect(RectF(x0, y - 0.4 * u, x1, y + 0.4 * u), 0.2 * u, 0.2 * u, fill)
            drawChevrons(c, (x0 + x1) / 2, y, side == .player, col, caster.castProgress)
            drawCountdown(c, (x0 + x1) / 2, y + 0.4 * u, col, caster.castTime * (1 - caster.castProgress) + Rules.FLIGHT_TIME)
        }
        let panel = RectF(fieldLeft - 0.14 * u, fieldTop - 0.14 * u, fr + 0.14 * u, fb + 0.14 * u)
        fill.color = Pal.PANEL
        c.drawRoundRect(panel, 0.3 * u, 0.3 * u, fill)
        stroke.color = Pal.PANEL_EDGE
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(panel, 0.3 * u, 0.3 * u, stroke)
        fill.color = withAlpha(WHITE, 12)
        for r in 0..<Rules.ROWS {
            for col in 0..<Rules.COLS { c.drawCircle(cellX(Float(col)), cellY(Float(r)), 0.36 * fu, fill) }
        }
        // Telegraph: the column a caster is raising walls in glows, with the seconds left at its top.
        for side in Side.allCases {
            let caster = battle.caster(side)
            let column = caster.castWallColumn
            if column < 0 { continue }
            let pulse = 0.5 + 0.5 * sin(clock * 10)
            let x0 = fieldLeft + Float(column) * fu
            let r = RectF(x0 + 0.04 * fu, fieldTop + 0.02 * fu, x0 + 0.96 * fu, fb - 0.02 * fu)
            fill.color = withAlpha(GameView.WALL_COLOR, Int(14 + 40 * caster.castProgress * pulse))
            c.drawRoundRect(r, 0.2 * u, 0.2 * u, fill)
            drawCountdown(c, r.centerX, r.top + 0.2 * u, GameView.WALL_COLOR, caster.castTime * (1 - caster.castProgress))
        }
    }

    /// Where the wall button of field column `col` is: centred over it, just above the field.
    func wallButtonRect(_ col: Int) -> RectF {
        let cx = cellX(Float(col))
        let half = GameView.WALL_BUTTON * u / 2
        let cy = fieldTop - 0.3 * u - half
        return RectF(cx - half, cy - half, cx + half, cy + half)
    }

    /// The three wall buttons over the middle columns (none on the first duel).
    func drawWallButtons(_ c: Canvas) {
        if !battle.opponent.walls { return }
        let p = battle.player
        let locked = p.isCasting || !battle.started || battle.winner != nil
        for col in Rules.WALL_COLUMNS {
            // 1 = usable; fades to 0 (grey and see-through) while the cell below is taken.
            let show = smooth01(wallButtonShow[col])
            let rect = wallButtonRect(col)
            for side in Side.allCases {
                let caster = battle.caster(side)
                if caster.castWallColumn != col { continue }
                art.drawCastRing(c, ringStyle[side.rawValue], rect.centerX, rect.centerY, rect.width * GameView.CAST_RING_SIZE,
                                 side == .player ? GameView.WALL_COLOR : Pal.ENEMY_HP, caster.castProgress, clock)
            }
            if show < 1 {
                greyPaint.alpha = Int(GameView.WALL_BUTTON_DISABLED_ALPHA * (1 - show))
                c.drawBitmap(art.wallButton(), nil, rect, greyPaint)
            }
            if show <= 0.01 { continue }
            let strength: Float = p.castWallColumn == col ? 230 : locked ? 130 : 255
            bitmapPaint.alpha = Int(show * strength)
            c.drawBitmap(art.wallButton(), nil, rect, bitmapPaint)
        }
        bitmapPaint.alpha = 255
    }

    /// The walls: a new one grows in with a flash, a standing one shimmers, a broken one shatters.
    func drawWalls(_ c: Canvas) {
        let board = battle.board
        let size = Float(max(8, Int(GameView.WALL_TILE * fu)))
        for r in 0..<board.rows {
            for col in 0..<board.cols {
                if !board.isWall(r, col) { continue }
                let k = wallRise[r][col]
                if k <= 0 { continue }
                let scale = k < 1 ? easeOutBack(k) : 1
                let half = size * scale / 2
                let x = cellX(Float(col))
                let y = cellY(battle.wallDrawRow(r, col)) // walls fall with the globes
                let rect = RectF(x - half, y - half, x + half, y + half)
                let shimmer = 0.9 + 0.1 * sin(clock * 2.6 + Float(r) * 1.7 + Float(col) * 2.3)
                bitmapPaint.alpha = Int(255 * min(1, k * 2) * shimmer)
                c.drawBitmap(art.wallBlock(board.wallLook(r, col), board.wallOwner(r, col) == .player), nil, rect, bitmapPaint)
                if k < 1 {
                    // A flash of conjuring light as it appears.
                    fill.color = withAlpha(GameView.WALL_COLOR, Int(110 * (1 - k)))
                    c.drawRoundRect(rect, 0.06 * size, 0.06 * size, fill)
                }
            }
        }
        for b in brokenWalls {
            let clip = art.wallBreak(b.mine)
            let k = b.t / GameView.WALL_BREAK_TIME
            if let clip {
                let half = size * (1 + GameView.WALL_BREAK_GROW * easeOut(k)) / 2
                bitmapPaint.alpha = Int(255 * (1 - smooth01((k - 0.8) / 0.2)))
                drawClip(c, clip, k, RectF(b.x - half, b.y - half, b.x + half, b.y + half), bitmapPaint)
            }
            // The wall itself fades out.
            let wall = clip != nil ? 1 - smooth01(k / 0.2) : 1 - k
            if wall > 0 {
                bitmapPaint.alpha = Int(255 * wall)
                c.drawBitmap(art.wallBlock(b.look, b.mine), nil, RectF(b.x - size / 2, b.y - size / 2, b.x + size / 2, b.y + size / 2), bitmapPaint)
            }
        }
        bitmapPaint.alpha = 255
    }

    /// The colour of what `caster` is casting.
    private func castColor(_ caster: Caster) -> ARGB? {
        if let element = caster.castElement { return art.color(element) }
        if caster.castWallColumn >= 0 { return GameView.WALL_COLOR }
        if caster.castMove == .refreshAll { return GameView.REFRESH_COLOR }
        return nil
    }

    /// The seconds until a shot reaches the field (or walls rise): a small, quiet number.
    private func drawCountdown(_ c: Canvas, _ cx: Float, _ bottom: Float, _ color: ARGB, _ eta: Float) {
        label(c, String(format: "%.1f", eta), cx, bottom - 0.06 * u, 0.21 * u, mix(color, WHITE, 0.55), .center, 0.75)
    }

    private func drawChevrons(_ c: Canvas, _ cx: Float, _ cy: Float, _ pointRight: Bool, _ color: ARGB, _ k: Float, _ alpha: Float = 1) {
        let d: Float = pointRight ? 1 : -1
        let spacing = 0.3 * u
        let drift = (clock * 1.5).truncatingRemainder(dividingBy: 1) * spacing
        stroke.color = withAlpha(color, Int((120 + 135 * k) * alpha))
        stroke.strokeWidth = 0.06 * u
        for i in -1...1 {
            let x = cx + (Float(i) * spacing + drift - spacing / 2) * d
            path.reset()
            path.moveTo(x - 0.1 * u * d, cy - 0.16 * u)
            path.lineTo(x + 0.06 * u * d, cy)
            path.lineTo(x - 0.1 * u * d, cy + 0.16 * u)
            c.drawPath(path, stroke)
        }
    }

    func drawGlobes(_ c: Canvas) {
        let size = Float(max(8, Int(0.9 * fu)))
        let popping = battle.phase == .pop
        freezing.removeAll(keepingCapacity: true)
        battle.board.forEachGlobe { _, _, g in
            let mine = g.owner == .player // your globes wear your element pack
            if g.inFlight {
                // Still a projectile sliding through the row.
                drawShot(c, g.element, cellX(g.drawCol), cellY(g.drawRow), g.headingRight ? 1 : -1, 0, g.look, 1, mine)
                return
            }
            var scale: Float = 1
            var alpha: Float = 1
            let hasFreeze = g.freeze > 0 && art.freeze(g.element, mine) != nil
            if g.popping && popping {
                let p = battle.phaseProgress
                scale = 1 + 0.45 * p
                alpha = 1 - p
            } else if hasFreeze {
                // The shot is freezing into this globe: the globe shows through at the end of the clip.
                alpha = smooth01((1 - g.freeze - 0.6) / 0.4)
                freezing.append(g)
            }
            // Globes falling into a cleared field come into sight at its upper edge.
            if g.drawRow < 0 { alpha *= max(0, 1 + g.drawRow) }
            let x = cellX(g.drawCol)
            let y = cellY(g.drawRow)
            let half = size * scale / 2
            bitmapPaint.alpha = Int(255 * alpha)
            if alpha > 0 {
                art.drawGlobe(c, g.element, RectF(x - half, y - half, x + half, y + half), animFrame(g.look), g.look, bitmapPaint, mine)
            }
            if g.freeze > 0 && !hasFreeze {
                // No freeze animation: a white flash fades off the new globe.
                fill.color = withAlpha(0xFFE8F6FF, Int(190 * g.freeze))
                c.drawCircle(x, y, half * 0.9, fill)
            }
        }
        // Freezing shots go over the other globes.
        for g in freezing { drawFreeze(c, g) }
        bitmapPaint.alpha = 255
    }

    /// Height of the freeze clip; its globe matches the field's globes.
    private func freezeHeight() -> Float { Float(Int(Float(max(8, Int(0.9 * fu))) / Art.FREEZE_GLOBE)) }

    /// The clip of a shot freezing into its crystal globe.
    private func drawFreeze(_ c: Canvas, _ g: Globe) {
        guard let anim = art.freeze(g.element, g.owner == .player) else { return }
        let t = 1 - g.freeze
        let h = freezeHeight()
        let w = h * anim.aspect
        let x = cellX(g.drawCol)
        let y = cellY(g.drawRow)
        c.save()
        c.translate(x, y)
        // The clip's globe sits half a frame height in from its right edge; enemy shots face left.
        if !g.headingRight { c.scale(-1, 1) }
        bitmapPaint.alpha = Int(255 * smooth01(t / 0.15) * (1 - smooth01((t - 0.8) / 0.2)))
        anim.draw(c, min(anim.count - 1, Int(t * Float(anim.count))), RectF(h / 2 - w, -h / 2, h / 2, h / 2), bitmapPaint)
        c.restore()
        // The live comet keeps moving at first and fades out as the frost takes over.
        let live = 1 - smooth01(t / 0.35)
        if live > 0 { drawShot(c, g.element, x, y, g.headingRight ? 1 : -1, 0, g.look, live, g.owner == .player) }
        bitmapPaint.alpha = 255
    }

    func drawRings(_ c: Canvas) {
        for r in rings {
            let k = r.t / r.duration
            stroke.color = withAlpha(r.color, Int(220 * (1 - k)))
            stroke.strokeWidth = 0.07 * u * (1 - k) + 0.01 * u
            c.drawCircle(r.x, r.y, r.r0 + (r.r1 - r.r0) * easeOut(k), stroke)
        }
    }

    /// The flying projectile with its head at (`x`, `y`), travelling in direction (`dx`, `dy`).
    func drawShot(_ c: Canvas, _ e: Element, _ x: Float, _ y: Float, _ dx: Float, _ dy: Float, _ look: Int, _ alpha: Float = 1, _ mine: Bool = true) {
        guard let anim = art.projectile(e, look, mine) else { return }
        let h = GameView.SHOT_HEIGHT * fu
        let w = h * anim.aspect
        let headInset = h * GameView.SHOT_HEAD_INSET
        c.save()
        c.translate(x, y)
        let degrees: Float
        if dx < 0 {
            c.scale(-1, 1)
            degrees = atan2(dy, -dx) * 180 / .pi
        } else {
            degrees = atan2(dy, dx) * 180 / .pi
        }
        if degrees != 0 { c.rotate(degrees) }
        bitmapPaint.alpha = Int(255 * alpha.clamped(0, 1))
        anim.draw(c, animFrame(look, GameView.COMET_FPS), RectF(headInset - w, -h / 2, headInset, h / 2), bitmapPaint)
        bitmapPaint.alpha = 255
        c.restore()
    }

    /// The current frame of a looping animation; each globe or shot starts at its own point (`look`).
    func animFrame(_ look: Int, _ fps: Float = GameView.ANIM_FPS) -> Int {
        Int(clock * fps) + look % (Art.ANIM_COLS * Art.ANIM_ROWS)
    }

    /// Comets shed bits of their element just behind the head.
    func shedFromShots(_ dt: Float) {
        let behind = 0.3 * fu
        for p in battle.projectiles {
            let dir: Float = p.owner.fromLeft ? 1 : -1
            let laneY = laneY(p.lane)
            let x: Float
            switch p.state {
            case .flying: x = startX(p.owner) + (endX(p.owner) - startX(p.owner)) * p.progress
            case .waiting: x = endX(p.owner)
            default: continue
            }
            effects.trail(p.element, x - dir * behind, laneY, dt * GameView.SHED_RATE)
            effects.crackle(p.element, x, laneY, dir, dt, GameView.CRACKLE_RATE)
            effects.windStreaks(p.element, x, laneY, dir, dt, GameView.WIND_RATE)
        }
        battle.board.forEachGlobe { _, _, g in
            if !g.inFlight { return }
            let dir: Float = g.headingRight ? 1 : -1
            effects.trail(g.element, cellX(g.drawCol) - dir * behind, cellY(g.drawRow), dt * GameView.SHED_RATE)
            effects.crackle(g.element, cellX(g.drawCol), cellY(g.drawRow), dir, dt, GameView.CRACKLE_RATE)
            effects.windStreaks(g.element, cellX(g.drawCol), cellY(g.drawRow), dir, dt, GameView.WIND_RATE)
        }
    }

    func drawProjectiles(_ c: Canvas) {
        for p in battle.projectiles {
            let sx = startX(p.owner)
            let ex = endX(p.owner)
            let laneY = laneY(p.lane)
            let dir: Float = p.owner.fromLeft ? 1 : -1
            let mine = p.maker == .player // your shots (and your globes pushed out) wear your element pack
            switch p.state {
            case .flying:
                drawShot(c, p.element, sx + (ex - sx) * p.progress, laneY, dir, 0, p.look, min(1, p.flown / GameView.SHOT_FADE_IN), mine)
            case .waiting:
                // The field is still moving: the shot holds at its edge until it can slide in.
                drawShot(c, p.element, ex, laneY, dir, 0, p.look, 1, mine)
            case .bouncing:
                // Backfire: the shot turns around and flies at its own caster.
                let target = chest(p.owner)
                let t = p.bounceProgress
                drawShot(c, p.element, ex + (target.x - ex) * t, laneY + (target.y - laneY) * t,
                         target.x - ex, target.y - laneY, p.look, 1, mine)
            case .ejected:
                // A globe shoved off the far edge of a full row flies at the opponent.
                let target = chest(p.owner.opponent)
                let from = cellX(p.owner.fromLeft ? 4 : 0)
                let t = p.bounceProgress
                let x = from + (target.x - from) * t
                let y = laneY + (target.y - laneY) * t
                let half = Float(max(8, Int(0.9 * fu))) / 2
                art.drawGlobe(c, p.element, RectF(x - half, y - half, x + half, y + half), animFrame(p.look), p.look, bitmapPaint, mine)
            case .done:
                break
            }
        }
    }

    // ---------------------------------------------------------------- your side

    func drawPlayerPanel(_ c: Canvas) {
        let x = left + 0.35 * u
        // From level 2 the bar ends before the Refresh all button.
        placeRefreshButton()
        let w = (battle.refreshUnlocked ? refreshButton.left - 0.2 * u : gridLeft - 0.9 * u) - x
        // A long name shrinks so it never runs into the HP number.
        let name = displayName
        let room = w - 1 * u
        let nameSize = 0.38 * u * min(1, room / max(1, Text.measure(name, 0.38 * u)))
        label(c, name, x, playerTop + 0.32 * u, nameSize, Pal.TEXT, .left)
        label(c, "\(Int(shownHp[Side.player.rawValue].rounded(.up)))", x + w, playerTop + 0.32 * u, 0.3 * u, Pal.TEXT_DIM, .right)
        drawHpBar(c, x, playerTop + 0.46 * u, w, 0.26 * u, .player, Pal.PLAYER_HP)

        // "Menu" button at the top right of the player panel, with the level next to it.
        let k = GameView.MENU_SCALE
        let bw = 1.6 * u * k
        let bh = 0.56 * u * k
        let bx1 = right - 0.3 * u
        let by0 = playerTop
        battleMenuButton.set(bx1 - bw, by0, bx1, by0 + bh)
        fill.color = Pal.TILE
        c.drawRoundRect(battleMenuButton, bh / 2, bh / 2, fill)
        stroke.color = Pal.PANEL_EDGE
        stroke.strokeWidth = 0.035 * u * k
        c.drawRoundRect(battleMenuButton, bh / 2, bh / 2, stroke)
        let ix = battleMenuButton.left + 0.36 * u * k
        let iy = battleMenuButton.centerY
        if pvpDuel != nil {
            // Online the button gives up (it asks first), and the time left stands next to it.
            let size = 0.28 * u * k
            let fit = size * min(1, (bw - 0.3 * u) / Text.measure(s("give_up"), size))
            label(c, s("give_up"), battleMenuButton.centerX, iy + fit * 0.36, fit, Pal.TEXT, .center)
        } else {
            stroke.color = Pal.TEXT
            stroke.strokeWidth = 0.045 * u * k
            for i in -1...1 {
                let y = iy + Float(i) * 0.1 * u * k
                c.drawLine(ix - 0.13 * u * k, y, ix + 0.13 * u * k, y, stroke)
            }
            label(c, s("menu"), battleMenuButton.left + 0.6 * u * k, iy + 0.1 * u * k, 0.28 * u * k, Pal.TEXT, .left)
        }
        let hurry = pvpDuel != nil && battle.started && battle.timeLeft < GameView.PVP_HURRY_TIME
        label(c, panelTag(), battleMenuButton.left - GameView.MENU_LABEL_GAP * u, iy + 0.13 * u * k, 0.26 * u * k, hurry ? Pal.ENEMY_HP : Pal.TEXT_DIM, .right)
    }


    /// "Cancel cast" above your mage's head; it fades in once the cast has run for `Rules.CANCEL_DELAY`.
    func drawCancelCast(_ c: Canvas) {
        let p = battle.player
        let w = 3 * u
        let h = 0.8 * u
        let top = playerTop + 1.15 * u
        cancelCastButton.set(playerX - w / 2, top, playerX + w / 2, top + h)
        if !p.isCasting || battle.winner != nil || p.castElapsed < Rules.CANCEL_DELAY { return }
        let a = min(1, (p.castElapsed - Rules.CANCEL_DELAY) / GameView.CANCEL_FADE_IN)
        let r = h / 2
        fill.color = withAlpha(Pal.CARD, Int(235 * a))
        c.drawRoundRect(cancelCastButton, r, r, fill)
        stroke.color = withAlpha(Pal.ENEMY_HP, Int(255 * a))
        stroke.strokeWidth = 0.045 * u
        c.drawRoundRect(cancelCastButton, r, r, stroke)
        // ✕ drawn as two lines, then the label.
        let cx = cancelCastButton.left + 0.45 * u
        let cy = cancelCastButton.centerY
        let arm = 0.14 * u
        stroke.strokeWidth = 0.06 * u
        c.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, stroke)
        c.drawLine(cx + arm, cy - arm, cx - arm, cy + arm, stroke)
        label(c, s("cancel_cast"), cancelCastButton.left + 0.8 * u, cy + 0.12 * u, 0.34 * u, Pal.TEXT, .left, a)
    }

    /// Where Refresh all goes: just left of the level title next to the Menu button.
    private func placeRefreshButton() {
        let k = GameView.MENU_SCALE
        let menuLeft = right - 0.3 * u - 1.6 * u * k
        // Online the clock's width is taken as "0:00", and the duel of the day's as "10 casts", so the button doesn't
        // shift as they change.
        let titleLeft = menuLeft - GameView.MENU_LABEL_GAP * u - Text.measure(pvpDuel != nil ? "0:00" : daily != nil ? casts(10) : panelTag(), 0.26 * u * k)
        let size = GameView.REFRESH_BUTTON * u
        let cx = titleLeft - GameView.REFRESH_GAP * u - size / 2
        let cy = playerTop + 0.28 * u * k + GameView.REFRESH_DROP * u
        refreshButton.set(cx - size / 2, cy - size / 2, cx + size / 2, cy + size / 2)
    }

    func drawRefreshButton(_ c: Canvas) {
        placeRefreshButton()
        let size = refreshButton.width
        let bx = refreshButton.centerX
        let by = refreshButton.centerY
        if !battle.refreshUnlocked { return }
        let a = smooth01(refreshShow)
        if a <= 0 { return }
        let p = battle.player
        let casting = p.castMove == .refreshAll
        let usable = casting || battle.canRefreshAll()
        if casting { art.drawCastRing(c, ringStyle[Side.player.rawValue], bx, by, size * 1.3, GameView.REFRESH_COLOR, p.castProgress, clock) }
        let img = art.refreshButton()
        if usable {
            bitmapPaint.alpha = Int(255 * a)
            c.drawBitmap(img, nil, refreshButton, bitmapPaint)
            bitmapPaint.alpha = 255
        } else {
            greyPaint.alpha = Int(GameView.WALL_BUTTON_DISABLED_ALPHA * a)
            c.drawBitmap(img, nil, refreshButton, greyPaint)
        }
    }

    func drawSpellGrid(_ c: Canvas) {
        let spells = battle.spells
        let caster = battle.player
        let locked = caster.isCasting || !battle.started || battle.winner != nil || battle.playerDown
        let rr = 0.2 * u
        for r in 0..<spells.rows {
            let y0 = gridTop + Float(r) * (tile + tileGap)
            let cy = y0 + tile / 2
            let bx = gridLeft - 0.36 * u
            fill.color = Pal.TILE
            c.drawCircle(bx, cy, 0.24 * u, fill)
            label(c, "\(r + 1)", bx, cy + 0.1 * u, 0.28 * u, Pal.TEXT_DIM, .center)
            for col in 0..<spells.cols {
                let x0 = gridLeft + Float(col) * (tile + tileGap)
                let rect = RectF(x0, y0, x0 + tile, y0 + tile)
                if !spells.isAvailable(r, col) {
                    fill.color = Pal.TILE_EMPTY
                    c.drawRoundRect(rect, rr, rr, fill)
                    // The new spell's symbol grows slowly during the cast.
                    guard let next = spells.upcoming(r, col) else { continue }
                    if r == tappedRow && col == tappedCol && caster.isCasting { continue } // the cast button, drawn below
                    drawUpcoming(c, next, rect.centerX, rect.centerY, caster.castProgress)
                    continue
                }
                let element = spells[r, col]
                let pop = tilePop[r][col]
                let scale = pop < 1 ? easeOutBack(pop) : 1
                c.save()
                c.scale(scale, scale, rect.centerX, rect.centerY)
                bitmapPaint.alpha = locked ? 130 : 255
                c.drawBitmap(art.button(element), nil, rect, bitmapPaint)
                bitmapPaint.alpha = 255
                c.restore()
            }
        }
        // The spell being cast stays in its tile while a progress ring fills around it.
        if let element = caster.castElement, tappedRow >= 0 {
            let x0 = gridLeft + Float(tappedCol) * (tile + tileGap)
            let y0 = gridTop + Float(tappedRow) * (tile + tileGap)
            let rect = RectF(x0 + 0.08 * u, y0 + 0.08 * u, x0 + tile - 0.08 * u, y0 + tile - 0.08 * u)
            art.drawCastRing(c, ringStyle[Side.player.rawValue], rect.centerX, rect.centerY, tile * GameView.CAST_RING_SIZE,
                             art.color(element), caster.castProgress, clock)
            bitmapPaint.alpha = 230
            c.drawBitmap(art.button(element), nil, rect, bitmapPaint)
            bitmapPaint.alpha = 255
        }
    }

    private func drawUpcoming(_ c: Canvas, _ e: Element, _ cx: Float, _ cy: Float, _ p: Float) {
        let size = tile * (0.24 + 0.62 * easeOut(p))
        bitmapPaint.alpha = Int(150 + 105 * p)
        art.drawSymbol(c, e, cx, cy, size, bitmapPaint)
        bitmapPaint.alpha = 255
    }

    // ---------------------------------------------------------------- magic and effects

    func drawBolts(_ c: Canvas) {
        for b in bolts {
            let t = (b.t / GameView.BOLT_TIME).clamped(0, 1)
            let tail = max(0, t - 0.45)
            let hx = b.x0 + (b.x1 - b.x0) * t
            let hy = b.y0 + (b.y1 - b.y0) * t
            let tx = b.x0 + (b.x1 - b.x0) * tail
            let ty = b.y0 + (b.y1 - b.y0) * tail
            stroke.color = withAlpha(b.color, 200)
            stroke.strokeWidth = 0.14 * u
            c.drawLine(tx, ty, hx, hy, stroke)
            stroke.color = withAlpha(WHITE, 230)
            stroke.strokeWidth = 0.05 * u
            c.drawLine(tx, ty, hx, hy, stroke)
        }
    }

    /// Where a spark is now (or `ago` seconds ago): speeding up along its curve, or zapping straight.
    func sparkAt(_ s: Spark, _ ago: Float = 0) -> PointF {
        let t = ((s.t - ago - s.delay) / s.duration).clamped(0, 1)
        let e = effects.travelsAsBolt(s.element) ? t : t * t
        let a = 1 - e
        return PointF(
            x: a * a * s.x0 + 2 * a * e * s.cx + e * e * s.x1,
            y: a * a * s.y0 + 2 * a * e * s.cy + e * e * s.y1
        )
    }

    /// Element particles, then the magic in flight on top.
    func drawSparks(_ c: Canvas) {
        effects.draw(c)
        for s in sparks where s.t >= s.delay {
            for i in 0..<Effects.TAIL_POINTS {
                let at = sparkAt(s, Float(i) * Effects.TAIL_STEP)
                sparkTail[i * 2] = at.x
                sparkTail[i * 2 + 1] = at.y
            }
            effects.drawTravel(c, s.element, s.x0, s.y0, sparkTail, s.t - s.delay, s.seed)
        }
    }

    /// Size of a hit burst on `side`'s mage.
    private func hitSize(_ side: Side) -> Float {
        Float(max(8, Int(side == .player ? playerH * 0.85 : enemyH * 1.1)))
    }

    /// Hit bursts over the mages: they pop in, keep spreading and fade out.
    func drawHitBursts(_ c: Canvas) {
        for b in bursts {
            let size = hitSize(b.side)
            guard let anim = art.hit(b.element) else { continue }
            let k = (b.t / GameView.HIT_TIME).clamped(0, 1)
            let at = chest(b.side)
            let grow = (0.55 + 0.45 * easeOut(min(1, k / 0.1))) * (1 + 0.3 * k)
            c.save()
            c.translate(at.x, at.y)
            c.rotate(b.spin)
            c.scale(b.flip ? -grow : grow, grow)
            bitmapPaint.alpha = Int(255 * (1 - smooth01((k - 0.67) / 0.33)))
            anim.draw(c, min(anim.count - 1, Int(k * Float(anim.count))), RectF(-size / 2, -size / 2, size / 2, size / 2), bitmapPaint)
            c.restore()
        }
        bitmapPaint.alpha = 255
    }

    func drawTexts(_ c: Canvas) {
        for t in texts {
            let k = t.t / t.duration
            let alpha = 1 - smooth01((k - 0.6) / 0.4)
            label(c, t.text, t.x, t.y - 0.9 * u * k, t.size * (1 + 0.15 * (1 - k)), t.color, .center, alpha)
        }
    }
}
