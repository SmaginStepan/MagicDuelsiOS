#if DEBUG
import DuelEngine
import Foundation

/// Debug builds only: with the launch argument `-autoplay YES` the game plays itself through the same
/// touches a finger sends (whenever your mage is
/// free it casts the spell that matches the most), logging how each duel goes. It collects the daily
/// gift, and after beating a mage it skips, or with `-autoplayFinish YES` finishes it off first.
extension GameView {
    func autoplay(_ dt: Float) {
        autoplayWait -= dt
        if autoplayWait > 0 { return }
        autoplayWait = 0.6
        if screen == .menu {
            if let r = menuButtons["continue"] { onTouch(r.centerX, r.centerY) }
        } else if dialog != nil {
            if let r = dialogButtons["collect"] ?? dialogButtons["close"] { onTouch(r.centerX, r.centerY) }
            if let r = dialogButtons["revive"] {
                print("AUTOPLAY level \(level + 1): down, reviving")
                onTouch(r.centerX, r.centerY)
            }
        } else if let winner = battle.winner {
            if endTimer > GameView.END_CARD_DELAY + GameView.TAP_DELAY + 2 {
                print("AUTOPLAY level \(level + 1): winner \(winner) after \(Int(battle.time)) s, hp \(battle.player.hp) : \(battle.enemy.hp)")
                if fatality == nil && !endFinish.isEmpty {
                    let finish = UserDefaults.standard.bool(forKey: "autoplayFinish") && defaultFatality() != nil
                    let r = finish ? endFinish : endSkip
                    onTouch(r.centerX, r.centerY)
                } else {
                    onTouch(width / 2, height / 2)
                }
            }
        } else if battle.started && !battle.player.isCasting && !battle.playerDown {
            // The spell whose push would match the most globes, ties at random; a lane with room
            // before a full one, where the shot would backfire.
            var free: [(row: Int, col: Int, score: Int)] = []
            for r in 0..<battle.spells.rows {
                for c in 0..<battle.spells.cols where battle.spells.isAvailable(r, c) {
                    free.append((r, c, autoplayScore(r, battle.spells[r, c])))
                }
            }
            guard let best = free.map(\.score).max(), let (r, c, _) = free.filter({ $0.score == best }).randomElement() else { return }
            onTouch(gridLeft + Float(c) * (tile + tileGap) + tile / 2, gridTop + Float(r) * (tile + tileGap) + tile / 2)
        }
    }

    /// How many globes would be in a line of three after pushing `element` into `lane`; -1 if the
    /// lane is full. Walls and shots still in flight are only roughly accounted for.
    private func autoplayScore(_ lane: Int, _ element: Element) -> Int {
        let board = battle.board
        var grid: [[Element?]] = (0..<board.rows).map { r in (0..<board.cols).map { board[r, $0]?.element } }
        guard let gap = (0..<board.cols).first(where: { grid[lane][$0] == nil && !board.isWall(lane, $0) }) else { return -1 }
        for col in stride(from: gap, to: 0, by: -1) { grid[lane][col] = grid[lane][col - 1] }
        grid[lane][0] = element
        for col in 0..<board.cols {
            for row in stride(from: board.rows - 1, to: 0, by: -1) {
                var above = row - 1
                while grid[row][col] == nil && !board.isWall(row, col) && above >= 0 {
                    grid[row][col] = grid[above][col]
                    grid[above][col] = nil
                    above -= 1
                }
            }
        }
        var matched = Set<Int>()
        for r in 0..<board.rows {
            for c in 0..<board.cols {
                guard let e = grid[r][c] else { continue }
                if c + 2 < board.cols && grid[r][c + 1] == e && grid[r][c + 2] == e { (0...2).forEach { matched.insert(r * 10 + c + $0) } }
                if r + 2 < board.rows && grid[r + 1][c] == e && grid[r + 2][c] == e { (0...2).forEach { matched.insert((r + $0) * 10 + c) } }
            }
        }
        return matched.count
    }
}
#endif
