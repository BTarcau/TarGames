import Foundation

// Orbs: tic-tac-toe in a 4 x 4 x 4 cube. Red and blue take turns putting a glowing orb in any
// empty space. Every three of your orbs side by side in a straight line (along the cube, across
// a layer or through the middle) is a point, so four in a row holds two. When the cube is full,
// the most points wins.

/// The straight runs of three spaces. A space is numbered x + 4y + 16z.
enum OrbsLines {
    static let n = 4
    static let count = n * n * n

    static func index(_ x: Int, _ y: Int, _ z: Int) -> Int { x + n * y + n * n * z }
    static func place(_ i: Int) -> (x: Int, y: Int, z: Int) { (i % n, (i / n) % n, i / (n * n)) }

    /// The 13 directions a line can run (each line once, not also backwards).
    static let directions: [(Int, Int, Int)] = {
        var list: [(Int, Int, Int)] = []
        for dz in -1...1 { for dy in -1...1 { for dx in -1...1 {
            // the first part that isn't 0 is +1
            let lead = dx != 0 ? dx : dy != 0 ? dy : dz
            if lead == 1 { list.append((dx, dy, dz)) }
        } } }
        return list
    }()

    /// Every run of three neighbors in a straight line: 224 of them.
    static let all: [[Int]] = {
        var lines: [[Int]] = []
        let inside = 0..<n
        for (dx, dy, dz) in directions {
            for z in inside { for y in inside { for x in inside {
                let ex = x + 2 * dx, ey = y + 2 * dy, ez = z + 2 * dz
                guard inside.contains(ex), inside.contains(ey), inside.contains(ez) else { continue }
                lines.append((0..<3).map { index(x + $0 * dx, y + $0 * dy, z + $0 * dz) })
            } } }
        }
        return lines
    }()

    /// For each space, the lines (as places in `all`) that pass through it.
    static let through: [[Int]] = {
        var list = [[Int]](repeating: [], count: count)
        for (k, line) in all.enumerated() { for cell in line { list[cell].append(k) } }
        return list
    }()
}

struct OrbsGame: Codable, Equatable, Sendable {
    /// 0 empty, 1 red, 2 blue.
    var cells: [UInt8] = Array(repeating: 0, count: OrbsLines.count)
    /// Whose turn: 0 red, 1 blue. Red goes first.
    var turn = 0
    /// Blue is played by the computer.
    var computer = false
    /// The space filled last.
    var last: Int?

    var filled: Int { cells.reduce(0) { $0 + ($1 == 0 ? 0 : 1) } }
    var isOver: Bool { filled == OrbsLines.count }
    func isEmpty(_ cell: Int) -> Bool { cells[cell] == 0 }

    /// The lines a player has made, as places in `OrbsLines.all`.
    func lines(of player: Int) -> [Int] {
        let mark = UInt8(player + 1)
        return OrbsLines.all.indices.filter { k in OrbsLines.all[k].allSatisfy { cells[$0] == mark } }
    }

    func score(_ player: Int) -> Int { lines(of: player).count }

    /// The lines the player whose turn it is would finish by filling this space.
    func gain(at cell: Int, for player: Int) -> [Int] {
        let mark = UInt8(player + 1)
        return OrbsLines.through[cell].filter { k in OrbsLines.all[k].allSatisfy { $0 == cell || cells[$0] == mark } }
    }

    /// Puts the current player's orb in an empty space. Returns the lines it finished, or nil when
    /// the space is taken or the game is over.
    @discardableResult
    mutating func place(at cell: Int) -> [Int]? {
        guard cells.indices.contains(cell), cells[cell] == 0 else { return nil }
        let made = gain(at: cell, for: turn)
        cells[cell] = UInt8(turn + 1)
        last = cell
        turn = 1 - turn
        return made
    }

    /// 0 or 1 for the winner, nil for a tie (or a game still going).
    var winner: Int? {
        guard isOver else { return nil }
        let red = score(0), blue = score(1)
        return red == blue ? nil : red > blue ? 0 : 1
    }
}

/// The computer player: takes the points it can, stops the other side's, and otherwise builds
/// toward lines of its own.
enum OrbsBot {
    static func pick<R: RandomNumberGenerator>(_ game: OrbsGame, using rng: inout R) -> Int? {
        let me = game.turn, them = 1 - me
        let mine = UInt8(me + 1), theirs = UInt8(them + 1)
        var best: [Int] = []
        var bestValue = -Double.infinity
        for cell in 0..<OrbsLines.count where game.isEmpty(cell) {
            var value = 0.0
            for k in OrbsLines.through[cell] {
                var own = 0, other = 0
                for c in OrbsLines.all[k] where c != cell {
                    if game.cells[c] == mine { own += 1 } else if game.cells[c] == theirs { other += 1 }
                }
                switch (own, other) {
                case (2, 0): value += 10      // a point now
                case (0, 2): value += 9       // stops their point
                case (1, 0): value += 1.5     // two of mine with room for a third
                case (0, 1): value += 1       // gets in their way
                case (0, 0): value += 0.2     // open ground
                default: break
                }
            }
            // what the other side could then score with their best answer
            var after = game
            after.place(at: cell)
            var reply = 0
            for c in 0..<OrbsLines.count where after.isEmpty(c) { reply = max(reply, after.gain(at: c, for: them).count) }
            value -= Double(reply) * 6
            if value > bestValue + 1e-9 { bestValue = value; best = [cell] } else if abs(value - bestValue) <= 1e-9 { best.append(cell) }
        }
        return best.randomElement(using: &rng)
    }

    static func random<R: RandomNumberGenerator>(_ game: OrbsGame, using rng: inout R) -> Int? {
        (0..<OrbsLines.count).filter(game.isEmpty).randomElement(using: &rng)
    }
}
