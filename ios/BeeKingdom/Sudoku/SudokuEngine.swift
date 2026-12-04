import Foundation

// Sudoku engine: the Swift twin of sudoku/engine.js. Any size (4x4, 6x6, 9x9), seeded
// generation, uniqueness check, and a human-style logic solver used to grade difficulty.
//
// It must make exactly the puzzles the JavaScript makes for the same inputs: the Daily is the
// same puzzle on the web and in the app, and the family leaderboard compares times. So the
// random numbers, the order of every loop and every tie-break follow engine.js line by line.
// ios/check-sudoku.sh runs both and compares them. Foundation only: no SwiftUI or UIKit here.

// MARK: - Geometry

struct SudokuGeom: Sendable {
    let N: Int, BR: Int, BC: Int, C: Int
    let ROW: [Int], COL: [Int], BOX: [Int]
    let rows: [[Int]], cols: [[Int]], boxes: [[Int]]
    /// rows, then columns, then boxes
    let units: [[Int]]
    /// each square's row, then column, then box neighbours, in that order, each once
    let PEERS: [[Int]]
    /// bits 1...N set
    let FULL: Int

    private static let g4 = SudokuGeom(4), g6 = SudokuGeom(6), g9 = SudokuGeom(9)
    static func of(_ N: Int) -> SudokuGeom { N == 4 ? g4 : N == 6 ? g6 : g9 }

    private init(_ N: Int) {
        let BR = N == 9 ? 3 : 2            // box rows
        let BC = N == 4 ? 2 : 3            // box cols
        let C = N * N
        var ROW = [Int](repeating: 0, count: C), COL = ROW, BOX = ROW
        for i in 0..<C {
            let r = i / N, c = i % N
            ROW[i] = r; COL[i] = c
            BOX[i] = (r / BR) * (N / BC) + c / BC
        }
        var rows = [[Int]](repeating: [], count: N), cols = rows, boxes = rows
        for i in 0..<C { rows[ROW[i]].append(i); cols[COL[i]].append(i); boxes[BOX[i]].append(i) }
        var peers: [[Int]] = []
        for i in 0..<C {
            var list: [Int] = [], seen = Set<Int>()
            for u in [rows[ROW[i]], cols[COL[i]], boxes[BOX[i]]] {
                for j in u where j != i && seen.insert(j).inserted { list.append(j) }
            }
            peers.append(list)
        }
        self.N = N; self.BR = BR; self.BC = BC; self.C = C
        self.ROW = ROW; self.COL = COL; self.BOX = BOX
        self.rows = rows; self.cols = cols; self.boxes = boxes
        self.units = rows + cols + boxes
        self.PEERS = peers
        self.FULL = ((1 << (N + 1)) - 1) & ~1
    }
}

// MARK: - Random

/// A source of numbers from 0 up to (not including) 1, like JavaScript's Math.random.
protocol SudokuRandom {
    mutating func next() -> Double
}

/// mulberry32, bit for bit as in engine.js (32-bit wrapping arithmetic; Math.imul keeps the low 32 bits).
struct Mulberry32: SudokuRandom {
    private var a: UInt32
    init(seed: UInt32) { a = seed }

    mutating func next() -> Double {
        a = a &+ 0x6D2B_79F5
        var t = a
        t = (t ^ (t >> 15)) &* (t | 1)
        t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
        return Double(t ^ (t >> 14)) / 4_294_967_296.0
    }
}

/// Math.random's stand-in for puzzles that don't need to match anyone else's.
struct SudokuSystemRandom: SudokuRandom {
    mutating func next() -> Double { Double.random(in: 0..<1) }
}

// MARK: - A finished puzzle

struct SudokuPuzzle: Sendable, Equatable {
    var sol: [Int]
    var puz: [Int]
    var clues: Int
    /// 1 singles, 2 locked candidates, 3 pairs/triples, 9 needs more
    var grade: Int
    var level: String
    var N: Int
    var daily: String?
}

enum SudokuEngine {
    static func popcount(_ x: Int) -> Int { x.nonzeroBitCount }
    static func lowDigit(_ m: Int) -> Int { m.trailingZeroBitCount }

