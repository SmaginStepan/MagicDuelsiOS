import DuelEngine
import Foundation

/// The essence counter and the popups: daily gift, shop, unlock, options, avatar and pack pickers.
extension GameView {
    // ---------------------------------------------------------------- essence

    /// Your essence in the menu's top right corner: the crystal and the count. A tap opens the shop.
    func drawEssenceCounter(_ c: Canvas) {
        let size = 0.4 * u
        let amount = "\(Int(shownEssence + 0.5))"
        let w = Text.measure(amount, size) + size * 0.95 + 0.55 * u
        let r = RectF(width - 0.35 * u - w, safeTop + 0.35 * u, width - 0.35 * u, safeTop + 0.35 * u + 0.75 * u)
        fill.color = withAlpha(Pal.CARD, 220)
        c.drawRoundRect(r, r.height / 2, r.height / 2, fill)
        stroke.color = withAlpha(mix(GameView.ESSENCE, Pal.PANEL_EDGE, 0.5 - 0.5 * essencePulse), 230)
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(r, r.height / 2, r.height / 2, stroke)
        drawAmount(c, amount, r.centerX, r.centerY + size * 0.36, size, Pal.TEXT, .center, glow: essencePulse)
        menuButtons["essence"] = r.insetBy(-0.2 * u, -0.2 * u)
    }

    /// The essence crystal: a glowing two-tone gem `size` tall; `glow` (0..1) makes its halo flare.
    private func drawGem(_ c: Canvas, _ cx: Float, _ cy: Float, _ size: Float, _ alpha: Float = 1, _ glow: Float = 0) {
        let a = Int(255 * alpha.clamped(0, 1))
        let hw = size * 0.36
        let top = cy - size / 2
        let bottom = cy + size / 2
        let belt = cy - size * 0.12
        let halo = size * (0.8 + 0.6 * glow)
        fill.color = BLACK
        fill.shader = RadialShader(cx: cx, cy: cy, radius: halo,
                                   inner: withAlpha(GameView.ESSENCE, Int((60 + 130 * glow) * alpha)), outer: withAlpha(GameView.ESSENCE, 0))
        c.drawCircle(cx, cy, halo, fill)
        fill.shader = nil
        // The lit left side, the shaded right side and the bright crown on top.
        path.reset(); path.moveTo(cx, top); path.lineTo(cx - hw, belt); path.lineTo(cx, bottom); path.close()
        fill.color = withAlpha(GameView.ESSENCE_LIGHT, a)
        c.drawPath(path, fill)
        path.reset(); path.moveTo(cx, top); path.lineTo(cx + hw, belt); path.lineTo(cx, bottom); path.close()
        fill.color = withAlpha(GameView.ESSENCE_DARK, a)
        c.drawPath(path, fill)
        path.reset(); path.moveTo(cx, top); path.lineTo(cx - hw, belt); path.lineTo(cx + hw, belt); path.close()
        fill.color = withAlpha(WHITE, Int(120 * alpha))
        c.drawPath(path, fill)
        stroke.color = withAlpha(mix(GameView.ESSENCE, WHITE, 0.6), a)
        stroke.strokeWidth = size * 0.05
        path.reset(); path.moveTo(cx, top); path.lineTo(cx + hw, belt); path.lineTo(cx, bottom); path.lineTo(cx - hw, belt); path.close()
        c.drawPath(path, stroke)
        c.drawLine(cx - hw, belt, cx + hw, belt, stroke)
    }

    /// `s` (an amount) followed by the essence crystal, aligned on `x` as a whole.
    func drawAmount(_ c: Canvas, _ s: String, _ x: Float, _ baseline: Float, _ size: Float, _ color: ARGB, _ align: TextAlign,
                            alpha: Float = 1, glow: Float = 0) {
        let tw = Text.measure(s, size)
        let gap = size * 0.22
        let gw = size * 0.7
        let total = tw + gap + gw
        let x0: Float
        switch align {
        case .left: x0 = x
        case .right: x0 = x - total
        case .center: x0 = x - total / 2
        }
        label(c, s, x0, baseline, size, color, .left, alpha)
        drawGem(c, x0 + tw + gap + gw / 2, baseline - size * 0.36, size * 0.95, alpha, glow)
    }

    /// `size`, or smaller so that `s` fits `room`.
    private func fitted(_ s: String, _ size: Float, _ room: Float) -> Float {
        size * min(1, room / Text.measure(s, size))
    }

    /// A soft round light in `color` over `r`, on the dim card drawn first.
    private func cardLight(_ c: Canvas, _ r: RectF, _ cx: Float, _ cy: Float, _ radius: Float, _ color: ARGB, _ alpha: Int) {
        fill.color = withAlpha(BLACK, 90)
        c.drawRoundRect(r, 0.25 * u, 0.25 * u, fill)
        // As on Android, the paint's alpha (the black above) dims the light.
        fill.shader = RadialShader(cx: cx, cy: cy, radius: radius, inner: withAlpha(color, alpha), outer: withAlpha(color, 0))
        c.drawRoundRect(r, 0.25 * u, 0.25 * u, fill)
        fill.shader = nil
    }

    private func edge(_ c: Canvas, _ r: RectF, _ color: ARGB, _ width: Float) {
        stroke.color = color
        stroke.strokeWidth = width * u
        c.drawRoundRect(r, 0.25 * u, 0.25 * u, stroke)
    }

    private func closeButton(_ c: Canvas, _ cx: Float, _ top: Float) {
        let close = RectF(cx - 1.4 * u, top, cx + 1.4 * u, top + 0.8 * u)
        drawButton(c, close, s("close"), nil, primary: false, small: true)
        dialogButtons["close"] = close
    }

