import DuelEngine
import Foundation

/// The tutorial card, the title and end cards, the popups and the start menu.
extension GameView {
    /// Splits `s` into lines that fit `maxWidth` at text size `size`.
    func wrap(_ s: String, _ size: Float, _ maxWidth: Float) -> [String] {
        var lines: [String] = []
        var line = ""
        for word in s.split(separator: " ", omittingEmptySubsequences: false) {
            let candidate = line.isEmpty ? String(word) : "\(line) \(word)"
            if line.isEmpty || Text.measure(candidate, size) <= maxWidth {
                line = candidate
            } else {
                lines.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// Keeps the lesson's hand on what it points at: the best spell to cast, the best wall button (the best
    /// spell while no column is free) or Refresh all. It shows only while you can cast and the field is
    /// still: nothing changes the field then, so the best move is worked out once each time.
    func updateHand(_ dt: Float) {
        let point = battle.still && !battle.player.isCasting ? tutorial?.pointsAt : nil
        if point != handFor {
            handFor = point
            handCell = nil
            handWall = nil
            handT = 0
        }
        if handCell == nil && handWall == nil {
            if point == .wall { handWall = Aim.bestWall(battle) }
            if point == .spell || (point == .wall && handWall == nil) { handCell = Aim.bestCast(battle) }
        }
        handRefresh = point == .refresh && battle.canRefreshAll()
        handT = handCell != nil || handWall != nil || handRefresh ? handT + dt : 0
    }

    /// The lesson's hand tapping the spell or the button it points at, with a gold frame around that.
    func drawHand(_ c: Canvas) {
        let show = smooth01(handT / GameView.HAND_FADE)
        // On the right column it comes from the left, so the screen's edge doesn't cut it off.
        var side: Float = 1
        var rect: RectF
        if let cell = handCell {
            let x0 = gridLeft + Float(cell.col) * (tile + tileGap)
            let y0 = gridTop + Float(cell.row) * (tile + tileGap)
            rect = RectF(x0, y0, x0 + tile, y0 + tile)
            if cell.col == Rules.GRID_COLS - 1 { side = -1 }
        } else if let wall = handWall {
            rect = wallButtonRect(wall)
        } else if handRefresh && refreshShow > 0.5 {
            rect = refreshButton
        } else {
            return
        }
        stroke.color = withAlpha(GOLD, Int(show * (170 + 80 * sin(clock * 5))))
        stroke.strokeWidth = 0.08 * u
        if handCell != nil || handWall != nil {
            c.drawRoundRect(rect.insetBy(-0.05 * u, -0.05 * u), 0.24 * u, 0.24 * u, stroke)
        } else {
            c.drawOval(rect.insetBy(-0.12 * u, -0.12 * u), stroke) // Refresh all is a round disc
        }
        PointingHand.draw(c, rect.centerX + side * 0.1 * u, rect.centerY + 0.12 * u, GameView.HAND_SIZE * u, side, handT, show)
    }

    /// The tutorial's current hint, in a card above the wall buttons, with a × that closes it.
    func drawTutorial(_ c: Canvas) {
        hintCloseButton.setEmpty()
        guard let t = tutorial, let key = t.hint, !closedHints.contains(key) else { return }
        let hint = s(key)
        if !battle.started || battle.winner != nil || battle.playerDown { return }
        let pulse = 0.5 + 0.5 * sin(clock * 5)
        let size = 0.28 * u
        let lineH = 0.38 * u
        let pad = 0.2 * u
        let x0 = left + 0.3 * u
        let x1 = right - 0.3 * u
        let lines = wrap(hint, size, x1 - x0 - 2 * pad - GameView.HINT_CLOSE * u)
        let bottom = wallButtonRect(Rules.WALL_COLUMNS.lowerBound).top - 0.15 * u
        let top = bottom - (Float(lines.count) * lineH + 2 * pad - 0.06 * u)
        let rect = RectF(x0, top, x1, bottom)
        fill.color = withAlpha(Pal.CARD, 235)
        c.drawRoundRect(rect, 0.22 * u, 0.22 * u, fill)
        stroke.color = withAlpha(GOLD, Int(110 + 80 * pulse))
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(rect, 0.22 * u, 0.22 * u, stroke)
        for (i, line) in lines.enumerated() {
            label(c, line, x0 + pad, top + pad + (Float(i) + 0.78) * lineH, size, Pal.TEXT, .left)
        }
        let cx = x1 - pad - 0.12 * u
        let cy = top + pad + 0.14 * u
        let arm = 0.11 * u
        stroke.color = Pal.TEXT_DIM
        stroke.strokeWidth = 0.045 * u
        c.drawLine(cx - arm, cy - arm, cx + arm, cy + arm, stroke)
        c.drawLine(cx - arm, cy + arm, cx + arm, cy - arm, stroke)
        hintCloseButton.set(cx - 0.4 * u, cy - 0.4 * u, cx + 0.4 * u, cy + 0.4 * u)
    }

    /// Closes the hint on screen for the rest of this duel.
    func closeHint() {
        if let hint = tutorial?.hint { closedHints.insert(hint) }
        hintCloseButton.setEmpty()
    }

    func drawButton(_ c: Canvas, _ r: RectF, _ title: String, _ sub: String?, primary: Bool, small: Bool, danger: Bool = false,
                    titleSize: Float? = nil) {
        let rr = 0.25 * u
        fill.color = primary ? mix(Pal.CARD, GOLD, 0.12) : Pal.CARD
        c.drawRoundRect(r, rr, rr, fill)
        stroke.color = danger ? Pal.ENEMY_HP : primary ? GOLD : Pal.PANEL_EDGE
        stroke.strokeWidth = (primary ? 0.05 : 0.035) * u
        c.drawRoundRect(r, rr, rr, stroke)
        let wanted = titleSize ?? (small ? 0.3 : primary ? 0.46 : 0.38) * u
        // A title too long for the button shrinks to fit.
        let size = wanted * min(1, (r.width - 0.25 * u) / Text.measure(title, wanted))
        let color = danger ? Pal.ENEMY_HP : primary ? GOLD : Pal.TEXT
        if let sub {
            label(c, title, r.centerX, r.centerY - 0.04 * u, size, color, .center)
            label(c, sub, r.centerX, r.centerY + size * 0.85, (small ? 0.22 : 0.26) * u, Pal.TEXT_DIM, .center)
        } else {
            label(c, title, r.centerX, r.centerY + size * 0.35, size, color, .center)
        }
    }

    // ---------------------------------------------------------------- menu

    /// Start menu: Continue (or Start) and PvP as two big rows, then leaderboard, shop and options.
    func drawMenu(_ c: Canvas) {
        let cx = width / 2
        let contentH = (dailyOpen ? 12.6 : 11) * u
        let availH = height - safeTop - safeBottom
        let top = safeTop + max(0.6 * u, (availH - contentH) * 0.4)
        let titleY = top + 1.1 * u
        label(c, s("app_name"), cx, titleY, 1.05 * u, GOLD, .center)
        label(c, s("tagline"), cx, titleY + 0.7 * u, 0.34 * u, Pal.TEXT_DIM, .center)

        let elements = Element.active(Rules.START_ELEMENTS)
        let gs = Float(max(8, Int(1.2 * u)))
        let gap = 0.3 * u
        let rowW = Float(elements.count) * gs + Float(elements.count - 1) * gap
        var gx = cx - rowW / 2
        let gy = titleY + 1.3 * u
        for e in elements {
            let bob = sin(clock * 2 + Float(e.ordinal)) * 0.07 * u
            art.drawGlobe(c, e, RectF(gx, gy + bob, gx + gs, gy + gs + bob), animFrame(e.ordinal * 5), 0, bitmapPaint)
            gx += gs + gap
        }

        menuButtons.removeAll(keepingCapacity: true)
        // The globes wear your element pack; a tap on them opens "Choose element pack".
        menuButtons["packs"] = RectF(cx - rowW / 2 - 0.2 * u, gy - 0.2 * u, cx + rowW / 2 + 0.2 * u, gy + gs + 0.2 * u)
        let bw = min(width - 1.8 * u, 6.6 * u)
        let bx = cx - bw / 2
        var by = gy + gs + 1 * u
        let opponent = Opponents.forLevel(level)
        let sub = s("level_fmt", level + 1) + " · " + opponentName(opponent)
            + (nightmareLabel(opponent).map { " · \($0)" } ?? "")
            + (level == 0 && !tutorialDone ? " · " + s("tutorial_tag") : "")
        let cont = RectF(bx, by, bx + bw, by + 1.25 * u)
        // While a duel of the day waits, "Continue" could mean either: this one is the ladder's.
        drawButton(c, cont, s(daily != nil ? "single_play" : "continue_game"), sub, primary: daily == nil, small: false)
        menuButtons["continue"] = cont
        by = cont.bottom + 0.35 * u
        if dailyOpen {
            let dayRow = RectF(bx, by, bx + bw, by + 1.25 * u)
            drawDayRow(c, dayRow)
            menuButtons["day"] = dayRow
            by = dayRow.bottom + 0.35 * u
        }
        let pvpRow = RectF(bx, by, bx + bw, by + 1.25 * u)
        let rating = pvp.savedRating
        let pvpSub = !pvp.configured ? s("soon") : rating >= 0 ? leagueName(Pvp.league(rating)) + " · \(rating)" : s("pvp_sub")
        drawButton(c, pvpRow, s("pvp_duel"), pvpSub, primary: false, small: false)
        if pvp.configured && rating >= 0 {
            let icon = 0.95 * u
            let iy = pvpRow.centerY - icon / 2
            c.drawBitmap(art.image(leagueIcon(Pvp.league(rating))), nil, RectF(pvpRow.left + 0.2 * u, iy, pvpRow.left + 0.2 * u + icon, iy + icon), bitmapPaint)
        }
        menuButtons["pvp"] = pvpRow
        by = pvpRow.bottom + 0.55 * u
        let sgap = 0.25 * u
        let sw = (bw - 2 * sgap) / 3
        for (i, title) in ["leaderboard", "shop", "options"].enumerated() {
            let x = bx + Float(i) * (sw + sgap)
            let r = RectF(x, by, x + sw, by + 0.9 * u)
            drawButton(c, r, s(title), nil, primary: false, small: true)
            menuButtons[title] = r
        }
        drawEssenceCounter(c)
        if let dialog { drawDialog(c, dialog) }
    }

    // ---------------------------------------------------------------- popups

    /// A popup card in the middle of the screen with its gold title.
    func drawCard(_ c: Canvas, _ w: Float, _ h: Float, _ title: String, titleSize: Float = 0.46) -> RectF {
        let cx = width / 2
        let cy = height / 2
        dialogCard.set(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
        fill.color = Pal.CARD
        c.drawRoundRect(dialogCard, 0.35 * u, 0.35 * u, fill)
        stroke.color = GOLD
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(dialogCard, 0.35 * u, 0.35 * u, stroke)
        fitLabel(c, title, cx, dialogCard.top + 0.85 * u, titleSize * u, w - 0.7 * u, GOLD, .center)
        return dialogCard
    }

    func drawDialog(_ c: Canvas, _ d: Dialog) {
        dialogButtons.removeAll(keepingCapacity: true)
        fill.color = withAlpha(BLACK, 170)
        c.drawRect(0, 0, width, height, fill)
        switch d {
        case .options: drawOptions(c)
        case .avatar: drawAvatarPicker(c)
        case .packs: drawPackPicker(c)
        case .daily: drawDaily(c)
        case .revive: drawRevive(c)
        case .shop: drawShop(c)
        case .unlock: drawUnlock(c)
        case .leaderboard: drawLeaderboard(c)
        case .day: drawDay(c)
        case .restart, .surrender, .pvp, .challenge, .leaveDay, .forfeit: drawQuestion(c, d)
        }
    }

    /// "Restart the game?" with Restart and Cancel, or the PvP "coming soon" card with OK.
    private func drawQuestion(_ c: Canvas, _ d: Dialog) {
        let restart = d == .restart
        let title: String
        let message: String
        switch d {
        case .restart: (title, message) = (s("restart_q"), s("restart_msg"))
        case .surrender: (title, message) = (s("give_up_q"), s("give_up_msg"))
        case .leaveDay: (title, message) = (s("day_leave_q"), s(daily?.battle.inProgress == true ? "day_leave_lost_msg" : "day_leave_msg"))
        case .forfeit: (title, message) = (s("forfeit_q"), s("forfeit_msg"))
        case .challenge: (title, message) = (s("challenge_title"), s("challenge_msg_fmt", pvp.challenge?.name ?? ""))
        default: (title, message) = (s("pvp_title"), s("pvp_msg"))
        }
        let w = min(width - 1.6 * u, 7 * u)
        let lines = wrap(message, 0.32 * u, w - 0.8 * u)
        let h = 1.2 * u + Float(lines.count) * 0.46 * u + 1.6 * u
        let cx = width / 2
        let cy = height / 2
        dialogCard.set(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
        let card = dialogCard
        fill.color = Pal.CARD
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, fill)
        stroke.color = GOLD
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, stroke)
        fitLabel(c, title, cx, card.top + 0.9 * u, 0.5 * u, w - 0.6 * u, GOLD, .center)
        for (i, line) in lines.enumerated() {
            label(c, line, cx, card.top + 1.55 * u + Float(i) * 0.46 * u, 0.32 * u, Pal.TEXT, .center)
        }
        let bTop = card.bottom - 1.1 * u
        if restart || d == .surrender || d == .leaveDay || d == .forfeit {
            let half = (w - 0.9 * u) / 2
            let yes = RectF(card.left + 0.3 * u, bTop, card.left + 0.3 * u + half, bTop + 0.8 * u)
            let no = RectF(card.right - 0.3 * u - half, bTop, card.right - 0.3 * u, bTop + 0.8 * u)
            let (yesText, yesId, noId) = restart ? ("restart", "restart", "cancel")
                : d == .leaveDay ? ("day_leave", "day_leave", "day_resume")
                : d == .forfeit ? ("day_leave", "forfeit_yes", "forfeit_no") : ("give_up", "give_up", "keep")
            drawButton(c, yes, s(yesText), nil, primary: false, small: true, danger: true)
            drawButton(c, no, s(restart ? "cancel" : "keep_fighting"), nil, primary: false, small: true)
            dialogButtons[yesId] = yes
            dialogButtons[noId] = no
        } else if d == .challenge {
            let half = (w - 0.9 * u) / 2
            let no = RectF(card.left + 0.3 * u, bTop, card.left + 0.3 * u + half, bTop + 0.8 * u)
            let yes = RectF(card.right - 0.3 * u - half, bTop, card.right - 0.3 * u, bTop + 0.8 * u)
            // No answer counts as no: that button counts the seconds down.
            drawButton(c, no, s("no") + "  \(pvp.challengeLeft)", nil, primary: false, small: true)
            drawButton(c, yes, s("yes"), nil, primary: true, small: true)
            dialogButtons["challenge_no"] = no
            dialogButtons["challenge_yes"] = yes
        } else {
            let ok = RectF(cx - 1.4 * u, bTop, cx + 1.4 * u, bTop + 0.8 * u)
            drawButton(c, ok, s("ok"), nil, primary: false, small: true)
            dialogButtons["ok"] = ok
        }
    }

    /// The revive popup, after your collapse: your fallen avatar and Revive (free for the first ones of a day, then
    /// for essence). It plays here:
    /// the avatar rises in a glow of its crystal's colour, then the duel starts over.
    private func drawRevive(_ c: Canvas) {
        let w = min(width - 1.2 * u, 7.4 * u)
        let pad = 0.35 * u
        let picH = 4.6 * u
        let playing = reviveT >= 0
        let day = GameView.epochDay()
        let cost = reviveFree ? 0 : economy.reviveCost(day)
        let text = reviveFree ? s("revive_msg")
            : cost > 0 ? s("revive_msg_paid", cost) : s("revive_msg_free", economy.freeRevivesLeft(day))
        let msg = wrap(text, 0.3 * u, w - 2 * pad)
        // With the price under its title the button is taller.
        let buttonH = (cost > 0 ? 1.15 : 0.9) * u
        let h = 1.3 * u + picH + 0.3 * u + Float(msg.count) * 0.42 * u + 0.35 * u + buttonH + pad
        let card = drawCard(c, w, h, s(playing ? "reviving" : "revive_title"))
        let cx = card.centerX
        let pic = RectF(card.left + pad, card.top + 1.3 * u, card.right - pad, card.top + 1.3 * u + picH)
        fill.color = withAlpha(BLACK, 90)
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, fill)
        let t = playing ? (reviveT / GameView.REVIVE_ANIM_TIME).clamped(0, 1) : 0
        // The glow swells as the avatar rises and settles once it stands.
        var light: Float = 0.25
        if playing {
            light = 0.35 + 0.65 * max(0, sin(Float.pi * min(1, t * 1.15)))
                + 0.25 * smooth01((reviveT - GameView.REVIVE_ANIM_TIME) / GameView.REVIVE_HOLD)
        }
        // The paint's alpha (the black above) dims the glow, as on Android.
        fill.shader = RadialShader(cx: pic.centerX, cy: pic.bottom - picH * 0.4, radius: picH * 0.6,
                                   inner: withAlpha(avatar.glow, Int(40 + 110 * light)), outer: withAlpha(avatar.glow, 0))
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, fill)
        fill.shader = nil
        c.save()
        c.clipRect(pic)
        let idle = art.avatarIdle(avatar)
        let fh = picH * 0.98
        let fw = fh * Float(idle.width) / Float(idle.height)
        let frame = RectF(pic.centerX - fw / 2, pic.bottom - fh, pic.centerX + fw / 2, pic.bottom)
        avatarPaint.alpha = 255
        avatarPaint.colorFilter = .none
        let defeat = art.sheetIfReady(avatar.defeatRes)
        let rise = avatar.reviveRes.flatMap { art.sheetIfReady($0) }
        if playing && t >= 1 {
            c.drawBitmap(idle, nil, frame, avatarPaint)
        } else if playing, let rise {
            drawClip(c, rise, t, frame, avatarPaint)
        } else if playing, let defeat {
            // Without its own revive clip the avatar plays its collapse backwards.
            drawClip(c, defeat, 1 - t, frame, avatarPaint)
        } else if playing {
            // Neither clip is decoded yet: the fallen pose fades into the idle one.
            avatarPaint.alpha = Int(255 * (1 - t))
            c.drawBitmap(art.image(avatar.defeatedRes), nil, frame, avatarPaint)
            avatarPaint.alpha = Int(255 * t)
            c.drawBitmap(idle, nil, frame, avatarPaint)
        } else if let defeat {
            defeat.draw(c, defeat.count - 1, frame, avatarPaint)
        } else {
            c.drawBitmap(art.image(avatar.defeatedRes), nil, frame, avatarPaint)
        }
        avatarPaint.alpha = 255
        if playing {
            // Motes of light drifting up around the figure.
            for i in 0..<18 {
                let k = (Float(i) * 0.6180339).truncatingRemainder(dividingBy: 1)
                let p = (reviveT * 0.55 + Float(i) * 0.137).truncatingRemainder(dividingBy: 1)
                let mx = pic.centerX + (k - 0.5) * fw * 0.9 + sin(reviveT * 2 + Float(i)) * 0.1 * u
                let my = pic.bottom - p * picH
                fill.color = withAlpha(mix(avatar.glow, WHITE, 0.4), Int(200 * sin(Float.pi * p) * min(1, light)))
                c.drawCircle(mx, my, (0.03 + 0.04 * k) * u, fill)
            }
        }
        c.restore()
        stroke.color = withAlpha(GOLD, 120)
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, stroke)
        let y = pic.bottom + 0.3 * u
        for (i, line) in msg.enumerated() { label(c, line, cx, y + 0.3 * u + Float(i) * 0.42 * u, 0.3 * u, Pal.TEXT, .center) }
        if playing { return }
        let by = card.bottom - pad - buttonH
        let go = RectF(cx - 1.8 * u, by, cx + 1.8 * u, by + buttonH)
        drawButton(c, go, s("revive"), cost > 0 ? s("revive_cost_fmt", cost) : nil, primary: true, small: false)
        dialogButtons["revive"] = go
    }

