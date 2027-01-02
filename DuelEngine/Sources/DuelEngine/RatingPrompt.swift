/// When to ask the store for its rating card: right after a win that matters (Android's game/RatingPrompt.kt).
/// The store decides whether the card really shows.
public struct RatingPrompt: Equatable {
    public static let NEVER = Int64.min
    public static let MAX_ASKS = 3
    public static let DAYS_BETWEEN: Int64 = 7
    /// Levels 3, 5 and 8 on screen.
    private static let LEVELS: Set<Int> = [2, 4, 7]

    public private(set) var asks: Int
    public private(set) var lastDay: Int64

    public init(asks: Int = 0, lastDay: Int64 = RatingPrompt.NEVER) {
        self.asks = asks
        self.lastDay = lastDay
    }

    public func due(_ today: Int64) -> Bool {
        asks < Self.MAX_ASKS && (lastDay == Self.NEVER || today - lastDay >= Self.DAYS_BETWEEN)
    }

    public mutating func asked(_ today: Int64) {
        asks += 1
        lastDay = today
    }

    /// The win that leads to this level (0-based) is worth asking after.
    public static func afterLevel(_ level: Int) -> Bool { LEVELS.contains(level) }
}
