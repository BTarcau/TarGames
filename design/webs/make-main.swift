import Foundation

// Webs' board maker: lays out each theme in design/webs/themes.txt and writes
// ios/BeeKingdom/Webs/webs.json. Run design/webs/make.sh. The same themes give the same boards.
//
// For each theme it finds many boards that keep the rules, then picks one as hard as its place in
// the level calls for:
//   - the words and the bridge fill the board, each letter used once
//   - the bridge runs from side to side or top to bottom
//   - no two threads cross
//   - each word can be traced in only one place, so the player is never "wrong" for finding it

struct Random: RandomNumberGenerator {
    var state: UInt64
    init(_ text: String) { state = text.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

struct Theme: Sendable { var level: WebsLevel; var sly: Int; var clue: String; var bridge: String; var words: [String] }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("make webs: " + message + "\n").utf8))
    exit(1)
}

func readThemes(_ path: String) -> [Theme] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("can't read \(path)") }
    return text.split(separator: "\n").filter { !$0.hasPrefix("#") && $0.contains("|") }.map { line in
        let p = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard p.count == 5, let level = WebsLevel(rawValue: p[0]), let sly = Int(p[1]) else { fail("bad line: \(line)") }
        let t = Theme(level: level, sly: sly, clue: p[2], bridge: p[3], words: p[4].split(separator: " ").map(String.init))
        let count = ([t.bridge] + t.words).joined().filter { $0 != " " }.count
        if count != level.cols * level.rows { fail("\(t.bridge): \(count) letters, not \(level.cols * level.rows)") }
        return t
    }
}

struct Board { var paths: [[Int]]; var letters: [Character]; var twist: Double; var falseStarts: Int
    var hardness: Double { twist * 10 + Double(min(falseStarts, 40)) * 0.15 } }

/// The shape of one level's board. Sets of squares are bits in a UInt64 (48 squares at most), which
/// is what makes trying thousands of layouts quick.
struct Shape {
    let cols: Int, rows: Int, n: Int
    let around: [UInt64]
    let left: UInt64, right: UInt64, top: UInt64, bottom: UInt64

    init(_ level: WebsLevel) {
        cols = level.cols; rows = level.rows; n = cols * rows
        let g = WebsGrid(cols: cols, rows: rows, letters: [])
        around = (0..<n).map { g.neighbours($0).reduce(0) { $0 | 1 << UInt64($1) } }
        var l: UInt64 = 0, r: UInt64 = 0, t: UInt64 = 0, b: UInt64 = 0
        for c in 0..<n {
            let bit: UInt64 = 1 << UInt64(c)
            if c % cols == 0 { l |= bit }
            if c % cols == cols - 1 { r |= bit }
            if c / cols == 0 { t |= bit }
            if c / cols == rows - 1 { b |= bit }
        }
        (left, right, top, bottom) = (l, r, t, b)
    }

    func spans(_ m: UInt64) -> Bool { (m & left != 0 && m & right != 0) || (m & top != 0 && m & bottom != 0) }

    /// The 2×2 block (its top left square's bit) a diagonal step runs through; 0 for a straight step.
    @inline(__always) func block(_ a: Int, _ b: Int) -> UInt64 {
        let ac = a % cols, bc = b % cols, ar = a / cols, br = b / cols
        return ar != br && ac != bc ? 1 << UInt64(min(ar, br) * cols + min(ac, bc)) : 0
    }
}

@inline(__always) func pick(_ m: UInt64, _ rng: inout Random) -> Int {
    var m = m
    for _ in 0..<Int(rng.next() % UInt64(m.nonzeroBitCount)) { m &= m - 1 }
    return m.trailingZeroBitCount
}

/// How many places a word can be traced in, counting the same squares in another order as one.
/// Stops at two.
func places(_ word: [UInt8], _ letters: [UInt8], _ s: Shape) -> Int {
    var first: UInt64 = 0, more = false
    func go(_ c: Int, _ at: Int, _ used: UInt64) {
        if more { return }
        let used = used | 1 << UInt64(c)
        if at == word.count - 1 {
            if first == 0 { first = used } else if first != used { more = true }
            return
        }
        var next = s.around[c] & ~used
        while next != 0 {
            let k = next.trailingZeroBitCount
            next &= next - 1
            if letters[k] == word[at + 1] { go(k, at + 1, used) }
        }
    }
    for c in 0..<s.n where letters[c] == word[0] { go(c, 0, 0) }
    return more ? 2 : first == 0 ? 0 : 1
}

