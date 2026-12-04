// Prints Trail puzzles from the Swift engine, in the same form as dump.js prints them from the
// JS engine. ios/check-trail.sh compares the two.
func show(_ label: String, _ p: TrailEngine.Puzzle) {
    let list: ([Int]) -> String = { $0.map(String.init).joined(separator: ",") }
    let walls = (p.walls ?? []).map { "\($0[0])-\($0[1])" }.joined(separator: ",")
    print("\(label) N=\(p.N) K=\(p.K) nums=\(list(p.nums)) walls=\(walls) sol=\(list(p.sol))")
}

let args = CommandLine.arguments
let days = args.count > 1 ? Int(args[1])! : 40
let seeds = args.count > 2 ? Int(args[2])! : 12

// the hash and the random numbers on their own
for s in ["", "a", "trail-daily-2026-12-03", "Tărcău ✓ 🐝"] { print("hash \(TrailEngine.hashStr(s))") }
var r = TrailEngine.Rng(12345)
print("rng " + (0..<8).map { _ in String(UInt32(r.next() * 4294967296)) }.joined(separator: ","))

// Dailies: days from 2026-01-01 on (plain calendar arithmetic, no time zones)
var (y, m, d) = (2026, 1, 1)
let monthDays = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
for _ in 0..<days {
    let date = "\(y)-" + (m < 10 ? "0" : "") + "\(m)-" + (d < 10 ? "0" : "") + "\(d)"
    show("daily \(date)", try TrailEngine.daily(date))
    d += 9
    while d > monthDays[m - 1] { d -= monthDays[m - 1]; m += 1; if m > 12 { m = 1; y += 1 } }
}
for level in ["easy", "hard"] {
    for k in 0..<seeds {
        let seed = UInt32(truncatingIfNeeded: k &* 2654435761 &+ 7)
        show("\(level) \(seed)", try TrailEngine.generate(level, seed: seed))
    }
}
