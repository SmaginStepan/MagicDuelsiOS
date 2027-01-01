public enum Side: Int, CaseIterable, Sendable {
    case player, enemy

    public var opponent: Side { self == .player ? .enemy : .player }
    /// Player shots enter the field from the left edge, enemy shots from the right edge.
    public var fromLeft: Bool { self == .player }
    /// Bot shots never backfire: into a full row they push anyway.
    public var pushesFullRows: Bool { self == .enemy }
}

public struct Shot: Equatable, Sendable {
    public let element: Element
    public let lane: Int
    public init(_ element: Element, _ lane: Int) {
        self.element = element
        self.lane = lane
    }
}

/// What a caster can cast (Kotlin: Spell, WallSpell, RefreshAll).
public enum Move: Equatable, Sendable {
    case spell(Shot)
    case wall(column: Int)
    case refreshAll

    public static func spell(_ element: Element, _ lane: Int) -> Move { .spell(Shot(element, lane)) }
}

/// A duellist: hit points plus the move currently being cast.
public final class Caster {
    public let side: Side
    public let maxHp: Int
    public let baseCastTime: Float
    public let castScale: Float
    public let laneScale: Float

    public private(set) var hp: Int
    /// The move being cast, or nil.
    public private(set) var castMove: Move?
    private var castT: Float = 0
    /// How long the current cast takes in total.
    public private(set) var castTime: Float = 0

    public init(_ side: Side, _ maxHp: Int, _ baseCastTime: Float, castScale: Float = 1, laneScale: Float = 1) {
        self.side = side
        self.maxHp = maxHp
        self.baseCastTime = baseCastTime
        self.castScale = castScale
        self.laneScale = laneScale
        hp = maxHp
    }

    private var shot: Shot? {
        if case .spell(let shot)? = castMove { return shot }
        return nil
    }

    public var castElement: Element? { shot?.element }
    public var castLane: Int { shot?.lane ?? -1 }
    public var castWallColumn: Int {
        if case .wall(let column)? = castMove { return column }
        return -1
    }

    public var isCasting: Bool { castMove != nil }
    public var castProgress: Float { isCasting ? min(max(castT / castTime, 0), 1) : 0 }
    /// Seconds since the current cast started (0 when not casting).
    public var castElapsed: Float { isCasting ? castT : 0 }

    /// How long casting `move` takes this caster.
    public func castTimeOf(_ move: Move) -> Float {
        let base: Float
        switch move {
        case .spell(let shot): base = Rules.castTime(baseCastTime, shot.lane, laneScale)
        case .wall: base = Rules.wallCastTime(baseCastTime, laneScale)
        case .refreshAll: base = Rules.shortestCastTime(baseCastTime, laneScale)
        }
        return castScale * base
    }

    public var shortestCastTime: Float { castScale * Rules.shortestCastTime(baseCastTime, laneScale) }

    func startCast(_ move: Move) {
        castMove = move
        castT = 0
        castTime = castTimeOf(move)
    }

    func startCast(_ element: Element, _ lane: Int) { startCast(.spell(element, lane)) }

    func cancelCast() {
        castMove = nil
        castT = 0
    }

    /// Advances the cast and returns the move once casting completes.
    func advance(_ dt: Float) -> Move? {
        guard let move = castMove else { return nil }
        castT += dt
        if castT < castTime { return nil }
        cancelCast()
        return move
    }

    func takeDamage(_ amount: Int) { hp = max(hp - amount, 0) }
}

public final class Projectile {
    /// FLYING to the field, WAITING at its edge, BOUNCING back (backfire), EJECTED out of a full row.
    public enum State: Sendable { case flying, waiting, bouncing, ejected, done }

    public let owner: Side
    public let element: Element
    public let lane: Int
    public let flightTime: Float
    /// Drawing only.
    public let look: Int
    /// Drawing only: who made what flies.
    public let maker: Side?

    public internal(set) var state: State = .flying
    public internal(set) var flown: Float = 0
    public internal(set) var bounceT: Float = 0
    var arrivalOrder: Int64 = 0

    init(_ owner: Side, _ element: Element, _ lane: Int, _ flightTime: Float, look: Int, maker: Side?) {
        self.owner = owner
        self.element = element
        self.lane = lane
        self.flightTime = flightTime
        self.look = look
        self.maker = maker
    }

    public var progress: Float { min(max(flown / flightTime, 0), 1) }
    public var bounceProgress: Float { min(max(bounceT / Rules.BACKFIRE_TIME, 0), 1) }
}

