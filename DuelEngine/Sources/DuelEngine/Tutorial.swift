/// Short hints that follow what the player actually does (see Tutorial.kt).
public protocol Lesson: AnyObject {
    /// The hint to show right now (a string resource name), or nil.
    var hint: String? { get }
    var pointsAtSpells: Bool { get }
    var pointsAtWalls: Bool { get }
    var pointsAtRefresh: Bool { get }
    var done: Bool { get }
    func update(_ dt: Float)
    func onEvent(_ e: BattleEvent)
}

public extension Lesson {
    var pointsAtSpells: Bool { false }
    var pointsAtWalls: Bool { false }
    var pointsAtRefresh: Bool { false }
}

/// The walls lesson, on level 2, then Refresh all. With `walls` false it teaches only Refresh all.
public final class WallTutorial: Lesson {
    public static let HOW_THEY_BREAK_TIME: Float = 9
    public static let TAP_WALL = "tut_walls_tap"
    public static let HOW_THEY_BREAK = "tut_walls_break"
    public static let TAP_REFRESH = "tut_refresh"

    public enum Step: Sendable { case tapWall, watchWall, howTheyBreak, tapRefresh, watchRefresh, done }

    public let refreshOnly: Bool
    public private(set) var step: Step
    private var stepTime: Float = 0
    public private(set) var refreshTaught = false
    public var refreshSeen: Bool { refreshTaught || (refreshOnly && done) }

    public init(walls: Bool = true) {
        refreshOnly = !walls
        step = walls ? .tapWall : .tapRefresh
    }

    public var hint: String? {
        switch step {
        case .tapWall, .watchWall: return WallTutorial.TAP_WALL
        case .howTheyBreak: return WallTutorial.HOW_THEY_BREAK
        case .tapRefresh, .watchRefresh: return WallTutorial.TAP_REFRESH
        case .done: return nil
        }
    }

    public var pointsAtWalls: Bool { step == .tapWall }
    public var pointsAtRefresh: Bool { step == .tapRefresh }
    public var done: Bool { step == .done }

    public func update(_ dt: Float) {
        stepTime += dt
        if step == .howTheyBreak && stepTime >= WallTutorial.HOW_THEY_BREAK_TIME { advance(.tapRefresh) }
    }

    public func onEvent(_ e: BattleEvent) {
        switch e {
        case .wallCastStarted(let side, _):
            if side == .player && step == .tapWall { advance(.watchWall) }
        case .wallCastCancelled(let side, _):
            if side == .player && step == .watchWall { advance(.tapWall) }
        case .wallsRaised(let side, _, _):
            if side == .player && step == .watchWall { advance(.howTheyBreak) }
        case .refreshStarted:
            if step == .tapRefresh { advance(.watchRefresh) }
        case .refreshCancelled:
            if step == .watchRefresh { advance(.tapRefresh) }
        case .refreshDone:
            if step == .tapRefresh || step == .watchRefresh {
                refreshTaught = true
                advance(.done)
            }
        case .gameOver:
            advance(.done)
        default:
            break
        }
    }

    private func advance(_ next: Step) {
        step = next
        stepTime = 0
    }
}

/// A light tutorial for the first duel.
public final class Tutorial: Lesson {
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

    public var pointsAtSpells: Bool { step == .tapSpell && backfireTime <= 0 }
    public var done: Bool { step == .done }

    public func update(_ dt: Float) {
        stepTime += dt
        if backfireTime > 0 { backfireTime = max(backfireTime - dt, 0) }
        if step == .damage && stepTime >= Tutorial.DAMAGE_HINT_TIME { advance(.done) }
    }

    public func onEvent(_ e: BattleEvent) {
        switch e {
        case .castStarted(let side, _, _):
            if side == .player && step == .tapSpell { advance(.watchShot) }
        case .castCancelled(let side, _, _, _):
            if side == .player && step == .watchShot { advance(.tapSpell) }
        case .landed(let side, _, _, _):
            if side == .player && step == .watchShot { advance(.makeLine) }
        case .backfired(let side, _):
            if side == .player {
                backfireTime = Tutorial.BACKFIRE_HINT_TIME
                if step == .watchShot { advance(.makeLine) }
            }
        case .matched(_, _, let target, _, _):
            if target == .enemy && step.rawValue < Step.damage.rawValue { advance(.damage) }
        case .gameOver:
            backfireTime = 0
            advance(.done)
        default:
            break
        }
    }

    private func advance(_ next: Step) {
        step = next
        stepTime = 0
    }
}
