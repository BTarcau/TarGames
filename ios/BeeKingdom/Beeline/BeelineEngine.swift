import Foundation

// Beeline's rules, in plain Swift (checked by ios/check-beeline.sh).
//
// 108 tiles: six shapes in six colors, three of each. Everyone holds six. On your turn lay tiles
// in one straight line, touching what's there. Every line on the table must share a color (all
// different shapes) or share a shape (all different colors), so no line is longer than six.
// Each line you make or add to scores its length; a line of six, a beeline, scores six more.
// Or swap tiles instead of playing. When the bag is empty, the first to run out of tiles gets six
// more points and the game ends; the most points wins.

struct BeelineTile: Hashable, Codable, Sendable {
    var shape: Int   // 0..<6, see BeelineShape
    var color: Int   // 0..<6, see BeelineColors

    /// A set of 108: every shape in every color, three times.
    static let full: [BeelineTile] = (0..<3).flatMap { _ in
        (0..<6).flatMap { s in (0..<6).map { c in BeelineTile(shape: s, color: c) } }
    }

    /// Whether two tiles may share a line.
    func goes(with o: BeelineTile) -> Bool { (shape == o.shape) != (color == o.color) }
}

struct BeelineCell: Hashable, Codable, Sendable {
    var x: Int
    var y: Int
    init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    func moved(_ dx: Int, _ dy: Int) -> BeelineCell { BeelineCell(x + dx, y + dy) }
    var neighbors: [BeelineCell] { [moved(1, 0), moved(-1, 0), moved(0, 1), moved(0, -1)] }
}

struct BeelinePlacement: Hashable, Codable, Sendable {
    var tile: BeelineTile
    var cell: BeelineCell
}

struct BeelineScore: Equatable, Sendable {
    var points: Int
    /// How many lines of six were made.
    var beelines: Int
}

struct BeelineGame: Codable, Equatable, Sendable {
    static let handSize = 6
    static let longest = 6
    static let beelineBonus = 6
    static let lastTileBonus = 6

    /// What happened on a turn, for the line of news and the glow on the newest tiles.
    struct Event: Codable, Equatable, Sendable {
        enum Kind: Codable, Equatable, Sendable { case played, swapped, skipped }
        var player: Int
        var kind: Kind
        var placed: [BeelinePlacement] = []
        var swapped = 0
        var points = 0
        var beelines = 0
        var wentOut = false
    }

    let players: Int
    private(set) var table: [BeelinePlacement] = []
    private(set) var bag: [BeelineTile]
    private(set) var hands: [[BeelineTile]]
    private(set) var scores: [Int]
    private(set) var turn: Int
    private(set) var isOver = false
    private(set) var history: [Event] = []
    private var swapsInARow = 0

    init(players: Int) {
        var g = SystemRandomNumberGenerator()
        self.init(players: players, using: &g)
    }

    init<G: RandomNumberGenerator>(players: Int, using g: inout G) {
        var bag = BeelineTile.full.shuffled(using: &g)
        hands = (0..<players).map { _ in
            defer { bag.removeLast(Self.handSize) }
            return Array(bag.suffix(Self.handSize))
        }
        self.players = players
        self.bag = bag
        scores = Array(repeating: 0, count: players)
        // whoever holds the most tiles that go together starts
        let sets = hands.map { Self.bestSet(in: $0).count }
        turn = sets.firstIndex(of: sets.max()!)!
    }

    /// For checks: a game set up by hand.
    init(table: [BeelinePlacement], hands: [[BeelineTile]], bag: [BeelineTile], turn: Int = 0) {
        players = hands.count
        self.table = table
        self.hands = hands
        self.bag = bag
        scores = Array(repeating: 0, count: hands.count)
        self.turn = turn
    }

    var board: [BeelineCell: BeelineTile] { Dictionary(uniqueKeysWithValues: table.map { ($0.cell, $0.tile) }) }
    /// The newest turn.
    var last: Event? { history.last }

    // MARK: Lines

    /// The unbroken run of tiles through a cell, across (dx 1) or down (dx 0).
    static func line(through c: BeelineCell, across: Bool, on board: [BeelineCell: BeelineTile]) -> [BeelineTile] {
        let (dx, dy) = across ? (1, 0) : (0, 1)
        guard let here = board[c] else { return [] }
        var run = [here]
        var at = c.moved(dx, dy)
        while let t = board[at] { run.append(t); at = at.moved(dx, dy) }
        at = c.moved(-dx, -dy)
        while let t = board[at] { run.insert(t, at: 0); at = at.moved(-dx, -dy) }
        return run
    }

    /// All one color and different shapes, or all one shape and different colors.
    static func isValid(line: [BeelineTile]) -> Bool {
        guard line.count > 1 else { return true }
        guard line.count <= longest, Set(line).count == line.count else { return false }
        return Set(line.map(\.color)).count == 1 || Set(line.map(\.shape)).count == 1
    }

