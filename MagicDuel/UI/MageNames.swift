/// Random mage names, such as Maldor or Zorethas, for players who haven't chosen a name, so the
/// leaderboard isn't full of players called "You" (the Android game's ui/MageNames.kt).
///
/// A name is a first part, an optional joining vowel and an ending: about 1,600 names, all far shorter
/// than the name limit. Russian gets the same names in Cyrillic.
enum MageNames {
    private static let STARTS = [
        ("Al", "Ал"), ("Bel", "Бел"), ("Cor", "Кор"), ("Dra", "Дра"), ("El", "Эл"),
        ("Fen", "Фен"), ("Gal", "Гал"), ("Hal", "Хал"), ("Il", "Ил"), ("Kel", "Кел"),
        ("Lor", "Лор"), ("Mal", "Мал"), ("Mor", "Мор"), ("Nim", "Ним"), ("Or", "Ор"),
        ("Ral", "Рал"), ("Sar", "Сар"), ("Thal", "Тал"), ("Val", "Вал"), ("Zor", "Зор"),
    ]
    private static let JOINS = [("", ""), ("a", "а"), ("e", "е"), ("i", "и"), ("o", "о")]
    private static let ENDS = [
        ("dor", "дор"), ("ric", "рик"), ("mir", "мир"), ("wen", "вен"), ("thas", "тас"),
        ("ion", "ион"), ("dris", "дрис"), ("gon", "гон"), ("win", "вин"), ("ra", "ра"),
        ("ius", "иус"), ("as", "ас"), ("iel", "иэль"), ("rin", "рин"), ("nor", "нор"),
        ("vyn", "вин"), ("zar", "зар"), ("lith", "лит"), ("mund", "мунд"), ("eth", "эт"),
    ]

    /// A random name in the game's language ("en", "ru" or "es").
    static func random(_ language: String) -> String {
        let ru = language == "ru"
        func pick(_ parts: [(String, String)]) -> String {
            let part = parts.randomElement()!
            return ru ? part.1 : part.0
        }
        let start = pick(STARTS)
        let end = pick(ENDS)
        // No joining vowel before an ending that starts with a vowel (Malion, not Malaion).
        let join = "aeiouаеиоуэ".contains(end.prefix(1).lowercased()) ? "" : pick(JOINS)
        return start + join + end
    }
}
