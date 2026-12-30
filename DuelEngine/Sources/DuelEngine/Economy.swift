/// Essence, the game's crystal currency, and the daily gift that hands it out (see Economy.kt). The first win
/// of the day in the duel of the day brings `DUEL_REWARD` more.
public final class Economy {
    public static let START_ESSENCE = 3
    public static let PRICE_NORMAL = 10
    public static let PRICE_PREMIUM = 35
    public static let DAILY_ESSENCE = 1
    public static let STREAK_DAYS = 7
    /// The bonus on day 1 to 7 of the streak.
    public static let STREAK_BONUS = [0, 1, 1, 2, 2, 3, 5]
    public static let NEVER = Int64.min
    /// The first win of the day in the duel of the day.
    public static let DUEL_REWARD = 3

    public private(set) var essence: Int
    /// The epoch day of the last collected gift, or `NEVER`.
    public private(set) var lastClaimDay: Int64
    /// The day of the streak cycle the last gift was for, 0 before the first.
    public private(set) var streakDay: Int
    /// The epoch day of the last duel of the day that was won and rewarded, or `NEVER`.
    public private(set) var lastDuelDay: Int64

    public struct Gift: Equatable, Sendable {
        public let streakDay: Int
        public let base: Int
        public let bonus: Int
        public var total: Int { base + bonus }

        public init(_ streakDay: Int, _ base: Int, _ bonus: Int) {
            self.streakDay = streakDay
            self.base = base
            self.bonus = bonus
        }
    }

    public init(essence: Int = START_ESSENCE, lastClaimDay: Int64 = NEVER, streakDay: Int = 0, lastDuelDay: Int64 = NEVER) {
        self.essence = essence
        self.lastClaimDay = lastClaimDay
        self.streakDay = streakDay
        self.lastDuelDay = lastDuelDay
    }

    /// Whether winning the duel of `day` still brings its reward.
    public func duelRewardDue(_ day: Int64) -> Bool { day > lastDuelDay }

    /// The duel of `day` was won: adds the reward and returns it, or 0 if it was already given.
    @discardableResult
    public func wonDuel(_ day: Int64) -> Int {
        if !duelRewardDue(day) { return 0 }
        lastDuelDay = day
        essence += Economy.DUEL_REWARD
        return Economy.DUEL_REWARD
    }

    /// A day before the last gift's (the clock turned back) brings nothing.
    public func giftDue(_ today: Int64) -> Bool { today > lastClaimDay }

    /// Whether a new player's very first gift should still wait, so that its popup doesn't come before they
    /// know the game: until their second win, or in the menu (`onMenu`) until the first. Later gifts never wait.
    public func firstGiftWaits(wins: Int, onMenu: Bool) -> Bool {
        lastClaimDay == Economy.NEVER && wins < (onMenu ? 1 : 2)
    }

    public func giftFor(_ today: Int64) -> Gift? {
        if !giftDue(today) { return nil }
        let day = lastClaimDay != Economy.NEVER && today == lastClaimDay + 1 ? streakDay % Economy.STREAK_DAYS + 1 : 1
        return Gift(day, Economy.DAILY_ESSENCE, Economy.STREAK_BONUS[day - 1])
    }

    /// Collects today's gift. Nil if already collected.
    @discardableResult
    public func claim(_ today: Int64) -> Gift? {
        guard let gift = giftFor(today) else { return nil }
        essence += gift.total
        lastClaimDay = today
        streakDay = gift.streakDay
        return gift
    }

    @discardableResult
    public func spend(_ amount: Int) -> Bool {
        if amount < 0 || amount > essence { return false }
        essence -= amount
        return true
    }

    public func add(_ amount: Int) {
        if amount > 0 { essence += amount }
    }
}