    /// Whether these tiles can all go down in one turn (who holds them isn't checked here).
    static func isLegal(_ placed: [BeelinePlacement], on board: [BeelineCell: BeelineTile]) -> Bool {
        guard let first = placed.first, Set(placed.map(\.cell)).count == placed.count else { return false }
        guard placed.allSatisfy({ board[$0.cell] == nil }) else { return false }
        if !board.isEmpty, !placed.contains(where: { $0.cell.neighbors.contains { board[$0] != nil } }) { return false }
        var after = board
        for p in placed { after[p.cell] = p.tile }
        // one straight line with no gaps
        if placed.count > 1 {
            let xs = placed.map(\.cell.x), ys = placed.map(\.cell.y)
            if Set(ys).count == 1 {
                guard (xs.min()!...xs.max()!).allSatisfy({ after[BeelineCell($0, first.cell.y)] != nil }) else { return false }
            } else if Set(xs).count == 1 {
                guard (ys.min()!...ys.max()!).allSatisfy({ after[BeelineCell(first.cell.x, $0)] != nil }) else { return false }
            } else {
                return false
            }
        }
        return placed.allSatisfy { p in
            isValid(line: line(through: p.cell, across: true, on: after)) && isValid(line: line(through: p.cell, across: false, on: after))
        }
    }

    /// Every line of two or more these tiles make or add to, each once.
    static func lines(made placed: [BeelinePlacement], on board: [BeelineCell: BeelineTile]) -> [[BeelineTile]] {
        guard let first = placed.first else { return [] }
        var after = board
        for p in placed { after[p.cell] = p.tile }
        let found: [[BeelineTile]]
        if placed.count == 1 {
            found = [true, false].map { line(through: first.cell, across: $0, on: after) }
        } else {
            let across = first.cell.y == placed[1].cell.y
            found = [line(through: first.cell, across: across, on: after)]
                + placed.map { line(through: $0.cell, across: !across, on: after) }
        }
        return found.filter { $0.count > 1 }
    }

    static func score(_ placed: [BeelinePlacement], on board: [BeelineCell: BeelineTile]) -> BeelineScore {
        let lines = lines(made: placed, on: board)
        // one tile alone on an empty table
        if lines.isEmpty { return BeelineScore(points: placed.isEmpty ? 0 : 1, beelines: 0) }
        let six = lines.filter { $0.count == longest }.count
        return BeelineScore(points: lines.reduce(0) { $0 + $1.count } + six * beelineBonus, beelines: six)
    }

    /// The empty cells next to a tile, or the middle of an empty table.
    static func openCells(on board: [BeelineCell: BeelineTile]) -> Set<BeelineCell> {
        if board.isEmpty { return [BeelineCell(0, 0)] }
        return Set(board.keys.flatMap(\.neighbors)).filter { board[$0] == nil }
    }

    /// Where this tile can go, with these already laid this turn.
    static func spots(for tile: BeelineTile, with placed: [BeelinePlacement], on board: [BeelineCell: BeelineTile]) -> Set<BeelineCell> {
        var after = board
        for p in placed { after[p.cell] = p.tile }
        return openCells(on: after).filter { isLegal(placed + [BeelinePlacement(tile: tile, cell: $0)], on: board) }
    }

    func canPlay(_ player: Int) -> Bool {
        let board = board
        return Set(hands[player]).contains { !Self.spots(for: $0, with: [], on: board).isEmpty }
    }

    /// The most tiles in a hand that could all share one line.
    static func bestSet(in hand: [BeelineTile]) -> [BeelineTile] {
        let kinds = Set(hand)
        let sets = (0..<6).flatMap { i in [kinds.filter { $0.color == i }, kinds.filter { $0.shape == i }] }
        return Array(sets.max { $0.count < $1.count } ?? [])
    }

    // MARK: Turns

    /// Lays tiles for the player whose turn it is. False, changing nothing, if it isn't legal.
    @discardableResult
    mutating func play(_ placed: [BeelinePlacement]) -> Bool {
        let board = board
        guard !isOver, let left = Self.take(placed.map(\.tile), from: hands[turn]), Self.isLegal(placed, on: board) else { return false }
        let made = Self.score(placed, on: board)
        var event = Event(player: turn, kind: .played, placed: placed, points: made.points, beelines: made.beelines)
        table += placed
        hands[turn] = left
        draw(for: turn)
        swapsInARow = 0
        if hands[turn].isEmpty {
            event.wentOut = true
            event.points += Self.lastTileBonus
            isOver = true
        }
        scores[turn] += event.points
        history.append(event)
        if !isOver { advance() }
        return true
    }

    /// Puts tiles back and draws as many new ones; that's the whole turn.
    @discardableResult
    mutating func swap(_ tiles: [BeelineTile]) -> Bool {
        var g = SystemRandomNumberGenerator()
        return swap(tiles, using: &g)
    }

    @discardableResult
    mutating func swap<G: RandomNumberGenerator>(_ tiles: [BeelineTile], using g: inout G) -> Bool {
        guard !isOver, !tiles.isEmpty, tiles.count <= bag.count, let left = Self.take(tiles, from: hands[turn]) else { return false }
        hands[turn] = left
        draw(for: turn)
        // the old ones go back only after the new ones are drawn
        bag = (bag + tiles).shuffled(using: &g)
        history.append(Event(player: turn, kind: .swapped, swapped: tiles.count))
        swapsInARow += 1
        // nobody has played for a long while: nothing fits any more
        if swapsInARow >= players * 6 { isOver = true } else { advance() }
        return true
    }