    // ---------------------------------------------------------------- daily gift

    /// The daily gift, on the first launch of the day: the seven days of the streak, today's essence
    /// and streak bonus, their total and Collect.
    func drawDaily(_ c: Canvas) {
        guard let gift = dailyGift else { return }
        let w = min(width - 1 * u, 7.8 * u)
        let pad = 0.35 * u
        let chipGap = 0.12 * u
        let chipW = (w - 2 * pad - 6 * chipGap) / Float(Economy.STREAK_DAYS)
        let chipH = chipW * 1.6
        let lineH = 0.52 * u
        let hint = wrap(s("daily_hint"), 0.26 * u, w - 2 * pad)
        var h = 1.3 * u + 0.5 * u + chipH + 0.35 * u + 3 * lineH + 0.2 * u
        h += Float(hint.count) * 0.36 * u + 0.3 * u + 0.9 * u + pad
        let card = drawCard(c, w, h, s("daily_title"))
        let cx = card.centerX
        var y = card.top + 1.3 * u
        label(c, s("daily_streak_fmt", gift.streakDay), cx, y + 0.15 * u, 0.3 * u, Pal.TEXT_DIM, .center)
        y += 0.5 * u
        let pulse = 0.5 + 0.5 * sin(clock * 4)
        for d in 1...Economy.STREAK_DAYS {
            let x = card.left + pad + Float(d - 1) * (chipW + chipGap)
            let r = RectF(x, y, x + chipW, y + chipH)
            let past = d < gift.streakDay
            let today = d == gift.streakDay
            fill.color = today ? mix(Pal.CARD, GOLD, 0.16) : withAlpha(BLACK, past ? 110 : 70)
            c.drawRoundRect(r, 0.18 * u, 0.18 * u, fill)
            stroke.color = today ? withAlpha(GOLD, Int(170 + 85 * pulse)) : withAlpha(WHITE, 40)
            stroke.strokeWidth = (today ? 0.05 : 0.03) * u
            c.drawRoundRect(r, 0.18 * u, 0.18 * u, stroke)
            let dim: Float = past ? 0.45 : 1
            label(c, "\(d)", r.centerX, r.top + 0.33 * u, 0.24 * u, today ? GOLD : Pal.TEXT_DIM, .center)
            drawGem(c, r.centerX, r.centerY + 0.02 * u, chipW * 0.42, dim, today ? pulse : 0)
            label(c, "+\(Economy.DAILY_ESSENCE + Economy.STREAK_BONUS[d - 1])", r.centerX, r.bottom - 0.15 * u, 0.26 * u,
                  today ? GOLD : Pal.TEXT, .center, dim)
            if past {
                // A tick over the days already collected.
                stroke.color = Pal.PLAYER_HP
                stroke.strokeWidth = 0.06 * u
                let tx = r.centerX
                let ty = r.centerY
                let k = chipW * 0.2
                path.reset(); path.moveTo(tx - k, ty); path.lineTo(tx - k * 0.25, ty + k * 0.75); path.lineTo(tx + k * 1.1, ty - k * 0.8)
                c.drawPath(path, stroke)
            }
        }
        y += chipH + 0.35 * u
        let x0 = card.left + pad + 0.2 * u
        let x1 = card.right - pad - 0.2 * u
        label(c, s("daily_base"), x0, y + 0.35 * u, 0.3 * u, Pal.TEXT, .left)
        drawAmount(c, "+\(gift.base)", x1, y + 0.35 * u, 0.3 * u, Pal.TEXT, .right)
        y += lineH
        label(c, s("daily_bonus"), x0, y + 0.35 * u, 0.3 * u, Pal.TEXT, .left)
        drawAmount(c, "+\(gift.bonus)", x1, y + 0.35 * u, 0.3 * u, gift.bonus > 0 ? Pal.TEXT : Pal.TEXT_DIM, .right)
        y += lineH
        stroke.color = withAlpha(GOLD, 90)
        stroke.strokeWidth = 0.025 * u
        c.drawLine(x0, y + 0.02 * u, x1, y + 0.02 * u, stroke)
        label(c, s("daily_total"), x0, y + 0.42 * u, 0.36 * u, GOLD, .left)
        drawAmount(c, "+\(gift.total)", x1, y + 0.42 * u, 0.38 * u, GOLD, .right, glow: pulse)
        y += lineH + 0.2 * u
        for (i, line) in hint.enumerated() { label(c, line, cx, y + 0.26 * u + Float(i) * 0.36 * u, 0.26 * u, Pal.TEXT_DIM, .center) }
        let by = card.bottom - pad - 0.9 * u
        let collect = RectF(cx - 1.8 * u, by, cx + 1.8 * u, by + 0.9 * u)
        drawButton(c, collect, s("collect"), nil, primary: true, small: false)
        dialogButtons["collect"] = collect
    }

    // ---------------------------------------------------------------- shop

