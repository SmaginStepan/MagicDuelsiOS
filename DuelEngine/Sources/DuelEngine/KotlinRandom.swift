/// Kotlin's `Random(seed)` (XorWowRandom) and the stdlib helpers built on it, bit for bit: online duels
/// run the same simulation on the Kotlin server and on both phones from the same seeds (PVP.md).
public final class KotlinRandom {
    private var x: Int32
    private var y: Int32
    private var z: Int32 = 0
    private var w: Int32 = 0
    private var v: Int32
    private var addend: Int32

    private init(seed1: Int32, seed2: Int32) {
        x = seed1
        y = seed2
        v = ~seed1
        addend = (seed1 << 10) ^ KotlinRandom.ushr(seed2, 4)
        for _ in 0..<64 { _ = nextInt() }
    }

    /// Kotlin `Random(seed: Long)`.
    public convenience init(_ seed: Int64) {
        self.init(seed1: Int32(truncatingIfNeeded: seed), seed2: Int32(truncatingIfNeeded: seed >> 32))
    }

    private static func ushr(_ value: Int32, _ count: Int32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: value) &>> UInt32(bitPattern: count))
    }

    public func nextInt() -> Int32 {
        var t = x
        t ^= KotlinRandom.ushr(t, 2)
        x = y
        y = z
        z = w
        let v0 = v
        w = v0
        t = (t ^ (t << 1)) ^ v0 ^ (v0 << 4)
        v = t
        addend &+= 362437
        return t &+ addend
    }

    private func nextBits(_ bitCount: Int32) -> Int32 {
        KotlinRandom.ushr(nextInt(), 32 &- bitCount) & ((0 &- bitCount) >> 31)
    }

    /// Kotlin `nextInt(from, until)`.
    public func nextInt(from: Int32, until: Int32) -> Int32 {
        precondition(until > from, "Random range is empty")
        let n = until &- from
        if n > 0 || n == Int32.min {
            let rnd: Int32
            if n & (0 &- n) == n {
                rnd = nextBits(31 - Int32(n.leadingZeroBitCount))
            } else {
                var bits: Int32
                var value: Int32
                repeat {
                    bits = KotlinRandom.ushr(nextInt(), 1)
                    value = bits % n
                } while bits &- value &+ (n - 1) < 0
                rnd = value
            }
            return from &+ rnd
        }
        while true {
            let rnd = nextInt()
            if rnd >= from && rnd < until { return rnd }
        }
    }

    /// Kotlin `nextInt(until)`.
    public func nextInt(_ until: Int) -> Int { Int(nextInt(from: 0, until: Int32(until))) }

    /// Kotlin `nextLong()`.
    public func nextLong() -> Int64 {
        let high = Int64(nextInt()) << 32
        return high &+ Int64(nextInt())
    }

    public func nextFloat() -> Float { Float(nextBits(24)) / Float(1 << 24) }

    /// Kotlin `collection.random(random)` (for an `IntRange` too).
    public func element<C: RandomAccessCollection>(of collection: C) -> C.Element {
        collection[collection.index(collection.startIndex, offsetBy: nextInt(collection.count))]
    }

    /// Kotlin `list.shuffled(random)`.
    public func shuffled<T>(_ list: [T]) -> [T] {
        var out = list
        var i = out.count - 1
        while i >= 1 {
            let j = nextInt(i + 1)
            out.swapAt(i, j)
            i -= 1
        }
        return out
    }
}
