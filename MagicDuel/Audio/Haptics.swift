import UIKit

/// Android's performHapticFeedback: a light tap for what you press (VIRTUAL_KEY), a heavier knock
/// when you're hit or a fatality lands (LONG_PRESS).
final class Haptics {
    private let light = UIImpactFeedbackGenerator(style: .light)
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)

    func key() { light.impactOccurred() }

    func longPress() { heavy.impactOccurred() }
}