/// Things that happened during `Battle.update`, for the screen to animate (see Battle.kt).
public enum BattleEvent: Equatable, Sendable {
    case castStarted(side: Side, element: Element, lane: Int)
    case castCancelled(side: Side, element: Element, lane: Int, cells: [Cell])
    case wallCastStarted(side: Side, column: Int)
    case wallCastCancelled(side: Side, column: Int)
    case wallCastDone(side: Side, column: Int)
    case wallsRaised(side: Side, column: Int, cells: [Cell])
    case wallsBroken(cells: [Cell], byShot: Bool)
    case launched(side: Side, element: Element, lane: Int)
    case landed(side: Side, element: Element, row: Int, col: Int)
    case backfired(side: Side, lane: Int)
    case backfireHit(side: Side, damage: Int, element: Element)
    case matched(cells: [Cell], elements: [Element], target: Side, damage: Int, chain: Int)
    case spellsRefilled(cells: [Cell])
    case refreshStarted
    case refreshCancelled(cells: [Cell])
    case refreshDone
    case pushedOut(by: Side, lane: Int)
    case pushOutHit(target: Side, damage: Int, element: Element)
    /// `by`'s explosions left too few globes: these fly at the other side, which takes `damage` more, the
    /// walls that were left break, and new globes come (`fieldRefilled`).
    case fieldCleared(by: Side, damage: Int, globes: [Cell], elements: [Element], walls: [Cell])
    /// Against a bot the field filled up, with no empty cell left (`Battle.fullFieldLoses`): you lost
    /// (`playerDown` follows).
    case fieldFull
    /// New globes start falling into the empty field.
    case fieldRefilled
    case gameOver(winner: Side)
    /// An online duel was drawn.
    case draw
    /// You reached 0 HP: the duel pauses until you revive.
    case playerDown
}

/// How a duel ended. STALEMATE (online, a draw): every shot of either side would backfire.
public enum EndReason: Sendable { case hp, time, surrender, stalemate }

/// An online duel against another player (PVP.md). `firstSide` is the side of seat 0, whose moves are
/// handled first within a tick; `playerSeed` and `enemySeed` seed the two spell grids.
public struct PvpSetup: Sendable {
    public let firstSide: Side
    public let playerSeed: Int64
    public let enemySeed: Int64
    public let timeLimit: Float

    public init(_ firstSide: Side, _ playerSeed: Int64, _ enemySeed: Int64, timeLimit: Float = Pvp.TIME_LIMIT) {
        self.firstSide = firstSide
        self.playerSeed = playerSeed
        self.enemySeed = enemySeed
        self.timeLimit = timeLimit
    }
}

/// A duel with nothing left to chance (the duel of the day): `dealer` says which spells come to the player's
/// grid, `moves` are the opponent's, and `refills` the fields (as rows of text) that fall in when the field was
/// cleared; moves and refills come one after another and from the start again when they run out.
public struct DuelScript {
    public let dealer: SpellGrid.Dealer
    public let moves: [Move]
    public let refills: [[String]]

    public init(_ dealer: @escaping SpellGrid.Dealer, _ moves: [Move], _ refills: [[String]]) {
        self.dealer = dealer
        self.moves = moves
        self.refills = refills
    }
}

/// One duel. Call `update` every frame. Impacts are resolved one at a time.
public final class Battle {
    /// What the field is doing; the order is part of `stateHash`.
    public enum Phase: Int, Sendable { case idle, push, freeze, fall, pop, cleared }

    public let opponent: Opponent
    public let introTime: Float
    /// Set for an online duel; nil for the ladder.
    public let pvp: PvpSetup?
    /// Set for a duel whose spells and opponent's moves are fixed beforehand; nil for random ones.
    public let script: DuelScript?
    /// What falls in when the field is cleared the first time (a lesson's); nil for a random field.
    private let firstRefill: [String]?

    private let random: KotlinRandom
    public let elements: [Element]
    public let board: Board
    public let spells: SpellGrid
    /// The other player's spell grid in an online duel (not shown); nil against a bot.
    public let enemySpells: SpellGrid?
    public let player: Caster
    public let enemy: Caster

    /// The sides in the order their moves are handled within an update: seat 0 first online.
    private let sideOrder: [Side]

    private var plannedMoves: [Move] = []
    /// How many moves the bot has planned so far.
    private var planned = 0
    /// How many casts the player has completed: spells, walls and refreshes (cancelled ones don't count).
    public private(set) var playerCasts = 0
    /// How many times the field has been filled again.
    private var refilled = 0
    /// What falls in next, once someone asked (`nextField`).
    private var coming: Board?
    /// The bot's visible plan.
    public var botQueue: [Move] { plannedMoves }

    /// Wall casts that completed, waiting for the field to be still.
    private var pendingWalls: [(side: Side, column: Int)] = []
    /// The wall a sliding shot is about to break, or nil.
    public private(set) var breakingWall: Cell?
    private var botWait: Float
    private var flying: [Projectile] = []
    public var projectiles: [Projectile] { flying }

