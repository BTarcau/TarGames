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
    if level.rows.count > SmashField.maxRows + level.hidden { out.append("\(level.rows.count) rows") }
    for (r, row) in level.rows.enumerated() where row.count != SmashField.cols {
        out.append("row \(r + 1) has \(row.count) letters")
    }
    let all = level.rows.joined()
    for p in ["O", "Q"] {
        let n = all.filter { String($0) == p }.count
        if n != 0 && n != 2 { out.append("\(n) \(p) portals") }
    }
    if all.contains("L") && !all.contains("K") { out.append("locks with no key") }
    let bricks = SmashEngine.build(level)
    for p in bricks where p.kind == .prism && !bricks.contains(where: { $0.kind == .plain && $0.color == p.color }) {
        out.append("a prism with no bricks of its color")
    }
    if level.hidden > 0 && level.sinkEvery == nil { out.append("hidden rows that never come down") }
    if level.hangs {
        // these would fall with no way to do their job, or aren't where the board says they are
        for kind in [SmashBrickKind.key, .lock, .regrow, .mover, .portal] where bricks.contains(where: { $0.kind == kind }) {
            out.append("\(kind.name) on a hanging board")
        }
        var held = Set(bricks.filter { $0.row == 0 }.map { $0.row * 100 + $0.col })
        var grew = true
        while grew {
            grew = false
            for b in bricks where !held.contains(b.row * 100 + b.col) {
                let near = [(b.row - 1, b.col), (b.row + 1, b.col), (b.row, b.col - 1), (b.row, b.col + 1)]
                if near.contains(where: { held.contains($0.0 * 100 + $0.1) }) { held.insert(b.row * 100 + b.col); grew = true }
            }
        }
        if held.count != bricks.count { out.append("\(bricks.count - held.count) bricks loose from the start") }
    }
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
        case .mystery?, .bonus?, nil: break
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

struct Job: Sendable { var label: String; var level: SmashLevel; var seed: UInt64; var hold: SmashPickup? }
var jobs: [Job] = []

func check(_ label: String, _ level: SmashLevel, seed: UInt64, hold: SmashPickup? = nil) {
    jobs.append(Job(label: label, level: level, seed: seed, hold: hold))
}

/// Plays every board queued, several at once (each has its own engine and seed, so the results are
/// the same as one at a time), and prints them in order. Two cores are left free.
func runJobs() {
    let list = jobs
    var results = [(Bool, Double, Int, Int, Int)?](repeating: nil, count: list.count)
    let lock = NSLock()
    var next = 0
    DispatchQueue.concurrentPerform(iterations: max(1, ProcessInfo.processInfo.activeProcessorCount - 2)) { _ in
        while true {
            lock.lock()
            let i = next
            next += 1
            lock.unlock()
            guard i < list.count else { return }
            let r = play(list[i].level, seed: list[i].seed, hold: list[i].hold)
            lock.lock()
            results[i] = r
            lock.unlock()
        }
    }
    for (job, result) in zip(list, results) {
        let problems = layoutProblems(job.level)
        if !problems.isEmpty { failures.append("\(job.label): " + problems.joined(separator: ", ")) }
        let (cleared, time, lost, score, loops) = result!
        let line = job.label.padding(toLength: 30, withPad: " ", startingAt: 0)
            + String(format: " %@  %5.0f s  lost %2d  score %6d  loops %d", cleared ? "cleared" : "STUCK  ", time, lost, score, loops)
        print(line)
        if !cleared { failures.append("\(job.label): not cleared in \(Int(limit)) s") }
    }
}

if Set(SmashLevels.all.map(\.name)).count != SmashLevels.all.count { failures.append("two levels share a name") }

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

runJobs()