    // ---------------------------------------------------------------- title and end cards

    /// The level's title card as every duel starts; it fades as the duel begins.
    func drawBanner(_ c: Canvas) {
        let t = battle.time
        let intro = battle.introTime
        if t > intro + GameView.BANNER_FADE { return }
        let a = t < intro ? smooth01(t / GameView.BANNER_POP) : 1 - (t - intro) / GameView.BANNER_FADE
        let pop = 0.9 + 0.1 * easeOut(min(1, t / GameView.BANNER_POP))
        let cx = fieldLeft + 2.5 * fu
        let cy = fieldTop + 2.5 * fu
        let imgH = 2.5 * u
        let nightmare = nightmareLabel(battle.opponent)
        // Online: the other player's league and rating under their name.
        let online = pvpDuel != nil
        let standing = online ? pvp.opp.map { leagueName($0.league) + " · \($0.rating)" } : nil
        let h = 0.3 * u + imgH + 1.6 * u + (nightmare != nil || standing != nil ? 0.6 * u : 0)
        let top = cy - h / 2
        c.save()
        c.scale(pop, pop, cx, cy)
        let rect = RectF(left + 0.4 * u, top, right - 0.4 * u, top + h)
        fill.color = withAlpha(0xFF0B0820, Int(225 * a))
        c.drawRoundRect(rect, 0.3 * u, 0.3 * u, fill)
        stroke.color = withAlpha(GOLD, Int(170 * a))
        stroke.strokeWidth = 0.04 * u
        c.drawRoundRect(rect, 0.3 * u, 0.3 * u, stroke)
        let foot = top + 0.3 * u + imgH
        let o = battle.opponent
        let sprite = enemyAvatar
        let glow: ARGB = online ? pvpAvatar.glow : o.kind == .dummy ? GameView.BANNER_DUMMY_GLOW : sprite?.glow ?? mix(o.robeColor, WHITE, 0.3)
        let gy = foot - imgH * 0.45
        fill.shader = RadialShader(cx: cx, cy: gy, radius: imgH * 0.65, inner: withAlpha(glow, Int(80 * a)), outer: withAlpha(glow, 0))
        c.drawCircle(cx, gy, imgH * 0.65, fill)
        fill.shader = nil
        if online {
            // Their avatar, trimmed to the figure and mirrored to face you.
            let src = art.opaqueBounds(pvpAvatar.idleRes)
            let w = imgH * src.width / src.height
            bitmapPaint.alpha = Int(255 * a)
            c.save()
            c.scale(-1, 1, cx, 0)
            c.drawBitmap(art.image(pvpAvatar.idleRes), src, RectF(cx - w / 2, foot - imgH, cx + w / 2, foot), bitmapPaint)
            c.restore()
            bitmapPaint.alpha = 255
        } else if o.kind == .dummy {
            art.drawDummySprite(c, cx, foot, imgH * 0.95, -1, 0, 0, a)
        } else if let sprite {
            // Trimmed to the figure (bot frames keep room for their magic).
            let src = art.opaqueBounds(sprite.idleRes)
            let w = imgH * src.width / src.height
            bitmapPaint.alpha = Int(255 * a)
            c.drawBitmap(art.image(sprite.idleRes), src, RectF(cx - w / 2, foot - imgH, cx + w / 2, foot), bitmapPaint)
            bitmapPaint.alpha = 255
        } else {
            art.drawMage(c, cx, foot, imgH * 0.9, false, o.robeColor, true, nil, 0, clock, 0, 0, a)
        }
        let title = online ? s("pvp_duel") : daily != nil ? s("day_title") : s("level_fmt", level + 1)
        // A long title ("Duel of the day" in another language) shrinks to fit the card.
        label(c, title, cx, foot + 0.8 * u, 0.7 * u * min(1, (rect.width - 0.6 * u) / Text.measure(title, 0.7 * u)), GOLD, .center, a)
        label(c, opponentName(o), cx, foot + 1.32 * u, 0.38 * u, Pal.TEXT, .center, a)
        if let standing { label(c, standing, cx, foot + 1.95 * u, 0.36 * u, leagueColor(pvp.opp?.league ?? 0), .center, a) }
        if let nightmare {
            let size = 0.42 * u
            let tw = Text.measure(nightmare, 0.4 * u)
            let sw = drawSkulls(c, o.nightmare, 0, 0, size, measureOnly: true)
            let x0 = cx - (sw + 0.2 * u + tw) / 2
            drawSkulls(c, o.nightmare, x0 + sw, foot + 1.86 * u, size, a)
            label(c, nightmare, x0 + sw + 0.2 * u, foot + 2 * u, 0.4 * u, GameView.NIGHTMARE, .left, a)
        }
        c.restore()
    }

