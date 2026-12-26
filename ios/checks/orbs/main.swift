import Foundation

// Checks Orbs' rules (ios/BeeKingdom/Orbs/OrbsEngine.swift): the lines of three, the scoring,
// and whole games between the computer player and a random one.

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAILED: \(what)") } }

// 13 directions; 96 lines along the cube, 96 across a layer, 32 through the middle.
check(OrbsLines.directions.count == 13, "13 directions")
check(OrbsLines.all.count == 224, "224 lines, got \(OrbsLines.all.count)")
check(Set(OrbsLines.all.map { Set($0) }).count == 224, "no line twice")
var kinds = [0, 0, 0, 0]
for line in OrbsLines.all {
    let a = OrbsLines.place(line[0]), b = OrbsLines.place(line[1]), c = OrbsLines.place(line[2])
    let d = (b.x - a.x, b.y - a.y, b.z - a.z)
    check(c.x - b.x == d.0 && c.y - b.y == d.1 && c.z - b.z == d.2, "line is straight")
    kinds[abs(d.0) + abs(d.1) + abs(d.2)] += 1
}
check(kinds == [0, 96, 96, 32], "lines by kind \(kinds)")
check(OrbsLines.through.map(\.count).reduce(0, +) == 224 * 3, "every line listed at its three spaces")

// Four in a row is two points; a middle diagonal counts.
var g = OrbsGame()
for x in 0..<4 { g.cells[OrbsLines.index(x, 1, 2)] = 1 }
check(g.score(0) == 2 && g.score(1) == 0, "four in a row is 2 points")
g = OrbsGame()
for i in 1...3 { g.cells[OrbsLines.index(i, i, i)] = 2 }
check(g.score(1) == 1, "three through the middle is a point")
g = OrbsGame()
check(g.place(at: 5) == [] && g.place(at: 5) == nil && g.turn == 1, "a taken space can't be filled")

// Whole games: the points counted move by move match the count at the end.
var rng = Seeded(state: 7)
let games = Int(ProcessInfo.processInfo.environment["ORBS_GAMES"] ?? "") ?? 60
var botWins = 0, ties = 0, redWins = 0, total = [0, 0]
for n in 0..<games {
    var game = OrbsGame()
    let bot = n % 2   // the computer plays each color in turn, against random moves
    var running = [0, 0]
    while !game.isOver {
        let who = game.turn
        guard let cell = who == bot ? OrbsBot.pick(game, using: &rng) : OrbsBot.random(game, using: &rng),
              let made = game.place(at: cell) else { check(false, "no move in game \(n)"); break }
        running[who] += made.count
    }
    check(game.filled == 64, "game \(n) fills the cube")
    check(running == [game.score(0), game.score(1)], "game \(n) points add up")
    if game.winner == bot { botWins += 1 } else if game.winner == nil { ties += 1 }
}
check(botWins * 10 >= games * 9, "the computer beats random moves (\(botWins) of \(games))")

// Computer against itself: how even are red (first) and blue?
let mirror = max(20, games / 2)
for _ in 0..<mirror {
    var game = OrbsGame()
    while !game.isOver, let cell = OrbsBot.pick(game, using: &rng) { game.place(at: cell) }
    total[0] += game.score(0); total[1] += game.score(1)
    if game.winner == 0 { redWins += 1 }
}
print("Computer vs random: won \(botWins) of \(games), \(ties) tied.")
print("Computer vs itself: red (first) won \(redWins) of \(mirror); average points red \(total[0] / mirror), blue \(total[1] / mirror).")
if failures > 0 { print("Orbs engine: \(failures) checks failed."); exit(1) }
print("Orbs engine: all checks pass.")
