/// What a lesson's hand points at: the best spell to cast (`Aim.bestCast`), the best wall button
/// (`Aim.bestWall`) or Refresh all.
public enum Point: Sendable { case spell, wall, refresh }

/// Short hints that follow what the player actually does (see Tutorial.kt).
public protocol Lesson: AnyObject {
    /// The hint to show right now (a string resource name), or nil.
    var hint: String? { get }
    /// What the screen should point a hand at right now, or nil for no hand.
    var pointsAt: Point? { get }
    var done: Bool { get }
    func update(_ dt: Float)
    func onEvent(_ e: BattleEvent)
}

/// The walls lesson, on level 2 (the first duel where walls can be cast). Its duel starts from a prepared
/// field (`battle`) where no spell explodes anything until walls are up, whichever wall button is tapped:
///  1. the hand points at the best wall button;
///  2. with the walls up, it points at the spell they make so strong, and a hint explains how walls break;
///  3. its explosions clear the field (`Rules.FEW_GLOBES`), and a hint explains that and the numbers above;
///  4. the spells that come after that cast fit nothing in the new field, so the hand points at Refresh all,
///     which brings what the field needs;
///  5. the hand stays on the best spell until the dummy is beaten.
/// The player is free to do anything else meanwhile; the hand then points at the best move from there.
///
/// With `walls` false it teaches only Refresh all, in an ordinary duel (for a player who learned walls
/// before it existed, or whose walls duel ended before a refresh: its second and last chance).
public final class WallTutorial: Lesson {
    /// How long the hint about breaking walls stays at least, from the start of the cast that uses them.
    public static let HOW_THEY_BREAK_TIME: Float = 6.5
    public static let FINISH_HINT_TIME: Float = 8
    public static let TAP_WALL = "tut_walls_tap"
    public static let WATCH_WALL = "tut_walls_watch"
    public static let USE_WALL = "tut_walls_use"
    public static let HOW_THEY_BREAK = "tut_walls_break"
    /// How long the hint about the cleared field stays, unless a refresh begins sooner.
    public static let CLEARED_HINT_TIME: Float = 9
    public static let CLEARED = "tut_cleared"
    public static let TAP_REFRESH = "tut_refresh"
    public static let FINISH = "tut_refresh_done"

    public enum Step: Sendable { case tapWall, watchWall, useWall, howTheyBreak, tapRefresh, watchRefresh, finish, done }

    private let battle: Battle
    /// True for the lesson that teaches only Refresh all.
    public let refreshOnly: Bool
    public private(set) var step: Step
    private var stepTime: Float = 0
    public private(set) var refreshTaught = false
    public var refreshSeen: Bool { refreshTaught || (refreshOnly && done) }
    /// How long the hint about the cleared field still shows (over the step's own), and whether it has come.
    private var clearedTime: Float = 0
    private var clearedSeen = false
    /// True while the player could cast and the field is still, and then whether a spell explodes something.
    private var ready = false
    private var spellFits = false

    public init(_ battle: Battle, walls: Bool = true) {
        self.battle = battle
        refreshOnly = !walls
        step = walls ? .tapWall : .tapRefresh
    }

    /// Before a refresh is suggested, spells that still explode something go first.
    private var refreshNow: Bool { step == .tapRefresh && (refreshOnly || !spellFits) }

    public var hint: String? {
        if clearedTime > 0 { return WallTutorial.CLEARED }
        switch step {
        case .tapWall: return WallTutorial.TAP_WALL
        case .watchWall: return WallTutorial.WATCH_WALL
        case .useWall: return WallTutorial.USE_WALL
        case .howTheyBreak: return WallTutorial.HOW_THEY_BREAK
        case .tapRefresh: return refreshNow ? WallTutorial.TAP_REFRESH : nil
        case .watchRefresh: return WallTutorial.TAP_REFRESH
        case .finish: return stepTime < WallTutorial.FINISH_HINT_TIME ? WallTutorial.FINISH : nil
        case .done: return nil
        }
    }

    public var pointsAt: Point? {
        switch step {
        case .tapWall: return .wall
        case .useWall, .finish: return .spell
        case .tapRefresh: return refreshNow ? .refresh : .spell
        default: return nil
        }
    }

    public var done: Bool { step == .done }

    public func update(_ dt: Float) {
        stepTime += dt
        clearedTime = max(clearedTime - dt, 0)
        let wasReady = ready
        ready = battle.still && !battle.player.isCasting
        if ready && !wasReady { spellFits = Aim.bestDamage(battle) > 0 }
        // The hint about breaking walls stays while the shot is cast and explodes, and long enough to be read.
        if step == .howTheyBreak && ready && stepTime >= WallTutorial.HOW_THEY_BREAK_TIME {
            advance(refreshTaught ? .finish : .tapRefresh)
        }
    }

