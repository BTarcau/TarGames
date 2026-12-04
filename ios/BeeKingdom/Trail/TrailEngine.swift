import Foundation

// Trail engine, the Swift twin of trail/engine.js: one path that visits every square of a grid
// exactly once, moving up, down, left or right, and passes the numbered squares in order.
// It must make exactly the same puzzle as the JS for the same seed, so the Daily is the same
// on the web and in the app (ios/check-trail.sh proves it). Foundation only: no SwiftUI or UIKit.

enum TrailEngine {

    // MARK: Seeded random numbers (the same 32-bit sums as the JS)

    /// The JS hashStr: over the string's UTF-16 units, as charCodeAt reads them.
    static func hashStr(_ s: String) -> UInt32 {
        let units = Array(s.utf16)
        var h: UInt32 = 1779033703 ^ UInt32(truncatingIfNeeded: units.count)
        for c in units {
            h = (h ^ UInt32(c)) &* 3432918353
            h = (h << 13) | (h >> 19)
        }
        return h
    }

    /// The JS rng(seed): each call gives a number from 0 up to (not including) 1.
    struct Rng: Sendable {
        var a: UInt32
        init(_ seed: UInt32) { a = seed }
        mutating func next() -> Double {
            a = a &+ 0x6D2B79F5
            var t = (a ^ (a >> 15)) &* (1 | a)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4294967296
        }
        /// Math.floor(rand() * n)
        mutating func below(_ n: Int) -> Int { Int((next() * Double(n)).rounded(.down)) }
    }

    /// Math.round: halves go up.
    private static func jsRound(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }

    // MARK: Grid

    /// The squares next to each square, in the JS order: up, down, left, right.
    static func neighbors(_ N: Int) -> [[Int]] {
        var out: [[Int]] = []
        out.reserveCapacity(N * N)
        for i in 0..<(N * N) {
            let r = i / N, c = i % N
            var n: [Int] = []
            if r > 0 { n.append(i - N) }
            if r < N - 1 { n.append(i + N) }
            if c > 0 { n.append(i - 1) }
            if c < N - 1 { n.append(i + 1) }
            out.append(n)
        }
        return out
    }

    static func adjacent(_ N: Int, _ a: Int, _ b: Int) -> Bool {
        guard a >= 0, b >= 0, a < N * N, b < N * N else { return false }
        let d = abs(a - b)
        return d == N || (d == 1 && a / N == b / N)
    }

    // MARK: A random path through every square

    /// Start from a back-and-forth path and apply many "backbite" moves: join one end to a square
    /// next to it, and reverse the part of the path in between.
    static func randomPath(_ N: Int, _ rand: inout Rng) -> [Int] {
        let C = N * N
        var path: [Int] = []
        path.reserveCapacity(C)
        for r in 0..<N { for k in 0..<N { path.append(r * N + (r % 2 == 1 ? N - 1 - k : k)) } }
        let nb = neighbors(N)
        var pos = [Int](repeating: 0, count: C)
        for k in 0..<C { pos[path[k]] = k }
        let moves = C * C * 3
        for _ in 0..<moves {
            if rand.next() < 0.5 {
                path.reverse()
                for k in 0..<C { pos[path[k]] = k }
            }
            let end = path[C - 1], before = path[C - 2]
            let opts = nb[end].filter { $0 != before }
            let x = opts[rand.below(opts.count)], k = pos[x]
            // path[k] is next to the end: reverse path[k+1 .. C-1]
            var a = k + 1, b = C - 1
            while a < b { path.swapAt(a, b); a += 1; b -= 1 }
            if k + 1 < C { for i in (k + 1)..<C { pos[path[i]] = i } }
        }
        if rand.next() < 0.5 { path.reverse() }
        return path
    }

    // MARK: Solver

    static func edgeKey(_ a: Int, _ b: Int) -> Int { a < b ? a * 4096 + b : b * 4096 + a }

