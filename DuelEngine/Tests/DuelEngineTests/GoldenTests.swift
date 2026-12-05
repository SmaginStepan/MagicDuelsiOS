import XCTest
@testable import DuelEngine

/// Replays the data made by the real Kotlin code (android/testdata/pvp, made by server/.../GoldenData.kt): Swift must
/// match it bit for bit, or an iOS player's duel would desync from the server's.
final class GoldenTests: XCTestCase {
    private static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("android/testdata/pvp")

    private struct RandomFile: Decodable {
        struct Seed: Decodable {
            let seed: String
            let nextInt: [Int32]
            let nextIntUntil: [String: [Int]]
            let nextInt_2_7: [Int32]
            let nextFloatBits: [Int32]
            let shuffled0123: [[Int]]
        }
        let seeds: [Seed]
    }

    private struct Tap: Decodable {
        let tick: Int, seat: Int, key: String, row: Int, col: Int
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            tick = try c.decode(Int.self)
            seat = try c.decode(Int.self)
            key = try c.decode(String.self)
            row = try c.decode(Int.self)
            col = try c.decode(Int.self)
        }
        var input: PvpInput { PvpInput.of(key, row: row, col: col)! }
    }

    private struct Duel: Decodable {
        struct End: Decodable {
            let tick: Int, reason: String, winner: Int?, drawn: Bool, hp: [Int], hash: Int32
        }
        let protocolVersion: Int
        let boardSeed: String
        let seeds: [String]
        let timeLimit: Float
        let startBoard: [String]
        let startGrids: [[[String]]]
        let taps: [Tap]
        let end: End
        let hashes: [Int32]

        enum CodingKeys: String, CodingKey {
            case protocolVersion = "protocol"
            case boardSeed, seeds, timeLimit, startBoard, startGrids, taps, end, hashes
        }
    }

    private func load<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: GoldenTests.folder.appendingPathComponent(name)))
    }

    func testRandomMatchesKotlin() throws {
        let file = try load(RandomFile.self, "random.json")
        XCTAssertEqual(file.seeds.count, 7)
        for s in file.seeds {
            let seed = try XCTUnwrap(Int64(s.seed))
            var r = KotlinRandom(seed)
            XCTAssertEqual(s.nextInt.map { _ in r.nextInt() }, s.nextInt, "nextInt, seed \(seed)")
            XCTAssertEqual(s.nextIntUntil.count, 4)
            for (until, expected) in s.nextIntUntil {
                r = KotlinRandom(seed)
                let n = try XCTUnwrap(Int(until))
                XCTAssertEqual(expected.map { _ in r.nextInt(n) }, expected, "nextInt(\(until)), seed \(seed)")
            }
            r = KotlinRandom(seed)
            XCTAssertEqual(s.nextInt_2_7.map { _ in r.nextInt(from: 2, until: 7) }, s.nextInt_2_7, "nextInt(2, 7), seed \(seed)")
            r = KotlinRandom(seed)
            XCTAssertEqual(s.nextFloatBits.map { _ in Int32(bitPattern: r.nextFloat().bitPattern) }, s.nextFloatBits, "nextFloat, seed \(seed)")
            r = KotlinRandom(seed)
            XCTAssertEqual(s.shuffled0123.map { _ in r.shuffled([0, 1, 2, 3]) }, s.shuffled0123, "shuffled, seed \(seed)")
        }
    }

    func testDuelHp() throws { try replay("duel_hp.json") }
    func testDuelBusy() throws { try replay("duel_busy.json") }
    func testDuelSurrender() throws { try replay("duel_surrender.json") }
    func testDuelTime() throws { try replay("duel_time.json") }
    func testDuelStalemate() throws { try replay("duel_stalemate.json") }

    /// A duel file added by the Android side must get a test here.
    func testEveryDuelFileIsReplayed() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: GoldenTests.folder.path).filter { $0.hasPrefix("duel_") }
        XCTAssertEqual(names.sorted(), ["duel_busy.json", "duel_hp.json", "duel_stalemate.json", "duel_surrender.json", "duel_time.json"])
    }

    private func replay(_ name: String) throws {
        let d = try load(Duel.self, name)
        XCTAssertEqual(d.protocolVersion, Pvp.PROTOCOL)
        XCTAssertEqual(d.hashes.count, d.end.tick + 1)
        let boardSeed = try XCTUnwrap(Int64(d.boardSeed))
        let seeds = try d.seeds.map { try XCTUnwrap(Int64($0)) }
        let byTick = Dictionary(grouping: d.taps, by: \.tick)

        for seat in 0...1 {
            func duel() -> PvpDuel {
                PvpDuel(seat: seat, boardSeed: boardSeed, seeds: seeds, opponentName: "Golden", timeLimit: d.timeLimit)
            }
            let copy = duel()
            let board = seat == 0 ? copy.battle.board : copy.battle.board.mirrored()
            XCTAssertEqual(board.describe(), d.startBoard, "\(name) seat \(seat): start board")
            let mine = copy.battle.spells
            let theirs = try XCTUnwrap(copy.battle.enemySpells)
            for (i, grid) in (seat == 0 ? [mine, theirs] : [theirs, mine]).enumerated() {
                let rows = (0..<grid.rows).map { r in (0..<grid.cols).map { String(describing: grid[r, $0]).uppercased() } }
                XCTAssertEqual(rows, d.startGrids[i], "\(name) seat \(seat): grid of seat \(i)")
            }

            // Tick by tick: the hash before each tick's taps.
            for n in 0...d.end.tick {
                guard copy.hash() == d.hashes[n] else {
                    return XCTFail("\(name) seat \(seat): first different hash at tick \(n)")
                }
                for tap in byTick[n] ?? [] { copy.onTap(n, tap.seat, tap.input) }
                if n < d.end.tick {
                    XCTAssertFalse(copy.battle.over, "\(name) seat \(seat): over early at tick \(n)")
                    copy.onTick(n + 1)
                    copy.advance(1)
                }
            }
            XCTAssertEqual(copy.mismatches, 0, "\(name) seat \(seat)")
            check(copy, d, name)

            // As on a phone after a reconnect and in play: every tap known up front, checksums once a second.
            let ahead = duel()
            for tap in d.taps { ahead.onTap(tap.tick, tap.seat, tap.input) }
            ahead.onTick(d.end.tick)
            ahead.advance(Int.max)
            let sums = ahead.takeChecksums()
            XCTAssertEqual(sums.count, d.end.tick / Pvp.TICK_RATE, "\(name) seat \(seat)")
            XCTAssertEqual(sums.map(\.hash), sums.map { d.hashes[$0.tick] }, "\(name) seat \(seat): checksums")
            XCTAssertEqual(ahead.mismatches, 0)
            check(ahead, d, name)
        }
    }

    private func check(_ copy: PvpDuel, _ d: Duel, _ name: String) {
        let battle = copy.battle
        let label = "\(name) seat \(copy.seat)"
        XCTAssertEqual(copy.tick, d.end.tick, label)
        XCTAssertTrue(battle.over, label)
        XCTAssertEqual(battle.endReason.map { String(describing: $0).uppercased() }, d.end.reason, label)
        XCTAssertEqual(battle.drawn, d.end.drawn, label)
        XCTAssertEqual(battle.winner.map { $0 == .player ? copy.seat : 1 - copy.seat }, d.end.winner, label)
        let mine = battle.player.hp
        let theirs = battle.enemy.hp
        XCTAssertEqual(copy.seat == 0 ? [mine, theirs] : [theirs, mine], d.end.hp, label)
        XCTAssertEqual(copy.hash(), d.end.hash, label)
    }
}
