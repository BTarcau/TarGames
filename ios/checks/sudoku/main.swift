import Foundation

// Prints the Sudoku engine's puzzles for a fixed set of cases, from SudokuEngine.swift.
// ios/check-sudoku.sh compares this with expected.txt, the same cases from the old web engine.
func line(_ label: String, _ p: SudokuPuzzle) {
    print([label, p.level, String(p.grade), String(p.N), String(p.clues),
           p.puz.map(String.init).joined(), p.sol.map(String.init).joined()].joined(separator: " "))
}

// the Daily: 70 days in a row, then days around leap days, year ends and far dates
var dates: [String] = []
var utc = Calendar(identifier: .gregorian)
utc.timeZone = TimeZone(identifier: "UTC")!
let first = utc.date(from: DateComponents(year: 2026, month: 11, day: 1))!
for k in 0..<70 {
    let c = utc.dateComponents([.year, .month, .day], from: utc.date(byAdding: .day, value: k, to: first)!)
    dates.append(String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!))
}
dates += ["2024-02-29", "2025-12-31", "2028-02-29", "2030-01-01", "2000-01-01", "1999-12-31", "2100-03-01"]
for d in dates {
    print("level \(d) \(SudokuEngine.dailyLevel(d))")
    line("daily \(d)", SudokuEngine.daily(d))
}

// seeded puzzles on every level
for lv in ["easy", "medium", "hard", "expert", "k6", "k4"] {
    for seed: UInt32 in [1, 2, 3, 7, 42, 20_261_203, 4_294_967_295, 2_654_435_769] {
        var rnd = Mulberry32(seed: seed)
        line("seed \(lv) \(seed)", SudokuEngine.generate(lv, rnd: &rnd))
    }
}

// the pieces on their own
func jsNumber(_ x: Double) -> String {
    // JavaScript prints the shortest digits that read back as the same number; so does Swift
    "\(x)"
}
for s in ["", "a", "sudoku-daily-v1:2026-12-03", "TarGames é ✓"] {
    let quoted = String(data: try! JSONEncoder().encode(s), encoding: .utf8)!
    print("hash \(quoted) \(SudokuEngine.hashString(s))")
}
do {
    var r = Mulberry32(seed: 123_456_789)
    print("rnd " + (0..<8).map { _ in jsNumber(r.next()) }.joined(separator: " "))
}
for lv in ["easy", "hard", "expert", "k6"] {
    var rnd = Mulberry32(seed: 99)
    let p = SudokuEngine.generate(lv, rnd: &rnd, attempts: 1), G = SudokuGeom.of(p.N)
    let g = SudokuEngine.gradePuzzle(G, p.puz)
    let thinned = p.puz.enumerated().map { $0.offset % 3 != 0 ? $0.element : 0 }
    print("grade \(lv) \(g.solved) \(g.level) count \(SudokuEngine.countSolutions(G, p.puz, limit: 2)) open \(SudokuEngine.countSolutions(G, thinned, limit: 50))")
}
