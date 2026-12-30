/// The player's 5×3 grid of spells. Row r fires into lane r. Taking a spell dissolves its row and
/// column; their new spells are chosen at once and become usable when the cast completes.
///
/// The spells are random, or dealt by `dealer` (the duel of the day): then every place has its own fixed
/// order of spells, the same for every player whatever they cast, and cancelling changes nothing in it.
public final class SpellGrid {
    /// Which spell a place of the grid holds as its `n`-th (0: the one it starts with).
    public typealias Dealer = (_ row: Int, _ col: Int, _ n: Int) -> Element

    private let dealer: Dealer?
    /// How many spells each place has used up or holds now: the number of its next one for the `dealer`.
    private var dealt: [[Int]]
    private let random: KotlinRandom
    private let elements: [Element]
    public let rows = Rules.GRID_ROWS
    public let cols = Rules.GRID_COLS
    private var spells: [[Element]]
    private var refreshing: [[Bool]]
    private var next: [[Element?]]
    /// The new spells a Refresh all brings, kept until one completes.
    private var refreshPlan: [[Element]]?

    public init(_ random: KotlinRandom, _ elements: [Element], dealer: Dealer? = nil) {
        self.random = random
        self.elements = elements
        self.dealer = dealer
        dealt = Array(repeating: Array(repeating: 1, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
        spells = (0..<Rules.GRID_ROWS).map { r in
            (0..<Rules.GRID_COLS).map { c in dealer?(r, c, 0) ?? random.element(of: elements) }
        }
        refreshing = Array(repeating: Array(repeating: false, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
        next = Array(repeating: Array(repeating: nil, count: Rules.GRID_COLS), count: Rules.GRID_ROWS)
    }

    /// The next spell for a place: the dealer's (the same one again until it comes into use) or a random one.
    private func newSpell(_ row: Int, _ col: Int) -> Element { dealer?(row, col, dealt[row][col]) ?? random.element(of: elements) }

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
                next[r][c] = newSpell(r, c)
            }
        }
        return spells[row][col]
    }

    /// Refresh all: every spell dissolves, and its new spell comes from the refresh plan.
    public func takeAll() {
        // Dealt spells are fixed anyway, and a cast between two tries moves its places on: no plan to keep.
        let plan = refreshPlan ?? (0..<rows).map { r in (0..<cols).map { c in newSpell(r, c) } }
        if dealer == nil { refreshPlan = plan }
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
                spells[r][c] = next[r][c] ?? newSpell(r, c)
                dealt[r][c] += 1
                next[r][c] = nil
                refreshing[r][c] = false
                refilled.append(Cell(r, c))
            }
        }
        return refilled
    }
}
