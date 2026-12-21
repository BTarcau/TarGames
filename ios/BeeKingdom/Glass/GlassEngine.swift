import Foundation

// Glass Points: the rules. Pure Swift with no UI, so ios/check-glass.sh can compile and test it alone.
//
// A square board, 15 × 15 for two players, 18 × 18 for three and 20 × 20 for four, each with the same 21 pieces: every shape of 1 to 5 squares
// (89 squares in all). Each player starts from their own board corner, and their first piece has
// to cover that corner square. After that, every piece must touch one of the player's own pieces
// at a corner, and never along a side. Touching other players' pieces is fine. A player who can't
// place any piece is out; the others play on. At the end, the squares left in a player's hand are
// their points, and the fewest points wins. A tie goes to the player with fewer pieces left; if
// that ties too, they share the win.

struct GlassCell: Hashable, Codable, Sendable {
    var x: Int
    var y: Int
    init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
}

/// One of the 21 shapes, with every way it can lie on the board (turned and flipped).
struct GlassPiece: Sendable {
    var name: String
    var cells: [GlassCell]
    /// Each distinct way the piece can lie, moved so its smallest x and y are 0.
    var orientations: [[GlassCell]]
    var size: Int { cells.count }

    init(_ name: String, _ points: [(Int, Int)]) {
        self.name = name
        cells = points.map { GlassCell($0.0, $0.1) }
        var seen = Set<[GlassCell]>()
        var all: [[GlassCell]] = []
        var shape = cells
        for flip in 0..<2 {
            for _ in 0..<4 {
                let n = GlassPiece.normalized(shape)
                if seen.insert(n).inserted { all.append(n) }
                shape = shape.map { GlassCell(-$0.y, $0.x) }  // a quarter turn
            }
            if flip == 0 { shape = cells.map { GlassCell(-$0.x, $0.y) } }  // mirror
        }
        orientations = all
    }

    /// Moved so the smallest x and y are 0, sorted so equal shapes compare equal.
    static func normalized(_ cells: [GlassCell]) -> [GlassCell] {
        let mx = cells.map(\.x).min() ?? 0, my = cells.map(\.y).min() ?? 0
        return cells.map { GlassCell($0.x - mx, $0.y - my) }.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// The 21 pieces, smallest first.
    static let all: [GlassPiece] = [
        GlassPiece("1", [(0, 0)]),
        GlassPiece("2", [(0, 0), (1, 0)]),
        GlassPiece("I3", [(0, 0), (1, 0), (2, 0)]),
        GlassPiece("V3", [(0, 0), (1, 0), (0, 1)]),
        GlassPiece("I4", [(0, 0), (1, 0), (2, 0), (3, 0)]),
        GlassPiece("O4", [(0, 0), (1, 0), (0, 1), (1, 1)]),
        GlassPiece("T4", [(0, 0), (1, 0), (2, 0), (1, 1)]),
        GlassPiece("S4", [(1, 0), (2, 0), (0, 1), (1, 1)]),
        GlassPiece("L4", [(0, 0), (0, 1), (0, 2), (1, 2)]),
        GlassPiece("F", [(1, 0), (2, 0), (0, 1), (1, 1), (1, 2)]),
        GlassPiece("I5", [(0, 0), (1, 0), (2, 0), (3, 0), (4, 0)]),
        GlassPiece("L5", [(0, 0), (0, 1), (0, 2), (0, 3), (1, 3)]),
        GlassPiece("N", [(1, 0), (1, 1), (1, 2), (0, 2), (0, 3)]),
        GlassPiece("P", [(0, 0), (1, 0), (0, 1), (1, 1), (0, 2)]),
        GlassPiece("T5", [(0, 0), (1, 0), (2, 0), (1, 1), (1, 2)]),
        GlassPiece("U", [(0, 0), (2, 0), (0, 1), (1, 1), (2, 1)]),
        GlassPiece("V5", [(0, 0), (0, 1), (0, 2), (1, 2), (2, 2)]),
        GlassPiece("W", [(0, 0), (0, 1), (1, 1), (1, 2), (2, 2)]),
        GlassPiece("X", [(1, 0), (0, 1), (1, 1), (2, 1), (1, 2)]),
        GlassPiece("Y", [(1, 0), (0, 1), (1, 1), (1, 2), (1, 3)]),
        GlassPiece("Z", [(0, 0), (1, 0), (1, 1), (1, 2), (2, 2)])
    ]

    static let totalSquares = all.reduce(0) { $0 + $1.size }
}

/// A piece laid on the board: which piece, which way round, and where its top-left corner goes.
struct GlassMove: Hashable, Codable, Sendable {
    var piece: Int
    var orientation: Int
    var x: Int
    var y: Int