    public private(set) var time: Float = 0
    public var started: Bool { time >= introTime }
    public private(set) var winner: Side?
    /// True when an online duel ended in a draw.
    public private(set) var drawn = false
    public var over: Bool { winner != nil || drawn }
    /// True while nothing moves on the field and nothing is on its way to it.
    public var still: Bool { phase == .idle && flying.isEmpty && pendingWalls.isEmpty }
    public private(set) var endReason: EndReason?
    /// Seconds left before an online duel's time limit; 0 against a bot.
    public var timeLeft: Float {
        guard let pvp else { return 0 }
        return max(0, pvp.timeLimit - max(0, time - introTime))
    }

    public private(set) var phase: Phase = .idle
    public private(set) var phaseProgress: Float = 0
    private var phaseTime: Float = 0
    private var phaseDuration: Float = 0
    private var resolvingSide: Side = .player
    private var chain = 0
    private var popping: [Cell] = []
    private var arrivals: Int64 = 0

    // The shot currently sliding through its row (PUSH phase).
    private var pushShot: Globe?
    private var pushRow = 0
    private var pushCol = 0
    private var pushFromLeft = true

    private var events: [BattleEvent] = []

    /// Until this battle `time`, a cancelled Refresh all rests.
    public private(set) var refreshRestUntil: Float = 0
    private var enemyRefreshRestUntil: Float = 0

    /// True while you are at 0 HP and the duel is paused, waiting for the revive.
    public private(set) var playerDown = false

    /// `seed` defaults to a random one (only the ladder uses the default; PvP passes its seeds).
    public init(_ opponent: Opponent, seed: Int64? = nil, startBoard: Board? = nil, introTime: Float = 1.6, pvp: PvpSetup? = nil,
                script: DuelScript? = nil, firstRefill: [String]? = nil) {
        self.opponent = opponent
        self.introTime = introTime
        self.pvp = pvp
        self.script = script
        self.firstRefill = firstRefill
        let random = KotlinRandom(seed ?? Int64.random(in: Int64.min...Int64.max))
        self.random = random
        let elements = Element.active(opponent.elementCount)
        self.elements = elements
        board = startBoard ?? (pvp == nil && opponent.clears ? Battle.newField(random, elements) : Board.randomStart(random, elements))
        spells = pvp.map { SpellGrid(KotlinRandom($0.playerSeed), elements) } ?? SpellGrid(random, elements, dealer: script?.dealer)
        enemySpells = pvp.map { SpellGrid(KotlinRandom($0.enemySeed), elements) }
        player = Caster(.player, Rules.PLAYER_HP, Rules.PLAYER_CAST_TIME, castScale: Rules.PLAYER_CAST_SCALE)
        enemy = pvp == nil
            ? Caster(.enemy, opponent.hp, opponent.castTime, castScale: opponent.castScale, laneScale: opponent.laneScale)
            : Caster(.enemy, Rules.PLAYER_HP, Rules.PLAYER_CAST_TIME, castScale: Rules.PLAYER_CAST_SCALE)
        sideOrder = pvp?.firstSide == .enemy ? [.enemy, .player] : [.player, .enemy]
        botWait = opponent.idleTime * 0.5
        if pvp == nil && opponent.fires {
            for _ in 0..<Rules.BOT_SEQUENCE_LENGTH { plannedMoves.append(planMove()) }
        }
    }

    public var isPvp: Bool { pvp != nil }

    /// Leaving too few globes on the field hits the other side and brings new ones: on every level but the
    /// first and in the duel of the day, and not online (both phones and the server would need the rule).
    public var clearHits: Bool { pvp == nil && opponent.clears }

    /// Against a bot (the ladder, the lessons, the duel of the day) a field with no empty cell left (globes and
    /// walls everywhere) loses you the duel at once (`fieldFull`). Online such a field is a draw instead.
    public var fullFieldLoses: Bool { pvp == nil }

    /// True if no cell of the field is empty.
    private func noEmptyCell() -> Bool {
        (0..<board.rows).allSatisfy { r in (0..<board.cols).allSatisfy { !board.isEmpty(r, $0) } }
    }

    /// How many more globes have to go until the field is cleared, 0 if there are few enough; nil where that
    /// rule doesn't hold.
    public var globesToClear: Int? { clearHits ? max(0, board.globeCount - Rules.FEW_GLOBES) : nil }

    /// A random field where `clearHits` holds: it never has too few globes itself.
    private static func newField(_ random: KotlinRandom, _ elements: [Element]) -> Board {
        while true {
            let field = Board.randomStart(random, elements)
            if field.globeCount >= Rules.REFILL_GLOBES { return field }
        }
    }

    /// The bot's next move to plan: the script's, or a random one.
    private func planMove() -> Move {
        let n = planned
        planned += 1
        if let script { return script.moves[n % script.moves.count] }
        return randomMove()
    }

