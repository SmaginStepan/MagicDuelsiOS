import Foundation

/// 0xAARRGGBB, as in the Android code.
typealias ARGB = UInt32

let WHITE: ARGB = 0xFFFFFFFF
let BLACK: ARGB = 0xFF000000
let RED: ARGB = 0xFFFF3030
let GOLD: ARGB = 0xFFF0C75E
let SKIN: ARGB = 0xFFEBC9A4

/// Blends two ARGB colours: t = 0 gives `a`, t = 1 gives `b`.
func mix(_ a: ARGB, _ b: ARGB, _ t: Float) -> ARGB {
    let k = t.clamped(0, 1)
    func channel(_ shift: ARGB) -> ARGB {
        let x = Float((a >> shift) & 0xFF)
        let y = Float((b >> shift) & 0xFF)
        return ARGB(x + (y - x) * k) & 0xFF
    }
    return (channel(24) << 24) | (channel(16) << 16) | (channel(8) << 8) | channel(0)
}

func withAlpha(_ color: ARGB, _ alpha: Int) -> ARGB { (color & 0x00FFFFFF) | (ARGB(alpha.clamped(0, 255)) << 24) }

func smooth01(_ t: Float) -> Float {
    let k = t.clamped(0, 1)
    return k * k * (3 - 2 * k)
}

func easeOut(_ t: Float) -> Float {
    let k = 1 - t.clamped(0, 1)
    return 1 - k * k
}

func easeOutBack(_ t: Float) -> Float {
    let c1: Float = 1.70158
    let c3 = c1 + 1
    let k = t.clamped(0, 1) - 1
    return 1 + c3 * k * k * k + c1 * k * k
}

extension Comparable {
    /// Kotlin's `coerceIn`.
    func clamped(_ low: Self, _ high: Self) -> Self { min(max(self, low), high) }
}

/// Kotlin's `Math.floorMod`.
func floorMod(_ a: Int, _ b: Int) -> Int { ((a % b) + b) % b }

/// A random Float in 0..<1 for drawing only (never for the simulation).
func randomFloat() -> Float { Float.random(in: 0..<1) }