    /// The shop, in four tabs: essence packs, then the paid avatars, element packs and fatalities,
    /// three cards to a row. The card is as tall as the fullest tab. Your essence shows in the corner.
    func drawShop(_ c: Canvas) {
        let w = min(width - 1.2 * u, 7.6 * u)
        let pad = 0.35 * u
        let gap = 0.25 * u
        let cols = 3
        let cardW = (w - 2 * pad - Float(cols - 1) * gap) / Float(cols)
        let avatars = Avatars.paid.sorted { $0.price < $1.price }
        let packs = ElementPacks.paid.sorted { $0.price < $1.price }
        let fatals = Fatalities.all
        let essenceH = cardW * 1.3
        let avatarH = cardW * 1.6
        let packH = cardW * 1.3
        let fatalH = cardW * 1.6
        func gridH(_ n: Int, _ cardH: Float) -> Float {
            let rows = max(1, (n + cols - 1) / cols)
            return Float(rows) * cardH + Float(rows - 1) * gap
        }
        let contentH = max(essenceH + 0.55 * u, gridH(avatars.count, avatarH), gridH(packs.count, packH), gridH(fatals.count, fatalH))
        let tabH = 0.72 * u
        var h = 1.3 * u + tabH + 0.35 * u + contentH
        h += 0.35 * u + 0.8 * u + pad
        let card = drawCard(c, w, h, s("shop"))
        let cx = card.centerX
        drawAmount(c, "\(Int(shownEssence + 0.5))", card.right - pad, card.top + 0.8 * u, 0.34 * u, Pal.TEXT, .right, glow: essencePulse)

        // The tabs.
        let tabs = ShopTab.allCases
        let tabGap = 0.12 * u
        let tabW = (w - 2 * pad - Float(tabs.count - 1) * tabGap) / Float(tabs.count)
        let tabTop = card.top + 1.3 * u
        for (i, tab) in tabs.enumerated() {
            let x = card.left + pad + Float(i) * (tabW + tabGap)
            let r = RectF(x, tabTop, x + tabW, tabTop + tabH)
            let on = tab == shopTab
            fill.color = on ? mix(Pal.CARD, GOLD, 0.18) : withAlpha(BLACK, 80)
            c.drawRoundRect(r, 0.2 * u, 0.2 * u, fill)
            stroke.color = on ? GOLD : Pal.PANEL_EDGE
            stroke.strokeWidth = (on ? 0.05 : 0.03) * u
            c.drawRoundRect(r, 0.2 * u, 0.2 * u, stroke)
            // Long names shrink to fit their tab.
            let name = s(tab.labelRes)
            let size = fitted(name, 0.27 * u, tabW - 0.16 * u)
            label(c, name, r.centerX, r.centerY + size * 0.35, size, on ? GOLD : Pal.TEXT_DIM, .center)
            dialogButtons["shoptab_\(tab.rawValue)"] = r
        }

        // The open tab's cards, three to a row.
        let top = tabTop + tabH + 0.35 * u
        func cell(_ i: Int, _ cardH: Float) -> RectF {
            let x = card.left + pad + Float(i % cols) * (cardW + gap)
            let y = top + Float(i / cols) * (cardH + gap)
            return RectF(x, y, x + cardW, y + cardH)
        }
        switch shopTab {
        case .essence:
            for (i, amount) in GameView.SHOP_PACKS.enumerated() {
                let r = cell(i, essenceH)
                drawEssencePackCard(c, i, amount, r)
                dialogButtons["pack_\(amount)"] = r
            }
            // What the last tap on a pack came to, fading after a while.
            let note = 1 - smooth01((clock - shopNoteAt - 2.4) / 0.4)
            if note > 0 && !shopNote.isEmpty {
                label(c, shopNote, cx, top + essenceH + 0.4 * u, fitted(shopNote, 0.26 * u, w - 2 * pad), GOLD, .center, note)
            }
        case .avatars:
            for (i, a) in avatars.enumerated() {
                let r = cell(i, avatarH)
                drawShopAvatarCard(c, a, r)
                dialogButtons["skin_\(a.id)"] = r
            }
        // A tap uses a pack you own, or opens the unlock popup (the classic look is chosen in Options).
        case .packs:
            for (i, p) in packs.enumerated() {
                let r = cell(i, packH)
                drawPackCard(c, p, r, 0.24 * u)
                dialogButtons["epack_\(p.id)"] = r
            }
        case .fatalities:
            for (i, f) in fatals.enumerated() {
                let r = cell(i, fatalH)
                drawFatalityCard(c, f, r)
                dialogButtons["fatalshop_\(f.id)"] = r
            }
        }
        closeButton(c, cx, card.bottom - pad - 0.8 * u)
    }

    /// Essence pack `i` (`amount` essence) on card `r`: one, two or three crystals.
    private func drawEssencePackCard(_ c: Canvas, _ i: Int, _ amount: Int, _ r: RectF) {
        let cw = r.width
        let ch = r.height
        cardLight(c, r, r.centerX, r.top + ch * 0.38, cw * 0.6, GameView.ESSENCE, 50 + 25 * i)
        let gy = r.top + ch * 0.36
        let gs = cw * 0.34
        switch i {
        case 0: drawGem(c, r.centerX, gy, gs * 1.15)
        case 1:
            drawGem(c, r.centerX - gs * 0.3, gy + gs * 0.08, gs)
            drawGem(c, r.centerX + gs * 0.3, gy - gs * 0.05, gs * 1.1)
        default:
            drawGem(c, r.centerX - gs * 0.45, gy + gs * 0.12, gs * 0.9)
            drawGem(c, r.centerX + gs * 0.45, gy + gs * 0.12, gs * 0.9)
            drawGem(c, r.centerX, gy - gs * 0.08, gs * 1.15)
        }
        label(c, "\(amount)", r.centerX, r.top + ch * 0.72, 0.46 * u, Pal.TEXT, .center)
        // Its price from the App Store ("···" until it has sent it), or "Free · test" in Debug builds.
        #if DEBUG
        let free = buyEssence == nil
        #else
        let free = false
        #endif
        let price = free ? s("shop_free_test") : essencePrice(amount)
        label(c, price ?? "···", r.centerX, r.bottom - 0.2 * u, 0.24 * u, free ? Pal.PLAYER_HP : price != nil ? GOLD : Pal.TEXT_DIM, .center)
        edge(c, r, withAlpha(GameView.ESSENCE, 110), 0.035)
    }

