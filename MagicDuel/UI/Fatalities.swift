import DuelEngine

/// A way to finish off a beaten mage (ui/Fatalities.kt). The mage plays the "scared" clip (or is drawn
/// scared in code), the effect strikes, and the mage meets its `ending`.
final class Fatality {
    enum Ending {
        case dust, explode, burrow, happy, sheep

        /// The mage clip it plays; nil: the effect's own sheet takes the mage's place.
        var clip: String? {
            switch self {
            case .dust: return "dust"
            case .explode: return "explode"
            case .burrow: return "burrow"
            case .happy: return "happy"
            case .sheep: return nil
            }
        }
    }

    /// The effect sheet drawn over the mage; `oneShot` ones play once instead of looping.
    enum Effect {
        case flames, water, rocks, flowers, lightning, sheep

        var sheetRes: String {
            switch self {
            case .flames: return "fx_flames"
            case .water: return "fx_water"
            case .rocks: return "fx_rocks"
            case .flowers: return "fx_flowers"
            case .lightning: return "fx_lightning"
            case .sheep: return "fx_sheep"
            }
        }

        var scale: Float {
            switch self {
            case .flames: return 1.3
            case .flowers: return 0.65
            default: return 1
            }
        }

        var playTime: Float {
            switch self {
            case .flowers: return 2.6
            case .sheep: return 3.4
            default: return 4
            }
        }

        var oneShot: Bool { self == .flowers || self == .sheep }
    }

    let id: String
    let nameRes: String
    let price: Int
    let glow: ARGB
    let previewRes: String
    let ending: Ending
    let effect: Effect?
    /// The element whose shot is thrown at the mage, if any.
    let shot: Element?

    /// Something stays where the mage stood.
    var keepsRemains: Bool { ending == .happy || ending == .sheep }

    init(_ id: String, _ price: Int, _ glow: ARGB, _ ending: Ending, _ effect: Effect?, _ shot: Element?) {
        self.id = id
        nameRes = "fatality_\(id)"
        previewRes = "fatality_\(id)"
        self.price = price
        self.glow = glow
        self.ending = ending
        self.effect = effect
        self.shot = shot
    }
}

enum Fatalities {
    private static let unsorted = [
        Fatality("fire", Economy.PRICE_NORMAL, 0xFFFF8A3D, .dust, .flames, .fire),
        Fatality("thunder", Economy.PRICE_NORMAL, 0xFF7FC8FF, .dust, .lightning, .air),
        Fatality("rocks", Economy.PRICE_NORMAL, 0xFFC8955A, .explode, .rocks, .earth),
        Fatality("water", Economy.PRICE_NORMAL, 0xFF3FA8FF, .burrow, .water, .water),
        Fatality("sheep", Economy.PRICE_PREMIUM, 0xFFFF8AD8, .sheep, .sheep, nil),
        Fatality("friendship", Economy.PRICE_PREMIUM, 0xFFFFD36A, .happy, .flowers, nil),
    ]

    /// Every fatality, in price order.
    static let all = unsorted.sorted { $0.price < $1.price }

    static func byId(_ id: String?) -> Fatality? { all.first { $0.id == id } }
}
