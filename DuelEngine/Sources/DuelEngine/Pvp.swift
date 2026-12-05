/// Online duels against other players (PVP.md): a duel runs in fixed ticks of `TICK` seconds, on the
/// server and on both phones, fed with the same taps at the same ticks.
public enum Pvp {
    /// The wire protocol's version; must equal the server's (Pvp.kt).
    public static let PROTOCOL = 2

    public static let TICK_RATE = 60
    public static let TICK: Float = 1 / Float(TICK_RATE)
    /// Seconds of duel (after the intro) before the higher HP wins.
    public static let TIME_LIMIT: Float = 300
    public static let INTRO_TIME: Float = 1.6

    /// Leagues by shown rating.
    public static let LEAGUE_FLOORS = [0, 1000, 1200, 1400, 1600]

    /// The league (0 Bronze … 4 Diamond) of a shown `rating`.
    public static func league(_ rating: Int) -> Int { max(LEAGUE_FLOORS.lastIndex { rating >= $0 } ?? -1, 0) }

    /// The other player as an `Opponent`.
    public static func opponent(_ name: String) -> Opponent {
        Opponent(name, .mage, hp: Rules.PLAYER_HP, castTime: Rules.PLAYER_CAST_TIME, idleTime: 0, wallChance: 0)
    }

    /// The duel as `seat` (0 or 1) sees it: they are `.player`, shooting from the left.
    public static func battle(seat: Int, boardSeed: Int64, seeds: [Int64], opponentName: String, timeLimit: Float = TIME_LIMIT) -> Battle {
        precondition(seat == 0 || seat == 1, "seat \(seat)")
        let start = Board.randomStart(KotlinRandom(boardSeed), Element.active(Rules.START_ELEMENTS))
        return Battle(
            opponent(opponentName),
            startBoard: seat == 0 ? start : start.mirrored(),
            introTime: INTRO_TIME,
            pvp: PvpSetup(seat == 0 ? .player : .enemy, seeds[seat], seeds[1 - seat], timeLimit: timeLimit)
        )
    }

    /// The side `seat` plays in the copy of `viewer`.
    public static func sideOf(_ seat: Int, _ viewer: Int) -> Side { seat == viewer ? .player : .enemy }

    /// A field column as the other seat sees it.
    public static func mirrorColumn(_ column: Int) -> Int { Rules.COLS - 1 - column }
}

/// A tap in an online duel, applied between two ticks.
public enum PvpInput: Equatable, Sendable {
    case cast(row: Int, col: Int)
    case cancel
    case wall(column: Int)
    case refresh
    case surrender

    /// Its name on the wire (PVP.md).
    public var key: String {
        switch self {
        case .cast: return "cast"
        case .cancel: return "cancel"
        case .wall: return "wall"
        case .refresh: return "refresh"
        case .surrender: return "surrender"
        }
    }

    /// The same tap as the other seat sees it.
    public func mirrored() -> PvpInput {
        if case .wall(let column) = self { return .wall(column: Pvp.mirrorColumn(column)) }
        return self
    }

    /// The tap named `key` with its numbers, or nil.
    public static func of(_ key: String, row: Int, col: Int) -> PvpInput? {
        switch key {
        case "cast": return .cast(row: row, col: col)
        case "cancel": return .cancel
        case "wall": return .wall(column: col)
        case "refresh": return .refresh
        case "surrender": return .surrender
        default: return nil
        }
    }
}

/// A phone's copy of an online duel, run tick by tick only as far as the server has confirmed.
/// Taps arrive in seat 0's frame.
public final class PvpDuel {
    public let seat: Int
    private let boardSeed: Int64
    private let seeds: [Int64]
    private let opponentName: String
    private let timeLimit: Float

    public private(set) var battle: Battle
    /// Updates done.
    public private(set) var tick = 0
    /// The server's last heartbeat.
    public private(set) var confirmed = 0
    /// Taps by stamped tick, in arrival order.
    private var taps: [Int: [(by: Int, input: PvpInput)]] = [:]
    /// Taps this copy could not apply, or got too late.
    public private(set) var mismatches = 0
    private var checksums: [(tick: Int, hash: Int32)] = []

    public var behind: Int { confirmed - tick }

    public init(seat: Int, boardSeed: Int64, seeds: [Int64], opponentName: String, timeLimit: Float = Pvp.TIME_LIMIT) {
        self.seat = seat
        self.boardSeed = boardSeed
        self.seeds = seeds
        self.opponentName = opponentName
        self.timeLimit = timeLimit
        battle = Pvp.battle(seat: seat, boardSeed: boardSeed, seeds: seeds, opponentName: opponentName, timeLimit: timeLimit)
    }

    /// The checksums taken since the last call, each taken before that tick's taps.
    public func takeChecksums() -> [(tick: Int, hash: Int32)] {
        let out = checksums
        checksums.removeAll()
        return out
    }

    public func onTap(_ n: Int, _ bySeat: Int, _ input: PvpInput) {
        if n < tick {
            mismatches += 1
            return
        }
        taps[n, default: []].append((bySeat, input))
        applyDue()
    }

    /// A heartbeat: every tap stamped before `n` has been sent.
    public func onTick(_ n: Int) {
        if n > confirmed { confirmed = n }
    }

    /// Runs up to `max` ticks, never past `confirmed`; returns how many ran.
    @discardableResult
    public func advance(_ max: Int) -> Int {
        var done = 0
        applyDue()
        while tick < confirmed && done < max {
            battle.update(Pvp.TICK)
            tick += 1
            done += 1
            if tick % Pvp.TICK_RATE == 0 { checksums.append((tick, hash())) }
            applyDue()
        }
        return done
    }

    private func applyDue() {
        guard let due = taps.removeValue(forKey: tick) else { return }
        for (by, input) in due {
            let mine = seat == 1 ? input.mirrored() : input
            if !battle.apply(Pvp.sideOf(by, seat), mine) { mismatches += 1 }
        }
    }

    /// Starts the copy over from the server's log of taps and replays it to tick `n` at once.
    public func replay(_ log: [(tick: Int, seat: Int, input: PvpInput)], _ n: Int) {
        battle = Pvp.battle(seat: seat, boardSeed: boardSeed, seeds: seeds, opponentName: opponentName, timeLimit: timeLimit)
        tick = 0
        confirmed = n
        mismatches = 0
        taps.removeAll()
        for entry in log { taps[entry.tick, default: []].append((entry.seat, entry.input)) }
        advance(Int.max)
        _ = battle.drainEvents()
        checksums.removeAll() // the server has moved on from those
    }

    /// The copy's state hash in seat 0's frame.
    public func hash() -> Int32 { battle.stateHash(mirrored: seat == 1) }
}

public extension Battle {
    /// Applies `input` by `side` (an online duel). False if it can't be done right now.
    @discardableResult
    func apply(_ side: Side, _ input: PvpInput) -> Bool {
        switch input {
        case .cast(let row, let col): return tryCast(side, row, col)
        case .cancel: return cancelCast(side)
        case .wall(let column): return tryCastWall(side, column)
        case .refresh: return tryRefreshAll(side)
        case .surrender: return surrender(side)
        }
    }

    /// True if `side` could do `input` right now.
    func allows(_ side: Side, _ input: PvpInput) -> Bool {
        switch input {
        case .cast(let row, let col): return canCast(side, row, col)
        case .cancel: return canCancel(side)
        case .wall(let column): return canStartWall(side, column)
        case .refresh: return canRefreshAll(side)
        case .surrender: return !over
        }
    }
}
