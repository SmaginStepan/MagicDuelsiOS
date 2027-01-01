import XCTest
@testable import DuelEngine

final class BattleTests: XCTestCase {
    private let dummy = Opponent("Test dummy", .dummy, hp: 100)

    private func run(_ b: Battle, _ seconds: Float) {
        var t: Float = 0
        while t < seconds {
            b.update(0.02)
            t += 0.02
        }
    }

    /// How long the player's cast into `lane` takes (20% quicker than a bot's with the same base).
    private func playerCast(_ lane: Int) -> Float { Rules.PLAYER_CAST_SCALE * Rules.castTime(Rules.PLAYER_CAST_TIME, lane) }

    /// Enough time for the player's shot into `lane` to be cast, fly and fully resolve.
    private func shotTime(_ lane: Int) -> Float { playerCast(lane) + Rules.FLIGHT_TIME + 2.5 }

    private func mage(_ name: String = "Test mage", castTime: Float = 1.4, idleTime: Float = 2.5, wallChance: Float = Rules.BOT_WALL_CHANCE) -> Opponent {
        Opponent(name, .mage, hp: 100, castTime: castTime, idleTime: idleTime, wallChance: wallChance)
    }

    private func shot(_ move: Move) -> Shot {
        guard case .spell(let shot) = move else { fatalError("not a spell: \(move)") }
        return shot
    }

    private func wallColumn(_ move: Move) -> Int? {
        if case .wall(let column) = move { return column }
        return nil
    }

    private func isLanded(_ e: BattleEvent) -> Bool { if case .landed = e { return true }; return false }
    private func isLaunched(_ e: BattleEvent) -> Bool { if case .launched = e { return true }; return false }
    private func isGameOver(_ e: BattleEvent) -> Bool { if case .gameOver = e { return true }; return false }
    private func isBackfire(_ e: BattleEvent) -> Bool {
        switch e {
        case .backfired, .backfireHit: return true
        default: return false
        }
    }
    private func wallStarts(_ events: [BattleEvent]) -> [Int] {
        events.compactMap { if case .wallCastStarted(_, let column) = $0 { return column }; return nil }
    }

    func testTakingASpellRefreshesItsRowAndColumn() {
        let grid = SpellGrid(KotlinRandom(1), Element.active(4))
        grid.take(2, 1)
        let gone = (0..<grid.rows).flatMap { r in
            (0..<grid.cols).filter { c in !grid.isAvailable(r, c) }.map { c in Cell(r, c) }
        }
        XCTAssertEqual(7, gone.count)
        XCTAssertTrue(gone.allSatisfy { $0.row == 2 || $0.col == 1 })
        XCTAssertEqual(7, grid.refill().count)
        XCTAssertTrue((0..<grid.rows).allSatisfy { r in (0..<grid.cols).allSatisfy { c in grid.isAvailable(r, c) } })
    }

    func testNewSpellsAreChosenWhenTheCastStartsAndArriveWhenItEnds() {
        let grid = SpellGrid(KotlinRandom(4), Element.active(4))
        XCTAssertNil(grid.upcoming(0, 0))
        grid.take(2, 1)
        var coming: [(Cell, Element)] = []
        for r in 0..<grid.rows { for c in 0..<grid.cols { if let e = grid.upcoming(r, c) { coming.append((Cell(r, c), e)) } } }
        XCTAssertEqual(7, coming.count) // row 2 and column 1
        grid.refill()
        for (cell, e) in coming { XCTAssertEqual(e, grid[cell.row, cell.col]) }
        XCTAssertNil(grid.upcoming(2, 1))
        // A cancelled cast forgets the chosen spells: the old ones come back.
        let before = grid[0, 0]
        grid.take(0, 0)
        XCTAssertTrue(grid.upcoming(0, 0) != nil)
        grid.restore()
        XCTAssertNil(grid.upcoming(0, 0))
        XCTAssertEqual(before, grid[0, 0])
    }

    func testCastingTakesItsLanesTimeAndBlocksAnotherCast() {
        let b = Battle(dummy, seed: 3, introTime: 0)
        XCTAssertTrue(b.tryCast(0, 0))
        XCTAssertFalse(b.tryCast(1, 1))
        run(b, playerCast(0) - 0.1)
        XCTAssertTrue(b.player.isCasting) // the top lane takes the longest
        run(b, 0.15)
        XCTAssertFalse(b.player.isCasting)
        XCTAssertEqual(1, b.projectiles.count)
        XCTAssertTrue(b.tryCast(1, 1))
    }

    func testFastShotsKeepTheTimeFromCastToFieldPerLane() {
        for lane in 0..<Rules.ROWS {
            for base in [Rules.PLAYER_CAST_TIME, 0.8, 15] as [Float] {
                XCTAssertEqual(base + Rules.LANE_TIME[lane], Rules.castTime(base, lane) + Rules.FLIGHT_TIME, accuracy: 0.0001)
            }
            if lane > 0 { XCTAssertTrue(Rules.castTime(2.7, lane) < Rules.castTime(2.7, lane - 1)) }
        }
        XCTAssertTrue(Rules.FLIGHT_TIME < 0.2)
    }