    /// Paid avatar `a` on card `r` in the shop: the figure, its name, and its price (or Chosen / Owned).
    private func drawShopAvatarCard(_ c: Canvas, _ a: Avatar, _ r: RectF) {
        cardLight(c, r, r.centerX, r.top + r.height * 0.4, r.width * 0.62, a.glow, 70)
        let owned = owns(a)
        let src = art.opaqueBounds(a.idleRes)
        var ih = r.height - 1.05 * u
        var iw = ih * src.width / src.height
        let maxW = r.width - 0.16 * u
        if iw > maxW {
            ih *= maxW / iw
            iw = maxW
        }
        let iy = r.top + 0.12 * u + (r.height - 1.05 * u - ih)
        bitmapPaint.alpha = owned ? 255 : 150
        c.drawBitmap(art.avatarIdle(a), src, RectF(r.centerX - iw / 2, iy, r.centerX + iw / 2, iy + ih), bitmapPaint)
        bitmapPaint.alpha = 255
        fitLabel(c, s(a.nameRes), r.centerX, r.bottom - 0.58 * u, 0.26 * u, r.width - 0.3 * u, Pal.TEXT, .center)
        let chosen = a.id == avatar.id
        if chosen {
            label(c, s("avatar_chosen"), r.centerX, r.bottom - 0.18 * u, 0.24 * u, GOLD, .center)
        } else if owned {
            label(c, s("avatar_owned"), r.centerX, r.bottom - 0.18 * u, 0.24 * u, Pal.TEXT_DIM, .center)
        } else {
            drawAmount(c, "\(a.price)", r.centerX, r.bottom - 0.17 * u, 0.3 * u, GOLD, .center)
        }
        edge(c, r, chosen ? GOLD : withAlpha(a.glow, 120), chosen ? 0.06 : 0.035)
    }

    /// Element pack `p` on card `r`: its four globes two by two, its name, and Chosen, Owned or its
    /// price. `ts` is the text size; the rest scales with it.
    private func drawPackCard(_ c: Canvas, _ p: ElementPack, _ r: RectF, _ ts: Float) {
        let k = ts / (0.24 * u)
        cardLight(c, r, r.centerX, r.top + r.height * 0.38, r.width * 0.62, p.glow, 60)
        let owned = ownsPack(p)
        // Its four globes, two by two, in the room above the text.
        let room = r.height - 1.05 * u * k
        let gs = min((r.width - 0.45 * u) / 2, room / 2)
        let gx0 = r.centerX - gs - 0.04 * u
        let gy0 = r.top + max(0.12 * u, (room - 2 * gs - 0.08 * u) / 2)
        bitmapPaint.alpha = owned ? 255 : 170
        for (i, e) in Element.active(Rules.START_ELEMENTS).prefix(4).enumerated() {
            let gx = gx0 + Float(i % 2) * (gs + 0.08 * u)
            let gy = gy0 + Float(i / 2) * (gs + 0.08 * u)
            art.packGlobe(p, e)?.draw(c, animFrame(e.ordinal * 5), RectF(gx, gy, gx + gs, gy + gs), bitmapPaint)
        }
        bitmapPaint.alpha = 255
        fitLabel(c, s(p.nameRes), r.centerX, r.bottom - 0.58 * u * k, ts, r.width - 0.3 * u * k, Pal.TEXT, .center)
        let chosen = p.id == pack.id
        if chosen {
            label(c, s("avatar_chosen"), r.centerX, r.bottom - 0.18 * u * k, ts, GOLD, .center)
        } else if owned {
            label(c, s("avatar_owned"), r.centerX, r.bottom - 0.18 * u * k, ts, Pal.TEXT_DIM, .center)
        } else {
            drawAmount(c, "\(p.price)", r.centerX, r.bottom - 0.17 * u * k, 0.3 * u * k, GOLD, .center)
        }
        edge(c, r, chosen ? GOLD : withAlpha(p.glow, 120), chosen ? 0.06 : 0.035)
    }

    /// Element pack `p`'s look in `area`: its globes in a row, and under them a wall and a flying shot.
    private func drawPackPreview(_ c: Canvas, _ p: ElementPack, _ area: RectF) {
        let elements = Element.active(Rules.START_ELEMENTS)
        let n = Float(elements.count)
        let gap = 0.12 * area.width / n
        let gs = min((area.width - 0.4 * u - gap * (n - 1)) / n, area.height * 0.42)
        let gy = area.top + 0.2 * u
        var gx = area.centerX - (gs * n + gap * (n - 1)) / 2
        for e in elements {
            art.packGlobe(p, e)?.draw(c, animFrame(e.ordinal * 5), RectF(gx, gy, gx + gs, gy + gs), bitmapPaint)
            gx += gs + gap
        }
        let rowTop = gy + gs + 0.25 * u
        let ws = min(area.bottom - 0.2 * u - rowTop, area.width * 0.3)
        let shot = art.packShot(p, .fire)
        let shotH = ws * 0.9
        let shotW = min(shotH * (shot?.aspect ?? 2), area.width - ws - 0.9 * u)
        let left = area.centerX - (ws + 0.3 * u + shotW) / 2
        c.drawBitmap(art.packWall(p), nil, RectF(left, rowTop, left + ws, rowTop + ws), bitmapPaint)
        if let shot {
            let sx = left + ws + 0.3 * u
            let sy = rowTop + (ws - shotH) / 2
            shot.draw(c, animFrame(3), RectF(sx, sy, sx + shotW, sy + shotH), bitmapPaint)
        }
    }

