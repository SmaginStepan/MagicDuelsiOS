/// Magic elements. The first `Rules.START_ELEMENTS` are used from the start;
/// the rest are meant to unlock through levelling up.
public enum Element: Int, CaseIterable, Sendable {
    case fire, water, earth, air, lightning, shadow

    /// Kotlin's `ordinal`.
    public var ordinal: Int { rawValue }

    public static func active(_ count: Int) -> [Element] {
        Array(allCases.prefix(min(max(count, 3), allCases.count)))
    }
}