    private func spellsOf(_ side: Side) -> SpellGrid { side == .player ? spells : (enemySpells ?? spells) }

    private func randomMove() -> Move {
        if opponent.wallChance > 0 && random.nextFloat() < opponent.wallChance {
            return .wall(column: random.element(of: Rules.WALL_COLUMNS))
        }
        let element = random.element(of: elements)
        return .spell(element, random.nextInt(Rules.ROWS))
    }

    public func caster(_ side: Side) -> Caster { side == .player ? player : enemy }

    public func drainEvents() -> [BattleEvent] {
        let out = events
        events.removeAll()
        return out
    }

    /// `side` casts the spell at (row, col) of its own grid. False if it can't be cast right now.
    @discardableResult
    public func tryCast(_ side: Side, _ row: Int, _ col: Int) -> Bool {
        if !canCast(side, row, col) { return false }
        let element = spellsOf(side).take(row, col)
        caster(side).startCast(element, row)
        events.append(.castStarted(side: side, element: element, lane: row))
        return true
    }

    @discardableResult
    public func tryCast(_ row: Int, _ col: Int) -> Bool { tryCast(.player, row, col) }

    public func canCast(_ side: Side, _ row: Int, _ col: Int) -> Bool {
        if !canAct(side) { return false }
        let grid = spellsOf(side)
        return row >= 0 && row < grid.rows && col >= 0 && col < grid.cols && grid.isAvailable(row, col)
    }

    private func canAct(_ side: Side) -> Bool {
        started && !over && !playerDown && !caster(side).isCasting && (side == .player || pvp != nil)
    }

    /// `side` cancels its cast; only once it has run for `Rules.CANCEL_DELAY` (the enemy only online).
    @discardableResult
    public func cancelCast(_ side: Side = .player) -> Bool {
        if over || (side == .enemy && pvp == nil) { return false }
        let caster = caster(side)
        if caster.isCasting && caster.castElapsed < Rules.CANCEL_DELAY { return false }
        return callOffCast(side)
    }

    public func canCancel(_ side: Side) -> Bool {
        let caster = caster(side)
        return !over && caster.isCasting && caster.castElapsed >= Rules.CANCEL_DELAY && (side == .player || pvp != nil)
    }

    /// Calls off `side`'s cast at once (cancelled, or you went down).
    @discardableResult
    private func callOffCast(_ side: Side = .player) -> Bool {
        let caster = caster(side)
        guard let move = caster.castMove else { return false }
        switch move {
        case .spell(let shot):
            caster.cancelCast()
            let cells = spellsOf(side).restore()
            events.append(.castCancelled(side: side, element: shot.element, lane: shot.lane, cells: side == .player ? cells : []))
        case .wall(let column):
            caster.cancelCast()
            events.append(.wallCastCancelled(side: side, column: column))
        case .refreshAll:
            caster.cancelCast()
            let cells = spellsOf(side).restore()
            if side == .player {
                refreshRestUntil = time + Rules.REFRESH_REST
                events.append(.refreshCancelled(cells: cells))
            } else {
                enemyRefreshRestUntil = time + Rules.REFRESH_REST
            }
        }
        return true
    }

    /// Refresh all unlocks with the walls (from level 2).
    public var refreshUnlocked: Bool { opponent.walls }
    public var refreshResting: Bool { time < refreshRestUntil }

    public func canRefreshAll(_ side: Side = .player) -> Bool {
        refreshUnlocked && canAct(side) && time >= (side == .player ? refreshRestUntil : enemyRefreshRestUntil)
    }

    /// `side` starts a Refresh all of its own grid (the enemy only online).
    @discardableResult
    public func tryRefreshAll(_ side: Side = .player) -> Bool {
        if !canRefreshAll(side) { return false }
        spellsOf(side).takeAll()
        caster(side).startCast(.refreshAll)
        if side == .player { events.append(.refreshStarted) }
        return true
    }

    /// True if walls can be cast into field column `column` at all.
    public func canRaiseWall(_ column: Int) -> Bool {
        opponent.walls && Rules.WALL_COLUMNS.contains(column) && board.isEmpty(0, column)
    }

    public func canPlayerCastWall(_ column: Int) -> Bool { canCastWall(.player, column) }

    public func canCastWall(_ side: Side, _ column: Int) -> Bool {
        canRaiseWall(column) && caster(side.opponent).castWallColumn != column
    }

    public func canStartWall(_ side: Side, _ column: Int) -> Bool {
        canAct(side) && column >= 0 && column < board.cols && canCastWall(side, column)
    }