    public func onEvent(_ e: BattleEvent) {
        switch e {
        case .wallCastStarted(let side, _):
            if side == .player && step == .tapWall { advance(.watchWall) }
        case .wallCastCancelled(let side, _):
            if side == .player && step == .watchWall { advance(.tapWall) }
        case .wallsRaised(let side, _, _):
            if side == .player && step == .watchWall { advance(.useWall) }
        case .castStarted(let side, let element, let lane):
            if side != .player { break }
            if step == .useWall {
                bringDuds(fieldAfter(element, lane))
                advance(.howTheyBreak)
            } else if step == .finish {
                bringWhatFits(fieldAfter(element, lane))
            }
        case .castCancelled(let side, _, _, _):
            if side == .player && step == .howTheyBreak { advance(.useWall) }
        case .fieldCleared(let by, _, _, _, _):
            if by == .player && !clearedSeen && step != .done {
                clearedSeen = true
                clearedTime = WallTutorial.CLEARED_HINT_TIME
            }
        case .refreshStarted:
            clearedTime = 0 // the refresh has its own hint
            // The steps in which a refresh is the one the lesson teaches (not before walls were used).
            if step == .useWall || step == .howTheyBreak || step == .tapRefresh {
                if !refreshOnly { bringWhatFits(orNext(Aim.settled(battle))) }
                advance(.watchRefresh)
            }
        case .refreshCancelled:
            if step == .watchRefresh { advance(.tapRefresh) }
        case .refreshDone:
            if step == .watchRefresh {
                refreshTaught = true
                advance(refreshOnly ? .done : .finish)
            }
        case .gameOver:
            clearedTime = 0
            advance(.done)
        default:
            break
        }
    }

    /// `field`, or the one that takes its place if explosions have left too little of it.
    private func orNext(_ field: Board) -> Board {
        battle.clearHits && field.globeCount <= Rules.FEW_GLOBES ? Aim.copy(battle.nextField()) : field
    }

    /// The field once the shot being cast has landed too and everything has settled.
    private func fieldAfter(_ element: Element, _ lane: Int) -> Board {
        let field = orNext(Aim.settled(battle))
        if !Aim.backfires(field, lane) { _ = Aim.damageOf(field, lane, element) }
        return orNext(field)
    }

    /// The new spells after the cast that used the walls: none that would explode anything right after it, so
    /// that Refresh all is what helps next. Only this once: a cast before the refresh brings random ones.
    private func bringDuds(_ field: Board) {
        eachUpcoming { r, c in
            let duds = Aim.duds(field, r, battle.elements)
            return duds.isEmpty ? nil : duds[(r + c) % duds.count]
        }
    }

    /// What the lesson's Refresh all brings, and every cast after it: in every row the element that does the
    /// most damage there, and in one of its three cells the second best, so there is still something to
    /// choose. The field doesn't change by itself, so a cancelled refresh brings the same ones when cast again.
    private func bringWhatFits(_ field: Board) {
        let ranked = (0..<battle.spells.rows).map { Aim.ranked(field, $0, battle.elements) }
        eachUpcoming { r, c in ranked[r][c == (r + 1) % battle.spells.cols ? 1 : 0] }
    }

    /// Lets `choose` decide the new spell of every dissolved cell (nil keeps the random one).
    private func eachUpcoming(_ choose: (Int, Int) -> Element?) {
        let spells = battle.spells
        for r in 0..<spells.rows {
            for c in 0..<spells.cols where !spells.isAvailable(r, c) {
                if let element = choose(r, c) { spells.setUpcoming(r, c, element) }
            }
        }
    }

    private func advance(_ next: Step) {
        step = next
        stepTime = 0
    }

    /// The field that falls in when the lesson's first one is cleared. None of the spells that are left then
    /// explodes anything; the air that the refresh brings into the bottom lane completes three there and sets
    /// off a chain of three, more than enough for what the dummy has left.
    public static let REFILL = [".....", ".....", "W.F..", "AEEF.", "AAEF."]

    /// The second duel (the oak dummy, 130 HP), prepared for the lesson. As it starts, no spell explodes
    /// anything: a fire shot into the fourth lane pushes the two fires there apart. Walls in the second
    /// column hold it right beside them instead: the fires explode and the waters above drop into a chain,
    /// 70 damage in all. That leaves only two earths, so the field is cleared: 30 more. In the field that falls in
    /// then (`REFILL`), no spell explodes anything until the refresh, which brings what finishes the dummy.
    /// Walls in the other two columns hold the water shot of the first lane on top of the waters (25).
    public static func battle(seed: Int64? = nil, introTime: Float = 1.6) -> Battle {
        let field = Board.parse(
            ".....",
            "..WW.",
            "..WW.",
            "..FF.",
            "EFWE.")
        return preparedDuel(Opponents.forLevel(1), seed, field, ["WAE", "EWF", "AEW", "AFE", "FAW"], introTime, refill: REFILL)
    }
}

