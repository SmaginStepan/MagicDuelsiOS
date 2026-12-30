import XCTest
@testable import DuelEngine

final class TutorialTests: XCTestCase {
    func testHintsFollowWhatThePlayerDoes() {
        let t = Tutorial()
        XCTAssertEqual(Tutorial.TAP_SPELL, t.hint)
        t.onEvent(.castStarted(side: .player, element: .fire, lane: 2))
        XCTAssertEqual(Tutorial.WATCH_SHOT, t.hint)

        // The first shot explodes: the line hint says why, and stays to be read.
        t.onEvent(.landed(side: .player, element: .fire, row: 2, col: 4))
        XCTAssertEqual(Tutorial.MAKE_LINE, t.hint)

        t.onEvent(explosion(1))
        t.onEvent(explosion(2))
        XCTAssertEqual(Tutorial.MAKE_LINE, t.hint)
        t.update(Tutorial.LINE_HINT_TIME + 0.1)
        XCTAssertEqual(Tutorial.DAMAGE, t.hint)

        t.update(Tutorial.DAMAGE_HINT_TIME + 0.1)
        XCTAssertEqual(Tutorial.Step.done, t.step)
        XCTAssertNil(t.hint)
    }

    private func explosion(_ chain: Int = 1) -> BattleEvent {
        .matched(cells: [Cell(4, 0)], elements: [.fire], target: .enemy, damage: 15 * chain, chain: chain)
    }

    func testTheHandStaysUntilTheDuelEnds() {
        let t = Tutorial()
        XCTAssertEqual(.spell, t.pointsAt)
        t.onEvent(.castStarted(side: .player, element: .fire, lane: 2))
        t.onEvent(.landed(side: .player, element: .fire, row: 2, col: 4))
        t.onEvent(explosion())
        t.update(Tutorial.LINE_HINT_TIME + 0.1)
        t.update(Tutorial.DAMAGE_HINT_TIME + 0.1)
        XCTAssertTrue(t.done)
        XCTAssertEqual(.spell, t.pointsAt)
        t.onEvent(.gameOver(winner: .player))
        XCTAssertNil(t.pointsAt)
    }

    func testWhicheverSpellIsCastFirstItExplodesALineOfItsOwn() {
        for row in 0..<Rules.GRID_ROWS {
            for col in 0..<Rules.GRID_COLS {
                let b = Tutorial.battle(seed: 1)
                XCTAssertTrue(b.board.findMatches().isEmpty)
                XCTAssertFalse(b.board.mirrored().mirrored().applyGravity())
                while !b.started { b.update(0.05) }
                let element = b.spells[row, col]
                XCTAssertTrue(b.tryCast(row, col))
                var events: [BattleEvent] = []
                while b.player.isCasting || !b.still {
                    b.update(0.05)
                    events += b.drainEvents()
                }
                let first = events.compactMap { e -> [Element]? in
                    if case .matched(_, let elements, _, _, _) = e { return elements }
                    return nil
                }.first
                XCTAssertGreaterThanOrEqual(first?.filter { $0 == element }.count ?? 0, 3, "\(row) \(col)")
                XCTAssertEqual(40 - 15, b.enemy.hp, "\(row) \(col)")
            }
        }
    }

    func testFollowingTheHandBeatsTheDummyInAFewCasts() {
        for seed in Int64(1)...60 {
            let b = Tutorial.battle(seed: seed)
            var casts = 0
            var frames = 0
            while !b.over && frames < 4000 {
                frames += 1
                b.update(0.05)
                let backfired = b.drainEvents().contains { if case .backfired = $0 { return true } else { return false } }
                XCTAssertFalse(backfired)
                if !b.still { continue }
                guard let cell = Aim.bestCast(b) else { continue }
                XCTAssertTrue(b.tryCast(cell.row, cell.col))
                casts += 1
            }
            XCTAssertEqual(.player, b.winner)
            XCTAssertTrue((3...4).contains(casts), "seed \(seed) took \(casts)")
        }
    }

    func testCancellingTheFirstCastGoesBackToTheTapHint() {
        let t = Tutorial()
        t.onEvent(.castStarted(side: .player, element: .fire, lane: 1))
        t.onEvent(.castCancelled(side: .player, element: .fire, lane: 1, cells: []))
        XCTAssertEqual(Tutorial.TAP_SPELL, t.hint)
    }