    /// `side` starts walls in `column` (the enemy only online).
    @discardableResult
    public func tryCastWall(_ side: Side, _ column: Int) -> Bool {
        if !canStartWall(side, column) { return false }
        caster(side).startCast(.wall(column: column))
        events.append(.wallCastStarted(side: side, column: column))
        return true
    }

    @discardableResult
    public func tryCastWall(_ column: Int) -> Bool { tryCastWall(.player, column) }

    /// `side` gives up an online duel: the other side wins at once.
    @discardableResult
    public func surrender(_ side: Side) -> Bool {
        if pvp == nil || over { return false }
        end(side.opponent, .surrender)
        return true
    }

    /// Against a bot you left the duel while it was on (for another mode, or the app was closed): it counts as
    /// lost, and you go down as at 0 HP. Returns false online, once the duel is over or you are down already.
    @discardableResult
    public func forfeit() -> Bool {
        if pvp != nil || over || playerDown { return false }
        hurt(.player, player.hp)
        return true
    }

    /// True while a duel against a bot is on: leaving it now (`forfeit`) would lose it.
    public var inProgress: Bool { pvp == nil && started && !over && !playerDown }

    public func update(_ dt: Float) {
        time += dt
        if !over && !playerDown && started {
            if pvp != nil {
                // Online both sides are players; seat 0 goes first, the same on the server and both phones.
                for side in sideOrder { advanceCast(side, dt) }
            } else {
                advanceCast(.player, dt)
                updateBot(dt)
            }
            updateProjectiles(dt)
            if let pvp, !over, time - introTime >= pvp.timeLimit { timeUp() }
            if pvp != nil && !over && stalemate() { draw(.stalemate) }
        } else if over || playerDown {
            flying.removeAll { $0.state == .done }
        }
        updateBoard(dt)
        animateGlobes(dt)
    }

    private func advanceCast(_ side: Side, _ dt: Float) {
        guard let move = caster(side).advance(dt) else { return }
        if side == .player { playerCasts += 1 }
        switch move {
        case .spell(let shot):
            launch(side, shot)
            let cells = spellsOf(side).refill()
            if side == .player { events.append(.spellsRefilled(cells: cells)) }
        case .wall(let column):
            pendingWalls.append((side, column))
            events.append(.wallCastDone(side: side, column: column))
        case .refreshAll:
            let cells = spellsOf(side).finishRefreshAll()
            if side == .player {
                events.append(.spellsRefilled(cells: cells))
                events.append(.refreshDone)
            }
        }
    }

    private func timeUp() {
        if player.hp > enemy.hp {
            end(.player, .time)
        } else if enemy.hp > player.hp {
            end(.enemy, .time)
        } else {
            draw(.time)
        }
    }

    private func draw(_ reason: EndReason) {
        drawn = true
        endReason = reason
        player.cancelCast()
        enemy.cancelCast()
        for p in flying { p.state = .done }
        events.append(.draw)
    }

    /// Online, true when neither side can cast anything that lands.
    private func stalemate() -> Bool {
        phase == .idle && flying.isEmpty && pendingWalls.isEmpty &&
            Side.allCases.allSatisfy { side in (0..<board.rows).allSatisfy { backfires(side, $0) } } &&
            !Rules.WALL_COLUMNS.contains { canRaiseWall($0) }
    }

    private func backfires(_ side: Side, _ lane: Int) -> Bool {
        !board.canInsert(lane, fromLeft: side.fromLeft) && board.firstWall(lane, fromLeft: side.fromLeft) < 0 && !pushesFullRows(side)
    }

    private func pushesFullRows(_ side: Side) -> Bool { pvp == nil && side.pushesFullRows }

    private func launch(_ side: Side, _ shot: Shot) {
        flying.append(Projectile(side, shot.element, shot.lane, Rules.FLIGHT_TIME, look: randomLook(), maker: side))
        events.append(.launched(side: side, element: shot.element, lane: shot.lane))
    }

