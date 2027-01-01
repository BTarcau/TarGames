import Foundation

// Checks Flutterby's rules (ios/BeeKingdom/Flutterby/FlutterbyEngine.swift). Run by ios/check-flutterby.sh.

var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL: \(what)") } }

struct Seeded: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func T(_ s: Int, _ c: Int) -> FlutterbyTile { FlutterbyTile(shape: s, color: c) }
func P(_ s: Int, _ c: Int, _ x: Int, _ y: Int) -> FlutterbyPlacement { FlutterbyPlacement(tile: T(s, c), cell: FlutterbyCell(x, y)) }
func board(_ p: [FlutterbyPlacement]) -> [FlutterbyCell: FlutterbyTile] { Dictionary(uniqueKeysWithValues: p.map { ($0.cell, $0.tile) }) }
func legal(_ p: [FlutterbyPlacement], _ b: [FlutterbyPlacement]) -> Bool { FlutterbyGame.isLegal(p, on: board(b)) }
func points(_ p: [FlutterbyPlacement], _ b: [FlutterbyPlacement]) -> Int { FlutterbyGame.score(p, on: board(b)).points }

// The set
check(FlutterbyTile.full.count == 108, "108 tiles")
check(Dictionary(grouping: FlutterbyTile.full) { $0 }.allSatisfy { $0.value.count == 3 }, "three of each tile")
check(Set(FlutterbyTile.full).count == 36, "36 kinds")

check(FlutterbyGame(table: [P(1, 2, 0, 0), P(1, 2, 3, 3)], hands: [[], []], bag: []).left(T(1, 2)) == 1, "two laid, one left")

// Lines
check(FlutterbyGame.isValid(line: [T(0, 0), T(1, 0), T(2, 0)]), "one color, different shapes")
check(FlutterbyGame.isValid(line: [T(0, 0), T(0, 1), T(0, 2)]), "one shape, different colors")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(1, 0), T(0, 0)]), "no tile twice")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(0, 1), T(1, 1)]), "no changing from shape to color mid-line")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(1, 1)]), "something must match")

// Placing
let row = [P(0, 0, 0, 0), P(1, 0, 1, 0), P(2, 0, 2, 0)]
check(legal([P(0, 0, 0, 0)], []), "the first tile")
check(legal(row, []), "three at once on an empty table")
check(legal([P(3, 0, 3, 0)], row), "on the end of a line")
check(legal([P(3, 0, 3, 0), P(4, 0, -1, 0)], row), "one on each end")
check(!legal([P(3, 0, 5, 0)], row), "must touch")
check(!legal([P(3, 0, 3, 0), P(4, 0, 5, 0)], row), "no gaps")
check(!legal([P(3, 0, 3, 0), P(0, 1, 0, 1)], row), "one line only")
check(!legal([P(3, 0, 1, 0)], row), "not on top of a tile")
check(!legal([P(0, 1, 3, 0)], row), "must match the line")
check(!legal([P(1, 0, 3, 0)], row), "no repeats in a line")
check(!legal([P(0, 1, 0, 1), P(3, 1, 1, 1)], row), "the lines across must match too")

// Scoring
check(points([P(0, 0, 0, 0)], []) == 1, "a lone first tile is 1")
check(points(row, []) == 3, "three in a line is 3")
check(points([P(3, 0, 3, 0)], row) == 4, "adding to a line scores the whole line")
check(points([P(0, 1, 0, 1), P(1, 1, 1, 1)], row) == 6, "two new tiles under a line: 2 + 2 + 2")
check(points([P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], row) == 12, "a flutterby is 12")
check(FlutterbyGame.score([P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], on: board(row)).flutterbys == 1, "one flutterby counted")
check(FlutterbyGame.sixes(made: [P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], on: board(row)) == [(0..<6).map { FlutterbyCell($0, 0) }], "the finished row's cells, once")
check(FlutterbyGame.sixes(made: [P(3, 0, 3, 0)], on: board(row)).isEmpty, "four in a row is no flutterby")
let cross = (0..<5).map { P($0, 0, $0, 0) } + (1..<6).map { P(5, $0, 5, $0) }
check(FlutterbyGame.sixes(made: [P(5, 0, 5, 0)], on: board(cross)) == [(0..<6).map { FlutterbyCell($0, 0) }, (0..<6).map { FlutterbyCell(5, $0) }], "one tile can finish a row and a column")
check(points([P(0, 1, 0, 1)], row) == 2, "one tile under a line is only the new line")

