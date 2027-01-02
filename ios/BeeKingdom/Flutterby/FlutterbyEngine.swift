import Foundation

// Flutterby's rules, in plain Swift (checked by ios/check-flutterby.sh).
//
// 108 tiles: six shapes in six colors, three of each. Everyone holds six. Whoever was dealt the
// most tiles of one color goes first, picked at random if several were. On your turn lay tiles
// in one straight line, touching what's there. Every line on the table must share a color (all
// different shapes) or share a shape (all different colors), so no line is longer than six.
// Each line you make or add to scores its length; a line of six, a flutterby, scores six more.
// A turn that finishes a six can go on: more tiles may be laid right beside that row, in any
// direction, and every line they make scores too.
// Or swap tiles instead of playing. When the bag is empty, the first to run out of tiles gets six
// more points and the game ends; the most points wins.

struct FlutterbyTile: Hashable, Codable, Sendable {
    var shape: Int   // 0..<6, see FlutterbyShape
    var color: Int   // 0..<6, see FlutterbyColors

    /// A set of 108: every shape in every color, three times.
    static let full: [FlutterbyTile] = (0..<3).flatMap { _ in
        (0..<6).flatMap { s in (0..<6).map { c in FlutterbyTile(shape: s, color: c) } }
    }

    /// Whether two tiles may share a line.
    func goes(with o: FlutterbyTile) -> Bool { (shape == o.shape) != (color == o.color) }
}

struct FlutterbyCell: Hashable, Codable, Sendable {
    var x: Int
    var y: Int
    init(_ x: Int, _ y: Int) { self.x = x; self.y = y }
    func moved(_ dx: Int, _ dy: Int) -> FlutterbyCell { FlutterbyCell(x + dx, y + dy) }
    var neighbors: [FlutterbyCell] { [moved(1, 0), moved(-1, 0), moved(0, 1), moved(0, -1)] }
}

struct FlutterbyPlacement: Hashable, Codable, Sendable {
    var tile: FlutterbyTile
    var cell: FlutterbyCell
}

struct FlutterbyScore: Equatable, Sendable {
    var points: Int
    /// How many lines of six were made.
    var flutterbys: Int
}

struct FlutterbyGame: Codable, Equatable, Sendable {
    static let handSize = 6
    static let longest = 6
    static let flutterbyBonus = 6
    static let lastTileBonus = 6
    private static let edge = 1000

    /// What happened on a turn, for the line of news and the glow on the newest tiles.
    struct Event: Codable, Equatable, Sendable {
        enum Kind: Codable, Equatable, Sendable { case played, swapped, skipped, left }
        var player: Int
        var kind: Kind
        var placed: [FlutterbyPlacement] = []
        var swapped = 0
        var points = 0
        var flutterbys = 0
        var wentOut = false
    }

    let players: Int
    private(set) var table: [FlutterbyPlacement] = []
    private(set) var bag: [FlutterbyTile]
    private(set) var hands: [[FlutterbyTile]]
    private(set) var scores: [Int]
    private(set) var turn: Int
    private(set) var isOver = false
    private(set) var history: [Event] = []
    private var swapsInARow = 0
    /// Players who left an online game or let their time run out. (Optional: games saved before
    /// online play don't have it.)
    private var gone: Set<Int>?

    /// The most who can play: six hands leave 72 of the 108 tiles in the bag.
    static let most = 6

    init(players: Int) {
        var g = SystemRandomNumberGenerator()
        self.init(players: players, using: &g)
    }

    /// `first`: who starts, or nil for whoever holds the most tiles of one color, at random if that's several.
    init<G: RandomNumberGenerator>(players: Int, first: Int? = nil, using g: inout G) {
        var bag = Self.mixed(FlutterbyTile.full, using: &g)
        hands = (0..<players).map { _ in
            defer { bag.removeLast(Self.handSize) }
            return Array(bag.suffix(Self.handSize))
        }
        self.players = players
        self.bag = bag
        scores = Array(repeating: 0, count: players)
        if let first { turn = first; return }
        let most = hands.map(Self.mostOfOneColor)
        let tied = most.indices.filter { most[$0] == most.max() }
        turn = tied[Int(g.next() % UInt64(tied.count))]
    }

    /// How many tiles of a hand are of its commonest color, two of the same tile counting as two.
    static func mostOfOneColor(_ hand: [FlutterbyTile]) -> Int {
        (0..<6).map { c in hand.filter { $0.color == c }.count }.max()!
    }