/// Tries once to lay the words out; words[0] is the bridge. Gives up soon: starting again is
/// quicker than digging out of a bad start.
func layOut(_ words: [[UInt8]], _ s: Shape, _ rng: inout Random) -> Board? {
    let all: UInt64 = (1 << UInt64(s.n)) - 1
    var paths = [[Int]](repeating: [], count: words.count)
    var budget = 150

    /// A random path of `length` with square `through` at place `at`.
    func path(length: Int, through: Int, at: Int, free: UInt64, crossed: UInt64) -> (cells: [Int], mask: UInt64, blocks: UInt64)? {
        for _ in 0..<4 {
            var mask: UInt64 = 1 << UInt64(through), blocks = crossed
            var front: [Int] = [], back: [Int] = [], ok = true
            func grow(_ side: inout [Int]) {
                let end = side.last ?? through
                var can = s.around[end] & free & ~mask, open: UInt64 = 0
                while can != 0 {
                    let k = can.trailingZeroBitCount
                    can &= can - 1
                    if s.block(end, k) & blocks == 0 { open |= 1 << UInt64(k) }
                }
                if open == 0 { ok = false; return }
                let k = pick(open, &rng)
                blocks |= s.block(end, k)
                mask |= 1 << UInt64(k)
                side.append(k)
            }
            for _ in 0..<at where ok { grow(&front) }
            for _ in 0..<(length - 1 - at) where ok { grow(&back) }
            if ok { return (front.reversed() + [through] + back, mask, blocks) }
        }
        return nil
    }

    /// Every island of empty squares must be some of the words left, exactly.
    func possible(_ left: [Int], _ free: UInt64) -> Bool {
        var sums: UInt64 = 1
        for w in left { sums |= sums << UInt64(words[w].count) }
        var rest = free
        while rest != 0 {
            var island: UInt64 = rest & (~rest + 1), edge = island
            while edge != 0 {
                var grown: UInt64 = 0
                while edge != 0 { grown |= s.around[edge.trailingZeroBitCount]; edge &= edge - 1 }
                edge = grown & rest & ~island
                island |= edge
            }
            if sums >> UInt64(island.nonzeroBitCount) & 1 == 0 { return false }
            rest &= ~island
        }
        return true
    }

    func fill(_ left: [Int], _ free: UInt64, _ crossed: UInt64) -> Bool {
        if left.isEmpty { return true }
        budget -= 1
        if budget < 0 || !possible(left, free) { return false }
        // the empty square with the fewest ways out goes first
        var spot = 0, ways = 9, rest = free
        while rest != 0 {
            let c = rest.trailingZeroBitCount
            rest &= rest - 1
            let w = (s.around[c] & free).nonzeroBitCount
            if w < ways { (spot, ways) = (c, w) }
        }
        for w in left.shuffled(using: &rng) {
            for _ in 0..<4 {
                let at = Int(rng.next() % UInt64(words[w].count))
                guard let p = path(length: words[w].count, through: spot, at: at, free: free, crossed: crossed) else { continue }
                paths[w] = p.cells
                if fill(left.filter { $0 != w }, free & ~p.mask, p.blocks) { return true }
                if budget < 0 { return false }
            }
        }
        return false
    }

    // The bridge starts on a side and must reach the one across.
    let sides = s.left | s.right | s.top | s.bottom
    var free = all, crossed: UInt64 = 0
    for _ in 0..<200 {
        if let p = path(length: words[0].count, through: pick(sides, &rng), at: 0, free: all, crossed: 0), s.spans(p.mask) {
            paths[0] = p.cells
            free = all & ~p.mask
            crossed = p.blocks
            break
        }
    }
    guard free != all, fill(Array(1..<words.count), free, crossed) else { return nil }

    var letters = [UInt8](repeating: 0, count: s.n)
    for (w, cells) in paths.enumerated() { for (k, c) in cells.enumerated() { letters[c] = words[w][k] } }

    // one place only for each word
    for word in words where places(word, letters, s) != 1 { return nil }

    // how much the threads turn, and how often a word seems to start where it doesn't
    let done = WebsGrid(cols: s.cols, rows: s.rows, letters: letters.map { Character(UnicodeScalar($0)) })
    var turns = 0, chances = 0, starts = 0
    for (w, cells) in paths.enumerated() {
        for k in 1..<(cells.count - 1) {
            chances += 1
            let a = cells[k] - cells[k - 1], b = cells[k + 1] - cells[k]
            if a != b { turns += 1 }
        }
        starts += done.traces(String(decoding: words[w].prefix(3), as: UTF8.self)).filter { $0 != Array(cells.prefix(3)) }.count
    }
    return Board(paths: paths, letters: done.letters, twist: Double(turns) / Double(chances), falseStarts: starts)
}