    static func openNeighbors(_ N: Int, _ walls: [[Int]]) -> [[Int]] {
        let all = neighbors(N)
        if walls.isEmpty { return all }
        let w = Set(walls.map { edgeKey($0[0], $0[1]) })
        return all.enumerated().map { i, ns in ns.filter { !w.contains(edgeKey(i, $0)) } }
    }

    struct Solved: Sendable {
        var sols: [[Int]]
        /// false if it gave up after `budget` steps.
        var complete: Bool
    }

    /// Finds up to `limit` solutions. nums[i] is the number on square i, or 0.
    /// walls: pairs of squares the trail may not cross between.
    static func solve(_ N: Int, _ nums: [Int], limit: Int, budget: Int = 2_000_000, walls: [[Int]] = []) -> Solved {
        var s = Solver(N: N, nums: nums, limit: limit, budget: budget, nb: openNeighbors(N, walls))
        defer { s.free() }
        return s.run()
    }

    /// The search itself. It runs millions of steps for a 10x10, so its lists are plain memory
    /// (no bounds checks): each square's open neighbors sit four to a row in `nb`.
    private struct Solver {
        let C: Int, limit: Int, budget: Int
        let nums: UnsafeMutablePointer<Int32>, nb: UnsafeMutablePointer<Int32>, nbCount: UnsafeMutablePointer<Int32>
        let used: UnsafeMutablePointer<Bool>, seen: UnsafeMutablePointer<Int>
        let path: UnsafeMutablePointer<Int32>, stack: UnsafeMutablePointer<Int32>
        var start = -1, endCell = -1
        var count = 0, sols: [[Int]] = [], steps = 0, stamp = 0

        init(N: Int, nums list: [Int], limit: Int, budget: Int, nb lists: [[Int]]) {
            C = N * N
            self.limit = limit; self.budget = budget
            nums = .allocate(capacity: C); nb = .allocate(capacity: C * 4); nbCount = .allocate(capacity: C)
            used = .allocate(capacity: C); seen = .allocate(capacity: C)
            path = .allocate(capacity: C); stack = .allocate(capacity: C + 1)
            var K = 0
            for i in 0..<C {
                nums[i] = Int32(list[i]); used[i] = false; seen[i] = 0
                nbCount[i] = Int32(lists[i].count)
                for (k, y) in lists[i].enumerated() { nb[i * 4 + k] = Int32(y) }
                if list[i] != 0 {
                    K = max(K, list[i])
                    if list[i] == 1 { start = i }
                }
            }
            endCell = list.firstIndex(of: K) ?? -1
        }

        func free() {
            nums.deallocate(); nb.deallocate(); nbCount.deallocate(); used.deallocate(); seen.deallocate()
            path.deallocate(); stack.deallocate()
        }

        mutating func run() -> Solved {
            if start < 0 || endCell < 0 { return Solved(sols: [], complete: true) }
            used[start] = true
            path[0] = Int32(start)
            count = 1
            dfs(start, 2)
            return Solved(sols: sols, complete: steps <= budget)
        }

        // Every unused square must still be reachable from the head, and no unused square may be a
        // dead end (fewer than two free sides), except the last number's square, which ends the path.
        mutating func ok(_ head: Int) -> Bool {
            stamp += 1
            var reach = 0, top = 0
            stack[0] = Int32(head)
            top = 1
            seen[head] = stamp
            while top > 0 {
                top -= 1
                let x = Int(stack[top])
                for k in 0..<Int(nbCount[x]) {
                    let y = Int(nb[x * 4 + k])
                    if !used[y] && seen[y] != stamp {
                        seen[y] = stamp
                        reach += 1
                        stack[top] = Int32(y)
                        top += 1
                    }
                }
            }
            if reach != C - count { return false }
            var deadEnds = 0
            for i in 0..<C where !used[i] {
                var free = 0
                for k in 0..<Int(nbCount[i]) {
                    let y = Int(nb[i * 4 + k])
                    if !used[y] || y == head { free += 1 }
                }
                if free < 2 {
                    if i != endCell {
                        if free == 0 { return false }
                        deadEnds += 1
                        if deadEnds > 1 { return false }
                    } else if free == 0 { return false }
                }
            }
            return true
        }

