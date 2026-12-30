import DuelEngine
import Foundation
import QuartzCore

/// PvP: the PvP screen and online duels (PVP.md; Android's GameView.kt "PvP" sections). The session with
/// the server is in Net/PvpSession.
extension GameView {
    static let PVP_OPPONENT_SCALE: Float = 1.2
    static let PVP_CARD_FADE: Float = 0.5
    /// How long the result waits for this copy's last magic to land before its card shows anyway.
    static let PVP_RESULT_WAIT: Float = 3
    /// The duel clock turns red for the last this many seconds.
    static let PVP_HURRY_TIME: Float = 30
    /// The leagues' crests and colours, Bronze to Diamond (PVP.md).
    static let LEAGUE_ICONS = ["league_bronze", "league_silver", "league_gold", "league_platinum", "league_diamond"]
    static let LEAGUE_COLORS: [ARGB] = [0xFFD9925A, 0xFFC8D2E2, 0xFFFFCF4A, 0xFF8EE6DC, 0xFF9AD6FF]

    // ================================================================ the PvP screen and online duels

    /// "PvP duel" in the menu: the PvP screen (or, in a build without the server's address, "coming soon").
    func openPvp() {
        if !pvp.configured {
            openDialog(.pvp)
            return
        }
        screen = .pvp
        pvp.open()
    }

    /// Back from the PvP screen to the menu: out of the queue and offline.
    func leavePvp() {
        pvp.cancel()
        pvp.close()
        screen = .menu
    }

    /// Duel challenges (PVP.md): from level `CHALLENGE_LEVEL` on, once a level's fight is on, the server may
    /// offer you to another player who is playing too, with the message "X is challenging you to a duel".
    /// One a level at most. After a yes the level goes on until the other player agrees; then the online duel
    /// takes its place, and the level waits as it was. Runs every frame, whatever is on screen.
    func stepChallenge() {
        let inLevel = challengesOn && !inactive && pvp.configured && level + 1 >= GameView.CHALLENGE_LEVEL
            && screen == .battle && pvpDuel == nil && daily == nil
        if inLevel {
            let fighting = battle.started && !battle.over && !battle.playerDown
            if pvp.challenge?.accepted == true {
                // Waiting for the other player, also over the victory card and into the next level.
            } else if !fighting {
                pvp.retract()
            } else if challengedAtLevel == level {
                if pvp.challenge == nil { pvp.leaveLadder() }
            } else if dialog == nil && !naming {
                pvp.offer()
            }
        } else if pvpDuel == nil {
            pvp.leaveLadder()
        }
        guard inLevel, let asked = pvp.challenge, !asked.accepted else {
            if dialog == .challenge { dialog = nil }
            return
        }
        if (dialog == nil && !naming) || (dialog == .challenge && shownChallenge != asked.id) {
            challengedAtLevel = level
            shownChallenge = asked.id
            openDialog(.challenge)
            sounds.play(.refresh, 0.9)
            haptics.longPress()
        }
    }

    /// Your answer to the challenge on screen.
    func answerChallenge(_ yes: Bool) {
        pvp.answer(yes)
        dialog = nil
    }

    /// Where notes about a challenge stand: above the wall buttons, like the hints.
    var challengeNoteY: Float { wallButtonRect(Rules.WALL_COLUMNS.lowerBound).top - 0.35 * u }

    /// After your yes: who the level is waiting for, while it goes on.
    func drawChallengeWait(_ c: Canvas) {
        guard let waited = pvp.challenge, waited.accepted, pvpDuel == nil, tutorial?.hint == nil else { return }
        let note = s("challenge_waiting_fmt", waited.name)
        let y = challengeNoteY
        let half = min(Text.measure(note, 0.3 * u), width - 2 * u) / 2 + 0.3 * u
        fill.color = withAlpha(Pal.CARD, 235)
        c.drawRoundRect(RectF(width / 2 - half, y - 0.42 * u, width / 2 + half, y + 0.22 * u), 0.32 * u, 0.32 * u, fill)
        fitLabel(c, note, width / 2, y, 0.3 * u, width - 2 * u, GOLD, .center)
    }