    var cells: [GlassCell] {
        GlassPiece.all[piece].orientations[orientation].map { GlassCell($0.x + x, $0.y + y) }
    }
}

struct GlassGame: Codable, Equatable, Sendable {
    static let empty = -1

    /// Squares along each side of the board for this many players. Chosen from computer games so
    /// two or three players end about as tight as four on 20 × 20 (about 19 squares left each, the
    /// winner about 11): 14 and 17 left everyone noticeably more squares.
    static func size(for players: Int) -> Int { [2: 15, 3: 18][players] ?? 20 }

    /// Who owns each square, row by row; -1 is empty.
    private(set) var board: [Int]
    let players: Int
    /// The pieces each player still has.
    private(set) var hands: [[Bool]]
    /// Players who can't place anything more.
    private(set) var out: [Bool]
    /// Whose turn it is.
    private(set) var turn = 0
    /// Every move so far, with the player who made it.
    private(set) var history: [Played] = []
    /// Whether the last piece each player placed was the single square (for the results).
    private(set) var placedAll: [Bool]

    /// Squares along each side, read from the board so games saved before the smaller boards
    /// (always 20 × 20) still load as they were.
    var size: Int { Int(Double(board.count).squareRoot().rounded()) }

    struct Played: Codable, Equatable, Sendable {
        var player: Int
        var move: GlassMove
    }

    /// A new game. size is only for testing other board sizes; games use size(for:).
    init(players: Int, size: Int? = nil) {
        precondition((2...4).contains(players))
        self.players = players
        let n = size ?? Self.size(for: players)
        board = Array(repeating: Self.empty, count: n * n)
        hands = Array(repeating: Array(repeating: true, count: GlassPiece.all.count), count: players)
        out = Array(repeating: false, count: players)
        placedAll = Array(repeating: false, count: players)
    }

    /// Each player's home corner. Two players start from opposite corners; three or four go
    /// round the board clockwise from the top left.
    static func corner(of player: Int, players: Int, size: Int? = nil) -> GlassCell {
        let n = (size ?? Self.size(for: players)) - 1
        let clockwise = [GlassCell(0, 0), GlassCell(n, 0), GlassCell(n, n), GlassCell(0, n)]
        return players == 2 ? [clockwise[0], clockwise[2]][player] : clockwise[player]
    }
    func corner(of player: Int) -> GlassCell { Self.corner(of: player, players: players, size: size) }

    // MARK: Reading the board

    func inside(_ c: GlassCell) -> Bool { c.x >= 0 && c.y >= 0 && c.x < size && c.y < size }

    func owner(_ c: GlassCell) -> Int { inside(c) ? board[c.y * size + c.x] : Self.empty }
    func owner(_ x: Int, _ y: Int) -> Int { owner(GlassCell(x, y)) }

    private static let sides = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let diagonals = [(1, 1), (-1, 1), (1, -1), (-1, -1)]

    /// The player has placed nothing yet.
    func isFirstMove(_ player: Int) -> Bool { hands[player].allSatisfy { $0 } }

    var isOver: Bool { out.allSatisfy { $0 } }

    /// Squares left in the player's hand: their points.
    func points(_ player: Int) -> Int {
        hands[player].indices.reduce(0) { $0 + (hands[player][$1] ? GlassPiece.all[$1].size : 0) }
    }
    func piecesLeft(_ player: Int) -> Int { hands[player].filter { $0 }.count }

