/// The player's 5×3 grid of spells. Row r fires into lane r. Taking a spell dissolves its row and
/// column; their new spells are chosen at once and become usable when the cast completes.
public final class SpellGrid {
    private let random: KotlinRandom
    private let elements: [Element]
    public let rows = Rules.GRID_ROWS
    public let cols = Rules.GRID_COLS
    private var spells: [[Element]]
    private var refreshing: [[Bool]]
    private var next: [[Element?]]
    /// The new spells a Refresh all brings, kept until one completes.
    private var refreshPlan: [[Element]]?

    public init(_ random: KotlinRandom, _ elements: [Element]) {
        self.random = random
        self.elements = elements
        spells = (0..<Rules.GRID_ROWS).map { _ in (0..<Rules.GRID_COLS).map { _ in random.element(of: elements) } }
        refreshing = Array(repeating: Array(repeating: false, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
        next = Array(repeating: Array(repeating: nil, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
    }

    public subscript(row: Int, col: Int) -> Element {
        get { spells[row][col] }
        set { spells[row][col] = newValue }
    }

    public func isAvailable(_ row: Int, _ col: Int) -> Bool { !refreshing[row][col] }

    /// The new spell coming at a dissolved cell, or nil if the cell is usable.
    public func upcoming(_ row: Int, _ col: Int) -> Element? { refreshing[row][col] ? next[row][col] : nil }

    /// Decides the new spell coming at a dissolved cell, in place of the random one (the level 2 lesson);
    /// usable cells stay.
    public func setUpcoming(_ row: Int, _ col: Int, _ element: Element) {
        if refreshing[row][col] { next[row][col] = element }
    }

    /// Takes the spell at (row, col); its row and column dissolve, and their new spells are chosen.
    @discardableResult
    public func take(_ row: Int, _ col: Int) -> Element {
        for c in 0..<cols { refreshing[row][c] = true }
        for r in 0..<rows { refreshing[r][col] = true }
        for r in 0..<rows {
            for c in 0..<cols where refreshing[r][c] && next[r][c] == nil {
                next[r][c] = random.element(of: elements)
            }
        }
        return spells[row][col]
    }

    /// Refresh all: every spell dissolves, and its new spell comes from the refresh plan.
    public func takeAll() {
        let plan = refreshPlan ?? (0..<rows).map { _ in (0..<cols).map { _ in random.element(of: elements) } }
        refreshPlan = plan
        for r in 0..<rows {
            for c in 0..<cols {
                refreshing[r][c] = true
                next[r][c] = plan[r][c]
            }
        }
    }

    /// The Refresh all completed: every spell is replaced from the plan, which is used up.
    @discardableResult
    public func finishRefreshAll() -> [Cell] {
        refreshPlan = nil
        return refill()
    }

    /// The cast was cancelled: the dissolved spells come back unchanged. Returns those cells.
    @discardableResult
    public func restore() -> [Cell] {
        var restored: [Cell] = []
        for r in 0..<rows {
            for c in 0..<cols where refreshing[r][c] {
                refreshing[r][c] = false
                next[r][c] = nil
                restored.append(Cell(r, c))
            }
        }
        return restored
    }

    /// Every dissolved cell gets the new spell chosen for it; returns those cells.
    @discardableResult
    public func refill() -> [Cell] {
        var refilled: [Cell] = []
        for r in 0..<rows {
            for c in 0..<cols where refreshing[r][c] {
                spells[r][c] = next[r][c] ?? random.element(of: elements)
                next[r][c] = nil
                refreshing[r][c] = false
                refilled.append(Cell(r, c))
            }
        }
        return refilled
    }
}
