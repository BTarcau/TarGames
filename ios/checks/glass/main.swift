import Foundation

// Checks Glass Points' rules (ios/BeeKingdom/Glass/GlassEngine.swift). Run by ios/check-glass.sh.

var failures = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { failures += 1; print("FAIL: \(what)") }
}

// The piece set: all 21 shapes of 1 to 5 squares, 89 squares, 91 ways to lie.
let pieces = GlassPiece.all
check(pieces.count == 21, "21 pieces (got \(pieces.count))")
check(GlassPiece.totalSquares == 89, "89 squares (got \(GlassPiece.totalSquares))")
let ways = pieces.reduce(0) { $0 + $1.orientations.count }
check(ways == 91, "91 orientations (got \(ways))")
check(Set(pieces.map { $0.orientations.map { Set($0) } }.map { Set($0) }).count == 21, "no two pieces are the same shape")
for (size, want) in [(1, 1), (2, 1), (3, 2), (4, 5), (5, 12)] {
    check(pieces.filter { $0.size == size }.count == want, "\(want) pieces of \(size)")
}
for p in pieces {
    // every piece is one connected shape
    var seen: Set<GlassCell> = [p.cells[0]], stack = [p.cells[0]]
    let all = Set(p.cells)
    while let c = stack.popLast() {
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let n = GlassCell(c.x + dx, c.y + dy)
            if all.contains(n), seen.insert(n).inserted { stack.append(n) }
        }
    }
    check(seen.count == p.size, "\(p.name) is connected")
}

// Corners
check(GlassGame(players: 2).size == 15 && GlassGame(players: 3).size == 18 && GlassGame(players: 4).size == 20, "boards are 15, 18 and 20 squares")
check(GlassGame.corner(of: 1, players: 2) == GlassCell(14, 14), "two players start in opposite corners")
check(GlassGame.corner(of: 2, players: 3) == GlassCell(17, 17), "player 3 of 3 starts bottom right")
check(GlassGame.corner(of: 3, players: 4) == GlassCell(0, 19), "player 4 starts bottom left")

// The first move must cover the home corner.
var g = GlassGame(players: 4)
check(!g.play(GlassMove(piece: 0, orientation: 0, x: 1, y: 1)), "first piece off the corner is refused")
check(g.play(GlassMove(piece: 5, orientation: 0, x: 0, y: 0)), "2×2 in the corner is fine")
check(g.turn == 1, "turn passes to player 2")
check(g.play(GlassMove(piece: 0, orientation: 0, x: 19, y: 0)), "player 2 starts top right")
check(g.play(GlassMove(piece: 0, orientation: 0, x: 19, y: 19)), "player 3 starts bottom right")
check(g.play(GlassMove(piece: 0, orientation: 0, x: 0, y: 19)), "player 4 starts bottom left")
// Player 1 has the 2×2 at (0,0)-(1,1).
check(!g.isLegal(GlassMove(piece: 0, orientation: 0, x: 2, y: 0), for: 0), "touching your own side is refused")
check(!g.isLegal(GlassMove(piece: 0, orientation: 0, x: 3, y: 3), for: 0), "not touching your own corner is refused")
check(g.isLegal(GlassMove(piece: 0, orientation: 0, x: 2, y: 2), for: 0), "corner to corner is fine")
check(!g.isLegal(GlassMove(piece: 0, orientation: 0, x: 1, y: 1), for: 0), "on top of a piece is refused")
check(!g.isLegal(GlassMove(piece: 5, orientation: 0, x: 2, y: 2), for: 0), "a piece already played is refused")
check(g.play(GlassMove(piece: 1, orientation: 0, x: 2, y: 2)), "domino corner to corner")
// Player 2 may touch player 1's side.
var h = GlassGame(players: 2)
h.play(GlassMove(piece: 10, orientation: 0, x: 0, y: 0))  // I5 along the top, player 1
h.play(GlassMove(piece: 0, orientation: 0, x: 14, y: 14))
h.play(GlassMove(piece: 0, orientation: 0, x: 5, y: 1))   // player 1 corner of the I5
check(h.points(0) == 89 - 6, "points are the squares left (\(h.points(0)))")