// Going out, and being skipped
var g = FlutterbyGame(table: row, hands: [[T(3, 0)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.isOver && g.scores == [10, 0] && g.winners == [0], "the last tile: 4 + 6, and the game ends")
g = FlutterbyGame(table: row, hands: [[T(3, 0), T(4, 0)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.turn == 0 && !g.isOver && g.last?.kind == .skipped, "a player with nothing to play and no bag is skipped")
g = FlutterbyGame(table: row, hands: [[T(3, 0), T(4, 4)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.isOver, "when nobody can play the game ends")
g = FlutterbyGame(table: row, hands: [[T(3, 0)], [T(5, 5)]], bag: [T(1, 1)])
check(!g.swap([T(3, 0), T(3, 0)]) && !g.swap([T(2, 2)]), "only your own tiles can be swapped")
check(g.swap([T(3, 0)]) && g.hands[0] == [T(1, 1)] && g.bag == [T(3, 0)] && g.turn == 1, "a swap is the whole turn")
check(!g.play([P(3, 0, 3, 0)]), "you can't play a tile you don't hold")

// Whole games between computers, every move checked
let count = Int(ProcessInfo.processInfo.environment["FLUTTERBY_GAMES"] ?? "") ?? 60
var turns = 0, flutterbys = 0, total = 0, widest = 0, hardWins = 0.0, duels = 0, slowest = 0.0, firstWins = 0.0
for n in 0..<count {
    var r = Seeded(s: UInt64(n))
    let players = 2 + n % 3
    let duel = players == 2
    let levels: [FlutterbyBot.Level] = duel ? (n % 4 == 0 ? [.hard, .easy] : [.easy, .hard]) : Array(repeating: .hard, count: players)
    var game = FlutterbyGame(players: players, using: &r)
    let first = game.turn
    var guardTurns = 0
    while !game.isOver, guardTurns < 500 {
        guardTurns += 1
        let began = Date()
        guard let move = FlutterbyBot.choose(in: game, level: levels[game.turn], using: &r) else { check(false, "game \(n): nothing to do but not over"); break }
        slowest = max(slowest, Date().timeIntervalSince(began))
        switch move {
        case .play(let p): check(game.play(p), "game \(n): a legal play")
        case .swap(let t): check(game.swap(t, using: &r), "game \(n): a legal swap")
        }
        check(game.table.count + game.bag.count + game.hands.joined().count == 108, "game \(n): no tile lost")
    }
    check(game.isOver, "game \(n) ends")
    let b = game.board
    for c in b.keys {
        check(FlutterbyGame.isValid(line: FlutterbyGame.line(through: c, across: true, on: b)) && FlutterbyGame.isValid(line: FlutterbyGame.line(through: c, across: false, on: b)), "game \(n): every line on the table is right")
    }
    check((0..<players).allSatisfy { p in game.history.filter { $0.player == p }.reduce(0) { $0 + $1.points } == game.scores[p] }, "game \(n): the scores add up")
    check((try? JSONDecoder().decode(FlutterbyGame.self, from: JSONEncoder().encode(game))) == game, "game \(n): saves and loads")
    turns += game.history.count
    flutterbys += game.history.reduce(0) { $0 + $1.flutterbys }
    total += game.scores.reduce(0, +) / players
    widest = max(widest, b.keys.map(\.x).max()! - b.keys.map(\.x).min()! + 1, b.keys.map(\.y).max()! - b.keys.map(\.y).min()! + 1)
    if duel {
        duels += 1
        hardWins += game.winners.count > 1 ? 0.5 : levels[game.winners[0]] == .hard ? 1 : 0
    } else if game.winners.contains(first) { firstWins += 1 / Double(game.winners.count) }
}
print("\(count) games: \(turns / max(1, count)) turns, \(flutterbys / max(1, count)) flutterbys and \(total / max(1, count)) points a player in an average one; widest table \(widest); Clever beat Easy \(Int(100 * hardWins / Double(max(1, duels))))% of \(duels); slowest move \(Int(slowest * 1000)) ms")
if failures > 0 { print("\(failures) FAILED"); exit(1) }
print("Flutterby's rules check out.")
