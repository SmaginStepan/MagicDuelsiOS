import DuelEngine
import Foundation

/// The duel of the day: its tries, its row in the menu, its card and the reminder; and the cleared field with its
/// counter (Android's ui/GameView.kt).
extension GameView {
    /// A try at the duel of the day (`duel`, the one of `day`).
    final class DailyTry {
        let day: Int64
        let duel: DailyDuel
        /// The date it began on: with that day it ends (`endOldTry`).
        let began = GameView.epochDay()
        let battle: Battle
        /// Once it's won: how, and the essence it brought (0 if today's was already given).
        var result: DailyResult?
        var reward = 0

        init(_ day: Int64, _ duel: DailyDuel) {
            self.day = day
            self.duel = duel
            battle = duel.battle()
        }
    }

    /// The duel of the day opens when you reach level `DAILY_LEVEL` (and stays open, also after "Restart game").
    /// Until then nothing in the game speaks of it.
    var dailyOpen: Bool { leaderboard.bestLevel >= GameView.DAILY_LEVEL }

    /// You want to be reminded and the phone allows it.
    var remind: Bool { remindWanted && Reminder.shared.allowed }

    func today() -> Int64 { GameView.epochDay() + dayShift }

    /// A name such as "Grumm, the Giant" in the chosen language.
    func dailyName(_ m: DailyMage) -> String { str.array("daily_names")[DailyMage.allCases.firstIndex(of: m)!] }

    /// Shows the duel of the day's card once on its own: when a player reaches level `DAILY_LEVEL`, before that
    /// level's duel begins, or in the menu for a player from before it existed.
    func stepDailyIntro() {
        if dailyIntroSeen || !dailyOpen || dialog != nil || naming || pvpDuel != nil || daily != nil { return }
        let betweenLevels = screen == .battle && level > 0 && !battle.started
        if screen != .menu && !betweenLevels { return }
        dailyIntroSeen = true
        dailyIntro = true
        save()
        openDialog(.day)
    }

    /// A reminder was tapped.
    func openDaily() {
        endOldTry()
        // Not over something that waits for an answer, or in the middle of another duel than the ladder's.
        if !dailyOpen || pvpDuel != nil || (daily != nil && screen != .menu) || naming || dialog == .daily || dialog == .revive { return }
        if screen == .pvp { leavePvp() }
        screen = .menu
        showDay()
    }

    /// Opens the duel of the day's card; if you've won it already, your place on today's board is looked up for it.
    func showDay() {
        dailyIntroSeen = true
        openDialog(.day)
        if dailies.best(today()) != nil { dailies.open(today(), displayName) }
    }

    /// A try that waits in the menu ends with its day: then there is another duel.
    func endOldTry() {
        guard let t = daily else { return }
        if screen == .menu && dialog == nil && t.began != GameView.epochDay() { leaveDaily() }
    }

    /// Back from the menu into the try that waits there.
    func resumeDaily() {
        dialog = nil
        screen = .battle
    }

