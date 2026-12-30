public struct Cell: Hashable, Sendable {
    public let row: Int
    public let col: Int
    public init(_ row: Int, _ col: Int) {
        self.row = row
        self.col = col
    }
}

/// Range of the drawing-only `look` numbers of globes and projectiles.
let LOOKS = 1 << 16

/// A drawing-only random look; deliberately not part of the seeded simulation.
func randomLook() -> Int { Int.random(in: 0..<LOOKS) }

/// A crystal globe on the field. Draw positions are in cell units and are animated by `Battle`.
/// `look` and `owner` only affect drawing.
public final class Globe {
    public let element: Element
    public let look: Int
    public let owner: Side?

    public var drawCol: Float = 0
    public var drawRow: Float = 0
    var fromCol: Float = 0
    var fromRow: Float = 0

    /// True while a shot is still sliding through its row.
    public var inFlight = false
    /// Direction of the sliding shot: true for the player's shots (left to right).
    public var headingRight = true
    /// 1 right after the shot freezes into a globe, fading to 0.
    public var freeze: Float = 0
    /// True while the globe is part of a match that is exploding.
    public var popping = false

    public init(_ element: Element, look: Int? = nil, owner: Side? = nil) {
        self.element = element
        self.look = look ?? randomLook()
        self.owner = owner
    }
}

/// The shared 5×5 field. Row 0 is the top lane, column 0 is the player's (left) edge.
/// A cell holds a globe, a wall or nothing.
public final class Board {
    public let rows: Int
    public let cols: Int
    private var cells: [[Globe?]]
    private var walls: [[Bool]]
    // Drawing only: each wall's look and who conjured it; both move with the wall when it falls.
    private var wallLooks: [[Int]]
    private var wallOwners: [[Side?]]
    // Where each wall was before the last fall (in rows), for drawing it falling.
    private var wallFrom: [[Float]]

    public init(rows: Int = Rules.ROWS, cols: Int = Rules.COLS) {
        self.rows = rows
        self.cols = cols
        cells = Array(repeating: Array(repeating: nil, count: cols), count: rows)
        walls = Array(repeating: Array(repeating: false, count: cols), count: rows)
        wallLooks = Array(repeating: Array(repeating: 0, count: cols), count: rows)
        wallOwners = Array(repeating: Array(repeating: nil, count: cols), count: rows)
        wallFrom = (0..<rows).map { Array(repeating: Float($0), count: cols) }
    }

    public func wallLook(_ row: Int, _ col: Int) -> Int { wallLooks[row][col] }
    public func wallOwner(_ row: Int, _ col: Int) -> Side? { wallOwners[row][col] }

    public subscript(row: Int, col: Int) -> Globe? {
        get { cells[row][col] }
        set { cells[row][col] = newValue }
    }

    public func isWall(_ row: Int, _ col: Int) -> Bool { walls[row][col] }
    public func isEmpty(_ row: Int, _ col: Int) -> Bool { cells[row][col] == nil && !walls[row][col] }

    /// How many globes there are (walls don't count).
    public var globeCount: Int { cells.reduce(0) { $0 + $1.reduce(0) { $0 + ($1 == nil ? 0 : 1) } } }

    /// True if there is nothing on the field: no globe and no wall.
    public func isClear() -> Bool { (0..<rows).allSatisfy { r in (0..<cols).allSatisfy { isEmpty(r, $0) } } }

    /// Takes every globe and wall off the field.
    func clear() {
        for r in 0..<rows {
            for c in 0..<cols {
                cells[r][c] = nil
                walls[r][c] = false
            }
        }
    }

    /// The globes of `other` (a field of the same size, without walls) fall into this empty field from above it.
    func dropIn(_ other: Board) {
        other.forEachGlobe { r, c, g in
            g.fromCol = Float(c)
            g.fromRow = Float(r - rows)
            g.drawCol = g.fromCol
            g.drawRow = g.fromRow
            cells[r][c] = g
        }
    }