    private mutating func draw(for p: Int) {
        while hands[p].count < Self.handSize, let t = bag.popLast() { hands[p].append(t) }
    }

    /// On to the next player. With the bag empty nobody can swap, so anyone who can't play is
    /// skipped, and if that's everyone the game is over.
    private mutating func advance() {
        for _ in 0..<players {
            turn = (turn + 1) % players
            if !bag.isEmpty || canPlay(turn) { return }
            history.append(Event(player: turn, kind: .skipped))
        }
        isOver = true
    }

    private static func take(_ tiles: [BeelineTile], from hand: [BeelineTile]) -> [BeelineTile]? {
        var left = hand
        for t in tiles {
            guard let i = left.firstIndex(of: t) else { return nil }
            left.remove(at: i)
        }
        return left
    }

    // MARK: The end

    var winners: [Int] {
        guard isOver, let best = scores.max() else { return [] }
        return scores.indices.filter { scores[$0] == best }
    }

    /// Everyone, best first; ties share a place.
    var standings: [(player: Int, place: Int)] {
        scores.indices.sorted { (scores[$1], $0) < (scores[$0], $1) }
            .map { p in (player: p, place: 1 + scores.filter { $0 > scores[p] }.count) }
    }
}

// MARK: - The computer

enum BeelineBot {
    enum Level: String, Codable, CaseIterable, Sendable {
        case easy, hard
        var name: String { self == .easy ? "Easy" : "Clever" }
    }

    enum Turn: Equatable, Sendable {
        case play([BeelinePlacement])
        case swap([BeelineTile])
    }

    /// Every way this hand can play (the same tiles in the same cells once).
    static func plays(hand: [BeelineTile], on board: [BeelineCell: BeelineTile]) -> [[BeelinePlacement]] {
        var seen = Set<Set<BeelinePlacement>>()
        var all: [[BeelinePlacement]] = []
        func extend(_ placed: [BeelinePlacement], _ left: [BeelineTile]) {
            for t in Set(left) where placed.allSatisfy({ $0.tile.goes(with: t) }) {
                for c in BeelineGame.spots(for: t, with: placed, on: board) {
                    let next = placed + [BeelinePlacement(tile: t, cell: c)]
                    guard seen.insert(Set(next)).inserted else { continue }
                    all.append(next)
                    var rest = left
                    rest.remove(at: rest.firstIndex(of: t)!)
                    extend(next, rest)
                }
            }
        }
        extend([], hand)
        return all
    }

    static func choose(in game: BeelineGame, level: Level) -> Turn? {
        var g = SystemRandomNumberGenerator()
        return choose(in: game, level: level, using: &g)
    }

    static func choose<G: RandomNumberGenerator>(in game: BeelineGame, level: Level, using g: inout G) -> Turn? {
        guard !game.isOver else { return nil }
        let hand = game.hands[game.turn], board = game.board
        let plays = plays(hand: hand, on: board)
        guard !plays.isEmpty else {
            guard !game.bag.isEmpty else { return nil }
            // keep the tiles that go together and swap the rest
            var keep = BeelineGame.bestSet(in: hand), away: [BeelineTile] = []
            for t in hand {
                if let i = keep.firstIndex(of: t) { keep.remove(at: i) } else { away.append(t) }
            }
            if away.isEmpty { away = hand }
            return .swap(Array(away.prefix(game.bag.count)))
        }
        let rated = plays.map { p in (play: p, worth: worth(p, in: game, board: board, level: level) + Double.random(in: 0..<0.5, using: &g)) }
            .sorted { $0.worth > $1.worth }
        switch level {
        case .hard: return .play(rated[0].play)
        // a fair move, but not always the best one: somewhere in the better half
        case .easy: return .play(rated[Int.random(in: 0...(rated.count / 2), using: &g)].play)
        }
    }

    /// The points, less a worry about leaving a line of five for the next player to finish.
    private static func worth(_ placed: [BeelinePlacement], in game: BeelineGame, board: [BeelineCell: BeelineTile], level: Level) -> Double {
        var v = Double(BeelineGame.score(placed, on: board).points)
        guard level == .hard else { return v }
        for line in BeelineGame.lines(made: placed, on: board) where line.count == BeelineGame.longest - 1 {
            let sameColor = Set(line.map(\.color)).count == 1
            let missing = (0..<6).map { sameColor ? BeelineTile(shape: $0, color: line[0].color) : BeelineTile(shape: line[0].shape, color: $0) }
                .first { !line.contains($0) }!
            // copies this player can't see
            let out = board.values.filter { $0 == missing }.count + game.hands[game.turn].filter { $0 == missing }.count
            v -= [0, 2.5, 4, 5][max(0, 3 - out)]
        }
        return v
    }
}