    /// A duel was found: the duel screen shows it, the other player's avatar on the right.
    func startPvpDuel(_ d: PvpDuel) {
        duelFromLadder = screen == .battle && pvpDuel == nil
        foundWhilePlaying = duelFromLadder
        // Time to see "Opponent found!" before it begins.
        if foundWhilePlaying {
            pvp.readyDelay = GameView.FOUND_NOTE_TIME
            sounds.play(.refresh, 0.9)
            haptics.longPress()
        }
        if pvpDuel == nil && daily == nil { ladderTutorial = tutorial }
        tutorial = nil
        pvpDuel = d
        pvpAvatar = Avatars.byId(pvp.opp?.avatar)
        dialog = nil
        screen = .battle
        lastCastAnim = nil
        enemyLastCastAnim = nil
        art.preload(battle.elements)
        art.prepareWallBreak()
        art.prepareAvatarCast(avatar, castAnim)
        prepareSprites()
        resetEffects()
    }

    /// The result card was closed: back to the PvP screen, or to the ladder level the challenge came in (the
    /// ladder's duel waits as it was).
    func finishPvpDuel() {
        pvp.leaveDuel()
        pvpDuel = nil
        // (A duel of the day that waits has no lesson, and the ladder's stays put aside.)
        if daily == nil {
            tutorial = ladderTutorial
            ladderTutorial = nil
        }
        dialog = nil
        if duelFromLadder {
            pvp.close() // the level offers itself again with a new connection
            screen = .battle
        } else {
            screen = .pvp
        }
        duelFromLadder = false
        foundWhilePlaying = false
        pvp.readyDelay = 0
        lastCastAnim = nil
        enemyLastCastAnim = nil
        if battle.opponent.walls { art.prepareWallBreak() }
        prepareSprites()
        resetEffects()
    }

    /// Invite friends: the phone's share sheet with a line about the game.
    func invite() {
        share?(s("pvp_invite_text", s("app_name"), GameView.STORE_LINK).trimmingCharacters(in: .whitespaces))
    }

    /// Your tap in the duel: online it goes to the server, which applies it for both players (it shows
    /// once it comes back); in the ladder it goes straight into the duel. True if it was taken.
    func act(_ input: PvpInput) -> Bool {
        if pvpDuel != nil { return pvp.tap(input) }
        switch input {
        case let .cast(row, col): return battle.tryCast(row, col)
        case .cancel: return battle.cancelCast(.player)
        case let .wall(column): return battle.tryCastWall(column)
        case .refresh: return battle.tryRefreshAll()
        case .surrender: return false
        }
    }

    /// Runs the online duel's copy at 60 ticks a second as far as the server's heartbeats allow. It keeps
    /// a few ticks behind the newest one, so unevenly arriving packets still give smooth motion; it
    /// speeds up when it falls behind and jumps after a long hitch. Once a second of ticks it sends a checksum.
    func stepOnline(_ d: PvpDuel, _ dt: Float) {
        let behind = d.behind
        let rate: Float = behind > 40 ? 3 : behind > 12 ? 1.5 : behind < 3 ? 0.85 : 1
        tickBudget += dt * Float(Pvp.TICK_RATE) * rate
        let n = behind > 4 * Pvp.TICK_RATE ? behind - 6 : min(Int(tickBudget), behind)
        tickBudget = (tickBudget - Float(n)).clamped(0, 2)
        if n > 0 {
            d.advance(n)
            pvp.sendChecksums(d)
        }
    }

    /// The PvP screen's buttons: back to the menu, Play, Cancel (the search) and Invite friends.
    func onPvpTap(_ x: Float, _ y: Float) {
        switch menuButtons.first(where: { $0.value.contains(x, y) })?.key {
        case "back": leavePvp()
        case "play": pvp.play()
        case "search_cancel": pvp.cancel()
        case "invite": invite()
        default: return
        }
        haptics.key()
        sounds.play(.uiMenu, GameView.MENU_CLICK_VOLUME)
    }

    // ================================================================ drawing

    func leagueName(_ league: Int) -> String {
        let names = str.array("league_names")
        return names.isEmpty ? "" : names[league.clamped(0, GameView.LEAGUE_ICONS.count - 1)]
    }

    func leagueIcon(_ league: Int) -> String { GameView.LEAGUE_ICONS[league.clamped(0, GameView.LEAGUE_ICONS.count - 1)] }