    /// Shuffled by our own steps, not Swift's `shuffled`, whose order may change between iOS
    /// versions: online, every phone has to deal the same tiles from the same numbers.
    private static func mixed<G: RandomNumberGenerator>(_ tiles: [FlutterbyTile], using g: inout G) -> [FlutterbyTile] {
        var t = tiles
        for i in stride(from: t.count - 1, to: 0, by: -1) { t.swapAt(i, Int(g.next() % UInt64(i + 1))) }
        return t
    }

    /// For checks: a game set up by hand.
    init(table: [FlutterbyPlacement], hands: [[FlutterbyTile]], bag: [FlutterbyTile], turn: Int = 0) {
        players = hands.count
        self.table = table
        self.hands = hands
        self.bag = bag
        scores = Array(repeating: 0, count: hands.count)
        self.turn = turn
    }

    var board: [FlutterbyCell: FlutterbyTile] { Dictionary(uniqueKeysWithValues: table.map { ($0.cell, $0.tile) }) }
    /// The newest turn.
    var last: Event? { history.last }

    /// How many of a tile haven't been laid yet: in the bag or in someone's hand.
    func left(_ tile: FlutterbyTile) -> Int { 3 - table.filter { $0.tile == tile }.count }

    // MARK: Lines

    /// The unbroken run of tiles through a cell, across (dx 1) or down (dx 0).
    static func line(through c: FlutterbyCell, across: Bool, on board: [FlutterbyCell: FlutterbyTile]) -> [FlutterbyTile] {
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
    static func isValid(line: [FlutterbyTile]) -> Bool {
        guard line.count > 1 else { return true }
        guard line.count <= longest, Set(line).count == line.count else { return false }
        return Set(line.map(\.color)).count == 1 || Set(line.map(\.shape)).count == 1
    }

    /// Whether these tiles can all go down in one turn (who holds them isn't checked here): in one
    /// straight line with no gaps, or, once that finishes a six, beside the six as well.
    static func isLegal(_ placed: [FlutterbyPlacement], on board: [FlutterbyCell: FlutterbyTile]) -> Bool {
        // (108 tiles can't reach past `edge`; a forged move that far out would overflow)
        guard !placed.isEmpty, Set(placed.map(\.cell)).count == placed.count,
              placed.allSatisfy({ (-edge...edge).contains($0.cell.x) && (-edge...edge).contains($0.cell.y) }),
              placed.allSatisfy({ board[$0.cell] == nil }) else { return false }
        var after = board
        for p in placed { after[p.cell] = p.tile }
        guard placed.allSatisfy({ p in
            isValid(line: line(through: p.cell, across: true, on: after)) && isValid(line: line(through: p.cell, across: false, on: after))
        }) else { return false }
        // Each straight run of new tiles could be the one the turn began with.
        for p in placed {
            for across in [true, false] {
                let run = Set(cells(through: p.cell, across: across, on: after))
                var laid = placed.filter { run.contains($0.cell) }
                guard board.isEmpty || laid.contains(where: { $0.cell.neighbors.contains { board[$0] != nil } }) else { continue }
                while laid.count < placed.count {
                    let six = Set(sixes(made: laid, on: board).joined())
                    let beside = placed.filter { n in !laid.contains(n) && n.cell.neighbors.contains(where: six.contains) }
                    if beside.isEmpty { break }
                    laid += beside
                }
                if laid.count == placed.count { return true }
            }
        }
        return false
    }

    /// The cells of the unbroken run through a tile, left to right or top to bottom.
    private static func cells(through c: FlutterbyCell, across: Bool, on board: [FlutterbyCell: FlutterbyTile]) -> [FlutterbyCell] {
        let (dx, dy) = across ? (1, 0) : (0, 1)
        var at = c
        while board[at.moved(-dx, -dy)] != nil { at = at.moved(-dx, -dy) }
        var run: [FlutterbyCell] = []
        while board[at] != nil { run.append(at); at = at.moved(dx, dy) }
        return run
    }

    /// The cells of every line of two or more these tiles make or add to, each line once.
    private static func runs(made placed: [FlutterbyPlacement], on after: [FlutterbyCell: FlutterbyTile]) -> [[FlutterbyCell]] {
        var found: [[FlutterbyCell]] = []
        for p in placed {
            for across in [true, false] {
                let run = cells(through: p.cell, across: across, on: after)
                if run.count > 1, !found.contains(run) { found.append(run) }
            }
        }
        return found
    }

    /// Every line of two or more these tiles make or add to, each once.
    static func lines(made placed: [FlutterbyPlacement], on board: [FlutterbyCell: FlutterbyTile]) -> [[FlutterbyTile]] {
        var after = board
        for p in placed { after[p.cell] = p.tile }
        return runs(made: placed, on: after).map { $0.compactMap { after[$0] } }
    }

    /// The cells of each line of six these tiles finish, left to right or top to bottom.
    static func sixes(made placed: [FlutterbyPlacement], on board: [FlutterbyCell: FlutterbyTile]) -> [[FlutterbyCell]] {
        var after = board
        for p in placed { after[p.cell] = p.tile }
        return runs(made: placed, on: after).filter { $0.count == longest }
    }

    static func score(_ placed: [FlutterbyPlacement], on board: [FlutterbyCell: FlutterbyTile]) -> FlutterbyScore {
        let lines = lines(made: placed, on: board)
        // one tile alone on an empty table
        if lines.isEmpty { return FlutterbyScore(points: placed.isEmpty ? 0 : 1, flutterbys: 0) }
        let six = lines.filter { $0.count == longest }.count
        return FlutterbyScore(points: lines.reduce(0) { $0 + $1.count } + six * flutterbyBonus, flutterbys: six)
    }

    /// The empty cells next to a tile, or the middle of an empty table.
    static func openCells(on board: [FlutterbyCell: FlutterbyTile]) -> Set<FlutterbyCell> {
        if board.isEmpty { return [FlutterbyCell(0, 0)] }
        return Set(board.keys.flatMap(\.neighbors)).filter { board[$0] == nil }
    }

    /// Where this tile can go, with these already laid this turn.
    static func spots(for tile: FlutterbyTile, with placed: [FlutterbyPlacement], on board: [FlutterbyCell: FlutterbyTile]) -> Set<FlutterbyCell> {
        var after = board
        for p in placed { after[p.cell] = p.tile }
        return openCells(on: after).filter { c in
            // most spaces fail on the tile next door, which is quick to see
            c.neighbors.allSatisfy { after[$0]?.goes(with: tile) != false }
                && isLegal(placed + [FlutterbyPlacement(tile: tile, cell: c)], on: board)
        }
    }

    func canPlay(_ player: Int) -> Bool {
        let board = board
        return Set(hands[player]).contains { !Self.spots(for: $0, with: [], on: board).isEmpty }
    }

    /// The most tiles in a hand that could all share one line.
    static func bestSet(in hand: [FlutterbyTile]) -> [FlutterbyTile] {
        let kinds = Set(hand)
        let sets = (0..<6).flatMap { i in [kinds.filter { $0.color == i }, kinds.filter { $0.shape == i }] }
        return Array(sets.max { $0.count < $1.count } ?? [])
    }

    // MARK: Turns

    /// Lays tiles for the player whose turn it is. False, changing nothing, if it isn't legal.
    @discardableResult
    mutating func play(_ placed: [FlutterbyPlacement]) -> Bool {
        let board = board
        guard !isOver, let left = Self.take(placed.map(\.tile), from: hands[turn]), Self.isLegal(placed, on: board) else { return false }
        let made = Self.score(placed, on: board)
        var event = Event(player: turn, kind: .played, placed: placed, points: made.points, flutterbys: made.flutterbys)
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
    mutating func swap(_ tiles: [FlutterbyTile]) -> Bool {
        var g = SystemRandomNumberGenerator()
        return swap(tiles, using: &g)
    }

    @discardableResult
    mutating func swap<G: RandomNumberGenerator>(_ tiles: [FlutterbyTile], using g: inout G) -> Bool {
        guard !isOver, !tiles.isEmpty, tiles.count <= bag.count, let left = Self.take(tiles, from: hands[turn]) else { return false }
        hands[turn] = left
        draw(for: turn)
        // the old ones go back only after the new ones are drawn
        bag = Self.mixed(bag + tiles, using: &g)
        history.append(Event(player: turn, kind: .swapped, swapped: tiles.count))
        swapsInARow += 1
        // nobody has played for a long while: nothing fits any more
        if swapsInARow >= players * 6 { isOver = true } else { advance() }
        return true
    }

    /// The game as one player may see it: the other hands and the bag keep only their sizes.
    func seen(by p: Int) -> FlutterbyGame {
        var g = self
        let blank = FlutterbyTile(shape: 0, color: 0)
        g.bag = bag.map { _ in blank }
        g.hands = hands.enumerated().map { q, hand in q == p ? hand : hand.map { _ in blank } }
        return g
    }

    func isOut(_ p: Int) -> Bool { gone?.contains(p) == true }

    /// Takes a player out of an online game: their tiles go back in the bag, and they can't win.
    mutating func resign<G: RandomNumberGenerator>(_ p: Int, using g: inout G) {
        guard !isOver, hands.indices.contains(p), !isOut(p) else { return }
        gone = (gone ?? []).union([p])
        bag = Self.mixed(bag + hands[p], using: &g)
        hands[p] = []
        history.append(Event(player: p, kind: .left))
        if hands.indices.filter({ !isOut($0) }).count < 2 { isOver = true } else if turn == p { advance() }
    }

    private mutating func draw(for p: Int) {
        while hands[p].count < Self.handSize, let t = bag.popLast() { hands[p].append(t) }
    }

    /// On to the next player. With the bag empty nobody can swap, so anyone who can't play is
    /// skipped, and if that's everyone the game is over.
    private mutating func advance() {
        for _ in 0..<players {
            turn = (turn + 1) % players
            if isOut(turn) { continue }
            if !bag.isEmpty || canPlay(turn) { return }
            history.append(Event(player: turn, kind: .skipped))
        }
        isOver = true
    }

    private static func take(_ tiles: [FlutterbyTile], from hand: [FlutterbyTile]) -> [FlutterbyTile]? {
        var left = hand
        for t in tiles {
            guard let i = left.firstIndex(of: t) else { return nil }
            left.remove(at: i)
        }
        return left
    }

    // MARK: The end

    var winners: [Int] {
        let still = scores.indices.filter { !isOut($0) }
        guard isOver, let best = still.map({ scores[$0] }).max() else { return [] }
        return still.filter { scores[$0] == best }
    }

    /// Everyone, best first, and players who left at the end; ties share a place.
    var standings: [(player: Int, place: Int)] {
        func rank(_ p: Int) -> Int { isOut(p) ? scores[p] - 100_000 : scores[p] }
        return scores.indices.sorted { (rank($1), $0) < (rank($0), $1) }
            .map { p in (player: p, place: 1 + scores.indices.filter { rank($0) > rank(p) }.count) }
    }
}

// MARK: - The computer

enum FlutterbyBot {
    enum Level: String, Codable, CaseIterable, Sendable {
        case easy, hard
        var name: String { self == .easy ? "Easy" : "Clever" }
    }

    enum Turn: Equatable, Sendable {
        case play([FlutterbyPlacement])
        case swap([FlutterbyTile])
    }

    /// Every way this hand can play (the same tiles in the same cells once).
    static func plays(hand: [FlutterbyTile], on board: [FlutterbyCell: FlutterbyTile]) -> [[FlutterbyPlacement]] {
        var seen = Set<Set<FlutterbyPlacement>>()
        var all: [[FlutterbyPlacement]] = []
        func extend(_ placed: [FlutterbyPlacement], _ left: [FlutterbyTile]) {
            // once a six is finished, tiles that don't go with its row can still go beside it
            let any = !FlutterbyGame.sixes(made: placed, on: board).isEmpty
            // (there can be thousands of ways to go on, so it stops looking after plenty)
            if any, all.count > 3000 { return }
            for t in Set(left) where any || placed.allSatisfy({ $0.tile.goes(with: t) }) {
                for c in FlutterbyGame.spots(for: t, with: placed, on: board) {
                    let next = placed + [FlutterbyPlacement(tile: t, cell: c)]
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

    static func choose(in game: FlutterbyGame, level: Level) -> Turn? {
        var g = SystemRandomNumberGenerator()
        return choose(in: game, level: level, using: &g)
    }

    static func choose<G: RandomNumberGenerator>(in game: FlutterbyGame, level: Level, using g: inout G) -> Turn? {
        guard !game.isOver else { return nil }
        let hand = game.hands[game.turn], board = game.board
        let plays = plays(hand: hand, on: board)
        guard !plays.isEmpty else {
            guard !game.bag.isEmpty else { return nil }
            // keep the tiles that go together and swap the rest
            var keep = FlutterbyGame.bestSet(in: hand), away: [FlutterbyTile] = []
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
    private static func worth(_ placed: [FlutterbyPlacement], in game: FlutterbyGame, board: [FlutterbyCell: FlutterbyTile], level: Level) -> Double {
        var v = Double(FlutterbyGame.score(placed, on: board).points)
        guard level == .hard else { return v }
        for line in FlutterbyGame.lines(made: placed, on: board) where line.count == FlutterbyGame.longest - 1 {
            let sameColor = Set(line.map(\.color)).count == 1
            let missing = (0..<6).map { sameColor ? FlutterbyTile(shape: $0, color: line[0].color) : FlutterbyTile(shape: line[0].shape, color: $0) }
                .first { !line.contains($0) }!
            // copies this player can't see
            let out = board.values.filter { $0 == missing }.count + game.hands[game.turn].filter { $0 == missing }.count
            v -= [0, 2.5, 4, 5][max(0, 3 - out)]
        }
        return v
    }
}
