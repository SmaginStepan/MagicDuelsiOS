import Foundation

public enum AvatarKind: Sendable { case dummy, mage }

/// An opponent on the ladder. Dummies never fire. Mages repeat a visible, random sequence of shots.
public struct Opponent: Equatable, Sendable {
    public var name: String
    public var kind: AvatarKind
    public var hp: Int
    public var castTime: Float
    public var idleTime: Float
    public var elementCount: Int
    /// 0xAARRGGBB.
    public var robeColor: UInt32
    /// For showing the name in the player's language.
    public var dummyIndex: Int
    public var titleIndex: Int
    public var nameIndex: Int
    /// Its lane times as a share of the normal ones.
    public var laneScale: Float
    /// 0 on the first run up the ladder; n on its n-th repeat.
    public var nightmare: Int
    /// The chance that a move this bot plans is a wall.
    public var wallChance: Float
    /// False on the first duel (the tutorial).
    public var walls: Bool
    /// What share of the usual times all its casts take, spells and walls (`Rules.BOT_CAST_SCALE`).
    public var castScale: Float
    /// Whether clearing the field counts in its duel (`Battle.clearHits`): not on the first level.
    public var clears: Bool

    public init(
        _ name: String, _ kind: AvatarKind, hp: Int, castTime: Float = 1.4, idleTime: Float = 2.5,
        elementCount: Int = Rules.START_ELEMENTS, robeColor: UInt32 = 0xFF8E2C3A, dummyIndex: Int = -1,
        titleIndex: Int = -1, nameIndex: Int = -1, laneScale: Float = 1, nightmare: Int = 0,
        wallChance: Float = Rules.BOT_WALL_CHANCE, walls: Bool = true, castScale: Float = Rules.BOT_CAST_SCALE,
        clears: Bool? = nil
    ) {
        self.name = name
        self.kind = kind
        self.hp = hp
        self.castTime = castTime
        self.idleTime = idleTime
        self.elementCount = elementCount
        self.robeColor = robeColor
        self.dummyIndex = dummyIndex
        self.titleIndex = titleIndex
        self.nameIndex = nameIndex
        self.laneScale = laneScale
        self.nightmare = nightmare
        self.wallChance = wallChance
        self.walls = walls
        self.castScale = castScale
        self.clears = clears ?? (kind == .mage)
    }

    public var fires: Bool { kind == .mage }
}

/// The endless ladder: two training dummies, then mages that level up (see Opponents.kt).
public enum Opponents {
    private static let dummies = [
        Opponent("Target dummy", .dummy, hp: 40, dummyIndex: 0, walls: false),
        Opponent("Oak dummy", .dummy, hp: 130, dummyIndex: 1, clears: true),
    ]

    public static var dummyCount: Int { dummies.count }

    public static let FIRST_CAST_TIME: Float = 12
    public static let FIRST_IDLE_TIME: Float = 28
    public static let FIRST_SPEED_STEP: Float = 0.80
    public static let LAST_SPEED_STEP: Float = 0.95
    public static let SPEED_STEP_EASING: Float = 0.9
    public static let MIN_CAST_TIME: Float = 0.8
    public static let MIN_IDLE_TIME: Float = 0.6
    public static let LATE_SPEED_STEP: Float = 0.99
    public static let FIRST_MAGE_HP = 45
    public static let HP_PER_LEVEL = 8
    public static let MAX_HP = 250

    /// Kotlin `Float.pow(Int)`: computed in Double, rounded back.
    private static func powf(_ x: Float, _ n: Int) -> Float { Float(Foundation.pow(Double(x), Double(n))) }

    /// Mage `k`'s cast and wait times as a share of the first mage's.
    public static func speed(_ k: Int) -> Float {
        var s: Float = 1
        for i in 0..<max(k, 0) { s *= LAST_SPEED_STEP - (LAST_SPEED_STEP - FIRST_SPEED_STEP) * powf(SPEED_STEP_EASING, i) }
        return s
    }

    private static let castTurn: Int = {
        var k = 0
        while !(FIRST_CAST_TIME * speed(k) <= MIN_CAST_TIME) { k += 1 }
        return k
    }()

