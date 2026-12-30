import CryptoKit
import Foundation

/// One row of a leaderboard: `score` is the player's highest level.
struct ScoreEntry {
    let rank: Int
    let playerId: String
    let name: String
    let score: Int
}

/// A client for the leaderboard service (github.com/SmaginStepan/ScoreServer; Android's net/ScoreClient.kt).
/// A board keeps each player's best score; ties go to whoever reached it first. Every request carries the
/// game's API key; a score submission is also signed: X-Sig = HMAC-SHA256(secret,
/// "{ts}\n{METHOD}\n{path}\n{sha256hex(body)}"), where path is the server's own path (`/v1/...`), without
/// any prefix in `baseUrl` that a proxy strips.
///
/// Calls report on the main thread: the entries, or an error when the server can't be reached or answers
/// with one.
final class ScoreClient {
    struct Failure: Error {
        let message: String
    }

    static let TIMEOUT: TimeInterval = 8

    private let base: String
    private let game: String
    private let apiKey: String
    private let secret: String
    private let board: String

    /// False when the build has no server settings (Config/Secrets.xcconfig).
    let configured: Bool

    init(baseUrl: String, game: String, apiKey: String, secret: String, board: String = "alltime") {
        var base = baseUrl
        while base.hasSuffix("/") { base.removeLast() }
        self.base = base
        self.game = game
        self.apiKey = apiKey
        self.secret = secret
        self.board = board
        configured = !base.isEmpty && !game.isEmpty && !apiKey.isEmpty && !secret.isEmpty
    }

    /// The settings of this build (Info.plist keys, filled from the xcconfig).
    static func fromBundle(board: String = "alltime") -> ScoreClient {
        func value(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        return ScoreClient(baseUrl: value("ScoreURL"), game: value("ScoreGame"), apiKey: value("ScoreApiKey"), secret: value("ScoreSecret"), board: board)
    }

    /// Sends `score` for `playerId` under `name` (the board keeps the best; the name always updates). Reports your
    /// place on the board (0 if the server didn't say).
    func submit(playerId: String, name: String, score: Int, done: @escaping (Result<Int, Failure>) -> Void) {
        let json: [String: Any] = [
            "player_id": playerId, "name": name, "score": score, "device_ts": Int(Date().timeIntervalSince1970),
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: json) else { return done(.failure(Failure(message: "body"))) }
        request("POST", "/v1/\(game)/boards/\(board)/scores", body) { result in
            switch result {
            case let .success(reply):
                if reply["accepted"] as? Bool == true {
                    done(.success(reply["rank"] as? Int ?? 0))
                } else {
                    done(.failure(Failure(message: "score refused: \(reply["reason"] as? String ?? "")")))
                }
            case let .failure(e): done(.failure(e))
            }
        }
    }

    /// The best `limit` players.
    func top(_ limit: Int, done: @escaping (Result<[ScoreEntry], Failure>) -> Void) {
        request("GET", "/v1/\(game)/boards/\(board)/top?limit=\(limit)", nil) { done($0.map(Self.entries)) }
    }

    /// `playerId`'s row with up to `span` players above and below it; empty if they aren't on the board.
    func around(_ playerId: String, _ span: Int, done: @escaping (Result<[ScoreEntry], Failure>) -> Void) {
        request("GET", "/v1/\(game)/boards/\(board)/around/\(playerId)?span=\(span)", nil) { done($0.map(Self.entries)) }
    }

    private static func entries(_ reply: [String: Any]) -> [ScoreEntry] {
        (reply["entries"] as? [[String: Any]] ?? []).compactMap { e in
            guard let rank = e["rank"] as? Int, let id = e["player_id"] as? String, let name = e["name"] as? String,
                  let score = e["score"] as? Int else { return nil }
            return ScoreEntry(rank: rank, playerId: id, name: name, score: score)
        }
    }

    private func request(_ method: String, _ pathAndQuery: String, _ body: Data?,
                         done: @escaping (Result<[String: Any], Failure>) -> Void) {
        guard let url = URL(string: base + pathAndQuery) else { return done(.failure(Failure(message: "url"))) }
        var req = URLRequest(url: url, timeoutInterval: Self.TIMEOUT)
        req.httpMethod = method
        req.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            let ts = String(Int(Date().timeIntervalSince1970))
            let path = String(pathAndQuery.prefix { $0 != "?" })
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(ts, forHTTPHeaderField: "X-Ts")
            req.setValue(Self.signature(secret, ts, method, path, body), forHTTPHeaderField: "X-Sig")
            req.httpBody = body
        }
        URLSession.shared.dataTask(with: req) { data, response, error in
            let result: Result<[String: Any], Failure>
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error {
                result = .failure(Failure(message: error.localizedDescription))
            } else if !(200...299).contains(code) {
                result = .failure(Failure(message: "HTTP \(code)"))
            } else if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                result = .success(json)
            } else {
                result = .failure(Failure(message: "bad reply"))
            }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    /// The server's signature for a write: HMAC-SHA256(secret, "{ts}\n{METHOD}\n{path}\n{sha256hex(body)}"), hex.
    static func signature(_ secret: String, _ ts: String, _ method: String, _ path: String, _ body: Data) -> String {
        let bodyHash = hex(SHA256.hash(data: body))
        let payload = "\(ts)\n\(method.uppercased())\n\(path)\n\(bodyHash)"
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        return hex(mac)
    }

    private static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