    /// Unlocking a paid avatar, element pack or fatality: its picture, price and the essence you have,
    /// with Cancel and Unlock. Short of essence, a note says where to get more and Shop replaces Unlock.
    func drawUnlock(_ c: Canvas) {
        let a = unlocking
        let p = unlockingPack
        let f = unlockingFatality
        guard let price = a?.price ?? p?.price ?? f?.price, let glow = a?.glow ?? p?.glow ?? f?.glow else { return }
        let w = min(width - 1.6 * u, 6.8 * u)
        let pad = 0.35 * u
        let picH = 3.8 * u
        let enough = economy.essence >= price
        let note = enough ? [] : wrap(s("not_enough_essence"), 0.28 * u, w - 2 * pad)
        var h = 1.3 * u + picH + 0.25 * u + 0.6 * u + 0.45 * u
        h += Float(note.count) * 0.38 * u + 0.35 * u + 0.85 * u + pad
        let title = f.map { s("unlock_fatality_fmt", s($0.nameRes)) } ?? s("unlock_title_fmt", s(a?.nameRes ?? p!.nameRes))
        let card = drawCard(c, w, h, title)
        let cx = card.centerX
        let pic = RectF(card.left + pad, card.top + 1.3 * u, card.right - pad, card.top + 1.3 * u + picH)
        cardLight(c, pic, pic.centerX, pic.top + picH * 0.45, picH * 0.6, glow, 90)
        if let a {
            let src = art.opaqueBounds(a.idleRes)
            let ih = picH - 0.3 * u
            let iw = ih * src.width / src.height
            c.drawBitmap(art.avatarIdle(a), src, RectF(cx - iw / 2, pic.top + 0.15 * u, cx + iw / 2, pic.top + 0.15 * u + ih), bitmapPaint)
        } else if let p {
            drawPackPreview(c, p, pic)
        } else if let f {
            drawFatalityPreview(c, f, pic.insetBy(0.15 * u, 0.15 * u))
        }
        edge(c, pic, withAlpha(glow, 140), 0.035)
        var y = pic.bottom + 0.25 * u
        drawAmount(c, "\(price)", cx, y + 0.48 * u, 0.5 * u, GOLD, .center)
        y += 0.6 * u
        drawAmount(c, s("you_have_fmt", Int(shownEssence + 0.5)), cx, y + 0.34 * u, 0.28 * u, Pal.TEXT_DIM, .center, glow: essencePulse)
        y += 0.45 * u
        for (i, line) in note.enumerated() { label(c, line, cx, y + 0.3 * u + Float(i) * 0.38 * u, 0.28 * u, Pal.TEXT, .center) }
        let by = card.bottom - pad - 0.85 * u
        let half = (w - 2 * pad - 0.3 * u) / 2
        let cancel = RectF(card.left + pad, by, card.left + pad + half, by + 0.85 * u)
        let go = RectF(card.right - pad - half, by, card.right - pad, by + 0.85 * u)
        drawButton(c, cancel, s("cancel"), nil, primary: false, small: true)
        dialogButtons["unlock_cancel"] = cancel
        drawButton(c, go, s(enough ? "unlock" : "shop"), nil, primary: true, small: true)
        dialogButtons[enough ? "unlock" : "unlock_shop"] = go
    }

    // ---------------------------------------------------------------- options and pickers

