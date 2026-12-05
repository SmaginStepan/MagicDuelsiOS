import XCTest
@testable import DuelEngine

final class BoardTests: XCTestCase {
    private let empty = "....."

    private func lastRow(_ a: String, _ b: String, _ c: String, _ d: String, _ e: String) -> Board { Board.parse(a, b, c, d, e) }
    private func floor(_ row: String) -> Board { lastRow(empty, empty, empty, empty, row) }

    func testShotPushesEverythingToTheFarEnd() {
        let b = floor("..W.E")
        XCTAssertEqual(2, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual("..FWE", b.describe()[4])
    }

    func testShotPushesGlobesAtTheEntryEdgeToo() {
        let b = floor("W.E..")
        XCTAssertEqual(2, b.insert(4, fromLeft: true, Globe(.air)))
        XCTAssertEqual("..AWE", b.describe()[4])
    }

    func testShotCrossesAnEmptyRowToTheFarEdge() {
        let left = floor(empty)
        XCTAssertEqual(4, left.insert(0, fromLeft: true, Globe(.water)))
        XCTAssertEqual("....W", left.describe()[0])

        let right = floor(empty)
        XCTAssertEqual(0, right.insert(0, fromLeft: false, Globe(.water)))
        XCTAssertEqual("W....", right.describe()[0])
    }

    func testEnemyShotPushesToTheLeftEnd() {
        let b = floor("W.E..")
        XCTAssertEqual(2, b.insert(4, fromLeft: false, Globe(.fire)))
        XCTAssertEqual("WEF..", b.describe()[4])
    }

    func testFullRowRejectsTheShot() {
        let b = floor("FWEAF")
        XCTAssertFalse(b.canInsert(4, fromLeft: true))
        XCTAssertEqual(-1, b.insert(4, fromLeft: true, Globe(.water)))
        XCTAssertEqual("FWEAF", b.describe()[4])
    }

    func testPushThroughFullRowShovesTheFarGlobeOut() {
        let b = floor("FWEAF")
        let out = b.pushThroughFullRow(4, fromLeft: false, Globe(.earth))
        XCTAssertEqual(Element.fire, out.element)
        XCTAssertEqual("WEAFE", b.describe()[4])
        let out2 = b.pushThroughFullRow(4, fromLeft: true, Globe(.air))
        XCTAssertEqual(Element.earth, out2.element)
        XCTAssertEqual("AWEAF", b.describe()[4])
    }

    func testGravityDropsGlobesIntoGaps() {
        let b = Board.parse("F....", ".....", "W....", ".....", "E....")
        XCTAssertTrue(b.applyGravity())
        XCTAssertEqual([".....", ".....", "F....", "W....", "E...."], b.describe())
        XCTAssertFalse(b.applyGravity())
    }

    func testHorizontalAndVerticalLinesMatch() {
        let b = Board.parse(".....", ".....", "A....", "A....", "AFFFW")
        let expected: Set<Cell> = [Cell(2, 0), Cell(3, 0), Cell(4, 0), Cell(4, 1), Cell(4, 2), Cell(4, 3)]
        // Swift returns an ordered array without repeats where Kotlin returns a set.
        XCTAssertEqual(expected, Set(b.findMatches()))
        XCTAssertEqual(expected.count, b.findMatches().count)
    }

    func testCrossShapeMatches() {
        let b = Board.parse(".....", "..F..", ".FFF.", "..F..", "WEAWE")
        XCTAssertEqual(5, b.findMatches().count)
    }

    func testRectangleMatches() {
        let b = Board.parse(".....", ".....", ".....", "EEE..", "EEEW.")
        XCTAssertEqual(6, b.findMatches().count)
    }

    func testTwoByTwoSquareAloneDoesNotMatch() {
        let b = Board.parse(".....", ".....", ".....", "WW...", "WWF..")
        XCTAssertTrue(b.findMatches().isEmpty)
    }

    func testSameElementsConnectedToALineExplodeToo() {
        let b = Board.parse(".....", ".....", "...W.", "..WW.", "WWWEW")
        let expected: Set<Cell> = [Cell(4, 0), Cell(4, 1), Cell(4, 2), Cell(3, 2), Cell(3, 3), Cell(2, 3)]
        XCTAssertEqual(expected, Set(b.findMatches()))
        XCTAssertEqual(expected.count, b.findMatches().count)
    }

    func testSquareTouchingALineExplodesWithIt() {
        let b = Board.parse(".....", ".....", ".....", "EE...", "EEEW.")
        XCTAssertEqual(5, b.findMatches().count)
    }

    func testRandomStartHasNoMatchesAndRestsOnTheFloor() {
        for seed in 0..<200 {
            let b = Board.randomStart(KotlinRandom(Int64(seed)), Element.active(4))
            XCTAssertTrue(b.findMatches().isEmpty)
            XCTAssertFalse(b.applyGravity())
            XCTAssertTrue(!b.describe()[4].contains("."))
        }
    }

    // MARK: walls

    func testAShotThatReachesAWallBreaksItAndTakesItsCell() {
        let b = floor("..#.E")
        XCTAssertEqual(2, b.firstWall(4, fromLeft: true))
        XCTAssertEqual(2, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual("..F.E", b.describe()[4])
        b.removeWall(4, 2)
        XCTAssertFalse(b.isWall(4, 2))
    }

    func testAWallHoldsWhenTheShotPushesGlobesAgainstIt() {
        let b = floor(".W#..")
        XCTAssertEqual(0, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual("FW#..", b.describe()[4])
    }

    func testGlobesArePackedAgainstTheWallAndNothingPassesIt() {
        let b = floor("W..#E")
        XCTAssertEqual(1, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual(".FW#E", b.describe()[4])
    }

    func testAFullStretchInFrontOfAWallBlocksTheShot() {
        let b = floor("WE#..")
        XCTAssertFalse(b.canInsert(4, fromLeft: true))
        XCTAssertEqual(-1, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual("WE#..", b.describe()[4])
        XCTAssertTrue(b.canInsert(4, fromLeft: false))
        XCTAssertEqual(2, b.insert(4, fromLeft: false, Globe(.air)))
        XCTAssertEqual("WEA..", b.describe()[4])
    }

    func testAPushThroughAWallMovesTheGlobesInFrontIntoItsCell() {
        let b = floor("EA#WF")
        XCTAssertFalse(b.canInsert(4, fromLeft: false))
        XCTAssertEqual(4, b.pushThroughWall(4, fromLeft: false, Globe(.air)))
        XCTAssertEqual("EAWFA", b.describe()[4])
        let left = floor("EA#WF")
        XCTAssertEqual(0, left.pushThroughWall(4, fromLeft: true, Globe(.water)))
        XCTAssertEqual("WEAWF", left.describe()[4])
    }

    func testAWallRightAtTheEntryEdgeIsBrokenAtOnce() {
        let b = floor("#WE..")
        XCTAssertEqual(0, b.insert(4, fromLeft: true, Globe(.fire)))
        XCTAssertEqual("FWE..", b.describe()[4])
    }

    func testWallsFallLikeGlobesAndGlobesRestOnThem() {
        let b = Board.parse("W....", ".....", "#....", ".....", "E.#..")
        let look = b.wallLook(2, 0)
        XCTAssertTrue(b.applyGravity())
        XCTAssertEqual(look, b.wallLook(3, 0)) // a falling wall keeps its art variant
        XCTAssertEqual([".....", ".....", "W....", "#....", "E.#.."], b.describe())
        XCTAssertEqual(2, b.wallFromRow(3, 0))
        XCTAssertEqual(4, b.wallFromRow(4, 2))
        XCTAssertFalse(b.applyGravity())
        b.settleWalls()
        XCTAssertEqual(3, b.wallFromRow(3, 0))
    }

    func testWallsRiseInEveryEmptyCellOfTheColumn() {
        let b = Board.parse(".....", ".....", ".....", ".F...", ".W...")
        XCTAssertEqual([Cell(0, 1), Cell(1, 1), Cell(2, 1)], b.raiseWalls(1))
        XCTAssertEqual([".#...", ".#...", ".#...", ".F...", ".W..."], b.describe())
        XCTAssertTrue(b.raiseWalls(1).isEmpty)
    }

    func testWallsRememberWhoConjuredThemWhenTheyFall() {
        let b = Board.parse(".....", ".....", ".....", ".....", "E....")
        b.raiseWalls(1, owner: .player)
        b.raiseWalls(2, owner: .enemy)
        XCTAssertEqual(Side.player, b.wallOwner(0, 1))
        XCTAssertEqual(Side.enemy, b.wallOwner(4, 2))
        b.removeWall(4, 1)
        XCTAssertTrue(b.applyGravity())
        XCTAssertEqual(Side.player, b.wallOwner(4, 1)) // fell from above and kept its owner
        XCTAssertEqual(nil, Board.parse("#....").wallOwner(0, 0)) // a starting wall has none
    }

    func testAnExplosionBreaksTheWallsNextToItButNotDiagonally() {
        let b = Board.parse(".....", ".....", "#....", ".#..#", "#FFF#")
        let exploding = [Cell(4, 1), Cell(4, 2), Cell(4, 3)]
        XCTAssertEqual([Cell(4, 0), Cell(4, 4), Cell(3, 1)] as Set<Cell>, Set(b.breakWallsAround(exploding)))
        XCTAssertTrue(b.isWall(3, 4))
        XCTAssertTrue(b.isWall(2, 0))
        XCTAssertEqual(".FFF.", b.describe()[4])
        let below = Board.parse(".....", ".....", ".....", "..F..", "..#..")
        XCTAssertEqual([Cell(4, 2)], below.breakWallsAround([Cell(3, 2)]))
    }

    func testWallsBreakLinesOfEqualGlobes() {
        let b = Board.parse(".....", ".....", ".....", ".....", "FF#FF")
        XCTAssertTrue(b.findMatches().isEmpty)
    }
}
