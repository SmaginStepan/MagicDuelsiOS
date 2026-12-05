import XCTest
@testable import DuelEngine

final class TutorialTests: XCTestCase {
    func testHintsFollowWhatThePlayerDoes() {
        let t = Tutorial()
        XCTAssertEqual(Tutorial.TAP_SPELL, t.hint)
        XCTAssertTrue(t.pointsAtSpells)

        t.onEvent(.castStarted(side: .player, element: .fire, lane: 2))
        XCTAssertEqual(Tutorial.WATCH_SHOT, t.hint)
        XCTAssertFalse(t.pointsAtSpells)

        t.onEvent(.landed(side: .player, element: .fire, row: 2, col: 4))
        XCTAssertEqual(Tutorial.MAKE_LINE, t.hint)

        t.onEvent(.matched(cells: [Cell(4, 0)], elements: [.fire], target: .enemy, damage: 15, chain: 1))
        XCTAssertEqual(Tutorial.DAMAGE, t.hint)

        t.update(Tutorial.DAMAGE_HINT_TIME + 0.1)
        XCTAssertEqual(Tutorial.Step.done, t.step)
        XCTAssertNil(t.hint)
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

    func testAMatchBeforeTheLineHintStillTeachesDamage() {
        let t = Tutorial()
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
