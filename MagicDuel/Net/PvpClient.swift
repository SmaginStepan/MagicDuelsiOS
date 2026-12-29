import DuelEngine
import Foundation

/// The connection to the PvP duel server (PVP.md; Android's net/PvpClient.kt): this phone's identity (a
/// player id and a secret token the server issued, kept in `prefs`) and one WebSocket, open while the PvP
/// screen or an online duel is up, or while a ladder level waits for a challenge. After a drop it connects again by itself until `close`. Every
/// listener call runs on the main thread.
protocol PvpClientListener: AnyObject {
    /// The socket is open and "hello" has gone out (the server answers with "me").
    func onConnected()
    /// A message from the server.
    func onMessage(_ msg: [String: Any])
    /// The connection is down; it is tried again while wanted.
    func onDisconnected()
}

final class PvpClient: NSObject, URLSessionWebSocketDelegate {
    private static let KEY_ID = "pvp_player_id"
    private static let KEY_TOKEN = "pvp_token"
    private static let PING: TimeInterval = 2
    private static let RETRY_FIRST: TimeInterval = 0.5
    private static let RETRY_MAX: TimeInterval = 4
    private static let RETRY_PATIENT: TimeInterval = 60

    private let base: String
    private let prefs: UserDefaults

    /// False when the build has no server address (`PVP_URL` in Config/App.xcconfig).
    let configured: Bool

    weak var listener: PvpClientListener?

    /// After failed attempts, try again less and less often (up to `RETRY_PATIENT`): for a connection the
    /// player isn't waiting for (challenges in a ladder level, maybe played offline).
    var patient = false

    /// True while the socket is open (and "hello" has been sent).
    private(set) var connected = false
    /// True after a failed attempt, until the next one succeeds: the screen says it is retrying.
    private(set) var failing = false

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private var socket: URLSessionWebSocketTask?
    private var wanted = false
    /// Bumped by every new attempt and by `close`: callbacks of an older socket are ignored.
    private var generation = 0
    private var retries = 0
    private var hello: () -> [String: Any] = { [:] }
    private var pingTimer: Timer?
    private var retryTimer: Timer?

    init(baseUrl: String, prefs: UserDefaults = .standard) {
        var base = baseUrl
        while base.hasSuffix("/") { base.removeLast() }
        self.base = base
        self.prefs = prefs
        configured = !base.isEmpty
    }

    static func fromBundle() -> PvpClient {
        PvpClient(baseUrl: Bundle.main.object(forInfoDictionaryKey: "PvpURL") as? String ?? "")
    }

