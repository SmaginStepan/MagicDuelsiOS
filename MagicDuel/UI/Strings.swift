import Foundation

/// The game's texts in one language, whatever language the phone uses (strings.json, generated
/// from the Android strings by tools/gen_strings.py).
struct Strings {
    static let LANGUAGES = ["en", "ru", "es"]

    private static let all: [String: [String: Any]] = {
        guard let url = Bundle.main.url(forResource: "strings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return [:] }
        return json
    }()

    /// The phone's language if the game has it, else English.
    static var deviceLanguage: String {
        let code = String(Locale.preferredLanguages.first?.prefix(2) ?? "en")
        return LANGUAGES.contains(code) ? code : "en"
    }

    let language: String

    private func value(_ key: String) -> Any? { Self.all[language]?[key] ?? Self.all["en"]?[key] }

    func callAsFunction(_ key: String, _ args: CVarArg...) -> String {
        let s = value(key) as? String ?? key
        return args.isEmpty ? s : String(format: s, arguments: args)
    }

    func array(_ key: String) -> [String] { value(key) as? [String] ?? [] }

    /// The form of `key` for the number `n` (Android's getQuantityString), by the chosen language's rules.
    func plural(_ key: String, _ n: Int) -> String {
        let forms = value(key) as? [String: String] ?? [:]
        let quantity: String
        switch language {
        case "ru":
            let ten = n % 10, hundred = n % 100
            quantity = ten == 1 && hundred != 11 ? "one" : (2...4).contains(ten) && !(12...14).contains(hundred) ? "few" : "many"
        case "es": quantity = n == 1 ? "one" : n != 0 && n % 1_000_000 == 0 ? "many" : "other"
        default: quantity = n == 1 ? "one" : "other"
        }
        return String(format: forms[quantity] ?? forms["other"] ?? "%lld", n)
    }
}
