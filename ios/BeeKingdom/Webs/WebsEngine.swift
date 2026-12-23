import Foundation

// Webs' rules, with no screens in them: the puzzle, the board's shape, one game's progress and its
// points. design/webs/make (the board maker) and ios/check-webs.sh (the checks) build this same file.
//
// A board is a grid of letters. Its theme words, and the "bridge" (the word or phrase that names the
// theme and runs from one side of the board to the other, like the first line a spider lays), use
// every letter exactly once. Words turn any way between touching letters, corners included.

enum WebsLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy, medium, hard

    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    var cols: Int { self == .easy ? 5 : 6 }
    var rows: Int { switch self { case .easy: 6; case .medium: 7; case .hard: 8 } }
    /// The speed bonus runs out after this many seconds.
    var bonusTime: Int { switch self { case .easy: 300; case .medium: 600; case .hard: 900 } }
    /// The level's Game Center leaderboard; it must match App Store Connect.
    var leaderboardID: String { "webs." + rawValue }
}

struct WebsWord: Codable, Equatable, Sendable {
    /// As it's shown: "SPIDER WEB".
    var text: String
    /// The squares it runs through, in order (row × cols + column).
    var cells: [Int]
    /// Its letters alone: "SPIDERWEB".
    var letters: String { text.filter { $0 != " " } }
}

struct WebsPuzzle: Codable, Identifiable, Equatable, Sendable {
    /// Stays the same if the puzzles are put in another order, so saved games stay with their puzzle.
    var id: String
    var level: WebsLevel
    var clue: String
    var cols: Int
    var rows: Int
    /// Row by row.
    var letters: String
    var bridge: WebsWord
    var words: [WebsWord]

    /// The bridge, then the theme words.
    var all: [WebsWord] { [bridge] + words }
    var grid: WebsGrid { WebsGrid(cols: cols, rows: rows, letters: Array(letters)) }
}

struct WebsGrid: Sendable {
    var cols: Int
    var rows: Int
    var letters: [Character]

    func touching(_ a: Int, _ b: Int) -> Bool {
        a != b && abs(a / cols - b / cols) <= 1 && abs(a % cols - b % cols) <= 1
    }

    func neighbours(_ c: Int) -> [Int] {
        var out: [Int] = []
        let r = c / cols, k = c % cols
        for y in max(0, r - 1)...min(rows - 1, r + 1) {
            for x in max(0, k - 1)...min(cols - 1, k + 1) where y != r || x != k { out.append(y * cols + x) }
        }
        return out
    }

    /// Every way to trace a word, each as its squares in order.
    func traces(_ word: String) -> [[Int]] {
        let want = Array(word)
        guard !want.isEmpty else { return [] }
        var out: [[Int]] = [], path: [Int] = []
        func go(_ c: Int) {
            path.append(c)
            defer { path.removeLast() }
            if path.count == want.count { out.append(path); return }
            for n in neighbours(c) where letters[n] == want[path.count] && !path.contains(n) { go(n) }
        }
        for c in letters.indices where letters[c] == want[0] { go(c) }
        return out
    }

    /// True when the squares reach both the left and right sides, or both the top and the bottom.
    func spans(_ cells: [Int]) -> Bool {
        let x = Set(cells.map { $0 % cols }), y = Set(cells.map { $0 / cols })
        return (x.contains(0) && x.contains(cols - 1)) || (y.contains(0) && y.contains(rows - 1))
    }
}

/// One puzzle's progress, as it's saved.
struct WebsGame: Codable, Equatable, Sendable {
    struct Hint: Codable, Equatable, Sendable {
        var word: String
        /// False: the word's letters are ringed. True: its thread is shown too.
        var ordered = false
    }

    enum Outcome: Equatable {
        case theme(String), bridge(String)
        /// A real word that isn't part of the theme: it earns a dewdrop.
        case dew(String)
        case again(String), short, unknown(String)
    }

    static let dropsPerHint = 3
    static let shortest = 4

    var id: String
    var found: [String] = []      // WebsWord.text, in the order they were found
    var others: [String] = []     // the words that earned dewdrops
    var drops = 0
    var hintsUsed = 0
    var hint: Hint?
    var time = 0
    var done = false
    var points = 0

    init(_ puzzle: WebsPuzzle) { id = puzzle.id }

    var canHint: Bool { !done && drops >= Self.dropsPerHint && hint?.ordered != true }

    func isFound(_ word: WebsWord) -> Bool { found.contains(word.text) }

    /// The squares found words already use: they can't be traced again.
    func used(in puzzle: WebsPuzzle) -> Set<Int> {
        Set(puzzle.all.filter(isFound).flatMap(\.cells))
    }

    /// Takes a finished trace. `isWord` says whether something off the theme is a real word.
    mutating func submit(_ path: [Int], in puzzle: WebsPuzzle, isWord: (String) -> Bool) -> Outcome {
        let grid = puzzle.grid
        let text = String(path.map { grid.letters[$0] })
        let spot = Set(path)
        if !done, let hit = puzzle.all.first(where: { !isFound($0) && $0.letters == text && Set($0.cells) == spot }) {
            found.append(hit.text)
            if hint?.word == hit.text { hint = nil }
            if found.count == puzzle.all.count {
                done = true
                points = Self.points(level: puzzle.level, time: time, hints: hintsUsed)
            }
            return hit.text == puzzle.bridge.text ? .bridge(hit.text) : .theme(hit.text)
        }
        if text.count < Self.shortest { return .short }
        if others.contains(text) { return .again(text) }
        guard !done, isWord(text) else { return .unknown(text) }
        others.append(text)
        drops += 1
        return .dew(text)
    }

    /// Spends three dewdrops: rings the letters of a word still to find, or, when one is ringed
    /// already, shows how its thread runs. The bridge comes last.
    @discardableResult
    mutating func useHint(in puzzle: WebsPuzzle) -> Bool {
        guard canHint else { return false }
        if hint != nil {
            hint?.ordered = true
        } else {
            guard let word = (puzzle.words + [puzzle.bridge]).first(where: { !isFound($0) }) else { return false }
            hint = Hint(word: word.text)
        }
        drops -= Self.dropsPerHint
        hintsUsed += 1
        return true
    }

    /// 100 for the web, up to 50 more for speed, 10 off for each hint, never under 50.
    static func points(level: WebsLevel, time: Int, hints: Int) -> Int {
        let left = max(0, level.bonusTime - time)
        return max(50, 100 + 50 * left / level.bonusTime - 10 * hints)
    }
}

/// The first solve of each puzzle, kept for good: solving it again never changes it.
struct WebsScore: Codable, Equatable, Sendable {
    var points: Int
    var time: Int
    var hints: Int
}