    func leagueColor(_ league: Int) -> ARGB { GameView.LEAGUE_COLORS[league.clamped(0, GameView.LEAGUE_COLORS.count - 1)] }

    /// The time left in an online duel ("4:59"), your casts in the duel of the day, or the level in the ladder.
    func panelTag() -> String {
        if pvpDuel != nil { return GameView.clock(Int(battle.timeLeft.rounded(.up))) }
        return daily != nil ? casts(battle.playerCasts) : s("level_fmt", level + 1)
    }

    /// An arc of `stroke`'s colour and width on the oval `r`, from `start` degrees (clockwise from
    /// three o'clock) over `sweep` degrees.
    private func drawArc(_ c: Canvas, _ r: RectF, _ start: Float, _ sweep: Float) {
        let steps = max(2, Int(sweep / 8))
        var last: (Float, Float)?
        for i in 0...steps {
            let a = (start + sweep * Float(i) / Float(steps)) * Float.pi / 180
            let p = (r.centerX + cos(a) * r.width / 2, r.centerY + sin(a) * r.height / 2)
            if let last { c.drawLine(last.0, last.1, p.0, p.1, stroke) }
            last = p
        }
    }

    /// The PvP screen: your league crest (glowing in its colour), league and rating, your wins, losses and
    /// draws, and how far the next league is; at the bottom Play with how many opponents are online, or
    /// the search with Cancel, or (nobody else here) the message and Invite friends, or the connection state.
    func drawPvpScreen(_ c: Canvas) {
        menuButtons.removeAll(keepingCapacity: true)
        let cx = width / 2
        let top = safeTop

        // Back to the menu, top left.
        let back = RectF(0.35 * u, top + 0.35 * u, 0.35 * u + 2.3 * u, top + 0.35 * u + 0.75 * u)
        fill.color = withAlpha(Pal.CARD, 220)
        c.drawRoundRect(back, back.height / 2, back.height / 2, fill)
        stroke.color = Pal.PANEL_EDGE
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(back, back.height / 2, back.height / 2, stroke)
        stroke.color = Pal.TEXT
        stroke.strokeWidth = 0.06 * u
        let ax = back.left + 0.42 * u
        let ay = back.centerY
        c.drawLine(ax + 0.12 * u, ay - 0.18 * u, ax - 0.06 * u, ay, stroke)
        c.drawLine(ax - 0.06 * u, ay, ax + 0.12 * u, ay + 0.18 * u, stroke)
        label(c, s("menu"), back.left + 0.7 * u, ay + 0.11 * u, 0.32 * u, Pal.TEXT, .left)
        menuButtons["back"] = back.insetBy(-0.2 * u, -0.2 * u)

        let bottom = height - safeBottom
        let bw = min(width - 1.8 * u, 6.6 * u)
        let buttonTop = bottom - 3.3 * u
        // The crest and the texts under it fill the room above the buttons.
        let roomTop = top + 1.4 * u
        let roomBottom = buttonTop - 1.9 * u
        label(c, s("pvp_duel"), cx, roomTop + 0.4 * u, 0.8 * u, GOLD, .center)

        let me = pvp.me
        let rating = me?.rating ?? max(pvp.savedRating, 0)
        let league = Pvp.league(rating)
        let color = leagueColor(league)
        let textsH = 3.6 * u
        let iconSize = max(min(min(5 * u, width * 0.55), roomBottom - roomTop - 1.1 * u - textsH), 2 * u)
        let iconTop = roomTop + 1.0 * u + (roomBottom - roomTop - 1.0 * u - textsH - iconSize) / 2
        let iconCy = iconTop + iconSize / 2 + sin(clock * 1.6) * 0.06 * u
        let halo = iconSize * (0.62 + 0.04 * sin(clock * 2.2))
        fill.shader = RadialShader(cx: cx, cy: iconCy, radius: halo, inner: withAlpha(color, 90), outer: withAlpha(color, 0))
        c.drawCircle(cx, iconCy, halo, fill)
        fill.shader = nil
        c.drawBitmap(art.image(leagueIcon(league)), nil, RectF(cx - iconSize / 2, iconCy - iconSize / 2, cx + iconSize / 2, iconCy + iconSize / 2), bitmapPaint)

        var y = iconTop + iconSize + 0.75 * u
        label(c, leagueName(league), cx, y, 0.52 * u, mix(color, WHITE, 0.25), .center)
        y += 1.15 * u
        label(c, "\(rating)", cx, y, 0.9 * u, Pal.TEXT, .center)
        y += 0.5 * u
        label(c, s("pvp_rating"), cx, y, 0.3 * u, Pal.TEXT_DIM, .center)
        y += 0.6 * u
        if let me { label(c, s("pvp_record_fmt", me.wins, me.losses, me.draws), cx, y, 0.3 * u, Pal.TEXT_DIM, .center) }
        // How far the next league is: a bar from this league's floor to the next one's.
        y += 0.45 * u
        let barW = min(bw, 5 * u)
        let bar = RectF(cx - barW / 2, y, cx + barW / 2, y + 0.16 * u)
        if league < Pvp.LEAGUE_FLOORS.count - 1 {
            let floor = Pvp.LEAGUE_FLOORS[league]
            let next = Pvp.LEAGUE_FLOORS[league + 1]
            let k = (Float(rating - floor) / Float(next - floor)).clamped(0, 1)
            fill.color = Pal.HP_BACK
            c.drawRoundRect(bar, bar.height / 2, bar.height / 2, fill)
            if k > 0 {
                fill.color = color
                c.drawRoundRect(RectF(bar.left, bar.top, bar.left + bar.width * k, bar.bottom), bar.height / 2, bar.height / 2, fill)
            }
            label(c, s("pvp_next_fmt", leagueName(league + 1), next), cx, bar.bottom + 0.42 * u, 0.27 * u, Pal.TEXT_DIM, .center)
        } else {
            label(c, s("pvp_top_league"), cx, bar.bottom + 0.2 * u, 0.3 * u, color, .center)
        }

        // The bottom: Play, the search, the message with Invite friends, or the connection.
        let button = RectF(cx - bw / 2, buttonTop, cx + bw / 2, buttonTop + 1.25 * u)
        let pulse = 0.6 + 0.4 * sin(clock * 4)
        if pvp.updateNeeded {
            for (i, line) in wrap(s("pvp_update"), 0.34 * u, bw).enumerated() {
                label(c, line, cx, button.top + 0.4 * u + Float(i) * 0.48 * u, 0.34 * u, Pal.TEXT, .center)
            }
        } else if !pvp.connected || pvp.others < 0 {
            for (i, line) in wrap(s(pvp.failing ? "pvp_offline" : "pvp_connecting"), 0.34 * u, bw).enumerated() {
                label(c, line, cx, button.centerY + Float(i) * 0.48 * u, 0.34 * u, Pal.TEXT_DIM, .center, pulse)
            }
        } else if pvp.stage == .searching {
            // A turning arc and the time searched, then Cancel.
            let secs = Int(CACurrentMediaTime() - pvp.searchSince)
            let ty = button.top - 0.75 * u
            label(c, s("pvp_searching") + String(format: "  %d:%02d", secs / 60, secs % 60), cx, ty, 0.36 * u, Pal.TEXT, .center)
            let r = 0.32 * u
            stroke.color = color
            stroke.strokeWidth = 0.07 * u
            drawArc(c, RectF(cx - r, ty - 1.25 * u - r, cx + r, ty - 1.25 * u + r), (clock * 300).truncatingRemainder(dividingBy: 360), 260)
            drawButton(c, button, s("cancel"), nil, primary: false, small: false)
            menuButtons["search_cancel"] = button
        } else if pvp.others == 0 {
            // Nobody else is here: the message, and Invite friends instead of Play.
            let lines = wrap(s("pvp_alone"), 0.33 * u, bw)
            for (i, line) in lines.enumerated() {
                label(c, line, cx, button.top - 0.35 * u - Float(lines.count - 1 - i) * 0.46 * u, 0.33 * u, Pal.TEXT, .center)
            }
            drawButton(c, button, s("pvp_invite"), nil, primary: true, small: false)
            menuButtons["invite"] = button
        } else {
            drawButton(c, button, s("pvp_play"), nil, primary: true, small: false, titleSize: 0.56 * u)
            menuButtons["play"] = button
            label(c, s("pvp_online_fmt", pvp.others), cx, button.bottom + 0.55 * u, 0.3 * u, Pal.TEXT_DIM, .center)
        }
        if let dialog { drawDialog(c, dialog) }
    }