/// A light tutorial for the first duel: a few short hints that follow what the player does, and a hand on
/// the best spell all through the duel. The duel starts from a prepared field (`battle`).
public final class Tutorial: Lesson {
    /// How long the line hint stays once a first line has exploded (a second explosion ends it sooner).
    public static let LINE_HINT_TIME: Float = 7
    public static let DAMAGE_HINT_TIME: Float = 7
    public static let BACKFIRE_HINT_TIME: Float = 4
    public static let TAP_SPELL = "tut_tap_spell"
    public static let WATCH_SHOT = "tut_watch_shot"
    public static let MAKE_LINE = "tut_make_line"
    public static let DAMAGE = "tut_damage"
    public static let BACKFIRE = "tut_backfire"

    public enum Step: Int, Sendable { case tapSpell, watchShot, makeLine, damage, done }

    public private(set) var step: Step = .tapSpell
    private var stepTime: Float = 0
    private var backfireTime: Float = 0
    /// How many shots of the player's have landed, and whether one has exploded anything yet.
    private var landed = 0
    private var exploded = false

    public init() {}

    public var hint: String? {
        if backfireTime > 0 { return Tutorial.BACKFIRE }
        switch step {
        case .tapSpell: return Tutorial.TAP_SPELL
        case .watchShot: return Tutorial.WATCH_SHOT
        case .makeLine: return Tutorial.MAKE_LINE
        case .damage: return Tutorial.DAMAGE
        case .done: return nil
        }
    }

    /// Until the duel ends, also once every hint has been shown.
    public private(set) var pointsAt: Point? = .spell
    public var done: Bool { step == .done }

    public func update(_ dt: Float) {
        stepTime += dt
        if backfireTime > 0 { backfireTime = max(backfireTime - dt, 0) }
        if step == .makeLine && exploded && stepTime >= Tutorial.LINE_HINT_TIME {
            advance(.damage)
        } else if step == .damage && stepTime >= Tutorial.DAMAGE_HINT_TIME { advance(.done) }
    }

    public func onEvent(_ e: BattleEvent) {
        switch e {
        case .castStarted(let side, _, _):
            if side == .player && step == .tapSpell { advance(.watchShot) }
        case .castCancelled(let side, _, _, _):
            if side == .player && step == .watchShot { advance(.tapSpell) }
        case .landed(let side, _, _, _):
            if side == .player {
                landed += 1
                if step == .watchShot { advance(.makeLine) }
            }
        case .backfired(let side, _):
            if side == .player {
                backfireTime = Tutorial.BACKFIRE_HINT_TIME
                if step == .watchShot { advance(.makeLine) }
            }
        case .matched(_, _, let target, _, _):
            if target == .enemy {
                exploded = true
                // The first shot explodes right as the line hint appears, which says why: that one stays a while.
                if landed > 1 && step.rawValue < Step.damage.rawValue { advance(.damage) }
            }
        case .gameOver:
            backfireTime = 0
            pointsAt = nil
            advance(.done)
        default:
            break
        }
    }

    private func advance(_ next: Step) {
        step = next
        stepTime = 0
    }

    /// The first duel, prepared so that every spell of the grid completes a line of three of its own element
    /// at once. Each of those lines does 15 damage, so the dummy lasts for more casts. The new spells that
    /// come after a cast are random, as in any duel.
    public static func battle(seed: Int64? = nil, introTime: Float = 1.6) -> Battle {
        let field = Board.parse(
            ".....",
            ".....",
            "F...W",
            "F...W",
            "AA.EE")
        return preparedDuel(Opponents.forLevel(0), seed, field, ["WWW", "WWW", "EAE", "AAE", "AFF"], introTime)
    }
}

/// A duel that starts from `field` and the spells of `grid` (a row of element codes per lane).
private func preparedDuel(_ opponent: Opponent, _ seed: Int64?, _ field: Board, _ grid: [String], _ introTime: Float,
                          refill: [String]? = nil) -> Battle {
    let battle = Battle(opponent, seed: seed, startBoard: field, introTime: introTime, firstRefill: refill)
    for (r, line) in grid.enumerated() {
        for (c, code) in line.enumerated() { battle.spells[r, c] = Board.parse(String(code))[0, 0]!.element }
    }
    return battle
}