// Random games between the bots: the board always follows the rules.
var seed: UInt64 = 0x9e3779b97f4a7c15
func roll() -> Double {
    seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
    return Double(seed % 1_000_000) / 1_000_000
}
let games = Int(ProcessInfo.processInfo.environment["GLASS_GAMES"] ?? "") ?? 60
var start = Date(), turns = 0, best = Int.max, allPlaced = 0
for n in 0..<games {
    let players = 2 + n % 3
    var game = GlassGame(players: players)
    var guardSteps = 0
    while !game.isOver && guardSteps < 500 {
        guardSteps += 1
        let level: GlassBot.Level = (game.turn + n) % 2 == 0 ? .hard : .easy
        guard let m = GlassBot.choose(in: game, level: level, roll: roll) else {
            check(false, "game \(n): the player whose turn it is has no move")
            break
        }
        let me = game.turn
        check(game.isLegal(m, for: me), "game \(n): the bot's move is legal")
        game.play(m)
        turns += 1
    }
    check(game.isOver, "game \(n) ends")
    // every owned square belongs to a placed piece, and the counts add up
    for p in 0..<players {
        let n = game.size
        let onBoard = (0..<n * n).filter { game.owner($0 % n, $0 / n) == p }.count
        check(onBoard + game.points(p) == 89, "game \(n): player \(p + 1)'s squares add up")
        check(!game.canMove(p) || game.piecesLeft(p) == 0 || game.out[p], "game \(n): out players really can't move")
        best = min(best, game.points(p))
        if game.placedAll[p] { allPlaced += 1 }
    }
    // replay the history and check side contact piece by piece
    var replay = GlassGame(players: players)
    for played in game.history {
        check(replay.turn == played.player, "game \(n): turns go in order")
        check(replay.play(played.move), "game \(n): replay is legal")
    }
    check(replay == game, "game \(n): replay matches")
    check(!game.winners.isEmpty, "game \(n) has a winner")
}
// MARK: Online: phones taking turns through a pretend Game Center

do {
    var m = GlassOnlineMatch(players: 3)
    check(GlassOnlineMatch.isGlass(m.encoded()), "online: match data is marked as Glass Points")
    check(!GlassOnlineMatch.isGlass(Data("{\"version\":2}".utf8)), "online: other data isn't Glass Points")
    check(!GlassOnlineMatch.isBeeKingdom(m.encoded()) && GlassOnlineMatch.isBeeKingdom(Data("{\"version\":2}".utf8)) && GlassOnlineMatch.isBeeKingdom(Data()), "online: Bee Kingdom leaves Glass Points alone")
    check((try? GlassOnlineMatch.decoded(m.encoded())) == m, "online: data reads back")
    var newer = m
    newer.version = 99
    if case GlassOnlineMatch.ReadError.newerVersion? = (Result { try GlassOnlineMatch.decoded(newer.encoded()) }.failure) {} else {
        check(false, "online: a newer version says so")
    }
    m.claimColor(seat: 1, preferred: 4)
    m.claimColor(seat: 0, preferred: 4)
    check(m.colors[1] == 4 && m.colors[0] == 0, "online: a taken glass goes to the first free one")
    check(Set((0..<3).map(m.color)).count == 3, "online: everyone shows in a glass of their own")
    var bad = GlassOnlineMatch(players: 2)
    bad.steps = [.move(GlassMove(piece: 0, orientation: 0, x: 7, y: 7))]
    check(bad.replay() == nil, "online: a move against the rules is refused")
}

var onlineGames = 0, timeouts = 0, quits = 0
for n in 0..<40 {
    let players = [2, 3, 4][n % 3]
    var data = GlassOnlineMatch(players: players).encoded()
    var current = 0                       // Game Center's current participant
    var left = Set<Int>()                 // quit the match
    var rng = SystemRandomNumberGenerator()
    var turnsTaken = 0
    var ended = false
    while !ended && turnsTaken < 400 {
        turnsTaken += 1
        // the phone holding the turn sometimes lets it run out, or quits: Game Center passes it on
        let roll = Int.random(in: 0..<100, using: &rng)
        if roll < 4 || (roll < 6 && left.count < players - 1) {
            if roll >= 4 { left.insert(current); quits += 1 } else { timeouts += 1 }
            let active = (1...players).map { (current + $0) % players }.filter { !left.contains($0) }
            guard let next = active.first else { break }
            current = next
            continue
        }
        guard var match = try? GlassOnlineMatch.decoded(data) else { check(false, "online \(n): data reads"); break }
        match.claimColor(seat: current, preferred: Int.random(in: 0..<6, using: &rng))
        guard var game = match.catchUp(localSeat: current, left: left) else { check(false, "online \(n): replays"); break }
        if !game.isOver, game.turn == current {
            let move = GlassBot.choose(in: game, level: .easy)
            if let move {
                check(game.play(move), "online \(n): the move is legal")
                match.steps.append(.move(move))
            } else {
                game.advance()
            }
        }
        check(match.replay() == game, "online \(n): every phone gets the same game")
        data = match.encoded()
        if game.isOver { ended = true; break }
        check(!left.contains(game.turn), "online \(n): the turn never goes to a player who left")
        current = game.turn
    }
    check(ended, "online \(n) ends")
    let final = try? GlassOnlineMatch.decoded(data)
    check(final.map { Set((0..<players).map($0.color)).count == players } ?? false, "online \(n): no two players share a glass")
    onlineGames += 1
}
print("Glass Points online: \(onlineGames) games through a pretend Game Center, \(timeouts) turns run out, \(quits) players left.")

extension Result where Failure == Error {
    var failure: Error? { if case .failure(let e) = self { return e }; return nil }
}

let secs = Date().timeIntervalSince(start)
print("Glass Points: \(games) bot games, \(turns) moves in \(String(format: "%.1f", secs)) s; best score \(best), \(allPlaced) players placed every piece.")
if failures > 0 { print("\(failures) checks failed"); exit(1) }
print("All checks passed.")