    /// A try at today's duel begins (a second one brings no more essence, but maybe a better result). It takes the
    /// place of one that waits.
    func startDaily() {
        let day = today()
        // The ladder's duel, or a try that was on and that this one replaces, counts as lost.
        forfeitBotDuels()
        // After a lost try today the next one is a revive.
        if dailyLostDay == day && !payRevive() { return }
        dailyLostDay = Economy.NEVER
        save()
        if daily == nil { ladderTutorial = tutorial }
        dailyIntro = false
        daily = DailyTry(day, dailies.duel(day))
        tutorial = nil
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

    /// Today's duel is won: your result counts at once, and the first win of the day brings its essence.
    func dailyWon(_ t: DailyTry) {
        let b = t.battle
        let result = DailyResult(max(1, b.playerCasts), Int(b.time - b.introTime))
        t.result = result
        dailies.won(t.day, result, displayName)
        t.reward = economy.wonDuel(t.day)
        save()
    }

    /// The try at the duel of the day ends, won or not: the menu, and the ladder's duel is back as it was.
    func leaveDaily() {
        let reward = daily?.reward ?? 0
        daily = nil
        tutorial = ladderTutorial
        ladderTutorial = nil
        dialog = nil
        screen = .menu
        lastCastAnim = nil
        enemyLastCastAnim = nil
        if battle.opponent.walls { art.prepareWallBreak() }
        prepareSprites()
        resetEffects()
        if reward > 0 {
            essencePulse = 1
            sounds.play(.freeze, 0.8)
        }
    }

    /// "Remind me" (on the card or in Options): on, asking the phone's leave if it's needed, or off again.
    func toggleRemind() {
        if remind {
            remindWanted = false
        } else {
            remindWanted = true
            if !Reminder.shared.allowed { Reminder.shared.ask() }
        }
        save()
    }

    /// Today's board, from the duel of the day's card (closing it goes back there). It asks for a name like
    /// `openLeaderboard`.
    func openDayBoard() {
        if nameIsRandom {
            editName(forLeaderboard: true) { [weak self] in self?.showDayBoard() }
        } else {
            showDayBoard()
        }
    }

    private func showDayBoard() {
        dayBoard = true
        openDialog(.leaderboard)
        dailies.open(today(), displayName)
    }

    /// "7 h 42 min" or "42 min": how long today's duel is still on.
    private func untilNextDaily() -> String {
        let now = Date()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let minutes = Int(midnight.timeIntervalSince(now) / 60) + 1
        return minutes >= 60 ? s("hours_fmt", minutes / 60, minutes % 60) : s("minutes_fmt", minutes)
    }

    func casts(_ n: Int) -> String { str.plural("casts", n) }

    func text(of r: DailyResult) -> String { casts(r.casts) + " · " + GameView.clock(r.seconds) }

    static func clock(_ seconds: Int) -> String { String(format: "%d:%02d", seconds / 60, seconds % 60) }

    // ================================================================ the menu's row and the card

    /// The menu's row for the duel of the day: its opponent with their picture and what winning brings, or once
    /// you've won it your result and when the next one comes. While a try waits, it says how far that one is.
    func drawDayRow(_ c: Canvas, _ r: RectF) {
        let waiting = daily
        let day = waiting?.day ?? today()
        let mage = DailyCalendar.mage(day)
        let a = DailyAvatars.of(mage)
        let due = economy.duelRewardDue(day)
        let lit = due || waiting != nil
        let sub: String
        if let waiting {
            sub = s("day_waits_fmt", casts(waiting.battle.playerCasts))
        } else if let best = dailies.best(day) {
            sub = text(of: best) + " · " + s("day_next_fmt", untilNextDaily())
        } else {
            sub = dailyName(mage)
        }
        let rr = 0.25 * u
        fill.color = lit ? mix(Pal.CARD, a.glow, 0.16) : Pal.CARD
        c.drawRoundRect(r, rr, rr, fill)
        stroke.color = lit ? mix(Pal.PANEL_EDGE, a.glow, 0.55 + 0.35 * sin(clock * 3)) : Pal.PANEL_EDGE
        stroke.strokeWidth = (lit ? 0.05 : 0.035) * u
        c.drawRoundRect(r, rr, rr, stroke)
        // The opponent's head and shoulders, looking out of the row's left end.
        let img = art.image(a.idleRes)
        let head = DailyAvatars.head(mage)
        let side = (Float(img.height) * GameView.HEAD_SHARE).rounded(.down)
        let from = (head.x * Float(img.width) - side / 2).rounded(.down).clamped(0, max(0, Float(img.width) - side))
        let top = max(0, (head.y * Float(img.height) - side * 0.45).rounded(.down))
        c.drawBitmap(img, RectF(from, top, from + side, top + side),
                     RectF(r.left + 0.08 * u, r.top + 0.08 * u, r.left + 1.17 * u, r.top + 1.17 * u), bitmapPaint)
        let x0 = r.left + 1.4 * u
        let x1 = r.right - (due ? 1.25 * u : 0.3 * u)
        fitLabel(c, s("day_title"), (x0 + x1) / 2, r.centerY - 0.04 * u, 0.38 * u, x1 - x0, Pal.TEXT, .center)
        fitLabel(c, sub, (x0 + x1) / 2, r.centerY + 0.34 * u, 0.26 * u, x1 - x0, Pal.TEXT_DIM, .center)
        if due {
            drawAmount(c, "+\(Economy.DUEL_REWARD)", r.right - 0.25 * u, r.centerY + 0.14 * u, 0.4 * u, GOLD, .right,
                       glow: 0.5 + 0.5 * sin(clock * 3))
        }
    }

    /// The duel of the day's card: whose day it is, their picture and the field the duel starts with, what the first
    /// win brings, the master's result to beat and yours, then Fight (or, while a try waits, Start over and
    /// Continue), today's leaderboard and "Remind me".
    func drawDay(_ c: Canvas) {
        let day = today()
        let duel = dailies.duel(day)
        let a = DailyAvatars.of(duel.mage)
        let best = dailies.best(day)
        let due = economy.duelRewardDue(day)
        let w = min(width - 1 * u, 7.8 * u)
        let pad = 0.35 * u
        let inner = w - 2 * pad
        let picH = 3.3 * u
        let about = wrap(str.array("daily_abouts")[DailyMage.allCases.firstIndex(of: duel.mage)!], 0.28 * u, inner)
        let intro = dailyIntro ? wrap(s("day_intro"), 0.28 * u, inner) : []
        let lineH = 0.5 * u
        let introH = intro.isEmpty ? 0.42 * u : Float(intro.count) * 0.38 * u + 0.12 * u
        var h = 1.15 * u + introH + picH + 0.72 * u + Float(about.count) * 0.38 * u + 0.2 * u
        h += 3 * lineH + 0.25 * u + 1.05 * u + 0.2 * u + 0.75 * u + pad
        let card = drawCard(c, w, h, s("day_title"))
        let cx = card.centerX
        let x0 = card.left + pad
        let x1 = card.right - pad
        var y = card.top + 1.15 * u
        if intro.isEmpty {
            label(c, dayDate(day), cx, y + 0.2 * u, 0.28 * u, Pal.TEXT_DIM, .center)
        } else {
            for (i, line) in intro.enumerated() { label(c, line, cx, y + 0.24 * u + Float(i) * 0.38 * u, 0.28 * u, Pal.TEXT, .center) }
        }
        y += introH

        // The opponent on the left in their own light, the starting field on the right.
        let pic = RectF(x0, y, x1 - picH - 0.2 * u, y + picH)
        fill.color = withAlpha(BLACK, 90)
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, fill)
        fill.shader = RadialShader(cx: pic.centerX, cy: pic.top + picH * 0.5, radius: picH * 0.65,
                                   inner: withAlpha(a.glow, 100), outer: withAlpha(a.glow, 0))
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, fill)
        fill.shader = nil
        let image = best != nil ? a.defeatedRes : a.idleRes
        let src = art.opaqueBounds(image)
        let room = pic.insetBy(0.12 * u, 0.12 * u)
        // Beaten, they kneel as small as they do in the duel.
        let full = room.height / art.opaqueBounds(a.idleRes).height
        let k = min(full, room.width / src.width)
        let pw = src.width * k
        c.drawBitmap(art.image(image), src, RectF(room.centerX - pw / 2, room.bottom - src.height * k, room.centerX + pw / 2, room.bottom), bitmapPaint)
        stroke.color = withAlpha(a.glow, 140)
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(pic, 0.25 * u, 0.25 * u, stroke)
        drawSmallField(c, dayField(day, duel), RectF(x1 - picH, y, x1, y + picH))
        y += picH