    /// Over an online duel: the result card once it's over; before that, a band across the field while
    /// the duel waits (for the other player to load or come back, or for this phone to reconnect).
    func drawPvpOverlay(_ c: Canvas) {
        let r = pvp.result
        if let r, pvpResultT > 0 {
            drawPvpResult(c, r)
            return
        }
        let away = pvp.opponentAwayLeft
        let note: String
        if r != nil || battle.over {
            return
        } else if pvp.reconnecting {
            note = s("pvp_reconnecting")
        } else if away >= 0 {
            note = s("pvp_opponent_away_fmt", away)
        } else if !pvp.started {
            note = s(foundWhilePlaying ? "pvp_found" : "pvp_waiting")
        } else {
            return
        }
        let cy = fieldTop + 2.5 * fu
        fill.color = withAlpha(BLACK, 170)
        c.drawRect(0, cy - 0.65 * u, width, cy + 0.65 * u, fill)
        label(c, note, width / 2, cy + 0.14 * u, 0.4 * u, Pal.TEXT, .center, 0.7 + 0.3 * sin(clock * 4))
    }

    /// An online duel's result: your league crest, Victory / Defeated / Draw / "Duel called off", why it
    /// ended, and your rating counting from before to after (with a note when your league changed). A
    /// win pops in over a sunburst with confetti. A tap goes back to the PvP screen (or your ladder level).
    private func drawPvpResult(_ c: Canvas, _ r: PvpSession.Result) {
        let t = pvpResultT
        let k = smooth01(t / GameView.PVP_CARD_FADE)
        fill.color = withAlpha(BLACK, Int(150 * k))
        c.drawRect(0, 0, width, height, fill)
        let won = r.outcome == "win"
        let title: String
        let titleColor: ARGB
        switch r.outcome {
        case "win": (title, titleColor) = (s("victory"), GOLD)
        case "loss": (title, titleColor) = (s("defeated"), Pal.ENEMY_HP)
        case "draw": (title, titleColor) = (s("pvp_draw"), Pal.TEXT)
        case "void": (title, titleColor) = (s("pvp_void"), Pal.TEXT_DIM)
        default: (title, titleColor) = (s("pvp_over"), Pal.TEXT)
        }
        let other = pvp.opp?.name ?? ""
        let why: String
        if r.outcome == "void" {
            why = s("pvp_why_void")
        } else if r.outcome == "gone" {
            why = s("pvp_why_you_left")
        } else if r.reason == "time" {
            why = s(r.outcome == "draw" ? "pvp_why_time_draw" : "pvp_why_time")
        } else if r.reason == "stalemate" {
            why = s("pvp_why_stalemate")
        } else if r.reason == "surrender" {
            why = won ? s("pvp_why_gave_up_fmt", other) : s("pvp_why_you_gave_up")
        } else if r.reason == "disconnect" {
            why = won ? s("pvp_why_left_fmt", other) : s("pvp_why_you_left")
        } else {
            why = s(won ? "beaten_fmt" : "wins_fmt", other)
        }
        let leagueAfter = Pvp.league(r.after)
        let leagueBefore = Pvp.league(r.before)
        let accent = leagueColor(leagueAfter)
        let cx = width / 2
        let cy = fieldTop + 2.5 * fu
        let icon = 2.1 * u
        let card = RectF(left + 0.6 * u, cy - 3.3 * u, right - 0.6 * u, cy + 2.9 * u)
        if won { drawSunburst(c, cx, card.centerY, k, accent) }
        c.save()
        if won {
            let pop = t < GameView.POP_TIME ? 0.7 + 0.3 * backOut(t / GameView.POP_TIME) : 1
            c.scale(pop, pop, cx, card.centerY)
        }
        fill.color = withAlpha(Pal.CARD, Int(240 * k))
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, fill)
        stroke.color = withAlpha(won ? mix(GOLD, WHITE, 0.25 + 0.25 * sin(clock * 3)) : GOLD, Int(200 * k))
        stroke.strokeWidth = 0.05 * u
        c.drawRoundRect(card, 0.35 * u, 0.35 * u, stroke)