    func testEnemyCastsDoNotAdvanceTheTutorial() {
        let t = Tutorial()
        t.onEvent(.castStarted(side: .enemy, element: .water, lane: 0))
        XCTAssertEqual(Tutorial.Step.tapSpell, t.step)
    }

    func testBackfireShowsItsOwnHintForAWhile() {
        let t = Tutorial()
        t.onEvent(.castStarted(side: .player, element: .water, lane: 4))
        t.onEvent(.backfired(side: .player, lane: 4))
        XCTAssertEqual(Tutorial.BACKFIRE, t.hint)
        t.update(Tutorial.BACKFIRE_HINT_TIME + 0.1)
        XCTAssertEqual(Tutorial.MAKE_LINE, t.hint)
    }

    func testALaterExplosionMovesOnToDamage() {
        let t = Tutorial()
        t.onEvent(.castStarted(side: .player, element: .earth, lane: 4))
        t.onEvent(.landed(side: .player, element: .earth, row: 4, col: 0))
        XCTAssertEqual(Tutorial.MAKE_LINE, t.hint)
        t.onEvent(.castStarted(side: .player, element: .earth, lane: 4))
        t.onEvent(.landed(side: .player, element: .earth, row: 4, col: 0))
        t.onEvent(.matched(cells: [Cell(4, 0)], elements: [.earth], target: .enemy, damage: 15, chain: 1))
        XCTAssertEqual(Tutorial.DAMAGE, t.hint)
    }

    func testEndOfTheDuelEndsTheTutorial() {
        let t = Tutorial()
        t.onEvent(.gameOver(winner: .player))
        XCTAssertNil(t.hint)
    }

    func testWallsAreLockedOnTheFirstDuelAndUnlockOnTheSecond() {
        XCTAssertFalse(Opponents.forLevel(0).walls)
        XCTAssertTrue(Opponents.forLevel(1).walls)
        XCTAssertTrue(Opponents.forLevel(2).walls)
        let first = Battle(Opponents.forLevel(0), seed: 1, introTime: 0)
        XCTAssertFalse(first.canRaiseWall(1))
        XCTAssertFalse(first.tryCastWall(1))
        let second = Battle(Opponents.forLevel(1), seed: 1, startBoard: Board.parse(".....", ".....", ".....", ".....", "....."), introTime: 0)
        XCTAssertTrue(second.tryCastWall(1))
    }

    /// A walls lesson in its prepared duel, past the intro, played as the screen plays it.
    private final class WallsDuel {
        let battle: Battle
        let lesson: WallTutorial
        var events: [BattleEvent] = []
        var hints: [String] = []

        init(_ seed: Int64 = 1) {
            battle = WallTutorial.battle(seed: seed)
            lesson = WallTutorial(battle)
            while !battle.started { step() }
        }

        func step() {
            battle.update(0.05)
            for e in battle.drainEvents() {
                events.append(e)
                lesson.onEvent(e)
            }
            lesson.update(0.05)
            if let hint = lesson.hint, !hints.contains(hint) { hints.append(hint) }
        }

        /// Until the player can act again and the hand is out.
        func settle() {
            repeat { step() } while !battle.over && !(battle.still && !battle.player.isCasting && lesson.pointsAt != nil)
        }

        func grid() -> [String] {
            (0..<5).map { r in String((0..<3).map { Board.code(battle.spells[r, $0]) }) }
        }

        /// Does what the hand shows.
        func followHand(file: StaticString = #filePath, line: UInt = #line) {
            switch lesson.pointsAt {
            case .wall: XCTAssertTrue(battle.tryCastWall(Aim.bestWall(battle)!), file: file, line: line)
            case .refresh: XCTAssertTrue(battle.tryRefreshAll(), file: file, line: line)
            default:
                let cell = Aim.bestCast(battle)!
                XCTAssertTrue(battle.tryCast(cell.row, cell.col), file: file, line: line)
            }
            settle()
        }
    }

