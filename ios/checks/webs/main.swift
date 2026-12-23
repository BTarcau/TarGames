import AppKit

// Checks every web that ships, and the rules (see ios/check-webs.sh).

var problems = 0
func check(_ ok: Bool, _ what: @autoclosure () -> String) {
    if !ok { problems += 1; print("✗ " + what()) }
}

let puzzles = try JSONDecoder().decode([WebsPuzzle].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
check(Set(puzzles.map(\.id)).count == puzzles.count, "two webs share an id")
check(Set(puzzles.map { $0.clue.lowercased() }).count == puzzles.count, "two webs share a clue")
for level in WebsLevel.allCases { check(puzzles.contains { $0.level == level }, "no \(level) webs") }

// Words a spell checker doesn't know but that are right: design/webs/known-words.txt, one a line.
let known = Set((try? String(contentsOfFile: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "", encoding: .utf8))?
    .split(whereSeparator: \.isWhitespace).map { $0.uppercased() } ?? [])
let speller = NSSpellChecker.shared
func spelled(_ word: String) -> Bool {
    if known.contains(word) { return true }
    // names are only right with a capital
    return [word.lowercased(), word.capitalized].contains {
        speller.checkSpelling(of: $0, startingAt: 0, language: "en_US", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }
}

for p in puzzles {
    let g = p.grid, name = "\(p.id): "
    check(p.cols == p.level.cols && p.rows == p.level.rows, name + "wrong size")
    check(g.letters.count == p.cols * p.rows, name + "wrong number of letters")
    check(p.all.flatMap(\.cells).sorted() == Array(0..<(p.cols * p.rows)), name + "a square is missed or used twice")
    check(g.spans(p.bridge.cells), name + "the bridge doesn't cross the board")
    check(Set(p.all.map(\.letters)).count == p.all.count, name + "a word is there twice")
    var diagonals = Set<Int>()
    for w in p.all {
        check(w.letters.count >= WebsGame.shortest, name + "\(w.text) is too short")
        check(String(w.cells.map { g.letters[$0] }) == w.letters, name + "\(w.text) isn't what its squares say")
        for (a, b) in zip(w.cells, w.cells.dropFirst()) {
            check(g.touching(a, b), name + "\(w.text) jumps")
            if a / p.cols != b / p.cols, a % p.cols != b % p.cols {
                check(diagonals.insert(min(a / p.cols, b / p.cols) * p.cols + min(a % p.cols, b % p.cols)).inserted, name + "threads cross at \(w.text)")
            }
        }
        check(Set(g.traces(w.letters).map { $0.sorted() }).count == 1, name + "\(w.text) can be traced in two places")
        for part in w.text.split(separator: " ") { check(spelled(String(part)), name + "spelling: \(part)") }
        // a clue shouldn't give a word away
        let clue = p.clue.uppercased().split { !$0.isLetter }.map(String.init)
        check(!clue.contains(w.letters), name + "the clue says \(w.text)")
    }

    // play it through, words in any order
    var game = WebsGame(p)
    game.time = 60
    for w in p.all.shuffled() {
        check(!game.done, name + "finished early")
        let out = game.submit(w.cells, in: p) { _ in false }
        check(out == (w == p.bridge ? .bridge(w.text) : .theme(w.text)), name + "\(w.text) wasn't taken: \(out)")
    }
    check(game.done && game.points > 100, name + "not finished after every word")

    // hints alone finish it: each names a word that's still to find
    game = WebsGame(p)
    while !game.done {
        game.drops = 6
        check(game.useHint(in: p) && game.useHint(in: p), name + "no hint to give")
        guard game.canHint == false, let h = game.hint, let w = p.all.first(where: { $0.text == h.word }), !game.isFound(w) else {
            check(false, name + "a hint for nothing"); break
        }
        _ = game.submit(w.cells, in: p) { _ in false }
    }
    check(game.points == 50 || game.hintsUsed < 10, name + "hints cost nothing")
}

// the rules on a small made-up board:  P I N E
//                                      T S O L
let small = WebsPuzzle(id: "t", level: .easy, clue: "", cols: 4, rows: 2, letters: "PINETSOL",
                       bridge: WebsWord(text: "PINE", cells: [0, 1, 2, 3]), words: [WebsWord(text: "LOST", cells: [7, 6, 5, 4])])
var game = WebsGame(small)
check(game.submit([0, 1], in: small) { _ in true } == .short, "a short trace should be short")
check(game.submit([4, 5, 6, 7], in: small) { _ in false } == .unknown("TSOL"), "an unknown word should be unknown")
check(game.submit([6, 2, 3, 7], in: small) { _ in true } == .dew("ONEL") && game.drops == 1, "a real word should earn a drop")
check(game.submit([6, 2, 3, 7], in: small) { _ in true } == .again("ONEL") && game.drops == 1, "a word earns only once")
check(!game.canHint && !game.useHint(in: small), "a hint takes three drops")
game.drops = 4
check(game.useHint(in: small) && game.drops == 1 && game.hint == .init(word: "LOST"), "a hint takes three drops and skips the bridge")
check(game.submit([7, 6, 5, 4], in: small) { _ in false } == .theme("LOST") && game.hint == nil, "finding the word ends its hint")
check(game.submit([7, 6, 5, 4], in: small) { _ in true } == .again("LOST") && game.drops == 1, "a found word earns nothing more")
check(game.submit([4, 5, 6, 2], in: small) { _ in true } == .dew("TSON") && game.drops == 2, "a found word's letters still earn drops")
check(WebsGame.points(level: .easy, time: 0, hints: 0) == 150, "150 is the most")
check(WebsGame.points(level: .easy, time: 150, hints: 1) == 115, "half the time and one hint is 115")
check(WebsGame.points(level: .hard, time: 9999, hints: 0) == 100, "no speed bonus is 100")
check(WebsGame.points(level: .hard, time: 9999, hints: 20) == 50, "50 is the least")

if problems > 0 { print("\(problems) problems"); exit(1) }
print("✓ \(puzzles.count) webs, " + WebsLevel.allCases.map { l in "\(puzzles.filter { $0.level == l }.count) \(l.rawValue)" }.joined(separator: ", "))