    /// FNV-1a over the string's UTF-16 code units (JavaScript's charCodeAt).
    static func hashString(_ s: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for unit in s.utf16 { h ^= UInt32(unit); h = h &* 16_777_619 }
        return h
    }

    static func shuffle<T, R: SudokuRandom>(_ a: inout [T], _ rnd: inout R) {
        var i = a.count - 1
        while i > 0 {
            let j = Int((rnd.next() * Double(i + 1)).rounded(.down))
            a.swapAt(i, j)
            i -= 1
        }
    }

    // MARK: Solution counting (bitmask backtracking, most-constrained square first)

    static func countSolutions(_ G: SudokuGeom, _ g: [Int], limit: Int) -> Int {
        var counter = Counter(G: G, grid: g, limit: limit)
        counter.rec()
        return counter.count
    }

    private struct Counter {
        let G: SudokuGeom
        var grid: [Int]
        let limit: Int
        var count = 0
        var rows: [Int], cols: [Int], boxes: [Int]

        init(G: SudokuGeom, grid: [Int], limit: Int) {
            self.G = G; self.grid = grid; self.limit = limit
            rows = [Int](repeating: 0, count: G.N); cols = rows; boxes = rows
            for i in 0..<G.C where grid[i] != 0 {
                let b = 1 << grid[i]
                rows[G.ROW[i]] |= b; cols[G.COL[i]] |= b; boxes[G.BOX[i]] |= b
            }
        }

        mutating func rec() {
            var best = -1, bestMask = 0, bestCount = 99
            for i in 0..<G.C where grid[i] == 0 {
                let m = ~(rows[G.ROW[i]] | cols[G.COL[i]] | boxes[G.BOX[i]]) & G.FULL
                let c = m.nonzeroBitCount
                if c == 0 { return }
                if c < bestCount { bestCount = c; best = i; bestMask = m; if c == 1 { break } }
            }
            if best < 0 { count += 1; return }
            let r = G.ROW[best], c = G.COL[best], b = G.BOX[best]
            for d in 1...G.N where bestMask & (1 << d) != 0 {
                let bit = 1 << d
                grid[best] = d; rows[r] |= bit; cols[c] |= bit; boxes[b] |= bit
                rec()
                grid[best] = 0; rows[r] &= ~bit; cols[c] &= ~bit; boxes[b] &= ~bit
                if count >= limit { return }
            }
        }
    }

    static func fullGrid<R: SudokuRandom>(_ G: SudokuGeom, _ rnd: inout R) -> [Int] {
        var g = [Int](repeating: 0, count: G.C)
        let digits = Array(1...G.N)
        func ok(_ i: Int, _ d: Int) -> Bool {
            for p in G.PEERS[i] where g[p] == d { return false }
            return true
        }
        func rec(_ i: Int) -> Bool {
            if i == G.C { return true }
            var order = digits
            shuffle(&order, &rnd)
            for d in order where ok(i, d) {
                g[i] = d
                if rec(i + 1) { return true }
            }
            g[i] = 0
            return false
        }
        _ = rec(0)
        return g
    }

    // MARK: Logic solver for grading