    func testNoSpellExplodesAnythingOnLevel2UntilWallsAreUp() {
        let b = WallTutorial.battle(seed: 1)
        XCTAssertTrue(b.board.findMatches().isEmpty)
        XCTAssertFalse(b.board.mirrored().mirrored().applyGravity())
        for row in 0..<Rules.GRID_ROWS {
            for col in 0..<Rules.GRID_COLS {
                XCTAssertFalse(Aim.backfires(b.board, row), "\(row) \(col)")
                XCTAssertEqual(0, Aim.damageOf(b.board.mirrored().mirrored(), row, b.spells[row, col]), "\(row) \(col)")
            }
        }
    }

    func testFollowingTheHandOnLevel2IsWallsSpellRefreshSpell() {
        for seed in Int64(1)...40 {
            let d = WallsDuel(seed)
            XCTAssertEqual(WallTutorial.TAP_WALL, d.lesson.hint)
            XCTAssertEqual(.wall, d.lesson.pointsAt)
            XCTAssertEqual(1, Aim.bestWall(d.battle))
            d.followHand()
            // The walls make one spell strong: 4 fires, then 5 waters as a chain.
            XCTAssertEqual(.spell, d.lesson.pointsAt)
            XCTAssertEqual(WallTutorial.USE_WALL, d.lesson.hint)
            XCTAssertEqual(5, d.battle.globesToClear)
            d.followHand()
            XCTAssertEqual(130 - 70 - 30, d.battle.enemy.hp, "seed \(seed)")
            XCTAssertEqual(WallTutorial.REFILL, d.battle.board.describe())
            XCTAssertEqual(5, d.battle.globesToClear)
            // Nothing fits now, so the hand is on Refresh all; the hint about the cleared field stays a while.
            XCTAssertEqual(0, Aim.bestDamage(d.battle), "seed \(seed) \(d.grid())")
            XCTAssertEqual(.refresh, d.lesson.pointsAt)
            XCTAssertEqual(WallTutorial.CLEARED, d.lesson.hint)
            if seed % 2 == 0 {
                for _ in 0..<Int(WallTutorial.CLEARED_HINT_TIME / 0.05) { d.step() }
                XCTAssertEqual(WallTutorial.TAP_REFRESH, d.lesson.hint)
                XCTAssertEqual(.refresh, d.lesson.pointsAt)
            }
            d.followHand()
            XCTAssertTrue(d.lesson.refreshTaught)
            XCTAssertEqual(.spell, d.lesson.pointsAt)
            XCTAssertEqual(WallTutorial.FINISH, d.lesson.hint)
            XCTAssertFalse(d.lesson.done)
            XCTAssertGreaterThanOrEqual(Aim.bestDamage(d.battle), 100)
            d.followHand()
            XCTAssertEqual(.player, d.battle.winner, "seed \(seed)")
            XCTAssertTrue(d.lesson.done)
            XCTAssertTrue(d.lesson.refreshSeen)
            XCTAssertNil(d.lesson.hint)
            XCTAssertNil(d.lesson.pointsAt)
            XCTAssertEqual([WallTutorial.TAP_WALL, WallTutorial.WATCH_WALL, WallTutorial.USE_WALL, WallTutorial.HOW_THEY_BREAK,
                            WallTutorial.CLEARED, WallTutorial.TAP_REFRESH, WallTutorial.FINISH], d.hints)
        }
    }

    func testWhicheverWallButtonIsTappedTheNextSpellExplodesALineAndTheHandStillWins() {
        for column in Rules.WALL_COLUMNS {
            for seed in Int64(1)...40 {
                let d = WallsDuel(seed)
                XCTAssertTrue(d.battle.tryCastWall(column))
                d.settle()
                d.followHand()
                XCTAssertLessThanOrEqual(d.battle.enemy.hp, 130 - 25, "column \(column)")
                var moves = 2
                while !d.battle.over && moves < 30 {
                    d.followHand()
                    moves += 1
                }
                XCTAssertLessThanOrEqual(moves, 10, "column \(column) seed \(seed)")
                XCTAssertFalse(d.events.contains { if case .backfired = $0 { return true } else { return false } })
            }
        }
    }