    /// Empty squares where the player could start a piece: diagonal to one of their own squares
    /// and not beside one. Before their first piece, only their home corner.
    func anchors(for player: Int) -> [GlassCell] {
        if isFirstMove(player) {
            let c = corner(of: player)
            return owner(c) == Self.empty ? [c] : []
        }
        var found: [GlassCell] = []
        var seen = Set<GlassCell>()
        let n = size
        for y in 0..<n {
            for x in 0..<n where board[y * n + x] == player {
                for (dx, dy) in Self.diagonals {
                    let c = GlassCell(x + dx, y + dy)
                    if inside(c), owner(c) == Self.empty, !touchesSide(c, of: player), seen.insert(c).inserted {
                        found.append(c)
                    }
                }
            }
        }
        return found
    }

    private func touchesSide(_ c: GlassCell, of player: Int) -> Bool {
        Self.sides.contains { owner(GlassCell(c.x + $0.0, c.y + $0.1)) == player }
    }

    /// Whether the player may lay these squares down.
    func fits(_ cells: [GlassCell], for player: Int) -> Bool {
        var corner = false
        let first = isFirstMove(player)
        let home = self.corner(of: player)
        for c in cells {
            guard inside(c), owner(c) == Self.empty, !touchesSide(c, of: player) else { return false }
            if first {
                if c == home { corner = true }
            } else if !corner {
                corner = Self.diagonals.contains { owner(GlassCell(c.x + $0.0, c.y + $0.1)) == player }
            }
        }
        return corner
    }

    func isLegal(_ move: GlassMove, for player: Int) -> Bool {
        hands.indices.contains(player) && GlassPiece.all.indices.contains(move.piece) && hands[player][move.piece]
            && GlassPiece.all[move.piece].orientations.indices.contains(move.orientation)
            && fits(move.cells, for: player)
    }

    /// Every legal move for the player, optionally for one piece only.
    func moves(for player: Int, piece only: Int? = nil) -> [GlassMove] {
        var found = Set<GlassMove>()
        let anchors = anchors(for: player)
        if anchors.isEmpty { return [] }
        for p in GlassPiece.all.indices where hands[player][p] && (only == nil || only == p) {
            for (o, shape) in GlassPiece.all[p].orientations.enumerated() {
                for a in anchors {
                    for c in shape {
                        let m = GlassMove(piece: p, orientation: o, x: a.x - c.x, y: a.y - c.y)
                        if !found.contains(m), fits(m.cells, for: player) { found.insert(m) }
                    }
                }
            }
        }
        return found.sorted { ($0.piece, $0.orientation, $0.y, $0.x) < ($1.piece, $1.orientation, $1.y, $1.x) }
    }

    /// Whether the player can place anything, stopping at the first move found.
    func canMove(_ player: Int) -> Bool { anyMove(for: player, piece: nil) }

    /// Whether this piece fits anywhere, in any orientation.
    func canPlace(piece: Int, for player: Int) -> Bool { hands[player][piece] && anyMove(for: player, piece: piece) }

    private func anyMove(for player: Int, piece only: Int?) -> Bool {
        let anchors = anchors(for: player)
        if anchors.isEmpty { return false }
        for p in GlassPiece.all.indices where hands[player][p] && (only == nil || only == p) {
            for shape in GlassPiece.all[p].orientations {
                for a in anchors {
                    for c in shape where fits(shape.map { GlassCell($0.x + a.x - c.x, $0.y + a.y - c.y) }, for: player) {
                        return true
                    }
                }
            }
        }
        return false
    }

    // MARK: Playing

    /// Lays the piece for the player whose turn it is, then passes the turn on. Returns false
    /// (and changes nothing) if the move isn't legal.
    @discardableResult
    mutating func play(_ move: GlassMove) -> Bool {
        guard !isOver, !out[turn], isLegal(move, for: turn) else { return false }
        let n = size
        for c in move.cells { board[c.y * n + c.x] = turn }
        hands[turn][move.piece] = false
        history.append(Played(player: turn, move: move))
        if piecesLeft(turn) == 0 {
            out[turn] = true
            placedAll[turn] = true
        }
        advance()
        return true
    }

    /// Takes a player out of the game (online: they left, or let their turn run out). Their
    /// pieces stay on the board and their squares left still count.
    mutating func resign(_ player: Int) {
        guard (0..<players).contains(player), !out[player] else { return }
        out[player] = true
        if turn == player { advance() } else if !isOver { for p in 0..<players where !out[p] && !canMove(p) { out[p] = true } }
    }