    /// Conjures walls for `owner` in every empty cell of `col`. Returns those cells, top to bottom.
    @discardableResult
    public func raiseWalls(_ col: Int, owner: Side? = nil) -> [Cell] {
        var raised: [Cell] = []
        for r in 0..<rows where isEmpty(r, col) {
            walls[r][col] = true
            wallLooks[r][col] = randomLook()
            wallOwners[r][col] = owner
            raised.append(Cell(r, col))
        }
        return raised
    }

    public func removeWall(_ row: Int, _ col: Int) { walls[row][col] = false }

    /// Walls right next to exploding globes, which the explosion breaks. Removes them and returns them.
    @discardableResult
    public func breakWallsAround<S: Sequence>(_ exploding: S) -> [Cell] where S.Element == Cell {
        var broken: [Cell] = []
        for cell in exploding {
            for (dr, dc) in Board.NEIGHBOURS {
                let r = cell.row + dr
                let c = cell.col + dc
                if r >= 0 && r < rows && c >= 0 && c < cols && walls[r][c] && !broken.contains(Cell(r, c)) {
                    broken.append(Cell(r, c))
                }
            }
        }
        for cell in broken { walls[cell.row][cell.col] = false }
        return broken
    }

    /// The first wall a shot entering `row` from that edge runs into, or -1 if there is none.
    public func firstWall(_ row: Int, fromLeft: Bool) -> Int {
        if fromLeft {
            return (0..<cols).first { walls[row][$0] } ?? -1
        }
        return (0..<cols).reversed().first { walls[row][$0] } ?? -1
    }

    /// The cells a shot can move through: up to the far edge or the first wall.
    private func span(_ row: Int, _ fromLeft: Bool) -> Range<Int> {
        let wall = firstWall(row, fromLeft: fromLeft)
        if wall < 0 { return 0..<cols }
        return fromLeft ? 0..<wall : (wall + 1)..<cols
    }

    /// True if a shot entering `row` from that edge has somewhere to go.
    public func canInsert(_ row: Int, fromLeft: Bool) -> Bool {
        let span = span(row, fromLeft)
        let free = span.contains { cells[row][$0] == nil }
        return free || (firstWall(row, fromLeft: fromLeft) >= 0 && !span.contains { cells[row][$0] != nil })
    }

    /// Sends a shot into `row`; it travels as far as it can, pushing every globe ahead of it (see Board.kt).
    /// Returns the column where the shot froze, or -1 (changing nothing) when it can't enter.
    @discardableResult
    public func insert(_ row: Int, fromLeft: Bool, _ globe: Globe) -> Int {
        if !canInsert(row, fromLeft: fromLeft) { return -1 }
        let span = span(row, fromLeft)
        let globes = span.compactMap { cells[row][$0] }
        if globes.isEmpty && firstWall(row, fromLeft: fromLeft) >= 0 {
            let wall = firstWall(row, fromLeft: fromLeft)
            cells[row][wall] = globe
            return wall
        }
        for c in span { cells[row][c] = nil }
        if fromLeft {
            let first = span.upperBound - globes.count
            for (i, g) in globes.enumerated() { cells[row][first + i] = g }
            cells[row][first - 1] = globe
            return first - 1
        } else {
            let first = span.lowerBound
            for (i, g) in globes.enumerated() { cells[row][first + i] = g }
            cells[row][first + globes.count] = globe
            return first + globes.count
        }
    }

    /// A shot into a row whose stretch in front of the first wall is full: the globes move one cell
    /// into the wall's cell. Returns the shot's column.
    @discardableResult
    public func pushThroughWall(_ row: Int, fromLeft: Bool, _ globe: Globe) -> Int {
        let wall = firstWall(row, fromLeft: fromLeft)
        precondition(wall >= 0 && !canInsert(row, fromLeft: fromLeft), "row \(row) is not blocked by a wall")
        if fromLeft {
            for c in stride(from: wall, through: 1, by: -1) { cells[row][c] = cells[row][c - 1] }
            cells[row][0] = globe
            return 0
        } else {
            for c in stride(from: wall, to: cols - 1, by: 1) { cells[row][c] = cells[row][c + 1] }
            cells[row][cols - 1] = globe
            return cols - 1
        }
    }