    func testBiggerFieldAndSlowerShotsAreWorkedOutTogether() {
        let fieldUnits: Float = 5 * Rules.FIELD_CELL_UNITS
        let laneUnits: Float = (9.75 - fieldUnits) / 2
        let flightUnits: Float = laneUnits - 0.5 - 0.5 * Rules.FIELD_CELL_UNITS
        XCTAssertEqual(6.25, fieldUnits, accuracy: 0.0001)
        XCTAssertEqual(flightUnits, Rules.FLIGHT_CELLS * Rules.FIELD_CELL_UNITS, accuracy: 0.0001)
        XCTAssertEqual(9 * 0.75, Rules.SHOT_SPEED * Rules.FIELD_CELL_UNITS, accuracy: 0.0001)
        XCTAssertEqual(flightUnits / Rules.SHOT_SCREEN_SPEED, Rules.FLIGHT_TIME, accuracy: 0.0001)
        XCTAssertEqual(7.558, playerCast(0), accuracy: 0.001)
        XCTAssertEqual(3.514, playerCast(4), accuracy: 0.001)
    }

    func testLaneCastTimesSpreadHalfAgainAsWideAsTheOriginalFlights() {
        let original: [Float] = [6.0, 5.16, 4.32, 3.47, 2.63]
        XCTAssertEqual(1.5 * (original[0] - original[4]), Rules.LANE_TIME[0] - Rules.LANE_TIME[4], accuracy: 0.001)
        XCTAssertEqual(original[2], Rules.LANE_TIME[2], accuracy: 0.0001)
        for lane in 0..<Rules.ROWS {
            XCTAssertEqual(original[2] + 1.5 * (original[lane] - original[2]), Rules.LANE_TIME[lane], accuracy: 0.001)
            if lane > 0 { XCTAssertTrue(Rules.LANE_TIME[lane] < Rules.LANE_TIME[lane - 1]) }
        }
        XCTAssertTrue(Rules.castTime(0.8, 4) > 2)
    }

    func testAShotFreezesInPlaceBeforeItFalls() {
        let board = Board.parse(".....", "....F", "....W", "....E", "....A")
        let b = Battle(dummy, seed: 3, startBoard: board, introTime: 0)
        XCTAssertTrue(b.tryCast(1, 0))
        let arrives = playerCast(1) + Rules.FLIGHT_TIME
        let slide: Float = 4 / Rules.SHOT_SPEED // from one cell outside the field to column 3
        run(b, arrives + slide + 0.1)
        XCTAssertEqual(Battle.Phase.freeze, b.phase)
        XCTAssertTrue(b.board[1, 3] != nil && !b.board[1, 3]!.inFlight)
        XCTAssertNil(b.board[4, 3])
        run(b, Rules.FREEZE_TIME - 0.2)
        XCTAssertTrue(b.board[1, 3] != nil) // still frozen in place
        run(b, 0.2 + Rules.FALL_TIME + 0.1)
        XCTAssertNil(b.board[1, 3])
        XCTAssertTrue(b.board[4, 3] != nil)
        XCTAssertTrue(b.board[4, 3]!.freeze == 0)
    }