    private func updateBot(_ dt: Float) {
        if plannedMoves.isEmpty { return }
        if enemy.isCasting {
            // A wall cast into a column whose top cell has meanwhile been taken is dropped at once.
            if case .wall(let column)? = enemy.castMove, !canRaiseWall(column) {
                enemy.cancelCast()
                events.append(.wallCastCancelled(side: .enemy, column: column))
                plannedMoves.removeFirst()
                plannedMoves.append(planMove())
                botWait = 0
                return
            }
            guard let move = enemy.advance(dt) else { return }
            switch move {
            case .spell(let shot): launch(.enemy, shot)
            case .wall(let column):
                pendingWalls.append((.enemy, column))
                events.append(.wallCastDone(side: .enemy, column: column))
            case .refreshAll: break // the bot never refreshes
            }
            plannedMoves.removeFirst()
            plannedMoves.append(planMove())
            botWait = opponent.idleTime
        } else {
            botWait -= dt
            if botWait <= 0 {
                // A planned wall into a blocked column moves to a free one (or becomes a shot).
                if case .wall(let column) = plannedMoves[0], !canRaiseWall(column) {
                    let free = Rules.WALL_COLUMNS.filter { canRaiseWall($0) }
                    if script != nil {
                        // In a scripted duel the way out is fixed too: the first free column, or a shot that goes with the wall's column.
                        plannedMoves[0] = free.first.map { .wall(column: $0) }
                            ?? .spell(elements[column % elements.count], Rules.ROWS - 1 - column)
                    } else if free.isEmpty {
                        let element = random.element(of: elements)
                        plannedMoves[0] = .spell(element, random.nextInt(Rules.ROWS))
                    } else {
                        plannedMoves[0] = .wall(column: random.element(of: free))
                    }
                }
                let move = plannedMoves[0]
                switch move {
                case .spell(let shot):
                    enemy.startCast(move)
                    events.append(.castStarted(side: .enemy, element: shot.element, lane: shot.lane))
                case .wall(let column):
                    enemy.startCast(move)
                    events.append(.wallCastStarted(side: .enemy, column: column))
                case .refreshAll: break
                }
            }
        }
    }

    private func raiseWalls(_ side: Side, _ column: Int) {
        let cells = board.raiseWalls(column, owner: side)
        events.append(.wallsRaised(side: side, column: column, cells: cells))
    }

    private func updateProjectiles(_ dt: Float) {
        for p in flying {
            switch p.state {
            case .flying:
                p.flown += dt
                if p.flown >= p.flightTime {
                    p.state = .waiting
                    p.arrivalOrder = arrivals
                    arrivals += 1
                }
            case .bouncing:
                p.bounceT += dt
                if p.bounceT >= Rules.BACKFIRE_TIME {
                    p.state = .done
                    events.append(.backfireHit(side: p.owner, damage: Rules.BACKFIRE_DAMAGE, element: p.element))
                    hurt(p.owner, Rules.BACKFIRE_DAMAGE)
                }
            case .ejected:
                p.bounceT += dt
                if p.bounceT >= Rules.BACKFIRE_TIME {
                    p.state = .done
                    let target = p.owner.opponent
                    events.append(.pushOutHit(target: target, damage: Rules.PUSH_OUT_DAMAGE, element: p.element))
                    hurt(target, Rules.PUSH_OUT_DAMAGE)
                }
            case .waiting, .done:
                break
            }
        }
        while phase == .idle && !over && !playerDown {
            // Finished wall casts first: they only fill empty cells and the field stays still.
            if !pendingWalls.isEmpty {
                let (side, column) = pendingWalls.removeFirst()
                raiseWalls(side, column)
                // Walls fill empty cells, so they can fill the field up too.
                loseIfFull()
                continue
            }
            guard let next = flying.filter({ $0.state == .waiting }).min(by: { $0.arrivalOrder < $1.arrivalOrder }) else { break }
            resolveImpact(next)
        }
        flying.removeAll { $0.state == .done }
    }

    private func resolveImpact(_ p: Projectile) {
        let fromLeft = p.owner.fromLeft
        let full = !board.canInsert(p.lane, fromLeft: fromLeft)
        let wall = board.firstWall(p.lane, fromLeft: fromLeft)
        if backfires(p.owner, p.lane) {
            p.state = .bouncing
            events.append(.backfired(side: p.owner, lane: p.lane))
            return
        }
        p.state = .done
        snapshotPositions()
        // The shot enters one cell outside the field edge and slides until it is blocked.
        let shot = Globe(p.element, look: p.look, owner: p.owner)
        shot.fromCol = fromLeft ? -1 : Float(board.cols)
        shot.fromRow = Float(p.lane)
        shot.drawCol = shot.fromCol
        shot.drawRow = shot.fromRow
        shot.inFlight = true
        shot.headingRight = fromLeft
        let col: Int
        if full && wall >= 0 {
            // Blocked by a wall, but the shot pushes anyway: the front globe breaks into the wall's cell.
            breakingWall = Cell(p.lane, wall)
            col = board.pushThroughWall(p.lane, fromLeft: fromLeft, shot)
        } else if full {
            // Full row, but this caster pushes anyway: the far globe flies out at the opponent.
            breakingWall = nil
            let out = board.pushThroughFullRow(p.lane, fromLeft: fromLeft, shot)
            let ejected = Projectile(p.owner, out.element, p.lane, 0, look: out.look, maker: out.owner)
            ejected.state = .ejected
            flying.append(ejected)
            events.append(.pushedOut(by: p.owner, lane: p.lane))
            col = fromLeft ? 0 : board.cols - 1
        } else {
            col = board.insert(p.lane, fromLeft: fromLeft, shot)
            // A shot that stops in a wall's cell has hit it.
            breakingWall = wall >= 0 && col == wall ? Cell(p.lane, wall) : nil
        }
        pushShot = shot
        pushRow = p.lane
        pushCol = col
        pushFromLeft = fromLeft
        resolvingSide = p.owner
        chain = 0
        startPhase(.push, max(0.1, abs(Float(col) - shot.fromCol) / Rules.SHOT_SPEED))
    }