    /// A shot into a full row that pushes anyway; returns the globe pushed out of the field.
    @discardableResult
    public func pushThroughFullRow(_ row: Int, fromLeft: Bool, _ globe: Globe) -> Globe {
        precondition(cells[row].allSatisfy { $0 != nil }, "row \(row) is not full")
        if fromLeft {
            let out = cells[row][cols - 1]!
            for c in stride(from: cols - 1, through: 1, by: -1) { cells[row][c] = cells[row][c - 1] }
            cells[row][0] = globe
            return out
        } else {
            let out = cells[row][0]!
            for c in 0..<(cols - 1) { cells[row][c] = cells[row][c + 1] }
            cells[row][cols - 1] = globe
            return out
        }
    }

    /// Lets every globe and wall fall into the empty cells below it. Returns true if anything moved.
    @discardableResult
    public func applyGravity() -> Bool {
        var moved = false
        for c in 0..<cols {
            var target = rows - 1
            for r in stride(from: rows - 1, through: 0, by: -1) {
                let g = cells[r][c]
                let wall = walls[r][c]
                if g == nil && !wall { continue }
                if r != target {
                    cells[target][c] = g
                    cells[r][c] = nil
                    walls[target][c] = wall
                    if wall {
                        wallLooks[target][c] = wallLooks[r][c]
                        wallOwners[target][c] = wallOwners[r][c]
                    }
                    walls[r][c] = false
                    wallFrom[target][c] = wall ? wallFrom[r][c] : Float(target)
                    moved = true
                }
                target -= 1
            }
        }
        return moved
    }

    /// The row the wall now at (`row`, `col`) fell from in the last `applyGravity`, or `row` itself.
    public func wallFromRow(_ row: Int, _ col: Int) -> Float { wallFrom[row][col] }

    /// Forget where walls fell from (before a new board step).
    public func settleWalls() {
        for r in 0..<rows { for c in 0..<cols { wallFrom[r][c] = Float(r) } }
    }

    /// All cells that explode now: lines of 3+ equal elements and every connected globe of the same
    /// element. In row, column order (Kotlin returns a set; nothing in the rules depends on its order).
    public func findMatches() -> [Cell] {
        let lines = findLines()
        if lines.isEmpty { return [] }
        var exploding = lines
        var queue = Array(lines)
        var head = 0
        while head < queue.count {
            let cell = queue[head]
            head += 1
            guard let element = cells[cell.row][cell.col]?.element else { continue }
            for (dr, dc) in Board.NEIGHBOURS {
                let r = cell.row + dr
                let c = cell.col + dc
                if r < 0 || r >= rows || c < 0 || c >= cols { continue }
                if cells[r][c]?.element == element {
                    let next = Cell(r, c)
                    if exploding.insert(next).inserted { queue.append(next) }
                }
            }
        }
        return exploding.sorted { ($0.row, $0.col) < ($1.row, $1.col) }
    }

    /// Cells that are part of a horizontal or vertical line of 3+ equal elements.
    private func findLines() -> Set<Cell> {
        var found = Set<Cell>()
        for r in 0..<rows {
            scanLine(cols, { cells[r][$0]?.element }) { from, to in for c in from..<to { found.insert(Cell(r, c)) } }
        }
        for c in 0..<cols {
            scanLine(rows, { cells[$0][c]?.element }) { from, to in for r in from..<to { found.insert(Cell(r, c)) } }
        }
        return found
    }