    /// Marks every player who can't move as out, then gives the turn to the next player still in.
    mutating func advance() {
        for p in 0..<players where !out[p] && !canMove(p) { out[p] = true }
        guard !isOver else { return }
        var next = turn
        repeat { next = (next + 1) % players } while out[next]
        turn = next
    }

    /// Players from first to last place, with the place each one finished in (shared places for
    /// a full tie).
    func standings() -> [(player: Int, place: Int)] {
        let order = (0..<players).sorted {
            (points($0), piecesLeft($0), $0) < (points($1), piecesLeft($1), $1)
        }
        var out: [(Int, Int)] = []
        for (i, p) in order.enumerated() {
            if i > 0, let prev = out.last, points(p) == points(prev.0), piecesLeft(p) == piecesLeft(prev.0) {
                out.append((p, prev.1))
            } else {
                out.append((p, i + 1))
            }
        }
        return out.map { (player: $0.0, place: $0.1) }
    }

    /// The winners: everyone in first place.
    var winners: [Int] { standings().filter { $0.place == 1 }.map(\.player) }
}

// MARK: - The computer player

enum GlassBot {
    enum Level: String, Codable, CaseIterable, Sendable {
        case easy, hard
        var name: String { self == .easy ? "Easy" : "Hard" }
    }

    /// The move the computer makes for the player whose turn it is, or nil if there's none.
    /// `roll` is a random number in 0..<1 per call, so tests can make it repeatable.
    static func choose(in game: GlassGame, level: Level, roll: () -> Double = { Double.random(in: 0..<1) }) -> GlassMove? {
        let me = game.turn
        let moves = game.moves(for: me)
        guard !moves.isEmpty else { return nil }
        let placed = GlassPiece.all.count - game.piecesLeft(me)
        var theirs = Set<GlassCell>()
        for p in 0..<game.players where p != me && !game.out[p] { theirs.formUnion(game.anchors(for: p)) }
        let scored = moves.map { (move: $0, score: score($0, in: game, for: me, placed: placed, theirs: theirs)) }
            .sorted { $0.score > $1.score }
        switch level {
        case .hard:
            // the best few, with a little variety so games differ
            let top = scored.prefix { $0.score >= scored[0].score - 0.5 }
            return top[min(top.count - 1, Int(roll() * Double(top.count)))].move
        case .easy:
            // somewhere in the better half, with plenty of noise
            let pool = scored.prefix(max(1, scored.count / 2))
            return pool[min(pool.count - 1, Int(roll() * roll() * Double(pool.count)))].move
        }
    }

    /// How good a move looks: big pieces early, new corners of its own to grow from, corners taken
    /// away from the others, and heading for the middle at the start.
    static func score(_ move: GlassMove, in game: GlassGame, for me: Int, placed: Int, theirs: Set<GlassCell>) -> Double {
        let cells = move.cells
        let mine = Set(cells)
        let size = Double(cells.count)
        var score = size * 4

        // new places to grow from: empty diagonals of the new squares not beside any of my squares
        var newAnchors = Set<GlassCell>()
        for c in cells {
            for (dx, dy) in [(1, 1), (-1, 1), (1, -1), (-1, -1)] {
                let d = GlassCell(c.x + dx, c.y + dy)
                guard game.inside(d), game.owner(d) == GlassGame.empty, !mine.contains(d) else { continue }
                let beside = [(1, 0), (-1, 0), (0, 1), (0, -1)].contains {
                    let s = GlassCell(d.x + $0.0, d.y + $0.1)
                    return mine.contains(s) || game.owner(s) == me
                }
                if !beside { newAnchors.insert(d) }
            }
        }
        score += Double(newAnchors.count) * 1.5

        // squares the others wanted to grow from
        score += Double(cells.filter { theirs.contains($0) }.count) * 2.5

        // early on, reach toward the middle of the board
        if placed < 6 {
            let mid = Double(game.size - 1) / 2
            let cx = Double(cells.map(\.x).reduce(0, +)) / size, cy = Double(cells.map(\.y).reduce(0, +)) / size
            score -= (abs(cx - mid) + abs(cy - mid)) * 0.9
        }
        return score
    }
}