/// Tests of the newer bricks and boards, each on a tiny board.
do {
    func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
    func engine(_ rows: [String], hangs: Bool = false, sinkEvery: Double? = nil, hidden: Int = 0) -> SmashEngine {
        SmashEngine(level: SmashLevel(name: "test", rows: rows, hangs: hangs, sinkEvery: sinkEvery, hidden: hidden), mode: .daily, seed: 5)
    }
    func at(_ e: SmashEngine, _ r: Int, _ c: Int) -> Int { e.bricks.firstIndex { $0.row == r && $0.col == c }! }

    let prism = engine(["rPr....b......r"])
    prism.hit(at(prism, 0, 1), by: 1)
    expect(prism.bricksLeft == 1, "a prism should leave only the other color, left \(prism.bricksLeft)")

    let crate = engine(["rCC....b"])
    crate.hit(at(crate, 0, 1), by: 99)
    crate.blast(x: crate.bricks[1].cx, y: crate.bricks[1].cy, reach: 5)
    expect(crate.bricksLeft == 4, "a shut crate broke")
    crate.hit(at(crate, 0, 0), by: 1)
    expect(!crate.bricks[1].locked && crate.bricks[2].locked, "only the crate beside a broken brick should open")
    crate.hit(at(crate, 0, 7), by: 1)
    crate.hit(at(crate, 0, 1), by: 1)
    expect(!crate.bricks[2].locked, "the next crate should open in turn")
    let alone = engine(["r......C"])
    alone.hit(0, by: 1)
    expect(!alone.bricks[1].locked, "a crate left on its own should open")

    let hang = engine(["r..#", "yy.o", ".g.."], hangs: true)
    hang.hit(at(hang, 0, 0), by: 1)
    expect(hang.bricksLeft == 1, "bricks cut loose should fall and the held one stay, left \(hang.bricksLeft)")

    let count = engine(["4"])
    var bounces = 0
    count.tap()
    while count.bricks[0].alive && count.time < 60 {
        count.paddleTarget = (count.balls.first?.x ?? 280)
        if count.hasStuckBall { count.tap() }
        count.step(SmashEngine.stepLength)
        for e in count.events where e == .paddle { bounces += 1; if bounces == 3 { expect(count.bricks[0].locked, "a countdown opened early") } }
        count.events.removeAll()
        if bounces >= 4 { break }
    }
    expect(!count.bricks[0].locked, "a countdown of 4 should open after 4 paddle hits")

    // a sinking wall comes back from a save where it was, and never passes its floor
    let sink = engine(["r", "r", "r", "#"], sinkEvery: 1, hidden: 2)
    let start = sink.bricks[0].y
    sink.tap()
    for _ in 0..<Int(8 / SmashEngine.stepLength) {
        sink.paddleTarget = sink.balls.max { $0.y < $1.y }?.x ?? 280
        if sink.hasStuckBall { sink.tap() }
        sink.step(SmashEngine.stepLength)
    }
    expect(sink.bricks[0].y > start + 40, "the wall should have sunk")
    let back = engine(["r", "r", "r", "#"], sinkEvery: 1, hidden: 2)
    back.restore(sink.saved)
    expect(abs(back.bricks[0].y - sink.bricks[0].y) <= SmashField.brickH, "a sunk wall came back in the wrong place")
}

// capsules: the Daily replays the same from its seed, mystery capsules keep the two-slot rule,
// and bonus capsules drop fairly often but are worth less than clearing a board
do {
    let day = "2026-12-18"
    let a = play(SmashLevels.daily(day), seed: SmashRandom.seed(day)), b = play(SmashLevels.daily(day), seed: SmashRandom.seed(day))
    if a.1 != b.1 || a.2 != b.2 || a.3 != b.3 { failures.append("Daily \(day) played twice from its seed came out differently") }

    let e = SmashEngine(level: SmashLevels.all[0], mode: .level, seed: 42)
    var turnedInto = Set<String>()
    for _ in 0..<400 {
        let before = e.caught
        e.apply(.mystery)
        if e.caught != before + 1 { failures.append("a mystery capsule should count as one power-up caught") }
        let paddles = SmashPower.allCases.filter { $0.slot == .paddle && e.active($0) }
        if paddles.count > 1 { failures.append("mystery gave two paddle power-ups at once: \(paddles)") }
        for case .pickup(let item) in e.events where item != .mystery { turnedInto.insert(item.name) }
        if e.events.contains(where: { if case .pickup(.mystery) = $0 { false } else if case .pickup(let i) = $0 { !i.slotted } else { false } }) {
            failures.append("mystery turned into something that takes no slot")
        }
        e.events.removeAll()
    }
    if turnedInto.count < 8 { failures.append("mystery capsules only ever became \(turnedInto.sorted())") }

    let score = e.score
    e.apply(.bonus(250))
    if e.score != score + 250 { failures.append("a +250 capsule gave \(e.score - score) points") }

    // how many bonus capsules drop on a typical board, and what they're worth
    var dropped = 0, worth = 0, seen = 0
    for seed in 1...40 {
        let f = SmashEngine(level: SmashLevels.all[Int(seed) % SmashLevels.all.count], mode: .daily, seed: UInt64(seed))
        f.tap()
        for _ in 0..<Int(60 / SmashEngine.stepLength) {
            if let b = f.balls.filter({ $0.vy > 0 }).max(by: { $0.y < $1.y }) ?? f.balls.first { f.paddleTarget = b.x }
            if f.hasStuckBall { f.tap() }
            f.step(SmashEngine.stepLength)
            for d in f.drops where d.spin < SmashEngine.stepLength * 1.5 { seen += 1; if case .bonus(let n) = d.item { dropped += 1; worth += n } }
            f.drops.removeAll { if case .bonus = $0.item { true } else { false } }   // don't let catching skew the count
            f.events.removeAll()
            if f.phase == .cleared || f.phase == .over { break }
        }
    }
    print(String(format: "Capsules: %d dropped in 40 one-minute boards, %d of them bonus points worth %d (%.0f a board)", seen, dropped, worth, Double(worth) / 40))
    if dropped * 5 < seen * 2 { failures.append("only \(dropped) of \(seen) capsules were bonus points: should be about half") }
    if Double(worth) / 40 > 1000 { failures.append("bonus capsules are worth \(worth / 40) a board, more than clearing one") }
}

if failures.isEmpty {
    print("All \(SmashLevels.all.count) levels and \(days) dailies cleared, and every level with each special ball, the rubber, rocket, magnet and cannon paddles and Split ball.")
} else {
    print("\nProblems:")
    failures.forEach { print("  " + $0) }
    exit(1)
}