        mutating func dfs(_ head: Int, _ next: Int32) {
            if sols.count >= limit { return }
            steps += 1
            if steps > budget { return }
            if count == C {
                if head == endCell { sols.append((0..<C).map { Int(path[$0]) }) }
                return
            }
            for k in 0..<Int(nbCount[head]) {
                let y = Int(nb[head * 4 + k])
                if used[y] { continue }
                let n = nums[y]
                if n != 0 && n != next { continue }
                if y == endCell && count != C - 1 { continue }
                used[y] = true
                path[count] = Int32(y)
                count += 1
                if ok(y) { dfs(y, n != 0 ? next + 1 : next) }
                count -= 1
                used[y] = false
                if sols.count >= limit { return }
            }
        }
    }

    // MARK: Puzzles

    // easy: 7x7; hard: 10x10. Both have walls: a wall between two squares means the trail can't
    // go straight from one to the other. daily: 6x6, numbers only.
    struct Level: Sendable {
        var N: Int
        var start: Int
        var walls = false
        var wallStart = 0.0
    }

    static let levels: [String: Level] = [
        "easy": Level(N: 7, start: 5, walls: true, wallStart: 0.25),
        "hard": Level(N: 10, start: 6, walls: true, wallStart: 0.3),
        "daily": Level(N: 6, start: 6)
    ]

    /// A puzzle, with the same field names as the JS object (it is saved as "trail-next-<mode>").
    struct Puzzle: Codable, Sendable, Equatable {
        var N: Int
        var level: String
        var nums: [Int]
        var sol: [Int]
        var K: Int
        var walls: [[Int]]?
        var daily: String?
    }

    struct Failure: Error {}

    private static func firstDifference(_ a: [Int], _ b: [Int]) -> Int? {
        for k in 0..<a.count where a[k] != b[k] { return k }
        return nil
    }

    private static func place(_ marks: [Int], on sol: [Int], _ C: Int) -> [Int] {
        var nums = [Int](repeating: 0, count: C)
        for (k, p) in marks.sorted().enumerated() { nums[sol[p]] = k + 1 }
        return nums
    }

    /// Spread the starting numbers evenly along the path, with a little jitter. (A list without
    /// repeats, standing in for the JS Set.)
    private static func spreadMarks(_ L: Level, _ C: Int, _ rand: inout Rng) -> [Int] {
        var marks = [0, C - 1]
        let gap = Double(C - 1) / Double(L.start - 1)
        if L.start > 2 {
            for k in 1..<(L.start - 1) {
                let m = max(1, min(C - 2, jsRound(Double(k) * gap + (rand.next() - 0.5) * gap * 0.6)))
                if !marks.contains(m) { marks.append(m) }
            }
        }
        return marks
    }