let args = CommandLine.arguments
guard args.count == 3 else { fail("usage: make themes.txt webs.json") }

/// One theme to lay out, and how far up its level it comes (0 first, 1 last).
struct Job: Sendable { var theme: Theme; var place: Int; var climb: Double }

let themes = readThemes(args[1])
let jobs: [Job] = WebsLevel.allCases.flatMap { level in
    let set = themes.enumerated().filter { $0.element.level == level }
        .sorted { ($0.element.sly, $0.offset) < ($1.element.sly, $1.offset) }.map(\.element)
    return set.enumerated().map { Job(theme: $1, place: $0, climb: set.count > 1 ? Double($0) / Double(set.count - 1) : 0) }
}

/// Nil when no board keeps the rules: the theme is left out and named at the end.
func make(_ job: Job) -> WebsPuzzle? {
    let t = job.theme, shape = Shape(t.level)
    // each theme has its own random numbers, so it gets the same board whatever else is in the file
    var rng = Random(t.level.rawValue + t.bridge)
    let words = ([t.bridge] + t.words).map { Array($0.utf8.filter { $0 != 32 }) }
    var boards: [Board] = [], tries = 0
    while boards.count < 100 && tries < 100_000 {
        tries += 1
        if let b = layOut(words, shape, &rng) { boards.append(b) }
    }
    guard !boards.isEmpty else {
        FileHandle.standardError.write(Data("NO BOARD: \(t.level.rawValue) | \(t.bridge)\n".utf8))
        return nil
    }
    boards.sort { $0.hardness < $1.hardness }
    // easy takes the plainest boards it found, hard the most tangled; each level climbs a little
    let want: Double = switch t.level { case .easy: 0.2 * job.climb; case .medium: 0.3 + 0.3 * job.climb; case .hard: 0.7 + 0.28 * job.climb }
    let b = boards[Int(want * Double(boards.count - 1))]
    FileHandle.standardError.write(Data("\(t.level.rawValue) \(job.place + 1): \(t.bridge), \(boards.count) boards in \(tries) tries, turns \(Int(b.twist * 100))%, false starts \(b.falseStarts)\n".utf8))
    return WebsPuzzle(id: t.level.rawValue.prefix(1) + "-" + t.bridge.lowercased().replacingOccurrences(of: " ", with: "-"),
                      level: t.level, clue: t.clue, cols: shape.cols, rows: shape.rows, letters: String(b.letters),
                      bridge: WebsWord(text: t.bridge, cells: b.paths[0]),
                      words: zip(t.words, b.paths.dropFirst()).map { WebsWord(text: $0, cells: $1) })
}

// Four at a time (WEBS_THREADS to change it), so the Mac stays usable.
final class Shared: @unchecked Sendable {
    private let lock = NSLock()
    private var next = 0
    var made: [WebsPuzzle?]
    init(_ n: Int) { made = Array(repeating: nil, count: n) }
    func take() -> Int? { lock.withLock { next < made.count ? { next += 1; return next - 1 }() : nil } }
    func put(_ i: Int, _ p: WebsPuzzle?) { lock.withLock { made[i] = p } }
}
let shared = Shared(jobs.count)
DispatchQueue.concurrentPerform(iterations: Int(ProcessInfo.processInfo.environment["WEBS_THREADS"] ?? "") ?? 4) { _ in
    while let i = shared.take() { shared.put(i, make(jobs[i])) }
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
let lines = shared.made.compactMap { $0 }.map { String(decoding: try! encoder.encode($0), as: UTF8.self) }
try! ("[\n" + lines.joined(separator: ",\n") + "\n]\n").write(toFile: args[2], atomically: true, encoding: .utf8)
print("wrote \(lines.count) webs" + (lines.count < jobs.count ? "; \(jobs.count - lines.count) themes have no board (NO BOARD above): change their words or take them out" : ""))