    private static let idleTurn: Int = {
        var k = 0
        while !(FIRST_IDLE_TIME * speed(k) <= MIN_IDLE_TIME) { k += 1 }
        return k
    }()

    private static func curve(_ k: Int, _ first: Float, _ turn: Int, _ turnValue: Float) -> Float {
        k < turn ? first * speed(k) : turnValue * powf(LATE_SPEED_STEP, k - turn)
    }

    public static func laneScale(_ k: Int) -> Float { k < castTurn ? 1 : powf(LATE_SPEED_STEP, k - castTurn) }

    private static let titles = [
        "Novice", "Apprentice", "Initiate", "Adept", "Conjurer",
        "Magus", "Sorcerer", "Warlock", "Archmage", "Grand Archmage",
        "Spellforger", "Runelord", "Technomancer", "Aethermancer", "Ironmage",
        "Gearlord", "Reactor Sage", "Arch-Technomancer", "Mechanomancer", "Aether Lord",
        "Clockwork Sovereign", "Arcane Colossus", "Titan Magus", "Starforged", "Eternal Engine",
    ]
    private static let names = [
        "Cogwin", "Rustjaw", "Ozrin", "Tamsa", "Brannoc", "Rimeya",
        "Vexa", "Voltan", "Druven", "Ysolde", "Harrow", "Quill",
        "Morwen", "Kaldrek", "Vaelis", "Gorran", "Ashkar", "Malachar",
        "Fornak", "Oriel", "Draxus", "Tessra", "Vorm", "Kestran",
        "Ezariel", "Nyxar", "Brontus", "Cindra",
        "Verdane", "Ostrum", "Thalos", "Ravenna", "Gundrik", "Skelm",
        "Neve", "Vortigan", "Mirelle", "Azurak", "Pyrrhus", "Jadra",
        "Solarion", "Kravena", "Cerebrax", "Obsidius", "Leontor", "Glacius",
        "Nebrisa", "Viridax", "Ignarok", "Aeternum",
    ]
    private static let robes: [UInt32] = [0xFF7A3E9D, 0xFFB0432F, 0xFF2F7D6B, 0xFF8E2C3A, 0xFF9A7A1F, 0xFF3E4FA8]

    /// How many mages one run up the ladder has.
    public static var mageCount: Int { names.count }

    /// Which mage of the run the k-th mage of the ladder is (floor mod).
    public static func mageOf(_ k: Int) -> Int { ((k % mageCount) + mageCount) % mageCount }

    /// The first `EARLY_MAGES` mages (levels 3 to 6) need 15% less time for everything, casts and waits; from
    /// there it is a little more with each mage, until level 11 takes its full time.
    public static let EARLY_SCALE: Float = 0.85
    public static let EARLY_MAGES = 4
    public static let EARLY_FADE = 5

    public static func early(_ k: Int) -> Float {
        EARLY_SCALE + (1 - EARLY_SCALE) * min(max((Float(k - EARLY_MAGES) + 1) / Float(EARLY_FADE), 0), 1)
    }

    /// The opponent at `level` (0 = first duel).
    public static func forLevel(_ level: Int) -> Opponent {
        if level < dummies.count { return dummies[max(level, 0)] }
        let k = level - dummies.count
        let m = mageOf(k)
        let nightmare = k / mageCount
        return Opponent(
            "\(titles[min(m / 2, titles.count - 1)]) \(names[m])",
            .mage,
            hp: min(MAX_HP, FIRST_MAGE_HP + HP_PER_LEVEL * k),
            castTime: curve(k, FIRST_CAST_TIME, castTurn, MIN_CAST_TIME),
            idleTime: early(k) * curve(k, FIRST_IDLE_TIME, idleTurn, MIN_IDLE_TIME),
            robeColor: robes[m % robes.count],
            titleIndex: min(m / 2, titles.count - 1),
            nameIndex: m,
            laneScale: laneScale(k),
            nightmare: nightmare,
            castScale: early(k) * Rules.BOT_CAST_SCALE
        )
    }
}