    /// Options: language, sound effects, duel challenges, your name, avatar and element pack, the privacy policy, and
    /// "Restart game". Changes apply and are saved at once.
    func drawOptions(_ c: Canvas) {
        let w = min(width - 1.6 * u, 7 * u)
        let pad = 0.35 * u
        let rowH = 0.8 * u
        let avatarH = 3.6 * u
        let packH = 1.3 * u
        let creditH = 0.45 * u
        var h = 1.25 * u + 0.45 * u + rowH + 0.35 * u
        h += Float(2 + (pvp.configured ? 1 : 0) + (dailyOpen ? 1 : 0)) * (rowH + 0.3 * u) + avatarH + 0.3 * u + packH + 0.3 * u + 0.25 * u
        h += rowH + 0.3 * u + rowH + 0.35 * u + rowH + creditH + pad
        let cx = width / 2
        let card = drawCard(c, w, h, s("options"), titleSize: 0.5)
        let x0 = card.left + pad
        let x1 = card.right - pad
        var y = card.top + 1.25 * u

        // Language: one button per language, the chosen one highlighted.
        label(c, s("language"), x0, y + 0.3 * u, 0.28 * u, Pal.TEXT_DIM, .left)
        y += 0.45 * u
        let gap = 0.2 * u
        let lw = (x1 - x0 - 2 * gap) / 3
        for (i, entry) in GameView.LANGUAGES.enumerated() {
            let (code, name) = entry
            let x = x0 + Float(i) * (lw + gap)
            let r = RectF(x, y, x + lw, y + rowH)
            drawButton(c, r, name, nil, primary: code == language, small: true)
            dialogButtons["lang_\(code)"] = r
        }
        y += rowH + 0.35 * u

        // Sound effects on/off and your name: a label on the left, a button on the right.
        let bw = 2.6 * u
        label(c, s("sound_effects"), x0, y + rowH / 2 + 0.1 * u, 0.3 * u, Pal.TEXT, .left)
        let sound = RectF(x1 - bw, y, x1, y + rowH)
        drawButton(c, sound, s(soundOn ? "on" : "off"), nil, primary: soundOn, small: true)
        dialogButtons["sound"] = sound
        y += rowH + 0.3 * u
        if pvp.configured {
            label(c, s("duel_challenges"), x0, y + rowH / 2 + 0.1 * u, 0.3 * u, Pal.TEXT, .left)
            let duels = RectF(x1 - bw, y, x1, y + rowH)
            drawButton(c, duels, s(challengesOn ? "on" : "off"), nil, primary: challengesOn, small: true)
            dialogButtons["challenges"] = duels
            y += rowH + 0.3 * u
        }
        if dailyOpen {
            fitLabel(c, s("remind_option"), x0, y + rowH / 2 + 0.1 * u, 0.3 * u, x1 - x0 - bw - 0.2 * u, Pal.TEXT, .left)
            let reminder = RectF(x1 - bw, y, x1, y + rowH)
            drawButton(c, reminder, s(remind ? "on" : "off"), nil, primary: remind, small: true)
            dialogButtons["remind"] = reminder
            y += rowH + 0.3 * u
        }
        label(c, s("your_name"), x0, y + rowH / 2 + 0.1 * u, 0.3 * u, Pal.TEXT, .left)
        let name = RectF(x1 - bw, y, x1, y + rowH)
        drawButton(c, name, displayName, nil, primary: false, small: true)
        dialogButtons["name"] = name
        y += rowH + 0.3 * u
        // Your avatar: the full figure on a card; a tap opens "Choose your avatar".
        label(c, s("avatar"), x0, y + rowH / 2 + 0.1 * u, 0.3 * u, Pal.TEXT, .left)
        let av = RectF(x1 - bw, y, x1, y + avatarH)
        cardLight(c, av, av.centerX, av.top + avatarH * 0.42, bw * 0.65, avatar.glow, 70)
        let ih = avatarH - 0.7 * u
        let src = art.opaqueBounds(avatar.idleRes) // the figure, without the frame's empty room
        let iw = ih * src.width / src.height
        c.drawBitmap(art.avatarIdle(avatar), src, RectF(av.centerX - iw / 2, av.top + 0.08 * u, av.centerX + iw / 2, av.top + 0.08 * u + ih), bitmapPaint)
        label(c, s(avatar.nameRes), av.centerX, av.bottom - 0.25 * u, 0.3 * u, Pal.TEXT, .center)
        edge(c, av, withAlpha(GOLD, 150), 0.04)
        dialogButtons["avatar_open"] = av
        y += avatarH + 0.3 * u
        drawPackRow(c, x0, x1, y, packH, bw)
        y += packH + 0.3 * u + 0.25 * u

        // The privacy policy (opens in the browser) and, for players asked for ads consent, "Privacy
        // choices" to change that answer: one row, split in two when both are there.
        let choices = privacyOptionsRequired()
        let policy = RectF(x0, y, choices ? cx - gap / 2 : x1, y + rowH)
        drawButton(c, policy, s("privacy_policy"), nil, primary: false, small: true)
        dialogButtons["privacy_policy"] = policy
        if choices {
            let options = RectF(cx + gap / 2, y, x1, y + rowH)
            drawButton(c, options, s("privacy_choices"), nil, primary: false, small: true)
            dialogButtons["privacy_choices"] = options
        }
        y += rowH + 0.3 * u

        let restart = RectF(x0, y, x1, y + rowH)
        drawButton(c, restart, s("restart_game"), nil, primary: false, small: true, danger: true)
        dialogButtons["restart_open"] = restart
        y += rowH + 0.35 * u
        closeButton(c, cx, y)
        // The spell launch sounds are CC BY 4.0, which asks for this credit (see audio/SOUNDS.md).
        let credit = s("sound_credit")
        label(c, credit, cx, y + rowH + creditH * 0.75, fitted(credit, 0.22 * u, x1 - x0), Pal.TEXT_DIM, .center)
    }

    /// The "Element pack" row: the label from `x0`, and on the right a small card with the four globes
    /// of the pack you use and its name. A tap opens "Choose element pack".
    private func drawPackRow(_ c: Canvas, _ x0: Float, _ x1: Float, _ y: Float, _ packH: Float, _ bw: Float) {
        label(c, s("element_pack"), x0, y + packH / 2 + 0.1 * u, 0.3 * u, Pal.TEXT, .left)
        let pk = RectF(x1 - bw, y, x1, y + packH)
        cardLight(c, pk, pk.centerX, pk.top + packH * 0.35, bw * 0.6, pack.glow, 70)
        let elements = Array(Element.active(Rules.START_ELEMENTS).prefix(4))
        let n = Float(elements.count)
        let gg = 0.06 * u
        let gs = min((bw - 0.3 * u - gg * (n - 1)) / n, packH - 0.62 * u)
        var gx = pk.centerX - (gs * n + gg * (n - 1)) / 2
        for e in elements {
            art.packGlobe(pack, e)?.draw(c, animFrame(e.ordinal * 5), RectF(gx, pk.top + 0.12 * u, gx + gs, pk.top + 0.12 * u + gs), bitmapPaint)
            gx += gs + gg
        }
        label(c, s(pack.nameRes), pk.centerX, pk.bottom - 0.2 * u, 0.27 * u, Pal.TEXT, .center)
        edge(c, pk, withAlpha(GOLD, 150), 0.04)
        dialogButtons["packs_open"] = pk
    }

