/// What a shot of the player's would do, played out on a copy of the field, and from that the best spell
/// to cast (or wall to raise), which a lesson's hand points at (see Aim.kt). Everything is seen from the left side.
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
        return settle(field)
    }

    /// `damageOf`, and the hit for the cleared field on top if the shot leaves too few globes and that counts
    /// in the duel (`clears`, see `Battle.clearHits`).
    public static func worth(_ field: Board, _ lane: Int, _ element: Element, _ clears: Bool) -> Int {
        let damage = damageOf(field, lane, element)
        return clears && damage > 0 && field.globeCount <= Rules.FEW_GLOBES ? damage + Rules.CLEAR_DAMAGE : damage
    }

    /// Lets `field` fall and explode until it is still; returns the damage of its explosions.
    @discardableResult
    private static func settle(_ field: Board) -> Int {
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
        bestCast(battle.board, usable(battle), hp: battle.enemy.hp, clears: battle.clearHits)
    }

    /// The most damage a spell of the player's grid would do at once if cast now (0 while they can't cast).
    public static func bestDamage(_ battle: Battle) -> Int { bestDamage(battle.board, usable(battle), battle.clearHits) }

    /// The column the player should raise walls in now: the one after which a spell of their grid does the
    /// most damage (of equals the leftmost). Nil while they can't cast walls anywhere.
    public static func bestWall(_ battle: Battle) -> Int? {
        let spells = usable(battle)
        let scored = Rules.WALL_COLUMNS.filter { battle.canStartWall(.player, $0) }.map { column -> (Int, Int) in
            let field = copy(battle.board)
            _ = field.raiseWalls(column)
            return (column, bestDamage(field, spells, battle.clearHits))
        }
        return scored.max { $0.1 < $1.1 }?.0
    }

    /// The field once every shot of the player's still on its way has landed and nothing moves any more.
    public static func settled(_ battle: Battle) -> Board {
        let field = copy(battle.board)
        if let wall = battle.breakingWall { field.removeWall(wall.row, wall.col) }
        settle(field)
        for p in battle.projectiles where (p.state == .flying || p.state == .waiting) && p.owner == .player {
            if !backfires(field, p.lane) { _ = damageOf(field, p.lane, p.element) }
        }
        return field
    }

    /// `elements` from the most to the least useful to shoot into `lane` of `field`: by the damage done at
    /// once, then by how many neighbours of one element the shot leaves.
    public static func ranked(_ field: Board, _ lane: Int, _ elements: [Element]) -> [Element] {
        if backfires(field, lane) { return elements }
        return elements.enumerated().map { index, element -> (element: Element, damage: Int, pairs: Int, index: Int) in
            let after = copy(field)
            let damage = damageOf(after, lane, element)
            return (element, damage, pairs(after), index)
        }
        .sorted { ($0.damage, $0.pairs, -$0.index) > ($1.damage, $1.pairs, -$1.index) }
        .map(\.element)
    }

    /// Those of `elements` that would explode nothing if shot into `lane` of `field` (none if every one would).
    public static func duds(_ field: Board, _ lane: Int, _ elements: [Element]) -> [Element] {
        elements.filter { backfires(field, lane) || damageOf(copy(field), lane, $0) == 0 }
    }

    /// The player's spells that can be cast now, each at its place in the grid.
    private static func usable(_ battle: Battle) -> [(Cell, Element)] {
        var spells: [(Cell, Element)] = []
        for r in 0..<battle.spells.rows {
            for c in 0..<battle.spells.cols where battle.canCast(.player, r, c) {
                spells.append((Cell(r, c), battle.spells[r, c]))
            }
        }
        return spells
    }

    private static func bestDamage(_ field: Board, _ spells: [(Cell, Element)], _ clears: Bool) -> Int {
        spells.filter { !backfires(field, $0.0.row) }.map { worth(copy(field), $0.0.row, $0.1, clears) }.max() ?? 0
    }

    /// The best of `spells` (each at its place in the grid, in reading order) to cast into `field` against an
    /// opponent with `hp` left: the one that does the most damage at once. If none explodes anything, the one
    /// that sets up the most damage for the next cast, from the spells that stay in the grid (a cast
    /// dissolves its row and column). If that finds nothing either, the one that leaves the most neighbours
    /// of one element. Damage past `hp` doesn't count, and of equals the quickest wins: the lowest lane.
    /// `clears`: clearing the field counts too.
    public static func bestCast(_ field: Board, _ spells: [(Cell, Element)], hp: Int, clears: Bool = false) -> Cell? {
        let plans: [Plan] = spells.filter { !backfires(field, $0.0.row) }.map { cell, element in
            let after = copy(field)
            return Plan(cell: cell, damage: min(worth(after, cell.row, element, clears), hp), after: after)
        }
        let explodes = plans.contains { $0.damage > 0 }
        let scored = plans.map { plan -> (Cell, (Int, Int, Int)) in
            let score = explodes ? (plan.damage, 0, plan.cell.row)
                : (followUp(plan, spells, hp, clears), pairs(plan.after), plan.cell.row)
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

    static func copy(_ field: Board) -> Board { field.mirrored().mirrored() }

    /// The most damage the next cast could do after `plan`, from the spells that don't dissolve with it.
    private static func followUp(_ plan: Plan, _ spells: [(Cell, Element)], _ hp: Int, _ clears: Bool) -> Int {
        spells.filter { $0.0.row != plan.cell.row && $0.0.col != plan.cell.col && !backfires(plan.after, $0.0.row) }
            .map { min(worth(copy(plan.after), $0.0.row, $0.1, clears), hp) }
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
