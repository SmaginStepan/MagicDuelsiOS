import XCTest
import Foundation
@testable import DuelEngine

final class OpponentsTests: XCTestCase {
    func testLadderStartsWithTwoDummiesThatNeverFire() {
        XCTAssertFalse(Opponents.forLevel(0).fires)
        XCTAssertFalse(Opponents.forLevel(1).fires)
        XCTAssertTrue(Opponents.forLevel(2).fires)
    }

    func testFirstMageCasts12sAndWaits28sLess15Percent() {
        let first = Opponents.forLevel(2)
        XCTAssertEqual(12, first.castTime, accuracy: 0.001)
        XCTAssertEqual(0.85 * Rules.BOT_CAST_SCALE, first.castScale, accuracy: 0.001)
        XCTAssertEqual(0.85 * 28, first.idleTime, accuracy: 0.001)
    }

    func testTheFirstLevelsOpponentsAreQuickerStill() {
        let shares: [Float] = [0.85, 0.85, 0.85, 0.85, 0.88, 0.91, 0.94, 0.97, 1, 1]
        for (k, share) in shares.enumerated() {
            let o = Opponents.forLevel(2 + k)
            XCTAssertEqual(share * Rules.BOT_CAST_SCALE, o.castScale, accuracy: 0.0001)
            XCTAssertEqual(share * Opponents.FIRST_IDLE_TIME * Opponents.speed(k), o.idleTime, accuracy: 0.001)
        }
        for level in 10...200 { XCTAssertEqual(Rules.BOT_CAST_SCALE, Opponents.forLevel(level).castScale) }
    }

    func testTheSpeedUpIsBiggestAtTheBottomOfTheLadder() {
        XCTAssertEqual(0.8, Opponents.speed(1), accuracy: 0.0001)
        var previousStep: Float = 0
        for k in 1...40 {
            let step = Opponents.speed(k) / Opponents.speed(k - 1)
            XCTAssertTrue(step > previousStep, "step \(k)")
            XCTAssertTrue(step < Opponents.LAST_SPEED_STEP, "step \(k)")
            previousStep = step
        }
    }

    func testEveryLevelCastsQuickerThanTheLastWithNoPlateau() {
        let last = Opponents.dummyCount + Opponents.mageCount - 1 // the first run's last level
        var previous = Opponents.forLevel(2)
        for level in 3...(last + 2 * Opponents.mageCount) {
            let next = Opponents.forLevel(level)
            XCTAssertTrue(next.castTime < previous.castTime, "cast \(level)")
            XCTAssertTrue(next.idleTime < previous.idleTime, "wait \(level)")
            XCTAssertTrue(next.laneScale <= previous.laneScale, "lanes \(level)")
            XCTAssertTrue(next.hp >= previous.hp)
            for lane in Rules.LANE_TIME.indices {
                func cast(_ o: Opponent) -> Float { o.castScale * Rules.castTime(o.castTime, lane, o.laneScale) }
                XCTAssertTrue(cast(next) < cast(previous), "lane \(lane) at \(level)")
            }
            previous = next
        }
        XCTAssertEqual(Opponents.MIN_CAST_TIME, Opponents.forLevel(26).castTime, accuracy: 0.001)
        XCTAssertEqual(Opponents.MIN_IDLE_TIME, Opponents.forLevel(46).idleTime, accuracy: 0.001)
        XCTAssertEqual(1, Opponents.forLevel(26).laneScale, accuracy: 0.0001)
        XCTAssertEqual(Opponents.LATE_SPEED_STEP, Opponents.forLevel(27).laneScale, accuracy: 0.0001)
        let expected = Opponents.MIN_CAST_TIME * Float(pow(Double(Opponents.LATE_SPEED_STEP), Double(last - 26)))
        XCTAssertEqual(expected, Opponents.forLevel(last).castTime, accuracy: 0.001)
        XCTAssertEqual(Opponents.MAX_HP, Opponents.forLevel(last).hp)
        XCTAssertEqual(0, Opponents.forLevel(last).nightmare)
    }

    func testAfterTheLastMageTheMagesComeBackAsNightmaresEachLevelHarder() {
        let first = Opponents.dummyCount // the first mage
        let n = Opponents.mageCount
        for (level, nightmare) in [(first + n, 1), (first + 2 * n - 1, 1), (first + 2 * n, 2), (first + 3 * n, 3)] {
            let o = Opponents.forLevel(level)
            XCTAssertEqual(nightmare, o.nightmare, "level \(level)")
            XCTAssertTrue(o.fires)
        }
        XCTAssertEqual(Opponents.forLevel(first).nameIndex, Opponents.forLevel(first + n).nameIndex)
        XCTAssertEqual(Opponents.forLevel(first).titleIndex, Opponents.forLevel(first + n).titleIndex)
        XCTAssertEqual(Opponents.forLevel(first + n - 1).nameIndex, Opponents.forLevel(first + 2 * n - 1).nameIndex)
        var previous = Opponents.forLevel(first + n - 1)
        for level in (first + n)..<(first + 3 * n) {
            let next = Opponents.forLevel(level)
            XCTAssertEqual(Opponents.MAX_HP, next.hp)
            XCTAssertEqual(previous.castTime * Opponents.LATE_SPEED_STEP, next.castTime, accuracy: 0.0001)
            XCTAssertEqual(previous.idleTime * Opponents.LATE_SPEED_STEP, next.idleTime, accuracy: 0.0001)
            XCTAssertEqual(previous.laneScale * Opponents.LATE_SPEED_STEP, next.laneScale, accuracy: 0.0001)
            previous = next
        }
    }
}