    private func scanLine(_ length: Int, _ at: (Int) -> Element?, _ onRun: (Int, Int) -> Void) {
        var start = 0
        while start < length {
            let e = at(start)
            var end = start + 1
            if e != nil {
                while end < length && at(end) == e { end += 1 }
                if end - start >= 3 { onRun(start, end) }
            }
            start = end
        }
    }

    public func remove<S: Sequence>(_ targets: S) where S.Element == Cell {
        for cell in targets { cells[cell.row][cell.col] = nil }
    }

    public func forEachGlobe(_ action: (_ row: Int, _ col: Int, _ globe: Globe) -> Void) {
        for r in 0..<rows { for c in 0..<cols { if let g = cells[r][c] { action(r, c, g) } } }
    }

    /// A copy with left and right swapped: the field as the other side of an online duel sees it.
    public func mirrored() -> Board {
        let b = Board(rows: rows, cols: cols)
        for r in 0..<rows {
            for c in 0..<cols {
                let m = cols - 1 - c
                if let g = cells[r][c] {
                    let copy = Globe(g.element, look: g.look, owner: g.owner?.opponent)
                    copy.drawCol = Float(m)
                    copy.drawRow = Float(r)
                    b.cells[r][m] = copy
                }
                if walls[r][c] {
                    b.walls[r][m] = true
                    b.wallLooks[r][m] = wallLooks[r][c]
                    b.wallOwners[r][m] = wallOwners[r][c]?.opponent
                }
            }
        }
        return b
    }

    /// Rows as text such as "F.W#E", # a wall (used by tests and for debugging).
    public func describe() -> [String] {
        (0..<rows).map { r in
            String((0..<cols).map { c -> Character in
                if let g = cells[r][c] { return Board.code(g.element) }
                return walls[r][c] ? "#" : "."
            })
        }
    }

    private static let NEIGHBOURS: [(Int, Int)] = [(-1, 0), (1, 0), (0, -1), (0, 1)]
    private static let codes: [Character] = ["F", "W", "E", "A", "L", "S"]

    public static func code(_ e: Element) -> Character { codes[e.ordinal] }

    /// The element a letter of `parse` stands for.
    public static func element(_ code: Character) -> Element { Element.allCases[codes.firstIndex(of: code)!] }

    /// Builds a board from rows of text, e.g. parse(".....", "..F#."), # a wall.
    public static func parse(_ lines: String...) -> Board { parse(rows: lines) }

    public static func parse(rows lines: [String]) -> Board {
        let board = Board(rows: lines.count, cols: lines[0].count)
        for (r, line) in lines.enumerated() {
            for (c, ch) in line.enumerated() {
                if let index = codes.firstIndex(of: ch) {
                    let g = Globe(Element.allCases[index])
                    g.drawCol = Float(c)
                    g.drawRow = Float(r)
                    board[r, c] = g
                }
                if ch == "#" {
                    board.walls[r][c] = true
                    board.wallLooks[r][c] = randomLook()
                }
            }
        }
        return board
    }

    /// A partly filled starting field: 1–3 globes per column, resting on the floor, with no matches.
    public static func randomStart(_ random: KotlinRandom, _ elements: [Element], rows: Int = Rules.ROWS, cols: Int = Rules.COLS) -> Board {
        let board = Board(rows: rows, cols: cols)
        let heights = (0..<cols).map { _ in 1 + random.nextInt(3) }
        for r in stride(from: rows - 1, through: 0, by: -1) {
            for c in 0..<cols {
                if r < rows - heights[c] { continue }
                let element = random.shuffled(elements).first { e in
                    let lineLeft = c >= 2 && board[r, c - 1]?.element == e && board[r, c - 2]?.element == e
                    let lineBelow = r <= rows - 3 && board[r + 1, c]?.element == e && board[r + 2, c]?.element == e
                    return !lineLeft && !lineBelow
                }!
                let g = Globe(element)
                g.drawCol = Float(c)
                g.drawRow = Float(r)
                board[r, c] = g
            }
        }
        return board
    }
}
