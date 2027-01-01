import XCTest
@testable import DuelEngine

final class EconomyTests: XCTestCase {
    func testANewPlayerStartsWithThreeAndGetsDayOne() {
        let e = Economy()
        XCTAssertEqual(3, e.essence)
        let gift = e.claim(100)!
        XCTAssertEqual(1, gift.streakDay)
        XCTAssertEqual(1, gift.total)
        XCTAssertEqual(4, e.essence)
    }

    func testTheGiftComesOnceADay() {
        let e = Economy()
        e.claim(100)
        XCTAssertFalse(e.giftDue(100))
        XCTAssertNil(e.claim(100))
        XCTAssertEqual(4, e.essence)
        XCTAssertTrue(e.giftDue(101))
    }

    func testAStreakGrowsOverSevenDaysThenStartsAgain() {
        let e = Economy(essence: 0)
        let totals = (Int64(100)...108).map { e.claim($0)!.total }
        XCTAssertEqual([1, 2, 2, 3, 3, 4, 6, 1, 2], totals)
        XCTAssertEqual(totals.reduce(0, +), e.essence)
    }

    func testMissingADayResetsTheStreak() {
        let e = Economy(essence: 0)
        e.claim(100); e.claim(101); e.claim(102)
        XCTAssertEqual(3, e.streakDay)
        let gift = e.claim(104)! // skipped day 103
        XCTAssertEqual(1, gift.streakDay)
        XCTAssertEqual(1, gift.total)
    }

    func testTurningTheClockBackGivesNothing() {
        let e = Economy(essence: 0)
        e.claim(100)
        XCTAssertNil(e.claim(99))
        XCTAssertEqual(1, e.essence)
        XCTAssertEqual(2, e.claim(101)!.streakDay)
    }

    func testSpendingNeedsEnoughEssence() {
        let e = Economy(essence: 2)
        XCTAssertFalse(e.spend(3))
        XCTAssertEqual(2, e.essence)
        XCTAssertTrue(e.spend(2))
        XCTAssertEqual(0, e.essence)
    }

    func testTheVeryFirstGiftWaitsForANewPlayer() {
        let e = Economy()
        XCTAssertTrue(e.firstGiftWaits(wins: 0, onMenu: true))
        XCTAssertFalse(e.firstGiftWaits(wins: 1, onMenu: true))
        XCTAssertTrue(e.firstGiftWaits(wins: 1, onMenu: false))
        XCTAssertFalse(e.firstGiftWaits(wins: 2, onMenu: false))
        e.claim(100)
        XCTAssertFalse(e.firstGiftWaits(wins: 0, onMenu: true))
    }

    func testTheDuelOfTheDayIsRewardedOnceADay() {
        let e = Economy()
        XCTAssertTrue(e.duelRewardDue(100))
        XCTAssertEqual(Economy.DUEL_REWARD, e.wonDuel(100))
        XCTAssertEqual(0, e.wonDuel(100))
        XCTAssertEqual(0, e.wonDuel(99))
        XCTAssertEqual(Economy.DUEL_REWARD, e.wonDuel(101))
        XCTAssertEqual(Economy.START_ESSENCE + 2 * Economy.DUEL_REWARD, e.essence)
    }

    func testThreeRevivesADayAreFreeThenEachCostsOneEssence() {
        let e = Economy(essence: 1)
        for i in 0..<3 {
            XCTAssertEqual(3 - i, e.freeRevivesLeft(100))
            XCTAssertEqual(0, e.reviveCost(100))
            XCTAssertTrue(e.revive(100))
        }
        XCTAssertEqual(1, e.essence)
        XCTAssertEqual(0, e.freeRevivesLeft(100))
        XCTAssertEqual(Economy.REVIVE_PRICE, e.reviveCost(100))
        XCTAssertTrue(e.revive(100), "the fourth costs one essence")
        XCTAssertEqual(0, e.essence)
        XCTAssertFalse(e.revive(100), "without essence there is no fifth")
        XCTAssertEqual(4, e.revivesOn(100))
        // The next day the free ones are back; turning the clock back brings none.
        XCTAssertEqual(0, e.reviveCost(101))
        XCTAssertEqual(Economy.REVIVE_PRICE, e.reviveCost(99))
        XCTAssertTrue(e.revive(101))
        XCTAssertEqual(1, e.revivesOn(101))
        XCTAssertEqual(1, Economy(reviveDay: e.reviveDay, revivesUsed: e.revivesUsed).revivesOn(101))
    }
}