    /// level: 1 singles, 2 locked candidates, 3 pairs/triples, 9 needs more.
    static func gradePuzzle(_ G: SudokuGeom, _ puz: [Int]) -> (solved: Bool, level: Int) {
        let N = G.N, C = G.C
        var vals = puz
        var cand = [Int](repeating: 0, count: C)
        for i in 0..<C { cand[i] = vals[i] != 0 ? 0 : G.FULL }
        for i in 0..<C where vals[i] != 0 { for p in G.PEERS[i] { cand[p] &= ~(1 << vals[i]) } }
        var left = 0
        for i in 0..<C where vals[i] == 0 { left += 1 }
        var level = 0

        func place(_ i: Int, _ d: Int) {
            vals[i] = d; cand[i] = 0; left -= 1
            for p in G.PEERS[i] { cand[p] &= ~(1 << d) }
        }

        func singles() -> Bool {
            var any = false
            for i in 0..<C where vals[i] == 0 && cand[i].nonzeroBitCount == 1 {
                place(i, lowDigit(cand[i])); any = true
            }
            for u in G.units {
                for d in 1...N {
                    let bit = 1 << d
                    var pos = -1, n = 0, placed = false
                    for i in u {
                        if vals[i] == d { placed = true; break }
                        if cand[i] & bit != 0 { n += 1; pos = i }
                    }
                    if !placed && n == 1 { place(pos, d); any = true }
                }
            }
            return any
        }

        func locked() -> Bool {
            var changed = false
            // pointing: digit in a box confined to one row/col
            for b in G.boxes {
                for d in 1...N {
                    let bit = 1 << d
                    let ps = b.filter { cand[$0] & bit != 0 }
                    if ps.count < 2 { continue }
                    let r = G.ROW[ps[0]], c = G.COL[ps[0]], box = G.BOX[ps[0]]
                    if ps.allSatisfy({ G.ROW[$0] == r }) {
                        for i in G.rows[r] where G.BOX[i] != box && cand[i] & bit != 0 { cand[i] &= ~bit; changed = true }
                    }
                    if ps.allSatisfy({ G.COL[$0] == c }) {
                        for i in G.cols[c] where G.BOX[i] != box && cand[i] & bit != 0 { cand[i] &= ~bit; changed = true }
                    }
                }
            }
            // claiming: digit in a row/col confined to one box
            for line in G.rows + G.cols {
                for d in 1...N {
                    let bit = 1 << d
                    let ps = line.filter { cand[$0] & bit != 0 }
                    if ps.count < 2 { continue }
                    let bx = G.BOX[ps[0]]
                    if ps.allSatisfy({ G.BOX[$0] == bx }) {
                        for i in G.boxes[bx] where !line.contains(i) && cand[i] & bit != 0 { cand[i] &= ~bit; changed = true }
                    }
                }
            }
            return changed
        }

        func subsets() -> Bool {
            var changed = false
            for u in G.units {
                let open = u.filter { vals[$0] == 0 }
                // naked pairs / triples
                for k in 2...3 {
                    let pool = open.filter { let c = cand[$0].nonzeroBitCount; return c >= 2 && c <= k }
                    func combo(_ start: Int, _ chosen: [Int], _ mask: Int) {
                        if chosen.count == k {
                            if mask.nonzeroBitCount != k { return }
                            for i in open where !chosen.contains(i) && cand[i] & mask != 0 { cand[i] &= ~mask; changed = true }
                            return
                        }
                        var s = start
                        while s < pool.count {
                            let m = mask | cand[pool[s]]
                            if m.nonzeroBitCount <= k { combo(s + 1, chosen + [pool[s]], m) }
                            s += 1
                        }
                    }
                    combo(0, [], 0)
                }
                // hidden pairs
                var ds: [Int] = [], spots: [[Int]] = []
                for d in 1...N {
                    let ps = open.filter { cand[$0] & (1 << d) != 0 }
                    if ps.count == 2 { ds.append(d); spots.append(ps) }
                }
                for a in 0..<ds.count {
                    var b = a + 1
                    while b < ds.count {
                        let A = spots[a], B = spots[b]
                        if A[0] == B[0] && A[1] == B[1] {
                            let keep = (1 << ds[a]) | (1 << ds[b])
                            for i in A where cand[i] & ~keep != 0 { cand[i] &= keep; changed = true }
                        }
                        b += 1
                    }
                }
            }
            return changed
        }

        var guardCount = 0
        while left > 0 && guardCount < 2000 {
            guardCount += 1
            if singles() { level = max(level, 1); continue }
            if locked() { level = max(level, 2); continue }
            if subsets() { level = max(level, 3); continue }
            return (false, 9)
        }
        return (left == 0, max(level, 1))
    }

    // MARK: Levels

    /// target: clue count to dig down to (0 = as few as possible)
    struct Level: Sendable { var N: Int, target: Int, attempts: Int }