    func testAShotThatStaysPutDoesNotWaitForItsFreeze() {
        let board = Board.parse(".....", ".....", ".....", ".....", "....F")
        let b = Battle(dummy, seed: 3, startBoard: board, introTime: 0)
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, playerCast(4) + Rules.FLIGHT_TIME + 4 / Rules.SHOT_SPEED + 0.1)
        XCTAssertEqual(Battle.Phase.idle, b.phase)
        XCTAssertTrue(b.board[4, 3]!.freeze > 0) // still freezing (drawn only)
    }

    func testAShotReachesTheFieldRightAfterItsCast() {
        let b = Battle(dummy, seed: 3, introTime: 0)
        XCTAssertTrue(b.tryCast(3, 0))
        let before = playerCast(3) + Rules.FLIGHT_TIME
        run(b, before - 0.1)
        XCTAssertTrue(!b.drainEvents().contains(where: isLanded))
        run(b, 0.2 + 5 / Rules.SHOT_SPEED)
        XCTAssertTrue(b.drainEvents().contains { if case .landed(let side, _, _, _) = $0 { return side == .player }; return false })
    }

    func testCancellingACastFiresNothingAndBringsTheSpellsBack() {
        let b = Battle(dummy, seed: 3, introTime: 0)
        let before = grid(b)
        XCTAssertFalse(b.cancelCast()) // nothing to cancel yet
        XCTAssertTrue(b.tryCast(2, 1))
        run(b, Rules.PLAYER_CAST_TIME / 2)
        XCTAssertTrue(b.cancelCast())
        XCTAssertFalse(b.player.isCasting)
        let after = grid(b)
        XCTAssertEqual(before, after)
        XCTAssertTrue((0..<b.spells.rows).allSatisfy { r in (0..<b.spells.cols).allSatisfy { c in b.spells.isAvailable(r, c) } })
        let events = b.drainEvents()
        let cancelled: [[Cell]] = events.compactMap { if case .castCancelled(_, _, _, let cells) = $0 { return cells }; return nil }
        XCTAssertEqual(1, cancelled.count)
        XCTAssertEqual(7, cancelled.first?.count)
        run(b, Rules.PLAYER_CAST_TIME + 1)
        XCTAssertTrue(b.projectiles.isEmpty)
        XCTAssertTrue(!b.drainEvents().contains(where: isLaunched))
        XCTAssertTrue(b.tryCast(0, 0))
    }

    /// A battle where your next shot (into the full bottom row) backfires and takes your last HP.
    private func downedBattle() -> Battle {
        let board = Board.parse(".....", ".....", ".....", ".....", "FWEAF")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.player.takeDamage(Rules.PLAYER_HP - Rules.BACKFIRE_DAMAGE)
        b.spells[4, 0] = .water
        XCTAssertTrue(b.tryCast(4, 0))
        let events = runCollecting(b, shotTime(4))
        XCTAssertTrue(events.contains(.playerDown))
        return b
    }

    func testTheTestWinEndsTheRoundInYourFavour() {
        let b = Battle(Opponents.forLevel(12), seed: 1, introTime: 0)
        XCTAssertTrue(b.debugWin())
        XCTAssertEqual(Side.player, b.winner)
        XCTAssertEqual(0, b.enemy.hp)
        XCTAssertTrue(b.drainEvents().contains(.gameOver(winner: .player)))
        XCTAssertFalse(b.debugWin()) // only once
        XCTAssertFalse(downedBattle().debugWin()) // not while you are down
    }

    func testAtZeroHpYouGoDownAndTheDuelPauses() {
        let b = downedBattle()
        XCTAssertTrue(b.playerDown)
        XCTAssertNil(b.winner)
        XCTAssertEqual(0, b.player.hp)
        XCTAssertFalse(b.tryCast(0, 0))
        XCTAssertTrue(!b.drainEvents().contains(where: isGameOver))
    }

    func testWhileDownNothingHurtsAndTheBotDoesNotCast() {
        let b = downedBattle()
        _ = b.drainEvents()
        run(b, 30)
        XCTAssertTrue(b.playerDown)
        XCTAssertTrue(b.projectiles.isEmpty)
        XCTAssertFalse(b.enemy.isCasting)
        XCTAssertTrue(!b.drainEvents().contains { isLaunched($0) || isGameOver($0) })
    }

    func testYourShotBecomesYourGlobeAndStartingGlobesBelongToNobody() {
        let board = Board.parse(".....", ".....", ".....", ".....", "W....")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[3, 0] = .fire
        XCTAssertTrue(b.tryCast(3, 0))
        run(b, shotTime(3))
        var owners: [Element: Side?] = [:]
        b.board.forEachGlobe { _, _, g in owners.updateValue(g.owner, forKey: g.element) }
        XCTAssertEqual(Side.player, owners[.fire] ?? nil) // drawn in your element pack
        XCTAssertTrue(owners.keys.contains(.water))
        XCTAssertNil(owners[.water] ?? nil) // the starting globe keeps the classic look
    }

    func testShotIntoFullRowBackfiresOnCaster() {
        let board = Board.parse(".....", ".....", ".....", ".....", "FWEAF")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .water
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, shotTime(4))
        XCTAssertEqual(Rules.PLAYER_HP - Rules.BACKFIRE_DAMAGE, b.player.hp)
        XCTAssertEqual(dummy.hp, b.enemy.hp)
        XCTAssertEqual("FWEAF", board.describe()[4])
    }

    func testCompletingALineDamagesTheOpponent() {
        let board = Board.parse(".....", ".....", ".....", ".....", ".FFWE")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 2] = .fire
        XCTAssertTrue(b.tryCast(4, 2))
        run(b, shotTime(4))
        XCTAssertEqual(dummy.hp - Rules.matchDamage(3, 1), b.enemy.hp)
        XCTAssertEqual(Rules.PLAYER_HP, b.player.hp)
        XCTAssertEqual("...WE", board.describe()[4])
    }

    func testDamageGrowsWithGlobesAndChainStep() {
        XCTAssertEqual(15, Rules.matchDamage(3, 1))
        XCTAssertEqual(20, Rules.matchDamage(4, 1))
        XCTAssertEqual(30, Rules.matchDamage(3, 2))
        XCTAssertEqual(60, Rules.matchDamage(4, 3))
    }

    func testChainReactionUsesMultiplier() {
        let board = Board.parse(".....", ".....", ".....", "..FF.", "W.WWF")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .water
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, shotTime(4))
        XCTAssertEqual(dummy.hp - Rules.matchDamage(4, 1) - Rules.matchDamage(3, 2), b.enemy.hp)
        XCTAssertEqual([".....", ".....", ".....", ".....", "....."], board.describe())
    }

    func testShotCrossesTheFieldFreezesThenFalls() {
        let board = Board.parse(".....", ".....", ".....", ".....", "FW...")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[0, 1] = .earth
        XCTAssertTrue(b.tryCast(0, 1))
        var landed: [BattleEvent] = []
        var t: Float = 0
        while t < shotTime(0) {
            b.update(0.02)
            t += 0.02
            landed += b.drainEvents().filter(isLanded)
        }
        XCTAssertEqual([.landed(side: .player, element: .earth, row: 0, col: 4)], landed)
        XCTAssertEqual("FW..E", board.describe()[4])
    }

    func testEnemyShotCrossesAnEmptyFieldToTheLeftEdge() {
        let m = mage(castTime: 0.3, idleTime: 60, wallChance: 0)
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(m, seed: 9, startBoard: board, introTime: 0)
        let s = shot(b.botQueue[0])
        var seconds: Float = 30 + Rules.castTime(m.castTime, s.lane)
        seconds += Rules.FLIGHT_TIME + 6 / Rules.SHOT_SPEED
        seconds += Rules.FREEZE_TIME + 1
        run(b, seconds)
        XCTAssertEqual("\(Board.code(s.element))....", board.describe()[4])
    }

    func testBotCastsTheHeadOfItsQueueThenPlansANewShotAtTheTail() {
        let m = mage(castTime: 0.5, idleTime: 0.5, wallChance: 0)
        let b = Battle(m, seed: 5, introTime: 0)
        XCTAssertEqual(Rules.BOT_SEQUENCE_LENGTH, b.botQueue.count)
        var before = b.botQueue
        var launches = 0
        var t: Float = 0
        while launches < 7 && t < 80 {
            b.update(0.02)
            t += 0.02
            for e in b.drainEvents() {
                guard case .launched(let side, let element, let lane) = e, side == .enemy else { continue }
                XCTAssertEqual(before.first, .spell(element, lane))
                let now = b.botQueue
                XCTAssertEqual(Rules.BOT_SEQUENCE_LENGTH, now.count)
                XCTAssertEqual(Array(before.dropFirst(1)), Array(now.dropLast(1)))
                before = now
                launches += 1
            }
        }
        XCTAssertEqual(7, launches)
    }

    func testBotPlanIsRandomNotARepeatingLoop() {
        let m = mage(castTime: 0.2, idleTime: 0.2, wallChance: 0)
        let plans: [[Move]] = (Int64(1)...40).map { seed in
            let b = Battle(m, seed: seed, introTime: 0)
            var fired = b.botQueue
            var t: Float = 0
            while fired.count < 20 && t < 200 && !b.playerDown {
                b.update(0.02)
                t += 0.02
                if b.drainEvents().contains(where: { if case .launched(let side, _, _) = $0 { return side == .enemy }; return false }) {
                    fired.append(b.botQueue.last!)
                }
            }
            return fired
        }.filter { $0.count >= 20 } // (In the others the idle player went down before 20 shots.)
        XCTAssertGreaterThanOrEqual(plans.count, 5)
        for fired in plans { XCTAssertTrue((5..<20).contains { fired[$0] != fired[$0 - 5] }) }
    }

    func testBotShotIntoFullRowPushesAGlobeOutAtThePlayer() {
        // A field full but for its top left corner (a completely full one loses you the duel): the bot's shot
        // into another row still pushes it toward the player.
        let m = mage(castTime: 0.3, idleTime: 40, wallChance: 0)
        func field() -> Board { Board.parse(".WEAF", "EAFWE", "FWEAF", "EAFWE", "FWEAF") }
        let seed = (1...100).first { shot(Battle(m, seed: $0, startBoard: field(), introTime: 0).botQueue[0]).lane != 0 }!
        let b = Battle(m, seed: seed, startBoard: field(), introTime: 0)
        let s = shot(b.botQueue[0])
        var events: [BattleEvent] = []
        var t: Float = 0
        var limit: Float = 20 + Rules.castTime(m.castTime, s.lane)
        limit += Rules.FLIGHT_TIME + 2
        while t < limit {
            b.update(0.02)
            t += 0.02
            events += b.drainEvents()
        }
        XCTAssertEqual(1, events.filter { $0 == .pushedOut(by: .enemy, lane: s.lane) }.count)
        XCTAssertEqual(1, events.filter {
            if case .pushOutHit(let target, let damage, _) = $0 { return target == .player && damage == Rules.PUSH_OUT_DAMAGE }
            return false
        }.count)
        XCTAssertTrue(!events.contains(where: isBackfire))
        XCTAssertEqual(100, b.enemy.hp)
        XCTAssertTrue(b.player.hp <= Rules.PLAYER_HP - Rules.PUSH_OUT_DAMAGE)
    }

    func testDummyNeverFires() {
        let b = Battle(dummy, seed: 2, introTime: 0)
        run(b, 20)
        XCTAssertTrue(!b.projectiles.contains { $0.owner == .enemy })
        XCTAssertFalse(b.enemy.isCasting)
    }

    // MARK: walls

    private func runCollecting(_ b: Battle, _ seconds: Float) -> [BattleEvent] {
        var events: [BattleEvent] = []
        var t: Float = 0
        while t < seconds {
            b.update(0.02)
            t += 0.02
            events += b.drainEvents()
        }
        return events
    }

    func testAWallCastTakesLongerThanAnySpellAndRaisesWallsInItsColumn() {
        let board = Board.parse(".....", ".....", ".....", "..F..", "..W..")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        XCTAssertTrue(b.tryCastWall(2))
        XCTAssertFalse(b.tryCast(4, 0)) // one cast at a time
        let wallTime = b.player.castTime
        XCTAssertTrue((0..<Rules.ROWS).allSatisfy { wallTime > playerCast($0) + 1.5 })
        let events = runCollecting(b, wallTime + 0.1)
        XCTAssertEqual(["..#..", "..#..", "..#..", "..F..", "..W.."], board.describe())
        XCTAssertTrue(events.contains(.wallsRaised(side: .player, column: 2, cells: [Cell(0, 2), Cell(1, 2), Cell(2, 2)])))
        XCTAssertFalse(b.player.isCasting)
    }

    func testWallsCanOnlyBeCastIntoAColumnWhoseTopCellIsFree() {
        let board = Board.parse(".F...", ".W#..", ".E#..", ".A#..", ".F#..")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        XCTAssertFalse(b.canRaiseWall(1))
        XCTAssertFalse(b.tryCastWall(1))
        XCTAssertTrue(b.canRaiseWall(2))
        XCTAssertTrue(b.tryCastWall(2))
        run(b, b.player.castTime + 0.1)
        XCTAssertEqual(".F#..", board.describe()[0])
        XCTAssertFalse(b.canRaiseWall(2))
    }

    func testWallsCanOnlyBeCastIntoTheMiddleColumns() {
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        XCTAssertEqual([1, 2, 3], Array(Rules.WALL_COLUMNS))
        XCTAssertFalse(b.canRaiseWall(0))
        XCTAssertFalse(b.canRaiseWall(4))
        XCTAssertFalse(b.tryCastWall(0))
        XCTAssertFalse(b.tryCastWall(4))
        XCTAssertTrue((1...3).allSatisfy { b.canRaiseWall($0) })
        let m = mage("Wall mage", wallChance: 1)
        for seed in 0..<20 {
            XCTAssertTrue(Battle(m, seed: Int64(seed)).botQueue.allSatisfy { Rules.WALL_COLUMNS.contains(wallColumn($0)!) })
        }
    }

    func testTheBotMovesAPlannedWallOutOfABlockedColumn() {
        let m = mage("Wall mage", castTime: 0.4, idleTime: 0.4, wallChance: 1)
        let board = Board.parse("FW.EA", "WE.AF", "EA.FW", "AF.WE", "FW.EA")
        let b = Battle(m, seed: 3, startBoard: board, introTime: 0)
        let events = runCollecting(b, 1)
        XCTAssertTrue(events.contains(.wallCastStarted(side: .enemy, column: 2)))
        XCTAssertTrue(!wallStarts(events).contains { $0 != 2 })
    }

    func testTheBotDropsAWallCastWhoseColumnFillsUpAndMovesOn() {
        let m = mage("Wall mage", castTime: 0.4, idleTime: 30, wallChance: 1)
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(m, seed: 3, startBoard: board, introTime: 0)
        let started = wallStarts(runCollecting(b, 15.1))
        XCTAssertEqual(1, started.count)
        let column = started[0]
        let next = b.botQueue[1]
        board.raiseWalls(column)
        let events = runCollecting(b, 0.1)
        XCTAssertTrue(events.contains(.wallCastCancelled(side: .enemy, column: column)))
        let again = wallStarts(events)
        XCTAssertEqual(1, again.count)
        XCTAssertTrue(again.first != column)
        XCTAssertTrue(b.enemy.isCasting)
        XCTAssertEqual(Rules.BOT_SEQUENCE_LENGTH, b.botQueue.count)
        let expected: Move = (wallColumn(next) != nil && wallColumn(next) != column) ? next : b.botQueue[0]
        XCTAssertEqual(expected, b.botQueue[0])
        XCTAssertTrue(board.describe().allSatisfy { row in row.filter { $0 == "#" }.count == 1 })
    }

    func testYouCannotCastWallsIntoTheColumnTheBotIsWalling() {
        let m = mage("Wall mage", castTime: 0.4, idleTime: 30, wallChance: 1)
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(m, seed: 3, startBoard: board, introTime: 0)
        let starts = wallStarts(runCollecting(b, 15.1))
        XCTAssertEqual(1, starts.count)
        let column = starts[0]
        XCTAssertTrue(b.canRaiseWall(column))
        XCTAssertFalse(b.canPlayerCastWall(column))
        XCTAssertFalse(b.tryCastWall(column))
        let other = Rules.WALL_COLUMNS.first { $0 != column }!
        XCTAssertTrue(b.tryCastWall(other))
    }

    func testCancellingAWallCastRaisesNothing() {
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        XCTAssertTrue(b.tryCastWall(1))
        run(b, Rules.CANCEL_DELAY + 0.1)
        XCTAssertTrue(b.cancelCast())
        run(b, 3)
        XCTAssertTrue(!board.describe().contains { $0.contains("#") })
    }

    func testAShotBreaksTheWallItReachesAndStopsThere() {
        let board = Board.parse(".....", ".....", ".....", ".....", "..#.E")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .water
        XCTAssertTrue(b.tryCast(4, 0))
        let events = runCollecting(b, shotTime(4))
        XCTAssertEqual("..W.E", board.describe()[4])
        XCTAssertFalse(board.isWall(4, 2))
        XCTAssertTrue(events.contains(.wallsBroken(cells: [Cell(4, 2)], byShot: true)))
    }

    func testYourShotPushesThroughAWallLikeTheBots() {
        let board = Board.parse(".....", ".....", ".....", ".....", "FW#..")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .earth
        XCTAssertTrue(b.tryCast(4, 0))
        let events = runCollecting(b, shotTime(4))
        XCTAssertTrue(!events.contains(where: isBackfire))
        XCTAssertTrue(events.contains(.wallsBroken(cells: [Cell(4, 2)], byShot: true)))
        XCTAssertEqual(Rules.PLAYER_HP, b.player.hp)
        XCTAssertEqual("EFW..", board.describe()[4])
    }

    func testYourShotStillBouncesOffAFullRowWithoutWalls() {
        let board = Board.parse(".....", ".....", ".....", ".....", "FWAFW")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .earth
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, shotTime(4))
        XCTAssertEqual(Rules.PLAYER_HP - Rules.BACKFIRE_DAMAGE, b.player.hp)
        XCTAssertEqual("FWAFW", board.describe()[4])
    }

    func testABotShotPushesThroughTheFirstWallOfAFullRow() {
        let board = Board.parse("EA#WF", "WF#EA", "EA#WF", "WF#EA", "EA#WF")
        let m = mage(castTime: 0.3, idleTime: 40, wallChance: 0)
        let b = Battle(m, seed: 4, startBoard: board, introTime: 0)
        let lane = shot(b.botQueue[0]).lane
        let before = Array(board.describe()[lane])
        var seconds: Float = 20 + Rules.castTime(m.castTime, lane)
        seconds += Rules.FLIGHT_TIME + 0.5
        let events = runCollecting(b, seconds)
        XCTAssertTrue(!events.contains(where: isBackfire))
        XCTAssertTrue(events.contains(.wallsBroken(cells: [Cell(lane, 2)], byShot: true)))
        XCTAssertFalse(board.isWall(lane, 2))
        XCTAssertEqual(100, b.enemy.hp)
        XCTAssertEqual(String(before[0..<2] + before[3..<5]), String(board.describe()[lane].prefix(4)))
        // That leaves the field full (globes everywhere), which loses you the duel.
        XCTAssertTrue(events.contains(.fieldFull))
        XCTAssertTrue(b.playerDown)
    }

    func testAFullFieldLosesTheDuelAgainstABot() {
        // Your fire fills the last cell and makes no line: the field is full, so you lose at once, as at 0 HP.
        for opponent in [sleepyMage(), dummy] {
            let board = Board.parse("AAWWA", "AAWWA", "EEFFE", "EEFFE", ".AWWA")
            let b = Battle(opponent, seed: 1, startBoard: board, introTime: 0)
            XCTAssertTrue(b.fullFieldLoses)
            let events = fireBelow(b)
            XCTAssertEqual([.fieldFull, .playerDown], events.filter { $0 == .fieldFull || $0 == .playerDown })
            XCTAssertTrue(b.playerDown)
            XCTAssertEqual(0, b.player.hp)
            XCTAssertEqual(opponent.hp, b.enemy.hp)
            XCTAssertEqual("FAWWA", board.describe()[4])
        }
        // Online a full field is a draw instead (PvpTests).
        XCTAssertFalse(Battle(Pvp.opponent("Other"), seed: 1, pvp: PvpSetup(.player, 1, 2)).fullFieldLoses)
    }

    func testLeavingABotDuelThatIsOnLosesIt() {
        let b = Battle(sleepyMage(), seed: 1, introTime: 0.5)
        XCTAssertFalse(b.inProgress, "not yet: the intro is still on")
        run(b, 0.6)
        XCTAssertTrue(b.inProgress)
        XCTAssertTrue(b.forfeit())
        XCTAssertTrue(b.playerDown)
        XCTAssertEqual(0, b.player.hp)
        XCTAssertTrue(b.drainEvents().contains(.playerDown))
        XCTAssertFalse(b.inProgress)
        XCTAssertFalse(b.forfeit(), "once is enough")
        // Online there is no forfeit: leaving there is giving up.
        let online = Battle(Pvp.opponent("Other"), seed: 1, introTime: 0, pvp: PvpSetup(.player, 1, 2))
        XCTAssertFalse(online.inProgress)
        XCTAssertFalse(online.forfeit())
    }

    func testAFieldWithAnEmptyCellLeftLosesNothing() {
        // Your fire stops against the water in the top row; the corner beside it stays empty.
        let board = Board.parse("..WWA", "AAWWA", "EEFFE", "EEFFE", "AAWWA")
        let b = Battle(sleepyMage(), seed: 1, startBoard: board, introTime: 0)
        b.spells[0, 0] = .fire
        XCTAssertTrue(b.tryCast(0, 0))
        let events = runCollecting(b, shotTime(0) + 1)
        XCTAssertFalse(events.contains { $0 == .fieldFull || $0 == .playerDown })
        XCTAssertEqual(".FWWA", board.describe()[0])
        XCTAssertEqual(Rules.PLAYER_HP, b.player.hp)
    }

    func testAnExplosionBreaksTheWallBesideIt() {
        let board = Board.parse(".....", ".....", ".....", "...E.", ".FF#.")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .fire
        XCTAssertTrue(b.tryCast(4, 0))
        let events = runCollecting(b, shotTime(4))
        XCTAssertEqual(dummy.hp - Rules.matchDamage(3, 1), b.enemy.hp)
        XCTAssertTrue(events.contains(.wallsBroken(cells: [Cell(4, 3)], byShot: false)))
        XCTAssertEqual([".....", ".....", ".....", ".....", "...E."], board.describe())
    }

    func testAWallFallsIntoTheGapAPushLeavesBelowIt() {
        let board = Board.parse(".....", ".....", ".....", "#....", "F.F..")
        let b = Battle(dummy, seed: 1, startBoard: board, introTime: 0)
        b.spells[4, 0] = .fire
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, shotTime(4))
        XCTAssertEqual(dummy.hp - Rules.matchDamage(3, 1), b.enemy.hp)
        XCTAssertEqual([".....", ".....", ".....", ".....", "#...."], board.describe())
    }

    func testTheBotConjuresWallsToo() {
        let m = mage("Wall mage", castTime: 0.4, idleTime: 0.4, wallChance: 1)
        let board = Board.parse(".....", ".....", ".....", ".....", ".....")
        let b = Battle(m, seed: 3, startBoard: board, introTime: 0)
        XCTAssertTrue(b.botQueue.allSatisfy { wallColumn($0) != nil })
        let column = wallColumn(b.botQueue[0])!
        var seconds: Float = 0.3 + Rules.wallCastTime(m.castTime)
        seconds += 0.3
        let events = runCollecting(b, seconds)
        XCTAssertTrue(events.contains(.wallCastStarted(side: .enemy, column: column)))
        XCTAssertTrue(events.contains {
            if case .wallsRaised(let side, let col, let cells) = $0 { return side == .enemy && col == column && cells.count == 5 }
            return false
        })
        XCTAssertTrue(board.describe().allSatisfy { Array($0)[column] == "#" })
    }

    // MARK: refresh all and cancelling

    private func grid(_ b: Battle) -> [[Element]] {
        (0..<b.spells.rows).map { r in (0..<b.spells.cols).map { c in b.spells[r, c] } }
    }

    private func upcoming(_ b: Battle) -> [[Element?]] {
        (0..<b.spells.rows).map { r in (0..<b.spells.cols).map { c in b.spells.upcoming(r, c) } }
    }

    private func refreshCells(_ events: [BattleEvent]) -> [[Cell]] {
        events.compactMap { if case .refreshCancelled(let cells) = $0 { return cells }; return nil }
    }

    func testACastCanOnlyBeCancelledAfterASecond() {
        let b = Battle(dummy, seed: 3, introTime: 0)
        XCTAssertTrue(b.tryCast(4, 0))
        run(b, Rules.CANCEL_DELAY - 0.1)
        XCTAssertFalse(b.cancelCast())
        XCTAssertTrue(b.player.isCasting)
        run(b, 0.2)
        XCTAssertTrue(b.cancelCast())
    }

    func testRefreshAllTakesTheQuickestSpellsTimeAndReplacesEverySpell() {
        let b = Battle(dummy, seed: 5, introTime: 0)
        XCTAssertTrue(b.tryRefreshAll())
        XCTAssertEqual(b.player.shortestCastTime, b.player.castTime, accuracy: 1e-4)
        let plan = upcoming(b)
        XCTAssertTrue(plan.joined().allSatisfy { $0 != nil })
        XCTAssertFalse(b.tryCast(0, 0))
        XCTAssertFalse(b.tryRefreshAll())
        run(b, b.player.shortestCastTime + 0.1)
        XCTAssertFalse(b.player.isCasting)
        XCTAssertEqual(plan, grid(b).map { $0.map(Optional.some) })
        let events = b.drainEvents()
        let refilled: [[Cell]] = events.compactMap { if case .spellsRefilled(let cells) = $0 { return cells }; return nil }
        XCTAssertEqual(1, refilled.count)
        XCTAssertEqual(15, refilled.first?.count)
        XCTAssertTrue(events.contains(.refreshDone))
        XCTAssertTrue(b.projectiles.isEmpty) // nothing is fired
    }

    func testACancelledRefreshBringsTheSameSpellsNextTimeAndRestsASecond() {
        let b = Battle(dummy, seed: 7, introTime: 0)
        let before = grid(b)
        XCTAssertTrue(b.tryRefreshAll())
        let plan = upcoming(b)
        run(b, Rules.CANCEL_DELAY + 0.1)
        XCTAssertTrue(b.cancelCast())
        XCTAssertEqual(before, grid(b)) // the old spells are back
        let cancelled = refreshCells(b.drainEvents())
        XCTAssertEqual(1, cancelled.count)
        XCTAssertEqual(15, cancelled.first?.count)
        XCTAssertTrue(b.refreshResting)
        XCTAssertFalse(b.tryRefreshAll())
        run(b, Rules.REFRESH_REST + 0.05)
        XCTAssertTrue(b.canRefreshAll())
        XCTAssertTrue(b.tryRefreshAll())
        XCTAssertEqual(plan, upcoming(b))
        run(b, b.player.shortestCastTime + 0.1)
        XCTAssertEqual(plan, grid(b).map { $0.map(Optional.some) })
    }

    func testRefreshAllUnlocksWithTheWalls() {
        let first = Battle(Opponents.forLevel(0), seed: 1, introTime: 0)
        XCTAssertFalse(first.refreshUnlocked)
        XCTAssertFalse(first.tryRefreshAll())
        let second = Battle(Opponents.forLevel(1), seed: 1, introTime: 0)
        XCTAssertTrue(second.refreshUnlocked)
        XCTAssertTrue(second.tryRefreshAll())
    }

    // MARK: the cleared field

    /// A mage who hardly ever casts, so that only your shots matter.
    private func sleepyMage(_ hp: Int = 100) -> Opponent { Opponent("Test mage", .mage, hp: hp, idleTime: 1000, wallChance: 0) }

    /// Your fire into the bottom lane, played until everything has come to rest.
    private func fireBelow(_ b: Battle) -> [BattleEvent] {
        b.spells[4, 0] = .fire
        XCTAssertTrue(b.tryCast(4, 0))
        var events: [BattleEvent] = []
        var t: Float = 0
        while t < shotTime(4) + Rules.CLEAR_TIME + Rules.REFILL_FALL_TIME {
            b.update(0.02)
            events += b.drainEvents()
            t += 0.02
        }
        return events
    }

    private func cleared(_ events: [BattleEvent]) -> [BattleEvent] {
        events.filter { if case .fieldCleared = $0 { return true }; return false }
    }

    func testClearingTheFieldHitsTheOpponentAndBringsNewGlobes() {
        for seed in Int64(1)...40 {
            let board = Board.parse(".....", ".....", ".....", ".....", "...FF")
            let b = Battle(sleepyMage(), seed: seed, startBoard: board, introTime: 0)
            let events = fireBelow(b)
            XCTAssertEqual([.fieldCleared(by: .player, damage: Rules.CLEAR_DAMAGE, globes: [], elements: [], walls: [])], cleared(events))
            XCTAssertEqual(1, events.filter { $0 == .fieldRefilled }.count)
            XCTAssertEqual(100 - Rules.matchDamage(3, 1) - 30, b.enemy.hp)
            XCTAssertTrue((Rules.REFILL_GLOBES...15).contains(board.globeCount))
            XCTAssertTrue(board.findMatches().isEmpty)
            XCTAssertTrue(b.still)
        }
    }

    func testFiveGlobesAreTooFewAndSixAreNot() {
        for (top, left) in [("...E.", 5), ("...EA", 6)] {
            let board = Board.parse(".....", top, "...AW", "...WE", "...FF")
            let b = Battle(sleepyMage(), seed: 1, startBoard: board, introTime: 0)
            XCTAssertEqual(left, b.board.globeCount - 2)
            XCTAssertEqual(left == 5 ? 1 : 0, cleared(fireBelow(b)).count)
            XCTAssertEqual(left == 5 ? 55 : 85, b.enemy.hp)
        }
    }

    func testWallsThatAreLeftGoTooAndTheHitCanWin() {
        let board = Board.parse(".....", ".....", ".....", "#....", "F.F..")
        let b = Battle(sleepyMage(), seed: 1, startBoard: board, introTime: 0)
        XCTAssertEqual([.fieldCleared(by: .player, damage: 30, globes: [], elements: [], walls: [Cell(4, 0)])], cleared(fireBelow(b)))
        XCTAssertTrue(board.describe().allSatisfy { !$0.contains("#") })

        let last = Board.parse(".....", ".....", ".....", ".....", "...FF")
        let w = Battle(sleepyMage(40), seed: 1, startBoard: last, introTime: 0)
        XCTAssertFalse(fireBelow(w).contains(.fieldRefilled))
        XCTAssertEqual(.player, w.winner)
        XCTAssertTrue(last.isClear())
    }

    func testTheClearingRuleIsNotForTheFirstLevelAndOnlineDuels() {
        for pvp in [nil, PvpSetup(.player, 1, 2)] {
            let board = Board.parse(".....", ".....", ".....", ".....", "...FF")
            let b = Battle(pvp == nil ? dummy : sleepyMage(Rules.PLAYER_HP), seed: 1, startBoard: board, introTime: 0, pvp: pvp)
            XCTAssertFalse(b.clearHits)
            XCTAssertNil(b.globesToClear)
            XCTAssertTrue(cleared(fireBelow(b)).isEmpty)
            XCTAssertTrue(board.isClear())
        }
        XCTAssertFalse(Battle(Opponents.forLevel(0)).clearHits)
        XCTAssertTrue((1...60).allSatisfy { Battle(Opponents.forLevel($0)).clearHits })
    }

    func testABotsCastsTakeALittleLess() {
        for (level, share) in [(19, 0.935), (2, 0.85 * 0.935)] as [(Int, Float)] {
            let b = Battle(Opponents.forLevel(level), seed: 1)
            let base = b.opponent.castTime
            for lane in 0..<Rules.ROWS {
                XCTAssertEqual(share * Rules.castTime(base, lane), b.enemy.castTimeOf(.spell(.fire, lane)), accuracy: 1e-4)
            }
            XCTAssertEqual(share * Rules.wallCastTime(base), b.enemy.castTimeOf(.wall(column: 2)), accuracy: 1e-4)
        }
    }
}