    /// The sliding shot stops and freezes into a crystal globe.
    private func freezeShot() {
        guard let shot = pushShot else { return }
        shot.inFlight = false
        shot.freeze = 1
        events.append(.landed(side: resolvingSide, element: shot.element, row: pushRow, col: pushCol))
        pushShot = nil
    }

    private func startPhase(_ next: Phase, _ duration: Float) {
        phase = next
        phaseTime = 0
        phaseDuration = duration
        phaseProgress = 0
    }

    private func updateBoard(_ dt: Float) {
        if phase == .idle { return }
        phaseTime += dt
        phaseProgress = min(phaseTime / phaseDuration, 1)
        if phaseTime < phaseDuration { return }
        switch phase {
        case .push:
            if let wall = breakingWall {
                board.removeWall(wall.row, wall.col)
                events.append(.wallsBroken(cells: [wall], byShot: true))
                breakingWall = nil
            }
            let falls = pushRow + 1 < board.rows && board.isEmpty(pushRow + 1, pushCol)
            freezeShot()
            if falls { startPhase(.freeze, Rules.FREEZE_TIME) } else { settle() }
        case .freeze:
            settle()
        case .fall:
            checkMatches()
        case .pop:
            board.remove(popping)
            // An explosion breaks the walls right beside it.
            let broken = board.breakWallsAround(popping)
            if !broken.isEmpty { events.append(.wallsBroken(cells: broken, byShot: false)) }
            popping = []
            settle()
        case .cleared:
            refill()
        case .idle:
            break
        }
    }

    /// Gravity step: anything with empty cells below falls.
    private func settle() {
        snapshotPositions()
        if board.applyGravity() { startPhase(.fall, Rules.FALL_TIME) } else { checkMatches() }
    }

    private func checkMatches() {
        let matches = board.findMatches() // already in row, column order
        if matches.isEmpty {
            phase = .idle
            phaseProgress = 0
            if chain > 0 && clearHits && !over && !playerDown && board.globeCount <= Rules.FEW_GLOBES { cleared(resolvingSide) }
            else { loseIfFull() }
            return
        }
        chain += 1
        let damage = Rules.matchDamage(matches.count, chain)
        let elementsHit = matches.map { board[$0.row, $0.col]!.element }
        for cell in matches { board[cell.row, cell.col]!.popping = true }
        popping = matches
        events.append(.matched(cells: matches, elements: elementsHit, target: resolvingSide.opponent, damage: damage, chain: chain))
        hurt(resolvingSide.opponent, damage)
        startPhase(.pop, Rules.POP_TIME)
    }

    /// `by`'s explosions left too few globes: the last ones leave the field and hit the other side, and if the
    /// duel goes on new globes come.
    private func cleared(_ by: Side) {
        var globes: [Cell] = []
        var elements: [Element] = []
        var walls: [Cell] = []
        for r in 0..<board.rows {
            for c in 0..<board.cols {
                if let g = board[r, c] {
                    globes.append(Cell(r, c))
                    elements.append(g.element)
                }
                if board.isWall(r, c) { walls.append(Cell(r, c)) }
            }
        }
        events.append(.fieldCleared(by: by, damage: Rules.CLEAR_DAMAGE, globes: globes, elements: elements, walls: walls))
        board.clear()
        hurt(by.opponent, Rules.CLEAR_DAMAGE)
        if !over && !playerDown { startPhase(.cleared, Rules.CLEAR_TIME) }
    }

    /// Against a bot (`fullFieldLoses`) a still field with no empty cell left means you lost: you go down at once,
    /// as at 0 HP. Checked before any waiting shot lands, so none backfires or pushes into the full field first.
    private func loseIfFull() {
        if !fullFieldLoses || over || playerDown || phase != .idle || !noEmptyCell() { return }
        events.append(.fieldFull)
        hurt(.player, player.hp)
    }

    /// The field that falls in when this one is cleared: the script's or the lesson's, or a random one. Asking
    /// for it (the lessons do, to bring spells that fit it) doesn't change anything.
    public func nextField() -> Board {
        if let coming { return coming }
        let rows = script.map { $0.refills[refilled % $0.refills.count] } ?? (refilled == 0 ? firstRefill : nil)
        let field = rows.map { Board.parse(rows: $0) } ?? Battle.newField(random, elements)
        coming = field
        return field
    }