    static let levels: [String: Level] = [
        "k4": Level(N: 4, target: 7, attempts: 20),
        "k6": Level(N: 6, target: 15, attempts: 20),
        "easy": Level(N: 9, target: 38, attempts: 12),
        "medium": Level(N: 9, target: 30, attempts: 12),
        "hard": Level(N: 9, target: 25, attempts: 40),
        "expert": Level(N: 9, target: 0, attempts: 40),
    ]

    /// Whether a puzzle with this grade is the right kind for the level.
    static func accept(_ lv: String, _ grade: Int) -> Bool {
        switch lv {
        case "k4", "k6", "easy": grade <= 1
        case "medium": grade <= 2
        case "hard": grade >= 2 && grade <= 3
        default: grade == 9
        }
    }

    /// Picks the best fallback when no attempt is accepted.
    private static func score(_ lv: String, _ grade: Int, _ clues: Int) -> Int {
        if lv == "expert" { return grade * 100 - clues }
        if lv == "hard" { return (grade >= 2 && grade <= 3 ? 1000 : grade == 9 ? 500 : 0) - clues }
        return (accept(lv, grade) ? 1000 : 0) - clues
    }

    private static func digOnce<R: SudokuRandom>(_ G: SudokuGeom, _ rnd: inout R, target: Int) -> (sol: [Int], puz: [Int], clues: Int) {
        let sol = fullGrid(G, &rnd)
        var puz = sol
        var clues = G.C
        var order = Array(0..<G.C)
        shuffle(&order, &rnd)
        for i in order {
            if target != 0 && clues <= target { break }
            let keep = puz[i]
            puz[i] = 0
            if countSolutions(G, puz, limit: 2) != 1 { puz[i] = keep } else { clues -= 1 }
        }
        return (sol, puz, clues)
    }

    /// Makes a puzzle. `attempts` nil means the level's own count; `timeMs` stops trying after that long.
    static func generate<R: SudokuRandom>(_ lv: String, rnd: inout R, attempts: Int? = nil, timeMs: Double? = nil) -> SudokuPuzzle {
        let L = levels[lv] ?? levels["easy"]!
        let G = SudokuGeom.of(L.N)
        let tries = (attempts ?? 0) != 0 ? attempts! : L.attempts
        let t0 = Date()
        var best: SudokuPuzzle?
        var bestScore = Int.min
        for _ in 0..<tries {
            let p = digOnce(G, &rnd, target: L.target)
            let g = gradePuzzle(G, p.puz)
            let s = score(lv, g.level, p.clues)
            if best == nil || s > bestScore {
                bestScore = s
                best = SudokuPuzzle(sol: p.sol, puz: p.puz, clues: p.clues, grade: g.level, level: lv, N: L.N, daily: nil)
            }
            if accept(lv, g.level) { break }
            if let timeMs, timeMs != 0, Date().timeIntervalSince(t0) * 1000 > timeMs { break }
        }
        return best!
    }

    /// Makes a puzzle from the system's random numbers.
    static func generate(_ lv: String, timeMs: Double? = nil) -> SudokuPuzzle {
        var rnd = SudokuSystemRandom()
        return generate(lv, rnd: &rnd, timeMs: timeMs)
    }

    // MARK: Daily: same puzzle for everyone on a date. Difficulty rises through the week.

    private static let dailyByWeekday = ["expert", "easy", "easy", "medium", "medium", "hard", "hard"] // Sun..Sat

    /// The level of the Daily on a date written YYYY-MM-DD.
    static func dailyLevel(_ dateStr: String) -> String {
        let p = dateStr.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        guard p.count >= 3 else { return dailyByWeekday[0] }
        // days since 1970-01-01 (a Thursday), by the civil calendar: what Date.UTC gives in JavaScript
        var y = p[0]
        let m = p[1], d = p[2]
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        return dailyByWeekday[((days % 7) + 11) % 7]
    }

    static func daily(_ dateStr: String) -> SudokuPuzzle {
        let lv = dailyLevel(dateStr)
        var rnd = Mulberry32(seed: hashString("sudoku-daily-v1:" + dateStr))
        var p = generate(lv, rnd: &rnd, attempts: lv == "expert" ? 25 : levels[lv]!.attempts)
        p.daily = dateStr
        return p
    }
}
