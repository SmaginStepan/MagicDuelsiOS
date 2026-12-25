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
        XCTAssertTrue(t.pointsAtBestCast)
        t.onEvent(.castStarted(side: .player, element: .fire, lane: 2))
        t.onEvent(.landed(side: .player, element: .fire, row: 2, col: 4))
        t.onEvent(explosion())
        t.update(Tutorial.LINE_HINT_TIME + 0.1)
        t.update(Tutorial.DAMAGE_HINT_TIME + 0.1)
        XCTAssertTrue(t.done)
        XCTAssertTrue(t.pointsAtBestCast)
        t.onEvent(.gameOver(winner: .player))
        XCTAssertFalse(t.pointsAtBestCast)
        XCTAssertFalse(WallTutorial().pointsAtBestCast)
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

    func testTheWallsLessonFollowsTheFirstWallCast() {
        let t = WallTutorial()
        XCTAssertEqual(WallTutorial.TAP_WALL, t.hint)
        XCTAssertTrue(t.pointsAtWalls)
        t.onEvent(.castStarted(side: .player, element: .fire, lane: 2))
        t.onEvent(.wallCastStarted(side: .enemy, column: 1))
        XCTAssertEqual(WallTutorial.TAP_WALL, t.hint)
        t.onEvent(.wallCastStarted(side: .player, column: 3))
        XCTAssertFalse(t.pointsAtWalls)
        t.onEvent(.wallCastCancelled(side: .player, column: 3))
        XCTAssertTrue(t.pointsAtWalls)
        t.onEvent(.wallCastStarted(side: .player, column: 3))
        t.onEvent(.wallsRaised(side: .player, column: 3, cells: [Cell(0, 3)]))
        XCTAssertEqual(WallTutorial.HOW_THEY_BREAK, t.hint)
        XCTAssertFalse(t.done)
        t.update(WallTutorial.HOW_THEY_BREAK_TIME + 0.1)
        XCTAssertEqual(WallTutorial.TAP_REFRESH, t.hint)
        XCTAssertTrue(t.pointsAtRefresh)
        t.onEvent(.refreshStarted)
        XCTAssertFalse(t.pointsAtRefresh)
        t.onEvent(.refreshCancelled(cells: []))
        XCTAssertTrue(t.pointsAtRefresh)
        t.onEvent(.refreshStarted)
        XCTAssertFalse(t.done)
        XCTAssertFalse(t.refreshTaught)
        t.onEvent(.refreshDone)
        XCTAssertTrue(t.done)
        XCTAssertTrue(t.refreshTaught)
        XCTAssertNil(t.hint)
    }

    func testAPlayerWhoLearnedWallsGetsOnlyTheRefreshLesson() {
        let t = WallTutorial(walls: false)
        XCTAssertEqual(WallTutorial.TAP_REFRESH, t.hint)
        XCTAssertFalse(t.pointsAtWalls)
        t.onEvent(.gameOver(winner: .player))
        XCTAssertTrue(t.done)
        XCTAssertFalse(t.refreshTaught)
        XCTAssertTrue(t.refreshSeen)
    }

    func testAWallsDuelEndingBeforeARefreshLeavesRefreshAllForTheNextDuel() {
        let t = WallTutorial()
        XCTAssertFalse(t.refreshOnly)
        t.onEvent(.gameOver(winner: .player))
        XCTAssertTrue(t.done)
        XCTAssertFalse(t.refreshSeen)
    }
}