        let iconTop = card.top + 0.3 * u
        bitmapPaint.alpha = Int(255 * k)
        c.drawBitmap(art.image(leagueIcon(leagueAfter)), nil, RectF(cx - icon / 2, iconTop, cx + icon / 2, iconTop + icon), bitmapPaint)
        bitmapPaint.alpha = 255
        var y = iconTop + icon + 0.85 * u
        let titleSize = won ? 0.8 * u * (1 + 0.04 * sin(clock * 3.2)) : 0.8 * u
        label(c, title, cx, y, titleSize, titleColor, .center, k)
        if won { drawTwinkles(c, cx, y - 0.25 * u, card.width * 0.42, 0.55 * u, k, accent) }
        y += 0.65 * u
        let room = card.width - 0.6 * u
        let whySize = 0.34 * u * min(1, room / max(1, Text.measure(why, 0.34 * u)))
        label(c, why, cx, y, whySize, Pal.TEXT, .center, k)
        y += 0.75 * u
        // The rating counts up (or down) from before to after.
        let count = smooth01((t - GameView.PVP_CARD_FADE) / 1.2)
        let shown = Int(Float(r.before) + Float(r.after - r.before) * count)
        let delta = r.after - r.before
        let deltaText = delta > 0 ? " (+\(delta))" : delta < 0 ? " (\(delta))" : ""
        let ratingColor = delta > 0 ? GOLD : delta < 0 ? Pal.ENEMY_HP : Pal.TEXT_DIM
        label(c, s("pvp_rating_fmt", r.before, shown) + deltaText, cx, y, 0.38 * u, ratingColor, .center, k)
        if leagueAfter != leagueBefore {
            y += 0.6 * u
            let up = leagueAfter > leagueBefore
            let note = s(up ? "pvp_promoted_fmt" : "pvp_demoted_fmt", leagueName(leagueAfter))
            label(c, note, cx, y, 0.36 * u, up ? mix(accent, WHITE, 0.3) : Pal.TEXT_DIM, .center, k * count)
        }
        if t > GameView.PVP_CARD_FADE + GameView.TAP_DELAY {
            label(c, s("tap_continue"), cx, card.bottom - 0.35 * u, 0.3 * u, Pal.TEXT_DIM, .center, k * (0.6 + 0.4 * sin(clock * 4)))
        }
        c.restore()
        if won {
            drawConfetti(c, card, t, accent, 0)
            drawConfetti(c, card, t - 0.9, accent, 1)
        }
    }

    /// Under the other player's HP bar in an online duel: what they are casting (its button in its glyph
    /// ring, with the lane or the field column), and on the right their league crest and rating.
    func drawPvpOpponentInfo(_ c: Canvas, _ x: Float, _ w: Float, _ top: Float) {
        let chip = 0.74 * u
        let e = battle.enemy
        if let move = e.castMove, !battle.over {
            let col: ARGB
            let img: Bitmap
            var tag: String?
            switch move {
            case let .spell(shot):
                col = art.color(shot.element)
                img = art.button(shot.element)
                tag = "\(shot.lane + 1)"
            case let .wall(column):
                col = GameView.WALL_COLOR
                img = art.wallButton()
                tag = "↓\(column + 1)"
            case .refreshAll:
                col = GameView.REFRESH_COLOR
                img = art.refreshButton()
            }
            let r = RectF(x, top, x + chip, top + chip)
            art.drawCastRing(c, ringStyle[Side.enemy.rawValue], r.centerX, r.centerY, chip * GameView.CAST_RING_SIZE, col, e.castProgress, clock)
            c.drawBitmap(img, nil, r, bitmapPaint)
            stroke.strokeWidth = 0.06 * u
            stroke.color = col
            c.drawRoundRect(r, 0.14 * u, 0.14 * u, stroke)
            if let tag { label(c, tag, r.right - 0.1 * u, r.bottom - 0.08 * u, 0.26 * u, WHITE, .right) }
        }
        guard let o = pvp.opp else { return }
        let icon = 0.85 * u
        let cy = top + chip / 2
        let rating = "\(o.rating)"
        let tw = Text.measure(rating, 0.34 * u)
        label(c, rating, x + w, cy + 0.12 * u, 0.34 * u, Pal.TEXT, .right)
        let ix = x + w - tw - 0.1 * u - icon
        c.drawBitmap(art.image(leagueIcon(o.league)), nil, RectF(ix, cy - icon / 2, ix + icon, cy + icon / 2), bitmapPaint)
    }

    /// Where the other player's avatar is drawn in an online duel, standing on `enemyFoot` centred on `x`.
    func opponentFrame(_ x: Float) -> RectF {
        let img = art.avatarIdle(pvpAvatar)
        let h = enemyH * GameView.PVP_OPPONENT_SCALE * pvpAvatar.scale
        let w = h * Float(img.width) / Float(img.height)
        return RectF(x - w / 2, enemyFoot - h, x + w / 2, enemyFoot)
    }

    /// The other player in an online duel: their own avatar, mirrored to face you, with its idle loop,
    /// one of its casts while they cast (it ends with the throw as the shot leaves), white hit flashes,
    /// and its collapse when you win.
    func drawOpponentAvatar(_ c: Canvas) {
        let a = pvpAvatar
        let e = battle.enemy
        let lost = battle.winner == .player
        let defeat = lost ? art.sheetIfReady(a.defeatRes) : nil
        let fade = lost ? smooth01(endTimer / 0.8) : 0
        let k = defeat == nil ? fade : 0
        let x = enemyX + sin(clock * 55) * shake[1] * 0.08 * u
        let frame = opponentFrame(x)
        c.save()
        c.scale(-1, 1, frame.centerX, 0) // facing left, towards you
        if k > 0 { c.rotate(-GameView.DEFEAT_TILT * k, frame.centerX, frame.bottom) }
        let castSheet = e.isCasting && !battle.over ? art.sheetIfReady(a.castRes[0]) : nil
        let clipT = castSheet != nil ? castClipT(e, e.shortestCastTime) : 0
        drawAvatarShade(c, frame, 1 - 0.6 * fade)
        avatarPaint.alpha = Int(255 * (1 - 0.6 * k))
        avatarPaint.colorFilter = flash[1] > 0.01 ? .srcAtop(withAlpha(WHITE, Int(170 * flash[1]))) : .none
        if let defeat {
            drawClip(c, defeat, endTimer / GameView.DEFEAT_ANIM_TIME, frame, avatarPaint)
            enemyLastCastAnim = nil
        } else if let anim = clipT > 0 ? castSheet : nil {
            enemyLastCastFrame = drawClip(c, anim, clipT, frame, avatarPaint)
            fadeIdleOver(c, clipT, a.idleAnimRes, art.avatarIdle(a), frame)
            enemyLastCastAnim = anim
            enemyCastEndedAt = -1
        } else {
            drawIdle(c, a.idleAnimRes, art.avatarIdle(a), frame, avatarPaint)
            // After the cast (or a cancel) its last pose fades into the idle one.
            if let last = enemyLastCastAnim {
                if enemyCastEndedAt < 0 { enemyCastEndedAt = clock }
                let r = (clock - enemyCastEndedAt) / GameView.AVATAR_SETTLE_TIME
                if r >= 1 || battle.over {
                    enemyLastCastAnim = nil
                } else {
                    let base = avatarPaint.alpha
                    avatarPaint.alpha = Int(Float(base) * (1 - smooth01(r)))
                    last.draw(c, enemyLastCastFrame, frame, avatarPaint)
                    avatarPaint.alpha = base
                }
            }
        }
        avatarPaint.colorFilter = .none
        avatarPaint.alpha = 255
        c.restore()
    }

    /// Online, the spell you tapped glows while your tap travels to the server and back.
    func drawPendingTap(_ c: Canvas) {
        guard pvpDuel != nil, case let .cast(row, col)? = pvp.pending else { return }
        let x0 = gridLeft + Float(col) * (tile + tileGap)
        let y0 = gridTop + Float(row) * (tile + tileGap)
        let r = RectF(x0, y0, x0 + tile, y0 + tile).insetBy(-0.04 * u, -0.04 * u)
        stroke.color = withAlpha(GOLD, Int(190 + 65 * sin(clock * 18)))
        stroke.strokeWidth = 0.08 * u
        c.drawRoundRect(r, 0.22 * u, 0.22 * u, stroke)
    }
}