    /// New globes fall into the empty field.
    private func refill() {
        board.dropIn(nextField())
        coming = nil
        refilled += 1
        chain = 0
        events.append(.fieldRefilled)
        startPhase(.fall, Rules.REFILL_FALL_TIME)
    }

    private func hurt(_ side: Side, _ amount: Int) {
        if over || playerDown { return }
        let target = caster(side)
        target.takeDamage(amount)
        if target.hp > 0 { return }
        if side == .player && pvp == nil {
            // You are down, not out: the duel pauses until you revive.
            callOffCast()
            enemy.cancelCast()
            for p in flying { p.state = .done }
            playerDown = true
            events.append(.playerDown)
            return
        }
        // Online there is no revive: 0 HP loses, either side.
        end(side.opponent)
    }

    /// For testing (debug builds only): your win at once. Not online.
    @discardableResult
    public func debugWin() -> Bool {
        if !started || over || playerDown || pvp != nil { return false }
        hurt(.enemy, enemy.hp)
        return true
    }

    /// For the preview video capture: a mage's hit points as the scene needs them.
    public func debugSetHp(_ side: Side, _ value: Int) {
        let c = caster(side)
        c.takeDamage(c.hp - value)
    }

    private func end(_ winner: Side, _ reason: EndReason = .hp) {
        self.winner = winner
        endReason = reason
        player.cancelCast()
        enemy.cancelCast()
        for p in flying { p.state = .done }
        events.append(.gameOver(winner: winner))
    }

    /// A hash of an online duel's state in seat 0's frame (`mirrored`: this copy is seat 1's).
    /// Must equal Kotlin's: 32-bit wrapping arithmetic and Float raw bits.
    public func stateHash(mirrored: Bool) -> Int32 {
        var h: Int32 = 17
        func mix(_ v: Int32) { h = h &* 31 &+ v }
        func mix(_ v: Int) { mix(Int32(truncatingIfNeeded: v)) }
        func mix(_ f: Float) { mix(Int32(bitPattern: f.bitPattern)) }
        for r in 0..<board.rows {
            for c0 in 0..<board.cols {
                let c = mirrored ? board.cols - 1 - c0 : c0
                mix(board[r, c]?.element.ordinal ?? (board.isWall(r, c) ? 100 : -1))
            }
        }
        for side in mirrored ? [Side.enemy, .player] : [Side.player, .enemy] {
            let k = caster(side)
            mix(k.hp)
            mix(k.castLane)
            mix(k.castElement?.ordinal ?? -1)
            mix(k.castWallColumn < 0 || !mirrored ? k.castWallColumn : board.cols - 1 - k.castWallColumn)
            mix(k.castMove == .refreshAll ? 1 : 0)
            mix(k.castElapsed)
        }
        mix(flying.count)
        mix(phase.rawValue)
        mix(time)
        return h
    }

    private func snapshotPositions() {
        board.forEachGlobe { r, c, g in
            g.fromCol = Float(c)
            g.fromRow = Float(r)
            g.drawCol = g.fromCol
            g.drawRow = g.fromRow
        }
        board.settleWalls()
    }

    /// Where to draw the wall now at (`row`, `col`), in rows.
    public func wallDrawRow(_ row: Int, _ col: Int) -> Float {
        if phase != .fall { return Float(row) }
        let from = board.wallFromRow(row, col)
        return from + (Float(row) - from) * phaseProgress * phaseProgress
    }

    private func animateGlobes(_ dt: Float) {
        let p = phaseProgress
        if phase == .push, let shot = pushShot {
            // The shot slides at constant speed; each globe ahead starts moving when reached.
            let s = shot.fromCol + (Float(pushCol) - shot.fromCol) * p
            board.forEachGlobe { r, c, g in
                g.drawRow = Float(r)
                if r != pushRow {
                    g.drawCol = Float(c)
                } else if g === shot {
                    g.drawCol = s
                } else if pushFromLeft {
                    g.drawCol = max(g.fromCol, s + Float(c - pushCol))
                } else {
                    g.drawCol = min(g.fromCol, s + Float(c - pushCol))
                }
                if g.freeze > 0 { g.freeze = max(g.freeze - dt / Rules.FREEZE_TIME, 0) }
            }
            return
        }
        let t = phase == .fall ? p * p : 1 // accelerate like falling
        let moving = phase == .fall
        board.forEachGlobe { r, c, g in
            if moving {
                g.drawCol = g.fromCol + (Float(c) - g.fromCol) * t
                g.drawRow = g.fromRow + (Float(r) - g.fromRow) * t
            } else {
                g.drawCol = Float(c)
                g.drawRow = Float(r)
            }
            if g.freeze > 0 { g.freeze = max(g.freeze - dt / Rules.FREEZE_TIME, 0) }
        }
    }
}
