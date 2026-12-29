import DuelEngine
import Foundation
import QuartzCore

/// The PvP screen and the online duel (PVP.md; Android's ui/PvpSession.kt), as the server's messages
/// leave them: your rating, who else is on the PvP screen, the search, and the duel's copy (`duel`) with
/// its taps, pauses and result. `GameView` draws it and turns taps into calls here. `look` gives your
/// name, avatar and element pack for the other player.
final class PvpSession: PvpClientListener {
    /// Your rating as the server last sent it.
    struct Me {
        let rating: Int, league: Int, games: Int, wins: Int, losses: Int, draws: Int
    }

    /// The other player: name, avatar and element pack ids, and their shown rating and league.
    struct Opp {
        let name: String, avatar: String, pack: String, rating: Int, league: Int
    }

    /// How a duel ended for you: `outcome` is win, loss, draw, void (called off: no rating change) or
    /// gone (it ended while this phone was away, so only the new rating is known); `reason` hp, time,
    /// stalemate, surrender or disconnect (for void: load, left or abandoned). `before` and `after`: your
    /// shown rating.
    struct Result {
        let outcome: String, reason: String, before: Int, after: Int
    }

    /// In a ladder level: `name` challenges you to a duel, or, once you have said yes (`accepted`), is who
    /// you wait for. `until` is when the time to answer is up (`now` time).
    struct Challenge {
        let id: Int
        let name: String
        let until: Double
        let accepted: Bool
    }

    enum Stage { case lobby, searching, duel }

    private static let KEY_RATING = "pvp_rating"
    /// A tap not answered within this long (s) no longer blocks the next one.
    private static let PENDING_TIME = 1.5

    private let client: PvpClient
    private let prefs: UserDefaults
    private let look: () -> [String: Any]

    /// A duel was found: `GameView` shows it (the duel's copy is new).
    var onDuelFound: ((PvpDuel) -> Void)?
    /// The duel's copy was rebuilt from the server's log after a reconnect: its old battle is gone.
    var onDuelRebuilt: (() -> Void)?

    private(set) var stage = Stage.lobby
    private(set) var me: Me?
    /// How many other players are on the PvP screen (not in a duel); -1 until the server says.
    private(set) var others = -1
    /// When the search started (`now` time).
    private(set) var searchSince = 0.0
    /// The server refused this app's protocol: the game must be updated to play online.
    private(set) var updateNeeded = false
    private(set) var duel: PvpDuel?
    private(set) var opp: Opp?
    /// Both players are in and the duel's ticks run (false while the art loads).
    private(set) var started = false
    private(set) var result: Result?

    /// Connected (or connecting) from a ladder level, to be challenged; false on the PvP screen.
    private(set) var ladder = false
    /// The server was told that you may be challenged now (`offer`), and hasn't said yet that it's over.
    private(set) var offered = false
    /// The challenge to answer, or the one you said yes to and wait for.
    private(set) var challenge: Challenge?
    /// Seconds left to answer `challenge`.
    var challengeLeft: Int { challenge.map { max(Int(($0.until - now()).rounded(.up)), 0) } ?? 0 }
    /// You said yes, but nobody is free to duel you after all.
    var onNobodyFree: (() -> Void)?
    /// How long (s) after a duel was found this phone says it's ready, so a player who is in a ladder level
    /// sees what is coming before it begins. The server waits 15 s for both players.
    var readyDelay = 0.0

    /// Your rating when the duel began (for a duel that ended while you were away).
    private var ratingBefore = 0
    private var matchId: String?
    /// Back after a drop in a running duel: the server's log of taps is on its way.
    private var waitingLog = false
    private var opponentAwayUntil = 0.0
    private var sent: PvpInput?
    private var sentAt = 0.0

    init(client: PvpClient, prefs: UserDefaults = .standard, look: @escaping () -> [String: Any]) {
        self.client = client
        self.prefs = prefs
        self.look = look
        client.listener = self
    }

    var configured: Bool { client.configured }
    var connected: Bool { client.connected }
    /// True after a failed connection attempt, until one succeeds.
    var failing: Bool { client.failing }

    /// In a duel whose connection dropped: it waits until the phone is back in.
    var reconnecting: Bool { stage == .duel && result == nil && (!client.connected || waitingLog) }

    /// Your last tap on its way to the server (it lights up until the server applies or refuses it).
    var pending: PvpInput? { now() - sentAt < Self.PENDING_TIME ? sent : nil }

