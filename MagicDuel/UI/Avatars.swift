import DuelEngine

// The tables themselves are in AvatarTables.swift, generated from the Android ui/Avatars.kt.

/// A player avatar: an idle pose, three casts, a collapse and the defeated pose (see Avatars.kt).
final class Avatar {
    let id: String
    let nameRes: String
    let idleRes: String
    let castRes: [String]
    let defeatRes: String
    let defeatedRes: String
    let tipX: Float
    let tipY: Float
    let glow: ARGB
    let price: Int
    let scale: Float
    let reviveRes: String?
    let idleAnimRes: String?
    let fatalityClips: [String: String]

    var paid: Bool { price > 0 }

    init(
        id: String, nameRes: String, idleRes: String, castRes: [String], defeatRes: String, defeatedRes: String,
        tipX: Float, tipY: Float, glow: ARGB, price: Int = 0, scale: Float = 1, reviveRes: String? = nil,
        idleAnimRes: String? = nil, fatalityClips: [String: String] = [:]
    ) {
        self.id = id
        self.nameRes = nameRes
        self.idleRes = idleRes
        self.castRes = castRes
        self.defeatRes = defeatRes
        self.defeatedRes = defeatedRes
        self.tipX = tipX
        self.tipY = tipY
        self.glow = glow
        self.price = price
        self.scale = scale
        self.reviveRes = reviveRes
        self.idleAnimRes = idleAnimRes
        self.fatalityClips = fatalityClips
    }
}

enum Avatars {
    static func byId(_ id: String?) -> Avatar { all.first { $0.id == id } ?? all[0] }

    /// The avatars on sale (shown in the shop).
    static var paid: [Avatar] { all.filter(\.paid) }

    /// Cast sheets: 48 frames, 8 across and 6 down, looping back to the idle pose.
    static let CAST_COLS = 8
    static let CAST_ROWS = 6

    static let IDLE_ROWS = 4
    static let IDLE_FRAMES = CAST_COLS * IDLE_ROWS
    static let IDLE_LOOP_TIME: Float = 5

    static let FATALITY_ROWS = 5
}

/// An enemy mage's avatar, facing left (see Avatars.kt).
final class EnemyAvatar {
    let id: String
    let idleRes: String
    let castRes: String
    let defeatedRes: String
    let tipX: Float
    let tipY: Float
    let glow: ARGB
    let scale: Float
    let idleAnimRes: String?
    let female: Bool
    let fatalityClips: [String: String]

    init(
        id: String, idleRes: String, castRes: String, defeatedRes: String, tipX: Float, tipY: Float, glow: ARGB,
        scale: Float = 1, idleAnimRes: String? = nil, female: Bool = false, fatalityClips: [String: String] = [:]
    ) {
        self.id = id
        self.idleRes = idleRes
        self.castRes = castRes
        self.defeatedRes = defeatedRes
        self.tipX = tipX
        self.tipY = tipY
        self.glow = glow
        self.scale = scale
        self.idleAnimRes = idleAnimRes
        self.female = female
        self.fatalityClips = fatalityClips
    }
}

/// The opponents of the duel of the day (`DailyMage`, Monday's first): a still pose, a cast, an idle loop and a
/// defeated pose each. Their fatality endings are drawn in code.
enum DailyAvatars {
    private static func avatar(_ name: String, _ tipX: Float, _ tipY: Float, _ glow: ARGB, _ scale: Float, female: Bool = false) -> EnemyAvatar {
        let id = "day_\(name)"
        return EnemyAvatar(id: id, idleRes: id, castRes: "\(id)_cast1", defeatedRes: "\(id)_defeated", tipX: tipX, tipY: tipY,
                           glow: glow, scale: scale, idleAnimRes: "\(id)_idle", female: female)
    }

    private static let all: [DailyMage: EnemyAvatar] = [
        .bricta: avatar("bricta", 0.12, 0.20, 0xFF8C6BFF, 1.04, female: true),
        .scorch: avatar("scorch", 0.20, 0.25, 0xFFFF7A2A, 0.98),
        .grumm: avatar("grumm", 0.16, 0.23, 0xFF3BE07A, 1.18),
        .globbo: avatar("globbo", 0.15, 0.28, 0xFFFFC23A, 1.05),
        .fleeta: avatar("fleeta", 0.16, 0.22, 0xFF39E0F0, 1.0, female: true),
        .morrow: avatar("morrow", 0.16, 0.31, 0xFF5FEBD8, 1.08),
        .tempesta: avatar("tempesta", 0.17, 0.29, 0xFFF04FE0, 1.06, female: true),
    ]

    static func of(_ mage: DailyMage) -> EnemyAvatar { all[mage]! }

    /// Where the head is in the still pose, as a share of the frame (for a small portrait).
    static func head(_ mage: DailyMage) -> PointF {
        switch mage {
        case .bricta: return PointF(x: 0.50, y: 0.29)
        case .scorch: return PointF(x: 0.51, y: 0.25)
        case .grumm: return PointF(x: 0.48, y: 0.31)
        case .globbo: return PointF(x: 0.48, y: 0.33)
        case .fleeta: return PointF(x: 0.48, y: 0.27)
        case .morrow: return PointF(x: 0.52, y: 0.27)
        case .tempesta: return PointF(x: 0.47, y: 0.29)
        }
    }
}

enum EnemyAvatars {
    /// The avatar of the k-th mage (0 = the first), or nil if it has none yet.
    static func forMage(_ k: Int) -> EnemyAvatar? { all.indices.contains(k) ? all[k] : nil }
}

/// An element pack: another look for the globes, shots and walls (see Packs.kt).
final class ElementPack {
    let id: String
    let nameRes: String
    let prefix: String
    let price: Int
    let glow: ARGB

    init(_ id: String, _ nameRes: String, _ prefix: String, _ price: Int, _ glow: ARGB) {
        self.id = id
        self.nameRes = nameRes
        self.prefix = prefix
        self.price = price
        self.glow = glow
    }

    var paid: Bool { price > 0 }
}

enum ElementPacks {
    static let CLASSIC = ElementPack("classic", "pack_classic", "", 0, 0xFF7F8CFF)
    static let SPIKED = ElementPack("spiked", "pack_spiked", "spiked_", Economy.PRICE_NORMAL, 0xFFB45CFF)
    static let GROVE = ElementPack("grove", "pack_grove", "grove_", Economy.PRICE_PREMIUM, 0xFF6FD36A)
    static let PLUSH = ElementPack("plush", "pack_plush", "plush_", Economy.PRICE_PREMIUM, 0xFFFF8FC8)
    static let STREAM = ElementPack("stream", "pack_stream", "stream_", Economy.PRICE_PREMIUM, 0xFFFF4FD8)
    static let MECH = ElementPack("mech", "pack_mech", "mech_", Economy.PRICE_NORMAL, 0xFFE8C46A)

    static let all = [CLASSIC, SPIKED, GROVE, PLUSH, STREAM, MECH]

    /// The packs on sale.
    static var paid: [ElementPack] { all.filter(\.paid) }

    static func byId(_ id: String?) -> ElementPack { all.first { $0.id == id } ?? CLASSIC }
}