        fitLabel(c, dailyName(duel.mage), cx, y + 0.55 * u, 0.42 * u, inner, mix(a.glow, WHITE, 0.45), .center)
        y += 0.72 * u
        for (i, line) in about.enumerated() { label(c, line, cx, y + 0.24 * u + Float(i) * 0.38 * u, 0.28 * u, Pal.TEXT_DIM, .center) }
        y += Float(about.count) * 0.38 * u + 0.2 * u

        let lx = x0 + 0.15 * u
        let rx = x1 - 0.15 * u
        let half = (rx - lx) * 0.5
        fitLabel(c, s("day_reward"), lx, y + 0.35 * u, 0.3 * u, half * 1.4, Pal.TEXT, .left)
        if due {
            drawAmount(c, "+\(Economy.DUEL_REWARD)", rx, y + 0.35 * u, 0.34 * u, GOLD, .right, glow: 0.5 + 0.5 * sin(clock * 4))
        } else {
            // Already collected: a green tick.
            stroke.color = Pal.PLAYER_HP
            stroke.strokeWidth = 0.07 * u
            path.reset(); path.moveTo(rx - 0.42 * u, y + 0.24 * u); path.lineTo(rx - 0.28 * u, y + 0.38 * u); path.lineTo(rx, y + 0.08 * u)
            c.drawPath(path, stroke)
        }
        y += lineH
        label(c, s("day_master"), lx, y + 0.35 * u, 0.3 * u, Pal.TEXT, .left)
        label(c, casts(duel.par), rx, y + 0.35 * u, 0.3 * u, Pal.TEXT, .right)
        y += lineH
        label(c, s("day_yours"), lx, y + 0.35 * u, 0.3 * u, Pal.TEXT, .left)
        let yours: String
        if let best {
            yours = dailies.place > 0 ? s("day_place_fmt", text(of: best), dailies.place) : text(of: best)
        } else {
            yours = "—"
        }
        fitLabel(c, yours, rx, y + 0.35 * u, 0.3 * u, half * 1.35, best != nil ? GOLD : Pal.TEXT_DIM, .right)
        y += lineH + 0.25 * u