    /// Seconds left for the other player to come back, or -1 while they're connected.
    var opponentAwayLeft: Int {
        opponentAwayUntil == 0 || result != nil ? -1 : max(Int(((opponentAwayUntil - now())).rounded(.up)), 0)
    }

    /// Your shown rating as last known (kept for the menu), or -1 before your first visit.
    var savedRating: Int { prefs.object(forKey: Self.KEY_RATING) == nil ? -1 : prefs.integer(forKey: Self.KEY_RATING) }

    /// Connects (the PvP screen or a duel is up).
    func open() {
        if ladder { close() } // from a ladder level: a new connection, which counts as one on the PvP screen
        updateNeeded = false
        client.patient = false
        client.open(look)
    }

    /// Disconnects (the PvP screen was left, or the app went to the background).
    func close() {
        client.close()
        if stage == .searching { stage = .lobby }
        others = -1
        ladder = false
        offered = false
        challenge = nil
    }

    /// In a ladder level: you may be challenged from now on, once (connects first if needed). The server
    /// sends a challenge when another player is there.
    func offer() {
        if offered || updateNeeded || stage == .duel { return }
        offered = true
        if ladder {
            sendOffer(true)
            return
        }
        ladder = true
        client.patient = true
        let look = look
        client.open { look().merging(["ladder": true]) { _, new in new } }
    }

    /// You can't be challenged for now (the level ended, say); a challenge you haven't answered is over.
    func retract() {
        if !offered { return }
        offered = false
        challenge = nil
        sendOffer(false)
    }

    /// Out of the ladder level, or its challenge is done with: disconnects (never from the PvP screen or a duel).
    func leaveLadder() {
        if ladder && stage != .duel { close() }
    }

    /// Your answer to `challenge`. After a yes you wait: the duel begins once the other player agrees too.
    func answer(_ yes: Bool) {
        guard let c = challenge else { return }
        let sent = client.send(["t": "answer", "id": c.id, "yes": yes])
        challenge = yes && sent ? Challenge(id: c.id, name: c.name, until: c.until, accepted: true) : nil
        if challenge == nil { offered = false }
    }

    private func sendOffer(_ on: Bool) {
        client.send(["t": "avail", "on": on])
    }

    /// Play: joins the queue.
    func play() {
        if stage != .lobby || !client.send(["t": "play"]) { return }
        stage = .searching
        searchSince = now()
    }

    /// Cancel: leaves the queue.
    func cancel() {
        if stage != .searching { return }
        client.send(["t": "cancel"])
        stage = .lobby
    }

    /// Sends your tap `input` to the server, which applies it for both players (it shows once it comes
    /// back stamped). Returns false if it can't be done now, or a tap is still on its way.
    func tap(_ input: PvpInput) -> Bool {
        guard let d = duel, started, result == nil, !waitingLog else { return false }
        if pending != nil && input != .cancel { return false }
        if !d.battle.allows(.player, input) { return false }
        var msg: [String: Any] = ["t": "in", "k": input.key]
        switch input {
        case let .cast(row, col):
            msg["r"] = row
            msg["c"] = col
        case let .wall(column): msg["c"] = column
        default: break
        }
        if !client.send(msg) { return false }
        sent = input
        sentAt = now()
        return true
    }

    /// Gives up the duel (a loss; before the start it just calls the match off).
    func surrender() {
        if duel == nil || result != nil { return }
        client.send(["t": "in", "k": "surrender"])
    }

    /// The copy's checksums taken since the last call (one a second), so the server can spot a desync.
    func sendChecksums(_ d: PvpDuel) {
        for (n, h) in d.takeChecksums() { client.send(["t": "sum", "n": n, "h": Int(h)]) }
    }

    /// The result card was closed: back to the PvP screen.
    func leaveDuel() {
        duel = nil
        opp = nil
        result = nil
        matchId = nil
        started = false
        waitingLog = false
        sent = nil
        opponentAwayUntil = 0
        stage = .lobby
    }

    func onConnected() {
        if ladder && offered { sendOffer(true) }
    }

    func onDisconnected() {
        // The server forgets a search when the connection drops, and a challenge; a duel waits for us.
        if stage == .searching { stage = .lobby }
        others = -1
        sent = nil
        challenge = nil
    }

    private func int(_ msg: [String: Any], _ key: String, _ fallback: Int = 0) -> Int { (msg[key] as? NSNumber)?.intValue ?? fallback }
    private func string(_ msg: [String: Any], _ key: String) -> String { msg[key] as? String ?? "" }

