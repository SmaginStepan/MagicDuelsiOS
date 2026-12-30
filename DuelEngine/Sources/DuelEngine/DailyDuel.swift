import Foundation

/// The opponents of the duel of the day, one for each weekday, Monday first (see DailyDuel.kt). They aren't on
/// the ladder. The raw value is the name in the duels' file.
public enum DailyMage: String, CaseIterable, Sendable {
    case bricta = "BRICTA", scorch = "SCORCH", grumm = "GRUMM", globbo = "GLOBBO", fleeta = "FLEETA", morrow = "MORROW",
         tempesta = "TEMPESTA"

    public var englishName: String {
        switch self {
        case .bricta: return "Bricta, the Wall Builder"
        case .scorch: return "Scorch, the Fire Eater"
        case .grumm: return "Grumm, the Giant"
        case .globbo: return "Globbo, the Collector"
        case .fleeta: return "Fleeta, the Swift"
        case .morrow: return "Morrow, Warden of the Ruins"
        case .tempesta: return "Tempesta, Queen of Storms"
        }
    }

    public var castTime: Float {
        switch self {
        case .bricta: return 3
        case .scorch, .globbo: return 4
        case .grumm: return 7
        case .fleeta: return 2
        case .morrow: return 3.5
        case .tempesta: return 2.5
        }
    }

    public var idleTime: Float {
        switch self {
        case .bricta: return 4
        case .scorch, .globbo: return 6
        case .grumm: return 8
        case .fleeta: return 2.5
        case .morrow: return 5
        case .tempesta: return 3.5
        }
    }
}

/// The duel of one day, the same for every player: its opponent, the starting field, the refills, the spells
/// each place of the grid gets one after another, and the opponent's moves. `par` is the master's result.
public struct DailyDuel: Sendable {
    public let mage: DailyMage
    public let hp: Int
    public let par: Int
    public let field: [String]
    public let refills: [[String]]
    let spells: [String]
    let moves: [Move]

    /// A fresh start of this duel.
    public func battle(seed: Int64? = nil, introTime: Float = 1.6) -> Battle {
        let spells = spells.map { $0.map { Board.element($0) } }
        return Battle(
            Opponent(mage.englishName, .mage, hp: hp, castTime: mage.castTime, idleTime: mage.idleTime, castScale: Rules.DAILY_CAST_SCALE),
            seed: seed, startBoard: Board.parse(rows: field), introTime: introTime,
            script: DuelScript({ row, col, n in
                let order = spells[row * Rules.GRID_COLS + col]
                return order[n % order.count]
            }, moves, refills)
        )
    }

    /// Reads a line of the duels' file: opponent, HP, par, field, refills, spells and moves.
    public static func parse(_ line: String) -> DailyDuel {
        let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
        let letters = Array(parts[6])
        let moves: [Move] = stride(from: 0, to: letters.count, by: 2).map { i in
            let n = Int(letters[i + 1].asciiValue!) - Int(Character("1").asciiValue!)
            return letters[i] == "#" ? .wall(column: n) : .spell(Board.element(letters[i]), n)
        }
        return DailyDuel(
            mage: DailyMage(rawValue: parts[0])!, hp: Int(parts[1])!, par: Int(parts[2])!,
            field: parts[3].split(separator: "/").map(String.init),
            refills: parts[4].split(separator: "|").map { $0.split(separator: "/").map(String.init) },
            spells: parts[5].split(separator: "/").map(String.init), moves: moves
        )
    }
}

/// Which duel belongs to which day. `lines` is the duels' file, one duel a line, week after week from Monday
/// to Sunday. Days are epoch days of the phone's date. After the last week the list starts again.
public struct DailyCalendar: Sendable {
    /// Monday, December 28, 2026: the day of the file's first duel.
    public static let FIRST_DAY: Int64 = 20815
    private let lines: [String]

    public init(_ lines: [String]) { self.lines = lines }

    public func duel(_ day: Int64) -> DailyDuel { DailyDuel.parse(lines[DailyCalendar.floorMod(day - DailyCalendar.FIRST_DAY, lines.count)]) }

    /// Whose day it is, without the file.
    public static func mage(_ day: Int64) -> DailyMage { DailyMage.allCases[floorMod(day - FIRST_DAY, 7)] }

    private static func floorMod(_ a: Int64, _ n: Int) -> Int {
        let r = Int(a % Int64(n))
        return r < 0 ? r + n : r
    }
}

/// A result in the duel of the day: fewer casts are better; of equals, the quicker win. The leaderboard keeps
/// the highest number, so `score` turns it round.
public struct DailyResult: Equatable, Comparable, Sendable {
    public static let MAX_CASTS = 99
    public static let MAX_SECONDS = 999

    public let casts: Int
    public let seconds: Int

    public init(_ casts: Int, _ seconds: Int) {
        self.casts = casts
        self.seconds = seconds
    }

    public var score: Int {
        (DailyResult.MAX_CASTS + 1 - min(max(casts, 1), DailyResult.MAX_CASTS)) * 1000
            + (DailyResult.MAX_SECONDS - min(max(seconds, 0), DailyResult.MAX_SECONDS))
    }

    public static func of(_ score: Int) -> DailyResult { DailyResult(MAX_CASTS + 1 - score / 1000, MAX_SECONDS - score % 1000) }

    /// Better results are greater.
    public static func < (a: DailyResult, b: DailyResult) -> Bool { a.score < b.score }
}