    private static func makeWalled(_ level: String, _ rand: inout Rng) throws -> Puzzle {
        guard let L = levels[level] else { throw Failure() }
        let N = L.N, C = N * N, nbs = neighbors(N)
        for _ in 0..<20 {
            let sol = randomPath(N, &rand)
            let marks = spreadMarks(L, C, &rand)
            let nums = place(marks, on: sol, C)
            var onPath = Set<Int>()
            for k in 1..<C { onPath.insert(edgeKey(sol[k - 1], sol[k])) }
            var free: [[Int]] = [] // edges the answer never crosses: the only places a wall can go
            for i in 0..<C { for j in nbs[i] where i < j && !onPath.contains(edgeKey(i, j)) { free.append([i, j]) } }
            var walls: [[Int]] = [], walled = Set<Int>()
            func addWall(_ a: Int, _ b: Int) -> Bool {
                let k = edgeKey(a, b)
                if walled.contains(k) || onPath.contains(k) { return false }
                walled.insert(k)
                walls.append(a < b ? [a, b] : [b, a])
                return true
            }
            // a few walls to start with, so the search has less to try
            var n = jsRound(Double(free.count) * L.wallStart)
            while n > 0 {
                let e = free[rand.below(free.count)]
                if addWall(e[0], e[1]) { n -= 1 }
            }
            for _ in 0..<(free.count + 5) {
                let r = solve(N, nums, limit: 2, budget: 400_000, walls: walls)
                if r.complete && r.sols.count == 1 {
                    return Puzzle(N: N, level: level, nums: nums, sol: r.sols[0], K: marks.count, walls: walls)
                }
                if let alt = r.sols.first(where: { $0 != sol }), let d = firstDifference(alt, sol) {
                    if d > 0 { _ = addWall(alt[d - 1], alt[d]) }
                    continue
                }
                // Too many ways to search through: add a few walls where the answer doesn't go.
                var tried = 0, added = 0
                while tried < 50 && added < 3 {
                    let e = free[rand.below(free.count)]
                    if addWall(e[0], e[1]) { added += 1 }
                    tried += 1
                }
            }
        }
        throw Failure()
    }

    private static func makeNumbered(_ level: String, _ rand: inout Rng) throws -> Puzzle {
        guard let L = levels[level] else { throw Failure() }
        let N = L.N, C = N * N
        for _ in 0..<20 {
            let sol = randomPath(N, &rand)
            var marks = spreadMarks(L, C, &rand)
            var nums = place(marks, on: sol, C)
            // Add a number where another solution first strays from ours, until only ours is left.
            for _ in 0...C {
                let r = solve(N, nums, limit: 2)
                if !r.complete { break }
                if r.sols.count == 1 {
                    return Puzzle(N: N, level: level, nums: nums, sol: r.sols[0], K: marks.count)
                }
                guard let alt = r.sols.first(where: { $0 != sol }), let d = firstDifference(alt, sol) else { break }
                // Best: a number that the other solution would pass out of order, which rules it out.
                var altPos = [Int](repeating: 0, count: C)
                for (k, x) in alt.enumerated() { altPos[x] = k }
                let sorted = marks.sorted()
                func kills(_ j: Int) -> Bool { // with sol[j] numbered too, does alt still pass the numbers in order?
                    let order = (sorted + [j]).sorted().map { altPos[sol[$0]] }
                    for k in 1..<order.count where order[k] < order[k - 1] { return true }
                    return false
                }
                var pick = -1, fallback = -1
                if C > 2 {
                    for j in 1..<(C - 1) {
                        if marks.contains(j) || alt[j] == sol[j] { continue }
                        func closer(_ p: Int) -> Bool { p < 0 || abs(j - d) < abs(p - d) }
                        if kills(j) { if closer(pick) { pick = j } } else if closer(fallback) { fallback = j }
                    }
                }
                if pick < 0 { pick = fallback }
                if pick < 0 { break }
                marks.append(pick)
                nums = place(marks, on: sol, C)
            }
        }
        throw Failure()
    }

    private static func make(_ level: String, _ rand: inout Rng) throws -> Puzzle {
        guard let L = levels[level] else { throw Failure() }
        return L.walls ? try makeWalled(level, &rand) : try makeNumbered(level, &rand)
    }

    /// A puzzle for "easy", "hard" or "daily". With no seed, a random one.
    static func generate(_ level: String, seed: UInt32? = nil) throws -> Puzzle {
        var rand = Rng(seed ?? UInt32.random(in: 0...UInt32.max))
        return try make(level, &rand)
    }

    /// The Daily for a date like "2026-12-03": the same puzzle for everyone.
    static func daily(_ dateStr: String) throws -> Puzzle {
        var rand = Rng(hashStr("trail-daily-" + dateStr))
        var p = try make("daily", &rand)
        p.daily = dateStr
        return p
    }
}
