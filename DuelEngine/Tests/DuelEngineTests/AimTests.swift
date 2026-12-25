import XCTest
@testable import DuelEngine

final class AimTests: XCTestCase {
    private func copy(_ b: Board) -> Board { b.mirrored().mirrored() }

    func testTheMostDamagingSpellWinsUnlessLessIsEnough() {
        // Water in lane 4 makes a line of four (20 damage), fire in lane 5 a line of three (15).
        let field = Board.parse(".....", ".....", ".....", ".W.WW", ".FFAE")
        let spells: [(Cell, Element)] = [(Cell(3, 0), .water), (Cell(4, 0), .fire)]
        XCTAssertEqual(20, Aim.damageOf(copy(field), 3, .water))
        XCTAssertEqual(15, Aim.damageOf(copy(field), 4, .fire))
        XCTAssertEqual(Cell(3, 0), Aim.bestCast(field, spells, hp: 40))
        // Both finish an opponent with 15 HP left: the quicker one, in the lower lane, is better.
        XCTAssertEqual(Cell(4, 0), Aim.bestCast(field, spells, hp: 15))
    }

    func testOfEqualSpellsTheQuickestLaneWins() {
        let field = Board.parse(".....", ".....", ".....", "....F", "....F")
        let spells: [(Cell, Element)] = [(Cell(0, 0), .fire), (Cell(1, 1), .fire), (Cell(2, 0), .fire)]
        XCTAssertEqual(Cell(2, 0), Aim.bestCast(field, spells, hp: 40))
    }

    func testAShotThatWouldBackfireIsNeverPicked() {
        let full = Board.parse(".....", ".....", ".....", ".....", "FWEAF")
        XCTAssertEqual(Cell(3, 2), Aim.bestCast(full, [(Cell(4, 0), .fire), (Cell(3, 2), .air)], hp: 40))
        XCTAssertNil(Aim.bestCast(full, [(Cell(4, 0), .fire), (Cell(4, 1), .air)], hp: 40))
        XCTAssertNil(Aim.bestCast(full, [], hp: 40))
    }

    func testWithNothingToExplodeItSetsUpTheNextCast() {
        let field = Board.parse(".....", ".....", ".....", ".....", "....F")
        // Two more fires land on the first: either starts it, as the other stays in the grid for the next cast.
        let spells: [(Cell, Element)] = [(Cell(2, 2), .fire), (Cell(3, 1), .fire), (Cell(4, 0), .water)]
        XCTAssertEqual(Cell(3, 1), Aim.bestCast(field, spells, hp: 40))
        // No line within two casts (a cast dissolves its row): at least put equal elements together.
        XCTAssertEqual(Cell(4, 1), Aim.bestCast(field, [(Cell(4, 0), .water), (Cell(4, 1), .fire)], hp: 40))
    }

    func testAimingLeavesTheDuelAsItIs() {
        let b = Battle(Opponents.forLevel(0), seed: 3, introTime: 0)
        let before = b.board.describe()
        _ = Aim.bestCast(b)
        XCTAssertEqual(before, b.board.describe())
        // Nothing to point at while a spell is being cast.
        b.tryCast(0, 0)
        XCTAssertNil(Aim.bestCast(b))
    }
}