    /// "Choose your avatar": a card per avatar in a grid of two, in price order, and under it the
    /// "Element pack" row.
    func drawAvatarPicker(_ c: Canvas) {
        let w = min(width - 1.2 * u, 7.6 * u)
        let pad = 0.35 * u
        let gap = 0.3 * u
        let cols = 2
        let cardW = (w - 2 * pad - Float(cols - 1) * gap) / Float(cols)
        let cardH = cardW * 1.45
        let avatars = Avatars.all.sorted { $0.price < $1.price }
        let rows = (avatars.count + cols - 1) / cols
        let packH = 1.3 * u
        let gridH = Float(rows) * cardH + Float(rows - 1) * gap
        var h = 1.3 * u + gridH + 0.35 * u
        h += packH + 0.35 * u + 0.8 * u + pad
        let card = drawCard(c, w, h, s("choose_avatar"))
        let cx = card.centerX
        let top = card.top + 1.3 * u
        for (i, a) in avatars.enumerated() {
            let x = card.left + pad + Float(i % cols) * (cardW + gap)
            let y = top + Float(i / cols) * (cardH + gap)
            let r = RectF(x, y, x + cardW, y + cardH)
            // Soft light behind the figure, in the colour of its crystal.
            cardLight(c, r, r.centerX, r.top + cardH * 0.45, cardW * 0.6, a.glow, 70)
            let ih = cardH - 0.75 * u
            let src = art.opaqueBounds(a.idleRes)
            let iw = ih * src.width / src.height
            // One you haven't unlocked is dimmed, with its price in the corner.
            let owned = owns(a)
            bitmapPaint.alpha = owned ? 255 : 150
            c.drawBitmap(art.avatarIdle(a), src, RectF(r.centerX - iw / 2, r.top + 0.1 * u, r.centerX + iw / 2, r.top + 0.1 * u + ih), bitmapPaint)
            bitmapPaint.alpha = 255
            fitLabel(c, s(a.nameRes), r.centerX, r.bottom - 0.3 * u, 0.3 * u, r.width - 0.3 * u, Pal.TEXT, .center)
            if !a.paid {
                label(c, s("avatar_free"), r.right - 0.15 * u, r.top + 0.35 * u, 0.22 * u, Pal.TEXT_DIM, .right)
            } else if !owned {
                drawAmount(c, "\(a.price)", r.right - 0.15 * u, r.top + 0.42 * u, 0.3 * u, GOLD, .right)
            }
            let chosen = a.id == avatar.id
            edge(c, r, chosen ? GOLD : withAlpha(WHITE, 40), chosen ? 0.07 : 0.03)
            dialogButtons["avatar_\(a.id)"] = r
        }
        let py = top + gridH + 0.35 * u
        drawPackRow(c, card.left + pad, card.right - pad, py, packH, cardW)
        closeButton(c, cx, py + packH + 0.35 * u)
    }

    /// "Choose element pack": a card per pack in a grid of two, in price order.
    func drawPackPicker(_ c: Canvas) {
        let w = min(width - 1.2 * u, 7.6 * u)
        let pad = 0.35 * u
        let gap = 0.3 * u
        let cols = 2
        let cardW = (w - 2 * pad - Float(cols - 1) * gap) / Float(cols)
        let cardH = cardW * 1.2
        let packs = ElementPacks.all.sorted { $0.price < $1.price }
        let rows = (packs.count + cols - 1) / cols
        let gridH = Float(rows) * cardH + Float(rows - 1) * gap
        var h = 1.3 * u + gridH + 0.35 * u
        h += 0.8 * u + pad
        let card = drawCard(c, w, h, s("choose_pack"))
        let cx = card.centerX
        let top = card.top + 1.3 * u
        for (i, p) in packs.enumerated() {
            let x = card.left + pad + Float(i % cols) * (cardW + gap)
            let y = top + Float(i / cols) * (cardH + gap)
            let r = RectF(x, y, x + cardW, y + cardH)
            drawPackCard(c, p, r, 0.3 * u)
            dialogButtons["packpick_\(p.id)"] = r
        }
        closeButton(c, cx, top + gridH + 0.35 * u)
    }

    // ---------------------------------------------------------------- fatality cards

    /// Fatality `f` on card `r` in the shop: its picture, name, and Chosen, Owned or its price.
    private func drawFatalityCard(_ c: Canvas, _ f: Fatality, _ r: RectF) {
        let ts = 0.26 * u
        cardLight(c, r, r.centerX, r.top + r.height * 0.42, r.width * 0.62, f.glow, 80)
        let owned = ownsFatality(f)
        bitmapPaint.alpha = owned ? 255 : 170
        drawFatalityPreview(c, f, RectF(r.left + 0.08 * u, r.top + 0.12 * u, r.right - 0.08 * u, r.bottom - 0.9 * u))
        bitmapPaint.alpha = 255
        // A long name shrinks to fit the card.
        let name = s(f.nameRes)
        label(c, name, r.centerX, r.bottom - 0.55 * u, fitted(name, ts, r.width - 0.16 * u), Pal.TEXT, .center)
        let chosen = owned && f === defaultFatality()
        if chosen {
            label(c, s("avatar_chosen"), r.centerX, r.bottom - 0.17 * u, 0.24 * u, GOLD, .center)
        } else if owned {
            label(c, s("avatar_owned"), r.centerX, r.bottom - 0.17 * u, 0.24 * u, Pal.TEXT_DIM, .center)
        } else {
            drawAmount(c, "\(f.price)", r.centerX, r.bottom - 0.16 * u, 0.3 * u, GOLD, .center)
        }
        edge(c, r, chosen ? GOLD : withAlpha(f.glow, 120), chosen ? 0.06 : 0.035)
    }

