import XCTest
import Foundation
@testable import DuelEngine

/// The duel of the day against the Android data: its duels file and the master's winning casts (DailyDuelTest.kt).
final class DailyDuelTests: XCTestCase {
    private static let android = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("android")

    private static func lines(_ path: String) -> [String] {
        try! String(contentsOf: android.appendingPathComponent(path), encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
    }

    private lazy var lines = Self.lines("app/src/main/assets/daily/duels.txt")
    private lazy var calendar = DailyCalendar(lines)
    private lazy var duels = lines.map { DailyDuel.parse($0) }
    private let step: Float = 1 / 60

    func testEveryWeekdayHasItsOwnOpponent() {
        XCTAssertEqual(364, lines.count)
        XCTAssertEqual(lines.count, Set(lines).count)
        for i in -400...800 {
            let day = DailyCalendar.FIRST_DAY + Int64(i)
            let expected = DailyMage.allCases[((i % 7) + 7) % 7]
            XCTAssertEqual(expected, calendar.duel(day).mage)
            XCTAssertEqual(expected, DailyCalendar.mage(day))
        }
    }

    func testEveryDuelStartsAtRestAndFitsItsOpponent() {
        for (i, d) in duels.enumerated() {
            let b = d.battle()
            XCTAssertEqual(d.field, b.board.describe(), "day \(i)")
            XCTAssertTrue(b.board.findMatches().isEmpty, "day \(i)")
            XCTAssertFalse(b.board.mirrored().mirrored().applyGravity(), "day \(i)")
            XCTAssertEqual(d.hp, b.enemy.hp)
            XCTAssertEqual(1.1 * 0.935 * Rules.castTime(d.mage.castTime, 2), b.enemy.castTimeOf(.spell(.fire, 2)), accuracy: 1e-4)
            XCTAssertTrue(b.board.globeCount > Rules.FEW_GLOBES)
            XCTAssertEqual(3, Set(d.refills).count, "day \(i)")
        }
    }

    /// The master's casts win every duel in as many casts as its par says, whether the player thinks for one,
    /// two or three seconds before each: rules and timing match the Android game.
    func testEveryDuelCanBeWonInItsPar() {
        let wins = Self.lines("testdata/daily/wins.txt")
        XCTAssertEqual(duels.count, wins.count)
        var failed: [String] = []
        for (i, d) in duels.enumerated() {
            let casts = wins[i].split(separator: " ").map(String.init)
            XCTAssertEqual(d.par, casts.count, "day \(i)")
            for think in [1, 2, 3] as [Float] {
                let b = d.battle()
                play(b, casts, think)
                if b.winner != .player || b.playerCasts != d.par { failed.append("day \(i) \(d.mage) think \(think)") }
            }
        }
        XCTAssertTrue(failed.isEmpty, "\(failed.count) failed: \(failed.prefix(10))")
    }

    /// Casts one after another, each once the field has been still for `think` seconds.
    private func play(_ b: Battle, _ casts: [String], _ think: Float) {
        var next = 0
        var rest: Float = 0
        while !b.over && !b.playerDown && b.time < 300 {
            b.update(step)
            _ = b.drainEvents()
            if !b.started || b.player.isCasting || !b.still { rest = 0 } else { rest += step }
            if rest < think || next == casts.count { continue }
            let c = Array(casts[next].utf8).map { Int($0) }
            next += 1
            let done: Bool
            if c[0] == Int(UInt8(ascii: "#")) {
                done = b.tryCastWall(c[1] - Int(UInt8(ascii: "1")))
            } else if c[0] == Int(UInt8(ascii: "R")) {
                done = b.tryRefreshAll()
            } else {
                done = b.tryCast(c[0] - Int(UInt8(ascii: "1")), c[1] - Int(UInt8(ascii: "a")))
            }
            if !done { return }
        }
    }

    /// Whatever a player does, each place of the grid gets the same spells and the opponent plans the same moves.
    func testSpellsAndMovesDontDependOnThePlayer() {
        let duel = duels[2]
        var spells = Array(repeating: [Int: Element](), count: Rules.GRID_ROWS * Rules.GRID_COLS)
        var plans: [Int: Move] = [:]
        for seed in 0..<12 {
            let random = KotlinRandom(Int64(seed))
            let b = duel.battle()
            var dealt = Array(repeating: 0, count: spells.count)
            func see(_ row: Int, _ col: Int) {
                let place = row * Rules.GRID_COLS + col
                if let seen = spells[place][dealt[place]] {
                    XCTAssertEqual(seen, b.spells[row, col], "place \(place), spell \(dealt[place])")
                } else {
                    spells[place][dealt[place]] = b.spells[row, col]
                }
            }
            for r in 0..<Rules.GRID_ROWS { for c in 0..<Rules.GRID_COLS { see(r, c) } }
            var moves = 0
            while !b.over && !b.playerDown && b.time < 90 {
                if random.nextInt(20) == 0 {
                    switch random.nextInt(12) {
                    case 0: b.tryRefreshAll()
                    case 1: b.tryCastWall(1 + random.nextInt(3))
                    case 2, 3: b.cancelCast()
                    default: b.tryCast(random.nextInt(Rules.GRID_ROWS), random.nextInt(Rules.GRID_COLS))
                    }
                }
                b.update(step)
                for e in b.drainEvents() {
                    switch e {
                    case .spellsRefilled(let cells):
                        for cell in cells {
                            dealt[cell.row * Rules.GRID_COLS + cell.col] += 1
                            see(cell.row, cell.col)
                        }
                    case .launched(let side, _, _) where side == .enemy: moves += 1
                    case .wallCastDone(let side, _) where side == .enemy: moves += 1
                    case .wallCastCancelled(let side, _) where side == .enemy: moves += 1
                    default: break
                    }
                }
                for (i, m) in b.botQueue.dropFirst().enumerated() {
                    if let planned = plans[moves + 1 + i] { XCTAssertEqual(planned, m) } else { plans[moves + 1 + i] = m }
                }
            }
        }
        XCTAssertTrue(spells.allSatisfy { $0.count > 1 })
    }

    func testCancellingBringsNoOtherSpellsAndOnlyFinishedCastsCount() {
        let b = duels[0].battle()
        while !b.started { b.update(step) }
        XCTAssertTrue(b.tryCast(2, 1))
        let coming = (0..<Rules.GRID_ROWS).map { b.spells.upcoming($0, 1) }
        for _ in 0..<80 { b.update(step) }
        XCTAssertTrue(b.cancelCast())
        XCTAssertEqual(0, b.playerCasts)
        XCTAssertTrue(b.tryCast(4, 1))
        XCTAssertEqual(coming, (0..<Rules.GRID_ROWS).map { b.spells.upcoming($0, 1) })
        while b.player.isCasting { b.update(step) }
        XCTAssertEqual(1, b.playerCasts)
    }

    func testFewerCastsWinAndThenTheQuickerDuel() {
        let sorted = [DailyResult(4, 80), DailyResult(5, 30), DailyResult(4, 60), DailyResult(12, 200), DailyResult(3, 999)].sorted(by: >)
        XCTAssertEqual([DailyResult(3, 999), DailyResult(4, 60), DailyResult(4, 80), DailyResult(5, 30), DailyResult(12, 200)], sorted)
        for r in sorted { XCTAssertEqual(r, DailyResult.of(r.score)) }
        for casts in [0, 1, 50, 99, 500] {
            for seconds in [0, 1, 999, 5000] { XCTAssertTrue((0...100_000).contains(DailyResult(casts, seconds).score)) }
        }
    }
}