    func testAPlayerWhoIgnoresTheHandIsStillLedToTheWin() {
        for seed in Int64(1)...40 {
            for row in 0..<Rules.GRID_ROWS {
                let d = WallsDuel(seed)
                XCTAssertTrue(d.battle.tryCast(row, 0)) // a spell before any walls
                d.settle()
                XCTAssertEqual(.tapWall, d.lesson.step)
                var moves = 1
                while !d.battle.over && moves < 30 {
                    d.followHand()
                    moves += 1
                }
                XCTAssertEqual(.player, d.battle.winner)
                XCTAssertLessThanOrEqual(moves, 12, "row \(row) seed \(seed)")
            }
        }
    }

    func testTheLessonsRefreshBringsTheSameSpellsAfterACancel() {
        let d = WallsDuel()
        d.followHand()
        d.followHand()
        func coming() -> [Element?] { (0..<5).flatMap { r in (0..<3).map { d.battle.spells.upcoming(r, $0) } } }
        XCTAssertTrue(d.battle.tryRefreshAll())
        for _ in 0..<30 { d.step() }
        XCTAssertNil(d.lesson.pointsAt)
        let first = coming()
        XCTAssertTrue(d.battle.cancelCast())
        for _ in 0..<30 { d.step() }
        XCTAssertEqual(.refresh, d.lesson.pointsAt)
        XCTAssertFalse(d.lesson.refreshTaught)
        XCTAssertTrue(d.battle.tryRefreshAll())
        d.step()
        XCTAssertEqual(first, coming())
        // What it brings finishes the dummy.
        d.settle()
        XCTAssertGreaterThanOrEqual(Aim.bestDamage(d.battle), d.battle.enemy.hp)
    }

    func testCancellingInTheWallsLessonGoesBackAStep() {
        let d = WallsDuel()
        // The bot's walls don't count.
        d.lesson.onEvent(.wallCastStarted(side: .enemy, column: 1))
        XCTAssertEqual(.tapWall, d.lesson.step)
        XCTAssertTrue(d.battle.tryCastWall(1))
        for _ in 0..<30 { d.step() }
        XCTAssertEqual(WallTutorial.WATCH_WALL, d.lesson.hint)
        XCTAssertNil(d.lesson.pointsAt)
        XCTAssertTrue(d.battle.cancelCast())
        d.step()
        XCTAssertEqual(.wall, d.lesson.pointsAt)
        d.followHand()
        let before = d.grid()
        XCTAssertTrue(d.battle.tryCast(3, 1))
        for _ in 0..<30 { d.step() }
        XCTAssertEqual(WallTutorial.HOW_THEY_BREAK, d.lesson.hint)
        XCTAssertTrue(d.battle.cancelCast())
        d.step()
        XCTAssertEqual(WallTutorial.USE_WALL, d.lesson.hint)
        XCTAssertEqual(before, d.grid())
    }

    func testAPlayerWhoLearnedWallsGetsOnlyTheRefreshLesson() {
        let t = WallTutorial(Battle(Opponents.forLevel(2), seed: 1), walls: false)
        XCTAssertEqual(WallTutorial.TAP_REFRESH, t.hint)
        XCTAssertEqual(.refresh, t.pointsAt)
        // The duel ending first leaves Refresh all untaught, but this was its last chance.
        t.onEvent(.gameOver(winner: .player))
        XCTAssertTrue(t.done)
        XCTAssertFalse(t.refreshTaught)
        XCTAssertTrue(t.refreshSeen)
    }

    func testTheRefreshOnlyLessonEndsWithTheRefresh() {
        let t = WallTutorial(Battle(Opponents.forLevel(2), seed: 1), walls: false)
        t.onEvent(.refreshStarted)
        XCTAssertNil(t.pointsAt)
        t.onEvent(.refreshDone)
        XCTAssertTrue(t.done)
        XCTAssertNil(t.pointsAt) // no hand in a duel against a mage
        XCTAssertTrue(t.refreshSeen)
    }

    func testAWallsDuelEndingBeforeARefreshLeavesRefreshAllForTheNextDuel() {
        let t = WallTutorial(WallTutorial.battle())
        XCTAssertFalse(t.refreshOnly)
        t.onEvent(.gameOver(winner: .player))
        XCTAssertTrue(t.done)
        XCTAssertFalse(t.refreshSeen)
    }
}