    /// Fatality `f`'s picture, as large as fits in `area`, centred.
    private func drawFatalityPreview(_ c: Canvas, _ f: Fatality, _ area: RectF) {
        let src = art.opaqueBounds(f.previewRes)
        var h = area.height
        var w = h * src.width / src.height
        if w > area.width {
            h *= area.width / w
            w = area.width
        }
        let top = area.top + (area.height - h) / 2
        c.drawBitmap(art.image(f.previewRes), src, RectF(area.centerX - w / 2, top, area.centerX + w / 2, top + h), bitmapPaint)
    }
}

// ================================================================ leaderboard

extension GameView {
    /// The leaderboard: rank, name and highest level of the top 10. Your row is highlighted in gold,
    /// and if you're further down it follows after a gap, between your neighbours. While loading, or
    /// when the server can't be reached, a short message shows instead (with Retry after an error).
    func drawLeaderboard(_ c: Canvas) {
        let lb: ScoreBoard = dayBoard ? dailies : leaderboard
        let rowH = 0.62 * u
        let ready = lb.state == .ready
        let rows = ready ? lb.top.count + (lb.mine.isEmpty ? 0 : lb.mine.count + 1) : 0
        let bodyH = ready && rows > 0 ? 0.55 * u + Float(rows) * rowH : 1.6 * u
        let w = min(width - 1.2 * u, 7.6 * u)
        let h = 1.3 * u + bodyH + 0.35 * u + 0.8 * u + 0.35 * u
        let cx = width / 2
        let cy = height / 2
        dialogCard.set(cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2)
        let card = dialogCard
        fill.color = Pal.CARD
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, fill)
        stroke.color = GOLD
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, stroke)
        fitLabel(c, s(dayBoard ? "day_title" : "leaderboard"), cx, card.top + 0.85 * u, 0.46 * u, w - 0.8 * u, GOLD, .center)
        let x0 = card.left + 0.35 * u
        let x1 = card.right - 0.35 * u
        var y = card.top + 1.3 * u
        let message: String?
        switch lb.state {
        case .unavailable: message = s("lb_unavailable")
        case .error: message = s("lb_error")
        case _ where !ready: message = s("lb_loading")
        case _ where rows == 0: message = s("lb_empty")
        default: message = nil
        }
        if let message {
            for (i, line) in wrap(message, 0.3 * u, w - 0.8 * u).enumerated() {
                label(c, line, cx, y + 0.6 * u + Float(i) * 0.42 * u, 0.3 * u, Pal.TEXT_DIM, .center)
            }
        } else {
            // Column headings: rank, player, level.
            let rankX = x0 + 0.75 * u
            let nameX = x0 + 1.0 * u
            label(c, "#", rankX, y + 0.3 * u, 0.24 * u, Pal.TEXT_DIM, .right)
            label(c, s("lb_player"), nameX, y + 0.3 * u, 0.24 * u, Pal.TEXT_DIM, .left)
            label(c, s(dayBoard ? "lb_casts" : "lb_level"), x1 - 0.1 * u, y + 0.3 * u, 0.24 * u, Pal.TEXT_DIM, .right)
            y += 0.55 * u
            func row(_ e: ScoreEntry) {
                let me = e.playerId == lb.playerId
                if me {
                    c.drawRoundRect(RectF(x0, y, x1, y + rowH - 0.06 * u), 0.15 * u, 0.15 * u, { fill.color = withAlpha(GOLD, 40); return fill }())
                }
                let col = me ? GOLD : Pal.TEXT
                let base = y + rowH * 0.62
                label(c, "\(e.rank)", rankX, base, 0.3 * u, col, .right)
                var name = e.name
                let room = x1 - (dayBoard ? 2 : 1.3) * u - nameX
                while name.count > 1 && Text.measure(name, 0.3 * u) > room { name.removeLast() }
                if name != e.name { name = String(name.dropLast()) + "…" }
                label(c, name, nameX, base, 0.3 * u, col, .left)
                let value = dayBoard ? "\(DailyResult.of(e.score).casts) · \(GameView.clock(DailyResult.of(e.score).seconds))" : "\(e.score)"
                label(c, value, x1 - 0.1 * u, base, 0.3 * u, col, .right)
                y += rowH
            }
            lb.top.forEach(row)
            if !lb.mine.isEmpty {
                label(c, "⋯", cx, y + rowH * 0.6, 0.3 * u, Pal.TEXT_DIM, .center)
                y += rowH
                lb.mine.forEach(row)
            }
        }
        let by = card.bottom - 0.35 * u - 0.8 * u
        if lb.state == .error {
            let half = (w - 0.9 * u) / 2
            let retry = RectF(card.left + 0.3 * u, by, card.left + 0.3 * u + half, by + 0.8 * u)
            let close = RectF(card.right - 0.3 * u - half, by, card.right - 0.3 * u, by + 0.8 * u)
            drawButton(c, retry, s("lb_retry"), nil, primary: true, small: true)
            drawButton(c, close, s("close"), nil, primary: false, small: true)
            dialogButtons["lb_retry"] = retry
            dialogButtons["close"] = close
        } else {
            let close = RectF(cx - 1.4 * u, by, cx + 1.4 * u, by + 0.8 * u)
            drawButton(c, close, s("close"), nil, primary: false, small: true)
            dialogButtons["close"] = close
        }
    }
}