    /// Connects (registering this phone first if it has no identity yet) and keeps connecting after
    /// drops. `hello` gives the name, avatar and element pack to show the other player.
    func open(_ hello: @escaping () -> [String: Any]) {
        self.hello = hello
        if wanted || !configured { return }
        wanted = true
        retries = 0
        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: Self.PING, repeats: true) { [weak self] _ in
            // The server drops a phone it hasn't heard from for a while during a duel.
            if let self, self.connected { _ = self.send(["t": "ping"]) }
        }
        connect()
    }

    /// Closes the connection and stops reconnecting (the server then treats this phone as gone).
    func close() {
        wanted = false
        generation += 1
        pingTimer?.invalidate()
        pingTimer = nil
        retryTimer?.invalidate()
        retryTimer = nil
        let was = connected
        connected = false
        failing = false
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        if was { listener?.onDisconnected() }
    }

    /// Sends `msg` if connected; returns false if it couldn't.
    @discardableResult
    func send(_ msg: [String: Any]) -> Bool {
        guard connected, let socket, let data = try? JSONSerialization.data(withJSONObject: msg),
              let text = String(data: data, encoding: .utf8) else { return false }
        let gen = generation
        socket.send(.string(text)) { [weak self] error in
            if error != nil { self?.lost(gen) }
        }
        return true
    }

    /// The server didn't know this phone's token (its database was reset): get a new identity and connect again.
    func forgetIdentity() {
        prefs.removeObject(forKey: Self.KEY_ID)
        prefs.removeObject(forKey: Self.KEY_TOKEN)
        if !wanted { return }
        generation += 1
        connected = false
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        connect()
    }

    private func connect() {
        generation += 1
        let gen = generation
        guard let id = prefs.string(forKey: Self.KEY_ID), let token = prefs.string(forKey: Self.KEY_TOKEN) else {
            return register(gen)
        }
        let wsBase = base.hasPrefix("https") ? "wss" + base.dropFirst(5) : base.hasPrefix("http") ? "ws" + base.dropFirst(4) : base
        guard let url = URL(string: "\(wsBase)/v1/ws") else { return lost(gen) }
        let task = session.webSocketTask(with: url)
        task.taskDescription = "\(gen)"
        socket = task
        pendingHello[task.taskIdentifier] = (id, token)
        task.resume()
        receive(task, gen)
    }

    /// The identity to say hello with, per socket, until it opens.
    private var pendingHello: [Int: (id: String, token: String)] = [:]

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        guard let gen = Int(webSocketTask.taskDescription ?? ""), gen == generation,
              let (id, token) = pendingHello.removeValue(forKey: webSocketTask.taskIdentifier) else { return }
        var msg = hello()
        msg["t"] = "hello"
        msg["id"] = id
        msg["token"] = token
        msg["v"] = Pvp.PROTOCOL
        guard let data = try? JSONSerialization.data(withJSONObject: msg), let text = String(data: data, encoding: .utf8) else { return }
        webSocketTask.send(.string(text)) { _ in }
        connected = true
        failing = false
        retries = 0
        listener?.onConnected()
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        if let gen = Int(webSocketTask.taskDescription ?? "") { lost(gen) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        pendingHello.removeValue(forKey: task.taskIdentifier)
        if error != nil, let gen = Int(task.taskDescription ?? "") { lost(gen) }
    }

    private func receive(_ task: URLSessionWebSocketTask, _ gen: Int) {
        task.receive { [weak self] result in
            guard let self, gen == self.generation else { return }
            switch result {
            case let .success(message):
                var text: String?
                switch message {
                case let .string(s): text = s
                case let .data(d): text = String(data: d, encoding: .utf8)
                @unknown default: break
                }
                if let text, let data = text.data(using: .utf8),
                   let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    self.listener?.onMessage(msg)
                }
                if gen == self.generation { self.receive(task, gen) }
            case .failure:
                self.lost(gen)
            }
        }
    }

    /// Asks the server for an identity (a new player id and token), then connects.
    private func register(_ gen: Int) {
        guard let url = URL(string: "\(base)/v1/register") else { return lost(gen) }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": hello()["name"] as? String ?? ""])
        URLSession.shared.dataTask(with: req) { [weak self] data, response, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let ok = (response as? HTTPURLResponse).map { (200...299).contains($0.statusCode) } ?? false
                let reply = ok ? data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } : nil
                guard let id = reply?["player_id"] as? String, !id.isEmpty, let token = reply?["token"] as? String, !token.isEmpty else {
                    return self.lost(gen)
                }
                self.prefs.set(id, forKey: Self.KEY_ID)
                self.prefs.set(token, forKey: Self.KEY_TOKEN)
                if gen == self.generation && self.wanted { self.connect() }
            }
        }.resume()
    }

    /// Attempt `gen` failed or its socket closed: tell the game, and try again soon while wanted.
    private func lost(_ gen: Int) {
        if gen != generation { return }
        let was = connected
        connected = false
        failing = true
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        if was { listener?.onDisconnected() }
        if !wanted { return }
        // Quickly at first (a duel waits only 20 s for a dropped player), then every few seconds.
        let delay = min(Self.RETRY_FIRST * Double(1 << min(retries, 8)), patient ? Self.RETRY_PATIENT : Self.RETRY_MAX)
        retries += 1
        generation += 1
        let next = generation
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            if let self, next == self.generation, self.wanted { self.connect() }
        }
    }
}
