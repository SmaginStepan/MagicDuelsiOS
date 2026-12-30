/// Every tunable number of the duel, in one place. Rules.kt has the reasoning behind each.
public enum Rules {
    public static let ROWS = 5
    public static let COLS = 5

    /// Spell grid: one row per lane, three spells per row.
    public static let GRID_ROWS = 5
    public static let GRID_COLS = 3

    /// Elements available from the start; more unlock later through levelling up.
    public static let START_ELEMENTS = 4

    public static let PLAYER_HP = 100
    public static let DAMAGE_PER_GLOBE = 5
    public static let BACKFIRE_DAMAGE = 10

    /// The player's base cast time; casting into a lane takes longer, see `castTime`.
    public static let PLAYER_CAST_TIME: Float = 2.7
    /// Every cast of yours takes this share of the cast times; bots cast at the full times.
    public static let PLAYER_CAST_SCALE: Float = 0.8

    /// The same for the opponents of the levels: every cast of theirs takes 6.5% less, and on the first
    /// levels less still (`Opponents.early`).
    public static let BOT_CAST_SCALE: Float = 0.935
    /// The opponents of the duel of the day cast 10% longer than that.
    public static let DAILY_CAST_SCALE: Float = 1.1 * BOT_CAST_SCALE

    /// Whoever clears the field (their explosions leave no more than `FEW_GLOBES` globes) hits the other side
    /// for this much on top: the last globes fly at it, walls and all else goes, and a new field falls in.
    public static let CLEAR_DAMAGE = 30
    /// So many globes are too few to go on with; a random field has at least `REFILL_GLOBES`.
    public static let FEW_GLOBES = 5
    public static let REFILL_GLOBES = 8
    /// The field stays empty this long while that hit flies, then the new globes fall for `REFILL_FALL_TIME`.
    public static let CLEAR_TIME: Float = 0.9
    public static let REFILL_FALL_TIME: Float = 0.55
    /// A cast of yours can be cancelled only this long (seconds) after it started.
    public static let CANCEL_DELAY: Float = 1
    /// After you cancel a Refresh all, it rests this long (seconds).
    public static let REFRESH_REST: Float = 1
    /// Length of a bot's visible, repeating spell order.
    public static let BOT_SEQUENCE_LENGTH = 5
    /// Damage of the globe a bot's shot pushes off the player's edge.
    public static let PUSH_OUT_DAMAGE = 10

    public static let FIELD_CELL_UNITS: Float = 1.25
    public static let SHOT_SCREEN_SPEED: Float = 6.75
    /// Speed of a shot in field cells per second.
    public static let SHOT_SPEED: Float = SHOT_SCREEN_SPEED / FIELD_CELL_UNITS
    /// Length of a shot's flight from the caster to the field's edge, in field cells.
    public static let FLIGHT_CELLS: Float = 0.5
    /// Seconds a shot flies before it reaches the field (the same for every lane).
    public static let FLIGHT_TIME: Float = FLIGHT_CELLS / SHOT_SPEED

    /// Extra time per lane, from lane 1 (top, slowest) to lane 5 (bottom, fastest).
    public static let LANE_TIME: [Float] = [6.84, 5.58, 4.32, 3.045, 1.785]

    /// How long casting into `lane` takes for a caster whose base cast time is `base`.
    public static func castTime(_ base: Float, _ lane: Int, _ laneScale: Float = 1) -> Float {
        max(base + LANE_TIME[lane] * laneScale - FLIGHT_TIME, MIN_SPELL_CAST)
    }

    /// The shortest a spell cast can take, however quick the caster.
    public static let MIN_SPELL_CAST: Float = 0.1

    /// The caster's quickest spell cast (into the bottom lane).
    public static func shortestCastTime(_ base: Float, _ laneScale: Float = 1) -> Float {
        LANE_TIME.indices.map { castTime(base, $0, laneScale) }.min()!
    }

    /// Conjuring walls takes this many times as long as the caster's slowest spell.
    public static let WALL_CAST_FACTOR: Float = 1.25

    public static func wallCastTime(_ base: Float, _ laneScale: Float = 1) -> Float {
        castTime(base, 0, laneScale) * WALL_CAST_FACTOR
    }

    /// The chance that a move the bot plans is a wall instead of a shot.
    public static let BOT_WALL_CHANCE: Float = 0.2
    /// The field columns walls can be cast into: the middle three.
    public static let WALL_COLUMNS: Range<Int> = 1..<(COLS - 1)

    // Board animation steps, in seconds.
    public static let FALL_TIME: Float = 0.22
    public static let POP_TIME: Float = 0.38
    public static let BACKFIRE_TIME: Float = 0.4
    /// A landed shot freezes into a crystal globe over this long.
    public static let FREEZE_TIME: Float = 0.8

    /// Damage for `globes` exploding at step `chain` of a chain reaction.
    public static func matchDamage(_ globes: Int, _ chain: Int) -> Int { globes * DAMAGE_PER_GLOBE * chain }
}
