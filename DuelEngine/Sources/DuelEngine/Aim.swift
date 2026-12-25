/// What a shot of the player's would do, played out on a copy of the field, and from that the best spell
/// to cast, which the tutorial's hand points at (see Aim.kt). Everything is seen from the left side.
public enum Aim {
    /// True if a shot from the left into `lane` of `field` would bounce back at its caster.
    public static func backfires(_ field: Board, _ lane: Int) -> Bool {
        !field.canInsert(lane, fromLeft: true) && field.firstWall(lane, fromLeft: true) < 0
    }

    /// The damage a shot of `element` from the left into `lane` would do with the field as it stands, chain
    /// reactions included. Plays it out on `field`, which is left as the shot leaves it.
    public static func damageOf(_ field: Board, _ lane: Int, _ element: Element) -> Int {
        let shot = Globe(element)
        let wall = field.firstWall(lane, fromLeft: true)
        if field.canInsert(lane, fromLeft: true) {
            if field.insert(lane, fromLeft: true, shot) == wall && wall >= 0 { field.removeWall(lane, wall) }
        } else {
            field.pushThroughWall(lane, fromLeft: true, shot)
            field.removeWall(lane, wall)
        }
        var damage = 0
        var chain = 0
        while true {
            field.applyGravity()
            let matches = field.findMatches()
            if matches.isEmpty { return damage }
            chain += 1
            damage += Rules.matchDamage(matches.count, chain)
            field.remove(matches)
            field.breakWallsAround(matches)
        }
    }

    /// The best spell for the player to cast now, or nil while they can't cast or every shot would backfire.
    public static func bestCast(_ battle: Battle) -> Cell? {
        var spells: [(Cell, Element)] = []
        for r in 0..<battle.spells.rows {
            for c in 0..<battle.spells.cols where battle.canCast(.player, r, c) {
                spells.append((Cell(r, c), battle.spells[r, c]))
            }
        }
        return bestCast(battle.board, spells, hp: battle.enemy.hp)
    }

    /// The best of `spells` (each at its place in the grid, in reading order) to cast into `field` against an
    /// opponent with `hp` left: the one that does the most damage at once. If none explodes anything, the one
    /// that sets up the most damage for the next cast, from the spells that stay in the grid (a cast
    /// dissolves its row and column). If that finds nothing either, the one that leaves the most neighbours
    /// of one element. Damage past `hp` doesn't count, and of equals the quickest wins: the lowest lane.
    public static func bestCast(_ field: Board, _ spells: [(Cell, Element)], hp: Int) -> Cell? {
        let plans: [Plan] = spells.filter { !backfires(field, $0.0.row) }.map { cell, element in
            let after = copy(field)
            return Plan(cell: cell, damage: min(damageOf(after, cell.row, element), hp), after: after)
        }
        let explodes = plans.contains { $0.damage > 0 }
        let scored = plans.map { plan -> (Cell, (Int, Int, Int)) in
            let score = explodes ? (plan.damage, 0, plan.cell.row)
                : (followUp(plan, spells, hp), pairs(plan.after), plan.cell.row)
            return (plan.cell, score)
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    /// A cast tried out: its damage, and the field after it.
    private struct Plan {
        let cell: Cell
        let damage: Int
        let after: Board
    }

    private static func copy(_ field: Board) -> Board { field.mirrored().mirrored() }

    /// The most damage the next cast could do after `plan`, from the spells that don't dissolve with it.
    private static func followUp(_ plan: Plan, _ spells: [(Cell, Element)], _ hp: Int) -> Int {
        spells.filter { $0.0.row != plan.cell.row && $0.0.col != plan.cell.col && !backfires(plan.after, $0.0.row) }
            .map { min(damageOf(copy(plan.after), $0.0.row, $0.1), hp) }
            .max() ?? 0
    }

    /// How many neighbours in `field`, side by side or one on the other, share their element.
    private static func pairs(_ field: Board) -> Int {
        var n = 0
        field.forEachGlobe { r, c, g in
            if c + 1 < field.cols && field[r, c + 1]?.element == g.element { n += 1 }
            if r + 1 < field.rows && field[r + 1, c]?.element == g.element { n += 1 }
        }
        return n
    }
}