    func onMessage(_ msg: [String: Any]) {
        switch string(msg, "t") {
        case "me":
            let m = Me(rating: int(msg, "rating"), league: int(msg, "league"), games: int(msg, "games"),
                       wins: int(msg, "wins"), losses: int(msg, "losses"), draws: int(msg, "draws"))
            me = m
            prefs.set(m.rating, forKey: Self.KEY_RATING)
        case "lobby":
            others = int(msg, "others")
            // Back in the lobby with a duel still on screen: it ended while this phone was away.
            if stage == .duel && result == nil {
                result = Result(outcome: "gone", reason: "", before: ratingBefore, after: me?.rating ?? ratingBefore)
                waitingLog = false
            }
        case "searching":
            if stage != .duel {
                if stage != .searching { searchSince = now() }
                stage = .searching
            }
        case "idle":
            if stage == .searching { stage = .lobby }
        // Another player to duel, in a ladder level; or, after your yes, another one to wait for.
        case "challenge":
            if ladder && offered {
                challenge = Challenge(id: int(msg, "id"), name: msg["name"] as? String ?? "?",
                                      until: now() + Double(int(msg, "left", 15)), accepted: (msg["yes"] as? Bool) ?? false)
            }
        case "challenge_off":
            let waited = challenge?.accepted == true
            offered = false
            challenge = nil
            if waited { onNobodyFree?() }
        case "match": onMatch(msg)
        case "start": started = true
        case "in":
            guard let d = duel, let input = PvpInput.of(string(msg, "k"), row: int(msg, "r", -1), col: int(msg, "c", -1)) else { return }
            let by = int(msg, "s")
            d.onTap(int(msg, "n"), by, input)
            if by == d.seat { sent = nil }
        case "tick": duel?.onTick(int(msg, "n"))
        case "reject": sent = nil
        case "log":
            guard let d = duel else { return }
            let inputs = msg["inputs"] as? [[String: Any]] ?? []
            let log: [(tick: Int, seat: Int, input: PvpInput)] = inputs.compactMap { m in
                PvpInput.of(string(m, "k"), row: int(m, "r", -1), col: int(m, "c", -1)).map { (int(m, "n"), int(m, "s"), $0) }
            }
            d.replay(log, int(msg, "n"))
            started = true
            waitingLog = false
            onDuelRebuilt?()
        case "pause": opponentAwayUntil = now() + Double(int(msg, "left"))
        case "resume": opponentAwayUntil = 0
        case "end":
            result = Result(outcome: string(msg, "outcome"), reason: string(msg, "reason"), before: int(msg, "before"), after: int(msg, "after"))
            sent = nil
            opponentAwayUntil = 0
            waitingLog = false
        case "error":
            switch string(msg, "code") {
            case "auth": client.forgetIdentity()
            case "update":
                updateNeeded = true
                client.close()
            default: break
            }
        default: break
        }
    }

    private func onMatch(_ msg: [String: Any]) {
        let ready: [String: Any] = ["t": "ready"]
        let id = string(msg, "id")
        if id == matchId && duel != nil {
            // Back after a drop: a running duel's taps so far follow ("log"); one still loading waits for "ready" again.
            waitingLog = started
            client.send(ready)
            return
        }
        guard let seeds = msg["seeds"] as? [NSNumber], seeds.count >= 2 else { return }
        let o = msg["opp"] as? [String: Any] ?? [:]
        let other = Opp(name: o["name"] as? String ?? "?", avatar: string(o, "avatar"), pack: string(o, "pack"),
                        rating: int(o, "rating"), league: int(o, "league"))
        let d = PvpDuel(
            seat: int(msg, "seat"), boardSeed: (msg["boardSeed"] as? NSNumber)?.int64Value ?? 0,
            seeds: [seeds[0].int64Value, seeds[1].int64Value], opponentName: other.name,
            timeLimit: (msg["limit"] as? NSNumber)?.floatValue ?? Pvp.TIME_LIMIT
        )
        offered = false
        challenge = nil
        duel = d
        opp = other
        matchId = id
        stage = .duel
        started = false
        result = nil
        waitingLog = false
        sent = nil
        opponentAwayUntil = 0
        ratingBefore = me?.rating ?? max(savedRating, 0)
        onDuelFound?(d)
        if readyDelay > 0 {
            // By then it may be another duel, or none (called off).
            DispatchQueue.main.asyncAfter(deadline: .now() + readyDelay) { [weak self] in
                if let self, matchId == id, result == nil { client.send(ready) }
            }
        } else {
            client.send(ready)
        }
    }

    private func now() -> Double { CACurrentMediaTime() }
}
