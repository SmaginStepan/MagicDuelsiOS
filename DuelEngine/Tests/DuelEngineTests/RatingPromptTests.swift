import XCTest
@testable import DuelEngine

final class RatingPromptTests: XCTestCase {
    func testOnlyAfterLevelsThreeFiveAndEight() {
        XCTAssertEqual((0...20).filter(RatingPrompt.afterLevel), [2, 4, 7])
    }

    func testAWeekApartThreeTimesInAll() {
        var p = RatingPrompt()
        XCTAssertTrue(p.due(100))
        p.asked(100)
        XCTAssertFalse(p.due(100))
        XCTAssertFalse(p.due(106))
        XCTAssertTrue(p.due(107))
        p.asked(107)
        XCTAssertTrue(p.due(114))
        p.asked(114)
        XCTAssertFalse(p.due(1000))
    }

    func testASavedState() {
        let p = RatingPrompt(asks: 1, lastDay: 50)
        XCTAssertFalse(p.due(53))
        XCTAssertTrue(p.due(57))
    }
}
