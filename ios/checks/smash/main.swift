import Foundation

// Plays every Brick Smash level, and many Dailies, with a simple autopilot (the paddle follows
// the ball and aims a little to one side), to prove each board can be cleared and nothing hangs.
// Built with SmashEngine.swift and SmashLevels.swift by ios/check-smash.sh.

let args = CommandLine.arguments
let days = args.count > 1 ? Int(args[1]) ?? 60 : 60
let limit = 900.0   // seconds of play a board may take
var failures: [String] = []

func layoutProblems(_ level: SmashLevel) -> [String] {
    var out: [String] = []
    if level.rows.count > SmashField.maxRows { out.append("\(level.rows.count) rows") }
    for (r, row) in level.rows.enumerated() where row.count != SmashField.cols {
        out.append("row \(r + 1) has \(row.count) letters")
    }
    let all = level.rows.joined()
    for p in ["O", "Q"] {
        let n = all.filter { String($0) == p }.count
        if n != 0 && n != 2 { out.append("\(n) \(p) portals") }
    }
    if all.contains("L") && !all.contains("K") { out.append("locks with no key") }
    return out
}

/// Plays one board; returns (cleared, seconds played, balls lost, score, loops made).
func play(_ level: SmashLevel, seed: UInt64, hold: SmashPickup? = nil) -> (Bool, Double, Int, Int, Int) {
    let e = SmashEngine(level: level, mode: .daily, seed: seed)
    var rng = SmashRandom(seed: seed ^ 0xABCDEF)
    var aim = 0.0
    var loops = 0
    var steps = 0
    while e.time < limit && steps < Int(limit * 2 / SmashEngine.stepLength) {
        steps += 1
        if e.phase == .cleared { break }
        // keep the held power-up going: a ball kind or paddle power-up once it runs out, Split ball
        // whenever only one ball is left
        switch hold {
        case .ball(let id)?: if e.ballKind.id != id { e.apply(.ball(id)) }
        case .power(.split)?: if e.balls.count == 1 { e.apply(.power(.split)) }
        case .power(let p)?: if !e.active(p) { e.apply(.power(p)) }
        case nil: break
        }
        if e.hasStuckBall && steps % 30 == 0 { e.tap() }
        if e.canTap && rng.chance(0.02) { e.tap(); loops += 1 }
        // rockets: about one a second, with a tap like a player's
        if e.canFire && !e.canTap && rng.chance(0.004) { e.tap() }
        // follow the lowest falling ball, or else the lowest ball
        let falling = e.balls.filter { $0.vy > 0 && !$0.stuck }
        if let b = (falling.isEmpty ? e.balls : falling).max(by: { $0.y < $1.y }) {
            e.paddleTarget = b.x + aim
        }
        let before = e.events.count
        e.step(SmashEngine.stepLength)
        if e.events.dropFirst(before).contains(where: { $0 == .paddle || $0 == .rubber }) { aim = rng.range(-26, 26) }
        e.events.removeAll(keepingCapacity: true)
    }
    return (e.phase == .cleared, e.time, e.lost, e.score, loops)
}

func check(_ label: String, _ level: SmashLevel, seed: UInt64, hold: SmashPickup? = nil) {
    let problems = layoutProblems(level)
    if !problems.isEmpty { failures.append("\(label): " + problems.joined(separator: ", ")) }
    let (cleared, time, lost, score, loops) = play(level, seed: seed, hold: hold)
    let line = label.padding(toLength: 30, withPad: " ", startingAt: 0)
        + String(format: " %@  %5.0f s  lost %2d  score %6d  loops %d", cleared ? "cleared" : "STUCK  ", time, lost, score, loops)
    print(line)
    if !cleared { failures.append("\(label): not cleared in \(Int(limit)) s") }
}

for (i, level) in SmashLevels.all.enumerated() {
    check("Level \(i + 1) \(level.name)", level, seed: UInt64(i + 1))
}

let calendar = Calendar(identifier: .gregorian)
var date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
for _ in 0..<days {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    let day = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    check(day, SmashLevels.daily(day), seed: SmashRandom.seed(day))
    date = calendar.date(byAdding: .day, value: 1, to: date)!
}

// every level again with each special ball held, then with each of the newer paddles and Split ball
let paddles: [SmashPower] = [.rubber, .rocket, .magnet, .cannon]
let holds: [SmashPickup] = SmashBalls.all.map { .ball($0.id) } + paddles.map { .power($0) } + [.power(.split)]
for hold in holds {
    for (i, level) in SmashLevels.all.enumerated() {
        check("\(hold.name): level \(i + 1)", level, seed: UInt64(i + 101), hold: hold)
    }
}

if failures.isEmpty {
    print("All \(SmashLevels.all.count) levels and \(days) dailies cleared, and every level with each special ball, the rubber, rocket, magnet and cannon paddles and Split ball.")
} else {
    print("\nProblems:")
    failures.forEach { print("  " + $0) }
    exit(1)
}
