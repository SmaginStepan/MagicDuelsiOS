import Foundation

/// What the leaderboard popup shows: the ladder's board (`Leaderboard`) or the duel of the day's (`Dailies`).
protocol ScoreBoard: AnyObject {
    var state: Leaderboard.State { get }
    var top: [ScoreEntry] { get }
    var mine: [ScoreEntry] { get }
    var playerId: String { get }
}

/// The online leaderboard (Android's ui/Leaderboard.kt): each player's highest level, under their name.
/// Ties go to whoever reached the level first (the server's rule). You are a random player id kept on
/// the phone.
///
/// Your best level is sent whenever it rises or your name changes, and again later if the phone was
/// offline. `open` loads the top players and your own row with its neighbours.
final class Leaderboard: ScoreBoard {
    enum State { case idle, loading, ready, error, unavailable }

    static let TOP = 10
    static let AROUND = 1
    static let KEY_ID = "lbPlayerId"
    static let KEY_BEST = "bestLevel"
    static let KEY_SENT_LEVEL = "lbSentLevel"
    static let KEY_SENT_NAME = "lbSentName"

    private let client: ScoreClient
    private let prefs: UserDefaults

    private(set) var state = State.idle
    /// The best `TOP` players.
    private(set) var top: [ScoreEntry] = []
    /// Your row with its neighbours (empty until you're on the board).
    private(set) var mine: [ScoreEntry] = []
    let playerId: String
    /// Your highest level so far (it stays after "Restart game").
    private(set) var bestLevel: Int

    init(client: ScoreClient, prefs: UserDefaults = .standard) {
        self.client = client
        self.prefs = prefs
        if let id = prefs.string(forKey: Self.KEY_ID) {
            playerId = id
        } else {
            playerId = UUID().uuidString.lowercased()
            prefs.set(playerId, forKey: Self.KEY_ID)
        }
        bestLevel = prefs.integer(forKey: Self.KEY_BEST)
    }

    /// You reached level `levelNumber` (1 = the first duel); `name` is your name.
    func reached(_ levelNumber: Int, _ name: String) {
        if levelNumber > bestLevel {
            bestLevel = levelNumber
            prefs.set(bestLevel, forKey: Self.KEY_BEST)
        }
        sync(name)
    }

    /// Sends your best level and name if the server doesn't have them yet (or after a rename).
    func sync(_ name: String) {
        if !client.configured || bestLevel <= 0 { return }
        trySubmit(name) {}
    }

    /// Loads the board: the top players and your row.
    func open(_ name: String) {
        if !client.configured {
            state = .unavailable
            return
        }
        state = .loading
        trySubmit(name) { [self] in
            client.top(Self.TOP) { [self] result in
                guard case let .success(best) = result else { return fail() }
                if best.contains(where: { $0.playerId == playerId }) { return show(best, []) }
                client.around(playerId, Self.AROUND) { [self] result in
                    guard case let .success(around) = result else { return fail() }
                    show(best, around)
                }
            }
        }
    }

    private func fail() { state = .error }

    private func show(_ best: [ScoreEntry], _ around: [ScoreEntry]) {
        top = best
        mine = around
        state = .ready
    }

    /// Offline or refused: it is tried again on the next level, rename or visit to the board. `done`
    /// runs either way.
    private func trySubmit(_ name: String, done: @escaping () -> Void) {
        if bestLevel <= 0 { return done() }
        let sentLevel = prefs.integer(forKey: Self.KEY_SENT_LEVEL)
        let sentName = prefs.string(forKey: Self.KEY_SENT_NAME)
        if sentLevel == bestLevel && sentName == name { return done() }
        let level = bestLevel
        client.submit(playerId: playerId, name: name, score: level) { [self] result in
            if case .success = result {
                prefs.set(level, forKey: Self.KEY_SENT_LEVEL)
                prefs.set(name, forKey: Self.KEY_SENT_NAME)
            }
            done()
        }
    }
}
