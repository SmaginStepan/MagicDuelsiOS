import DuelEngine
import Foundation

/// The duels of the day (Android's ui/Dailies.kt): which one is today's, your best result in it, and the day's own
/// leaderboard (a board of its own on the ScoreServer for every date, see `board(of:)`).
///
/// Your best result is sent when it gets better, and again later if the phone was offline.
final class Dailies: ScoreBoard {
    static let KEY_DAY = "dailyDay"
    static let KEY_BEST = "dailyBest"
    static let KEY_SENT = "dailySent"

    let playerId: String
    private let prefs: UserDefaults
    /// A client for the board of that name.
    private let client: (String) -> ScoreClient

    /// Your place on the board of the day you last won, once the server has told it (0 until then).
    private(set) var place = 0
    private(set) var state = Leaderboard.State.idle
    private(set) var top: [ScoreEntry] = []
    private(set) var mine: [ScoreEntry] = []

    /// The duels, made for the Android game (assets/daily/duels.txt).
    private lazy var calendar: DailyCalendar = {
        let text = Bundle.main.url(forResource: "duels", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        return DailyCalendar((text ?? "").split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }()
    private var loaded: (day: Int64, duel: DailyDuel)?

    init(playerId: String, prefs: UserDefaults = .standard, client: @escaping (String) -> ScoreClient) {
        self.playerId = playerId
        self.prefs = prefs
        self.client = client
    }

    /// The duel of `day` (an epoch day).
    func duel(_ day: Int64) -> DailyDuel {
        if let loaded, loaded.day == day { return loaded.duel }
        let duel = calendar.duel(day)
        loaded = (day, duel)
        return duel
    }

    private var savedDay: Int64? { (prefs.object(forKey: Self.KEY_DAY) as? NSNumber)?.int64Value }

    /// Your best result in the duel of `day`, or nil if you haven't won it.
    func best(_ day: Int64) -> DailyResult? { savedDay == day ? DailyResult.of(prefs.integer(forKey: Self.KEY_BEST)) : nil }

    /// You won the duel of `day` with `result`: kept if it's your best, and sent under `name`.
    func won(_ day: Int64, _ result: DailyResult, _ name: String) {
        let before = best(day)
        if before.map({ result > $0 }) ?? true {
            prefs.set(NSNumber(value: day), forKey: Self.KEY_DAY)
            prefs.set(result.score, forKey: Self.KEY_BEST)
            prefs.set(false, forKey: Self.KEY_SENT)
        }
        if before == nil { place = 0 }
        sync(name)
    }

    /// Sends your best result if the server doesn't have it yet.
    func sync(_ name: String) { trySubmit(name) {} }

    /// Loads the board of `day`: the best players and your row.
    func open(_ day: Int64, _ name: String) {
        let board = client(Self.board(of: day))
        if !board.configured {
            state = .unavailable
            return
        }
        state = .loading
        trySubmit(name) { [self] in
            board.top(Leaderboard.TOP) { [self] result in
                guard case let .success(best) = result else { return state = .error }
                if best.contains(where: { $0.playerId == playerId }) { return show(best, []) }
                board.around(playerId, Leaderboard.AROUND) { [self] result in
                    guard case let .success(around) = result else { return state = .error }
                    show(best, around)
                }
            }
        }
    }

    private func show(_ best: [ScoreEntry], _ around: [ScoreEntry]) {
        top = best
        mine = around
        if let me = (best + around).first(where: { $0.playerId == playerId }) { place = me.rank }
        state = .ready
    }

    /// Offline or refused: it is tried again at the next win, start or visit to the board. `done` runs either way.
    private func trySubmit(_ name: String, done: @escaping () -> Void) {
        guard prefs.object(forKey: Self.KEY_SENT) != nil, !prefs.bool(forKey: Self.KEY_SENT), let day = savedDay else { return done() }
        let score = prefs.integer(forKey: Self.KEY_BEST)
        let board = client(Self.board(of: day))
        if !board.configured { return done() }
        board.submit(playerId: playerId, name: name, score: score) { [self] result in
            if case let .success(rank) = result {
                // Unless a better result came meanwhile (then that one goes next).
                if prefs.integer(forKey: Self.KEY_BEST) == score && savedDay == day { prefs.set(true, forKey: Self.KEY_SENT) }
                place = rank
            }
            done()
        }
    }

    /// The name of the day's board on the server, e.g. "daily-2026-12-31".
    static func board(of day: Int64) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return "daily-" + f.string(from: Date(timeIntervalSince1970: Double(day) * 86400))
    }
}