        var fight = RectF(x0, y, x1, y + 1.05 * u)
        if let waiting = daily, waiting.day == day {
            fight.right = x0 + (inner - 0.2 * u) * 0.4
            drawButton(c, fight, s("day_restart"), nil, primary: false, small: true)
            let resume = RectF(fight.right + 0.2 * u, y, x1, y + 1.05 * u)
            drawButton(c, resume, s("continue_game"), casts(waiting.battle.playerCasts), primary: true, small: false)
            dialogButtons["day_resume"] = resume
        } else {
            let next = best != nil ? s("day_next_fmt", untilNextDaily()) : nil
            drawButton(c, fight, s(best != nil ? "day_again" : "day_fight"), next, primary: best == nil, small: false)
        }
        dialogButtons["day_fight"] = fight
        y += 1.05 * u + 0.2 * u
        let gap = 0.2 * u
        let bw = (inner - 2 * gap) / 3
        let board = RectF(x0, y, x0 + bw, y + 0.75 * u)
        let bell = RectF(x0 + bw + gap, y, x0 + 2 * bw + gap, y + 0.75 * u)
        let close = RectF(x1 - bw, y, x1, y + 0.75 * u)
        drawButton(c, board, s("leaderboard"), nil, primary: false, small: true)
        drawButton(c, bell, s(remind ? "remind_is_on" : "remind_me"), nil, primary: !remind && best != nil, small: true)
        drawButton(c, close, s(dailyIntro ? "day_later" : "close"), nil, primary: false, small: true)
        dialogButtons["day_board"] = board
        dialogButtons["remind"] = bell
        dialogButtons["close"] = close
    }

    /// The day's date in the game's language, e.g. "Thursday, December 31".
    private func dayDate(_ day: Int64) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: language)
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: Date(timeIntervalSince1970: Double(day) * 86400))
    }

    /// The starting field of today's duel, for its card (its globes and walls keep their looks while it's shown).
    private func dayField(_ day: Int64, _ duel: DailyDuel) -> Board {
        if let shown = dayFieldShown, shown.day == day { return shown.field }
        let field = Board.parse(rows: duel.field)
        dayFieldShown = (day, field)
        return field
    }

    /// A small picture of `field` in `r`.
    private func drawSmallField(_ c: Canvas, _ field: Board, _ r: RectF) {
        fill.color = Pal.PANEL
        c.drawRoundRect(r, 0.25 * u, 0.25 * u, fill)
        stroke.color = Pal.PANEL_EDGE
        stroke.strokeWidth = 0.035 * u
        c.drawRoundRect(r, 0.25 * u, 0.25 * u, stroke)
        let pad = 0.12 * u
        let cell = (r.width - 2 * pad) / Float(field.cols)
        for row in 0..<field.rows {
            for col in 0..<field.cols {
                let x = r.left + pad + (Float(col) + 0.5) * cell
                let y = r.top + pad + (Float(row) + 0.5) * cell
                let g = field[row, col]
                let half = cell * (g != nil ? 0.45 : 0.47)
                let dst = RectF(x - half, y - half, x + half, y + half)
                if let g {
                    art.drawGlobe(c, g.element, dst, animFrame(g.look), g.look, bitmapPaint, false)
                } else if field.isWall(row, col) {
                    c.drawBitmap(art.wallBlock(field.wallLook(row, col), false), nil, dst, bitmapPaint)
                } else {
                    fill.color = withAlpha(WHITE, 14)
                    c.drawCircle(x, y, cell * 0.12, fill)
                }
            }
        }
    }

    // ================================================================ the cleared field

    /// The counter follows the battle: it lights up on a change, and its colour runs after the number.
    func stepClearCount(_ dt: Float) {
        let toClear = battle.globesToClear
        if toClear != clearCount {
            clearCount = toClear
            clearCountPop = 1
        }
        clearCountPop = max(0, clearCountPop - dt / GameView.CLEAR_COUNT_POP_TIME)
        if let toClear {
            let step = GameView.CLEAR_COUNT_SHADE_SPEED * dt
            clearCountShade += (Float(toClear) - clearCountShade).clamped(-step, step)
        }
    }

    /// How many more globes have to go until the field is cleared: the same plain number on both sides of the wall
    /// buttons, over the two edge columns. While there are many it stays in the background, gray and half
    /// see-through; as they get fewer it turns green, yellow and at last dark red, and solid. It lights up and pops
    /// a little whenever it changes, and glows while the lesson explains it.
    func drawClearCount(_ c: Canvas) {
        guard let n = battle.globesToClear else { return }
        let size = GameView.CLEAR_COUNT_SIZE * u * (1 + 0.3 * clearCountPop * clearCountPop)
        let explained = tutorial?.hint == WallTutorial.CLEARED
        let stops = GameView.CLEAR_COUNT_COLORS
        let first = stops[0].0
        let last = stops[stops.count - 1].0
        let shade = clearCountShade.clamped(last, first)
        let next = max(1, stops.firstIndex { shade >= $0.0 } ?? 1)
        let (from, fromColor) = stops[next - 1]
        let (to, toColor) = stops[next]
        let color = mix(fromColor, toColor, (from - shade) / (from - to))
        let near = (first - shade) / (first - last)
        let rest = GameView.CLEAR_COUNT_ALPHA + (1 - GameView.CLEAR_COUNT_ALPHA) * near
        let alpha = explained ? 0.75 + 0.25 * sin(clock * 5) : rest + (1 - rest) * clearCountPop
        let y = wallButtonRect(Rules.WALL_COLUMNS.lowerBound).centerY + 0.36 * size
        for col in [0, battle.board.cols - 1] { label(c, "\(n)", cellX(Float(col)), y, size, color, .center, alpha) }
    }

    /// The walls in `cells` have broken: a wall is magic crystal, it shatters into shards with a flash of its
    /// light, and its own sound: a heavy glass crash with an icy shatter on top.
    func shatter(_ cells: [Cell]) {
        sounds.play(.wallBreak, 1)
        sounds.play(.wallShards, 0.55)
        for cell in cells {
            let x = cellX(Float(cell.col))
            let y = cellY(Float(cell.row))
            brokenWalls.append(BrokenWall(x: x, y: y, look: battle.board.wallLook(cell.row, cell.col),
                                          mine: battle.board.wallOwner(cell.row, cell.col) == .player))
            rings.append(Ring(x: x, y: y, color: mix(GameView.WALL_COLOR, WHITE, 0.4), r0: 0.2 * fu, r1: 0.75 * fu, duration: 0.3))
        }
    }

    /// The field was cleared: a wave of light runs over it, and the last globes burst and fly at the other mage
    /// (or, if none was left, magic of every element gathered from all round the field). Walls that were left shatter.
    func spawnCleared(_ by: Side, _ damage: Int, _ globes: [Cell], _ elements: [Element], _ walls: [Cell]) {
        let victim = by.opponent
        let target = chest(victim)
        // It arrives just after the magic of the explosion that cleared the field, its damage beside that one's.
        let group = HitGroup(victim, damage, by == .player ? -1.3 * u : 1.3 * u)
        let color = by == .player ? GOLD : Pal.DAMAGE
        let cx = fieldLeft + 2.5 * fu
        let cy = fieldTop + 2.5 * fu
        rings.append(Ring(x: cx, y: cy, color: color, r0: 0.4 * fu, r1: 3.4 * fu, duration: 0.7))
        later.append(Later(0.12) { [unowned self] in rings.append(Ring(x: cx, y: cy, color: color, r0: 0.2 * fu, r1: 2.6 * fu, duration: 0.6)) })
        func fly(_ i: Int, _ x: Float, _ y: Float, _ el: Element, _ angle: Float) {
            let tx = target.x + (randomFloat() * 2 - 1) * 0.3 * u
            let ty = target.y + (randomFloat() * 2 - 1) * 0.3 * u
            // Each starts outward, so that they fan out before they meet at the mage.
            let mx = (x + tx) / 2 + cos(angle) * 2 * u
            let my = (y + ty) / 2 + sin(angle) * 2 * u
            sparks.append(Spark(x, y, mx, my, tx, ty, el, 0.4 + Float(i) * 0.03, effects.travelsAsBolt(el) ? GameView.ZAP_TIME : 0.6,
                                group, Int32.random(in: Int32.min...Int32.max)))
        }
        if globes.isEmpty {
            for i in 0..<GameView.CLEAR_SPARKS {
                let angle = 2 * Float.pi * Float(i) / Float(GameView.CLEAR_SPARKS)
                fly(i, cx + cos(angle) * 1.5 * fu, cy + sin(angle) * 1.5 * fu, battle.elements[i % battle.elements.count], angle)
            }
        }
        for (i, cell) in globes.enumerated() {
            let x = cellX(Float(cell.col))
            let y = cellY(Float(cell.row))
            effects.explode(elements[i], x, y)
            for k in 0..<3 { fly(i * 3 + k, x, y, elements[i], 2 * Float.pi * (Float(k) + randomFloat()) / 3) }
        }
        if !walls.isEmpty { shatter(walls) }
        texts.append(FloatText(text: s("field_cleared"), x: cx, y: fieldTop + 3.4 * fu, color: color, size: 0.6 * u, duration: 1.6))
        sounds.play(.launch, 0.9)
    }
}