    /// The defeated pose shown on the end card.
    private func endCardImage(_ won: Bool) -> String? {
        if !won { return avatar.defeatedRes }
        if battle.opponent.kind == .dummy { return "dummy_defeated" }
        return enemyAvatar?.defeatedRes
    }

    /// The end card: Victory (and whom you beat) above the loser's defeated pose, with a sunburst,
    /// confetti and twinkles; after beating a mage, "Finish him!", Skip and "Choose fatality".
    func drawEndOverlay(_ c: Canvas) {
        guard let winner = battle.winner else { return }
        let t = endTimer - GameView.END_CARD_DELAY
        // A fatality starting fades the card out.
        let leave = fatality != nil ? smooth01((clock - fatalityAt) / 0.3) : 0
        let k = smooth01(t / 0.5) * (1 - leave)
        if k <= 0 { return }
        fill.color = withAlpha(BLACK, Int(150 * k))
        c.drawRect(0, 0, width, height, fill)
        let won = winner == .player
        let image = endCardImage(won)
        let cx = width / 2
        let cy = fieldTop + 2.5 * fu
        let imageBottom = cy - 1.2 * u
        let top = image != nil ? imageBottom - (GameView.END_IMAGE_H + 0.25) * u : cy - 1.6 * u
        // A win you can finish has two rows of buttons, so its card is taller.
        let finishable = won && canFinish()
        let card = RectF(left + 0.6 * u, top, right - 0.6 * u, cy + (finishable ? 1.73 + GameView.FINISH_BUTTON_H : 1.6) * u)
        let accent = enemyAvatar?.glow ?? GOLD
        if won { drawSunburst(c, cx, card.centerY, k, accent) }

        c.save()
        if won {
            // Pops in from 70% with a little overshoot.
            let pop = t < GameView.POP_TIME ? 0.7 + 0.3 * backOut(t / GameView.POP_TIME) : 1
            c.scale(pop, pop, cx, card.centerY)
        }
        fill.color = withAlpha(Pal.CARD, Int(240 * k))
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, fill)
        stroke.color = withAlpha(won ? mix(GOLD, WHITE, 0.25 + 0.25 * sin(clock * 3)) : GOLD, Int(200 * k))
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, stroke)
        if let image {
            let src = art.opaqueBounds(image)
            let maxW = card.width - 1 * u
            var h = GameView.END_IMAGE_H * u
            var w = h * src.width / src.height
            if w > maxW {
                h *= maxW / w
                w = maxW
            }
            avatarPaint.alpha = Int(255 * k)
            avatarPaint.colorFilter = .none
            c.drawBitmap(art.image(image), src, RectF(cx - w / 2, imageBottom - h, cx + w / 2, imageBottom), avatarPaint)
            avatarPaint.alpha = 255
        }
        if won {
            // "Victory!" breathes gently, with stars twinkling around it.
            let titleSize = 0.8 * u * (1 + 0.04 * sin(clock * 3.2))
            label(c, s("victory"), cx, cy - 0.45 * u, titleSize, GOLD, .center, k)
            drawTwinkles(c, cx, cy - 0.7 * u, card.width * 0.42, 0.55 * u, k, accent)
        } else {
            label(c, s("defeated"), cx, cy - 0.45 * u, 0.8 * u, Pal.ENEMY_HP, .center, k)
        }
        let subtitle = daily?.result.map { text(of: $0) } ?? (s(won ? "beaten_fmt" : "wins_fmt", opponentName(battle.opponent))
            + (nightmareLabel(battle.opponent).map { " · \($0)" } ?? ""))
        let room = card.width - 0.6 * u
        let subWidth = Text.measure(subtitle, 0.36 * u)
        let subSize = subWidth > room ? 0.36 * u * room / subWidth : 0.36 * u
        label(c, subtitle, cx, cy + 0.35 * u, subSize, Pal.TEXT, .center, k)
        if endTimer > GameView.END_CARD_DELAY + GameView.TAP_DELAY && fatality == nil {
            if finishable {
                // A big "Finish him!" (your fatality's name under it); under it, go on or choose another.
                let x0 = card.left + 0.35 * u
                let x1 = card.right - 0.35 * u
                let by = cy + 0.65 * u
                endFinish.set(x0, by, x1, by + GameView.FINISH_BUTTON_H * u)
                let sy = endFinish.bottom + 0.18 * u
                let half = (x1 - x0 - 0.25 * u) / 2
                endSkip.set(x0, sy, x0 + half, sy + 0.6 * u)
                endChoose.set(x1 - half, sy, x1, sy + 0.6 * u)
                drawButton(c, endFinish, finishLabel(), defaultFatality().map { s($0.nameRes) }, primary: true, small: false,
                           danger: true, titleSize: 0.62 * u)
                drawButton(c, endSkip, s(freeSkips() > 0 ? "skip_free" : "skip"), nil, primary: false, small: true)
                drawButton(c, endChoose, s("choose_fatality_btn"), nil, primary: false, small: true)
            } else {
                label(c, s("tap_continue"), cx, cy + 1.05 * u, 0.3 * u, Pal.TEXT_DIM, .center, k * (0.6 + 0.4 * sin(clock * 4)))
            }
        }
        c.restore()
        if won {
            drawConfetti(c, card, t, accent, 0)
            drawConfetti(c, card, t - 0.9, accent, 1)
        }
    }

    func backOut(_ x: Float) -> Float {
        let p = x.clamped(0, 1) - 1
        return 1 + p * p * (2.7 * p + 1.7)
    }

    /// A cheap, repeatable random number in 0..1 for piece `i`, property `j`.
    func hash01(_ i: Int, _ j: Int) -> Float {
        var h = Int32(truncatingIfNeeded: i) &* 374761393 &+ Int32(truncatingIfNeeded: j) &* 668265263
        h = (h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 13)) &* 1274126177
        return Float((h ^ Int32(bitPattern: UInt32(bitPattern: h) >> 16)) & 0xFFFFFF) / 16777216
    }

    /// Soft rays turning slowly behind the victory card.
    func drawSunburst(_ c: Canvas, _ x: Float, _ y: Float, _ k: Float, _ accent: ARGB) {
        let radius = max(width, height)
        let spin = clock * 12
        for i in 0..<GameView.SUN_RAYS {
            let a0 = (spin + Float(i) * 360 / Float(GameView.SUN_RAYS)) * .pi / 180
            let a1 = a0 + (360 / Float(GameView.SUN_RAYS) * 0.45) * .pi / 180
            path.reset()
            path.moveTo(x, y)
            path.lineTo(x + radius * cos(a0), y + radius * sin(a0))
            path.lineTo(x + radius * cos(a1), y + radius * sin(a1))
            path.close()
            fill.color = withAlpha(i % 2 == 0 ? GOLD : accent, Int(34 * k))
            c.drawPath(path, fill)
        }
    }

    /// Four-pointed stars twinkling around the title.
    func drawTwinkles(_ c: Canvas, _ x: Float, _ y: Float, _ halfW: Float, _ halfH: Float, _ k: Float, _ accent: ARGB) {
        for i in 0..<GameView.TWINKLES {
            let phase = (clock * (0.7 + 0.5 * hash01(i, 7)) + hash01(i, 8)).truncatingRemainder(dividingBy: 1)
            let glow = sin(phase * Float.pi)
            if glow <= 0.05 { continue }
            let sx = x + (hash01(i, 9) * 2 - 1) * halfW
            let sy = y + (hash01(i, 10) * 2 - 1) * halfH
            let r = (0.08 + 0.1 * hash01(i, 11)) * u * glow
            fill.color = withAlpha(i % 3 == 0 ? accent : WHITE, Int(230 * k * glow))
            path.reset()
            path.moveTo(sx, sy - r * 2)
            path.quadTo(sx, sy, sx + r * 2, sy)
            path.quadTo(sx, sy, sx, sy + r * 2)
            path.quadTo(sx, sy, sx - r * 2, sy)
            path.quadTo(sx, sy, sx, sy - r * 2)
            c.drawPath(path, fill)
        }
    }

    /// One burst of confetti `t` seconds old, thrown up from the victory card's top corners.
    func drawConfetti(_ c: Canvas, _ card: RectF, _ t: Float, _ accent: ARGB, _ seed: Int) {
        if t <= 0 || t > 4.5 { return }
        let fade = 1 - smooth01((t - 3.5) / 1)
        for n in 0..<GameView.CONFETTI {
            let i = n + seed * GameView.CONFETTI
            let out: Float = n % 2 == 0 ? 1 : -1
            let x0 = out > 0 ? card.left + 0.4 * u : card.right - 0.4 * u
            let y0 = card.top + 0.2 * u
            let vx = out * (0.5 + 5.5 * hash01(i, 1)) * u
            let vy = -(6 + 7 * hash01(i, 2)) * u
            let e = (1 - exp(-GameView.CONFETTI_DRAG * t)) / GameView.CONFETTI_DRAG
            let sway = sin(t * (3 + 3 * hash01(i, 3)) + 6.28 * hash01(i, 4)) * 0.35 * u
            let px = x0 + vx * e + sway
            let py = y0 + vy * e + 2.25 * u * t * t + 2.2 * u * t
            if py > height + u { continue }
            let size = (0.1 + 0.08 * hash01(i, 5)) * u
            let spin = (hash01(i, 6) * 720 - 360) * t + 360 * hash01(i, 12)
            let flip = abs(cos(t * (4 + 5 * hash01(i, 13)) + 3 * hash01(i, 14)))
            let color = i % 6 < GameView.CONFETTI_COLORS.count ? GameView.CONFETTI_COLORS[i % 6] : accent
            fill.color = withAlpha(color, Int(255 * fade))
            c.save()
            c.translate(px, py)
            c.rotate(spin)
            c.scale(1, 0.25 + 0.75 * flip)
            if n % 5 == 0 {
                c.drawCircle(0, 0, size * 0.55, fill)
            } else {
                c.drawRect(-size, -size * 0.5, size, size * 0.5, fill)
            }
            c.restore()
        }
    }
}
