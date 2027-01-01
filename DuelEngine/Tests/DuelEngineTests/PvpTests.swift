import XCTest
@testable import DuelEngine

final class PvpTests: XCTestCase {
    /// Plays a duel of random taps through the server's copy and seat 1's mirrored copy; the two must
    /// stay exact mirror images, tick by tick, to the same end.
    @discardableResult
    private func playMirrored(_ seed: Int64, tapChance: Float = 0.04) -> Battle {
        let random = KotlinRandom(seed)
        let boardSeed = random.nextLong()
        let first = random.nextLong()
        let seeds = [first, random.nextLong()]
        let server = Pvp.battle(seat: 0, boardSeed: boardSeed, seeds: seeds, opponentName: "B")
        let mirror = Pvp.battle(seat: 1, boardSeed: boardSeed, seeds: seeds, opponentName: "A")
        XCTAssertEqual(server.stateHash(mirrored: false), mirror.stateHash(mirrored: true))
        var tick = 0
        while !server.over && tick < Int(Pvp.TIME_LIMIT + 5) * Pvp.TICK_RATE {
            if random.nextFloat() < tapChance {
                let seat = random.nextInt(2)
                let input: PvpInput
                switch random.nextInt(10) {
                case 0: input = .cancel
                case 1: input = .wall(column: random.nextInt(Rules.COLS))
                case 2: input = .refresh
                default:
                    let row = random.nextInt(Rules.GRID_ROWS)
                    input = .cast(row: row, col: random.nextInt(Rules.GRID_COLS))
                }
                let serverSide = Pvp.sideOf(seat, 0)
                let allowed = server.allows(serverSide, input)
                let applied = server.apply(serverSide, input)
                XCTAssertEqual(allowed, applied, "allows() and apply() disagree at tick \(tick): \(input)")
                if applied {
                    XCTAssertTrue(mirror.apply(Pvp.sideOf(seat, 1), input.mirrored()), "seat 1's copy refused \(input) at tick \(tick)")
                }
            }
            server.update(Pvp.TICK)
            mirror.update(Pvp.TICK)
            tick += 1
            let a = server.stateHash(mirrored: false)
            let b = mirror.stateHash(mirrored: true)
            let boards = server.board.describe()
            let reversed = mirror.board.describe().map { String($0.reversed()) }
            if a != b || boards != reversed {
                XCTAssertEqual(a, b, "diverged at tick \(tick) (seed \(seed))")
                XCTAssertEqual(boards, reversed)
                return server
            }
        }
        XCTAssertEqual(server.over, mirror.over)
        XCTAssertEqual(server.drawn, mirror.drawn)
        XCTAssertEqual(server.winner, mirror.winner?.opponent)
        XCTAssertEqual(server.endReason, mirror.endReason)
        return server
    }

    func testSeatCopiesStayMirrorImages() {
        var decided = 0
        for i in 0..<40 {
            let end = playMirrored(1000 + Int64(i))
            if end.winner != nil { decided += 1 }
        }
        XCTAssertTrue(decided > 20, "most random duels should end by HP before the time limit: \(decided)")
    }

    func testBusyDuelsStayMirrorImages() {
        for i in 0..<15 { playMirrored(5000 + Int64(i), tapChance: 0.3) }
    }

    func testTimeLimitDecidesByHp() {
        let b = Pvp.battle(seat: 0, boardSeed: 1, seeds: [2, 3], opponentName: "B", timeLimit: 2)
        for _ in 0..<(Int((Pvp.INTRO_TIME + 2) * Float(Pvp.TICK_RATE)) + 2) { b.update(Pvp.TICK) }
        XCTAssertTrue(b.over)
        XCTAssertTrue(b.drawn) // nobody cast: equal HP
        XCTAssertEqual(EndReason.time, b.endReason)
        XCTAssertEqual(0, b.timeLeft)
    }

    func testSurrenderEndsAtOnce() {
        let b = Pvp.battle(seat: 1, boardSeed: 1, seeds: [2, 3], opponentName: "A")
        XCTAssertTrue(b.apply(.enemy, .surrender))
        XCTAssertEqual(Side.player, b.winner)
        XCTAssertEqual(EndReason.surrender, b.endReason)
        XCTAssertFalse(b.apply(.player, .surrender))
    }

    func testBothSidesPlayByThePlayersRules() {
        let b = Pvp.battle(seat: 0, boardSeed: 7, seeds: [8, 9], opponentName: "B")
        for _ in 0..<(Int(Pvp.INTRO_TIME * Float(Pvp.TICK_RATE)) + 1) { b.update(Pvp.TICK) }
        XCTAssertEqual(Rules.PLAYER_HP, b.enemy.hp)
        XCTAssertTrue(b.apply(.enemy, .cast(row: 4, col: 0)))
        XCTAssertEqual(Rules.PLAYER_CAST_SCALE * Rules.castTime(Rules.PLAYER_CAST_TIME, 4), b.enemy.castTime, accuracy: 1e-5)
        XCTAssertTrue(b.botQueue.isEmpty)
        XCTAssertFalse(b.debugWin())
    }

    func testLeaguesFollowTheShownRating() {
        XCTAssertEqual(0, Pvp.league(0))
        XCTAssertEqual(0, Pvp.league(999))
        XCTAssertEqual(1, Pvp.league(1000))
        XCTAssertEqual(2, Pvp.league(1399))
        XCTAssertEqual(3, Pvp.league(1400))
        XCTAssertEqual(4, Pvp.league(2500))
    }

    /// A field full of globes with no line of three: every shot into it would backfire.
    private func fullBoard() -> Board {
        let e = Element.active(Rules.START_ELEMENTS)
        let (a, b, c, d) = (e[0], e[1], e[2], e[3])
        let pattern = [[a, a, b, b, a], [a, a, b, b, a], [c, c, d, d, c], [c, c, d, d, c], [a, a, b, b, a]]
        let board = Board()
        for r in 0..<board.rows { for col in 0..<board.cols { board[r, col] = Globe(pattern[r][col]) } }
        return board
    }

    private func pvpBattle(_ board: Board) -> Battle {
        Battle(Pvp.opponent("B"), startBoard: board, introTime: Pvp.INTRO_TIME, pvp: PvpSetup(.player, 1, 2))
    }

    private func runFor(_ b: Battle, _ seconds: Float) {
        for _ in 0..<Int(seconds * Float(Pvp.TICK_RATE)) { b.update(Pvp.TICK) }
    }

    func testAFullFieldIsAStalemateDraw() {
        let b = pvpBattle(fullBoard())
        runFor(b, Pvp.INTRO_TIME + 0.1)
        XCTAssertTrue(b.over)
        XCTAssertTrue(b.drawn)
        XCTAssertEqual(EndReason.stalemate, b.endReason)
        XCTAssertEqual(Rules.PLAYER_HP, b.player.hp)
        XCTAssertEqual(Rules.PLAYER_HP, b.enemy.hp)
        let ladder = Battle(Pvp.opponent("B"), startBoard: fullBoard(), introTime: Pvp.INTRO_TIME)
        runFor(ladder, Pvp.INTRO_TIME + 1)
        XCTAssertFalse(ladder.drawn)
    }

    func testAWallOrAnEmptyCellIsNoStalemate() {
        let walled = fullBoard()
        walled[4, 2] = nil
        walled.raiseWalls(2)
        let b = pvpBattle(walled)
        runFor(b, Pvp.INTRO_TIME + 3)
        XCTAssertFalse(b.over)
        let holed = fullBoard()
        holed[0, 0] = nil
        let gap = pvpBattle(holed)
        runFor(gap, Pvp.INTRO_TIME + 3)
        XCTAssertFalse(gap.over)
    }

    func testTheShotThatFillsTheFieldEndsItInADraw() {
        let holed = fullBoard()
        holed[0, 0] = nil
        let b = pvpBattle(holed)
        runFor(b, Pvp.INTRO_TIME + 0.1)
        XCTAssertTrue(b.apply(.player, .cast(row: 0, col: 0)))
        var t: Float = 0
        while !b.over && t < 15 {
            b.update(Pvp.TICK)
            t += Pvp.TICK
        }
        XCTAssertTrue(b.drawn)
        XCTAssertEqual(EndReason.stalemate, b.endReason)
        XCTAssertTrue(b.board[0, 0] != nil)
        XCTAssertEqual(Rules.PLAYER_HP, b.player.hp)
    }

    func testChecksumsAreTakenBeforeTheTicksTaps() {
        let seeds: [Int64] = [11, 22]
        let server = Pvp.battle(seat: 0, boardSeed: 7, seeds: seeds, opponentName: "B")
        let phone = PvpDuel(seat: 0, boardSeed: 7, seeds: seeds, opponentName: "B")
        let n = 2 * Pvp.TICK_RATE // past the intro
        for _ in 0..<n { server.update(Pvp.TICK) }
        let atN = server.stateHash(mirrored: false)
        let tap = PvpInput.cast(row: Rules.GRID_ROWS - 1, col: 0)
        XCTAssertTrue(server.apply(.player, tap))
        phone.onTap(n, 0, tap)
        phone.onTick(n + 2)
        phone.advance(n + 2)
        XCTAssertEqual(n, phone.tick - 2)
        let sums = phone.takeChecksums()
        XCTAssertEqual([Pvp.TICK_RATE, n], sums.map { $0.tick })
        XCTAssertEqual(atN, sums.last?.hash)
        XCTAssertTrue(phone.battle.player.isCasting) // the tap was applied, just after the checksum
        XCTAssertEqual(0, phone.mismatches)
        XCTAssertTrue(phone.takeChecksums().isEmpty)
    }
}
