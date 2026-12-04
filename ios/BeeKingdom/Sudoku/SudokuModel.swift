import SwiftUI

// Sudoku's game state and rules of play: the Swift twin of the script in sudoku/index.html.
// Saved data goes through TGStore under the web's own key names and JSON shapes ("sudoku-…").

// MARK: - Modes

enum SudokuModes {
    static let all = ["daily", "easy", "medium", "hard", "expert", "k4", "k6"]
    static let play = ["daily", "easy", "medium", "hard", "expert"]
    static let kids = ["k4", "k6"]

    static func name(_ mode: String) -> String {
        switch mode {
        case "daily": "Daily"
        case "easy": "Easy"
        case "medium": "Medium"
        case "hard": "Hard"
        case "expert": "Expert"
        case "k4": "4×4"
        case "k6": "6×6"
        default: mode
        }
    }

    /// "daily", "classic" or "kids"
    static func group(_ mode: String) -> String {
        mode == "daily" ? "daily" : kids.contains(mode) ? "kids" : "classic"
    }
}

// MARK: - Saved shapes

/// One game, saved as "sudoku-g-<mode>" exactly as the web saves it. The home screen reads
/// `daily` and `done` from the Daily's save for its "done" dot.
struct SudokuGame: Codable, Sendable, Equatable {
    struct Snap: Codable, Sendable, Equatable { var v: [Int]; var n: [Int] }

    var mode: String
    var N: Int
    var level: String
    var daily: String?
    var sol: [Int]
    var given: [Bool]
    var vals: [Int]
    /// pencil marks: bit d set means d is noted
    var notes: [Int]
    var hist: [Snap]
    var mistakes: Int
    /// Reveals
    var hints: Int
    var usedNotes: Bool
    var time: Int
    var done: Bool
    /// counted as a game played in the stats
    var counted: Bool
    var started: Bool?
    var helps: Int?
    var isBest: Bool?
    var prevBest: Int?
    var bestOk: Bool?

    init(mode: String, puzzle p: SudokuPuzzle) {
        self.mode = mode
        N = p.N; level = p.level; daily = p.daily; sol = p.sol
        given = p.puz.map { $0 > 0 }
        vals = p.puz
        notes = [Int](repeating: 0, count: p.N * p.N)
        hist = []
        mistakes = 0; hints = 0; usedNotes = false; time = 0; done = false; counted = false
    }

    /// Something has been entered, noted or counted.
    var touched: Bool {
        counted || zip(vals, given).contains { $0 != 0 && !$1 } || notes.contains { $0 != 0 }
    }

    /// Sane enough to play (a damaged save is thrown away).
    var valid: Bool {
        let C = N * N
        return [4, 6, 9].contains(N) && sol.count == C && given.count == C && vals.count == C && notes.count == C
            && SudokuEngine.levels[level] != nil
    }
}

struct SudokuStats: Codable, Sendable, Equatable {
    var played = 0, solved = 0, time = 0, perfect = 0
    var best: Int?
    var streak = 0, bestStreak = 0
    var lastDate: String?

    init() {}

    private enum Keys: String, CodingKey { case played, solved, time, perfect, best, streak, bestStreak, lastDate }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        played = (try? c.decode(Int.self, forKey: .played)) ?? 0
        solved = (try? c.decode(Int.self, forKey: .solved)) ?? 0
        time = (try? c.decode(Int.self, forKey: .time)) ?? 0
        perfect = (try? c.decode(Int.self, forKey: .perfect)) ?? 0
        best = try? c.decode(Int.self, forKey: .best)
        streak = (try? c.decode(Int.self, forKey: .streak)) ?? 0
        bestStreak = (try? c.decode(Int.self, forKey: .bestStreak)) ?? 0
        lastDate = try? c.decode(String.self, forKey: .lastDate)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(played, forKey: .played)
        try c.encode(solved, forKey: .solved)
        try c.encode(time, forKey: .time)
        try c.encode(perfect, forKey: .perfect)
        try c.encode(best, forKey: .best)          // null when there is none, as on the web
        try c.encode(streak, forKey: .streak)
        try c.encode(bestStreak, forKey: .bestStreak)
        try c.encode(lastDate, forKey: .lastDate)
    }
}

/// "sudoku-stats": one SudokuStats per mode, plus the web's "_migrated" flag.
struct SudokuStatsAll: Codable, Sendable, Equatable {
    private var by: [String: SudokuStats] = [:]

    init() {}

    subscript(mode: String) -> SudokuStats {
        get { by[mode] ?? SudokuStats() }
        set { by[mode] = newValue }
    }

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        for key in c.allKeys where key.stringValue != "_migrated" {
            if let s = try? c.decode(SudokuStats.self, forKey: key) { by[key.stringValue] = s }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for mode in SudokuModes.all { try c.encode(self[mode], forKey: Key(mode)) }
        try c.encode(true, forKey: Key("_migrated"))
    }
}

// MARK: - Awards

struct SudokuAward: Identifiable, Sendable {
    /// What a solve looked like, for deciding which awards it earns.
    struct Solve: Sendable {
        var mode: String, level: String
        var time: Int, mistakes: Int
        var perfect: Bool, usedNotes: Bool
        var total: Int, dailyStreak: Int, hour: Int
    }

    var id: String
    var name: String
    var desc: String
    var test: @Sendable (Solve) -> Bool

    static let all: [SudokuAward] = [
        SudokuAward(id: "first", name: "First solve", desc: "Solve any puzzle") { _ in true },
        SudokuAward(id: "k4", name: "Little grid", desc: "Solve a 4×4") { $0.level == "k4" },
        SudokuAward(id: "k6", name: "Six by six", desc: "Solve a 6×6") { $0.level == "k6" },
        SudokuAward(id: "easy", name: "Easy does it", desc: "Solve an Easy puzzle") { $0.level == "easy" },
        SudokuAward(id: "medium", name: "Middle ground", desc: "Solve a Medium puzzle") { $0.level == "medium" },
        SudokuAward(id: "hard", name: "Hard won", desc: "Solve a Hard puzzle") { $0.level == "hard" },
        SudokuAward(id: "expert", name: "Expert", desc: "Solve an Expert puzzle") { $0.level == "expert" },
        SudokuAward(id: "clean", name: "Clean sheet", desc: "No mistakes or hints") { $0.perfect },
        SudokuAward(id: "flawless", name: "Flawless", desc: "Hard or Expert, no mistakes or hints") { $0.perfect && ($0.level == "hard" || $0.level == "expert") },
        SudokuAward(id: "nopencil", name: "No pencil", desc: "Medium or harder without notes") { !$0.usedNotes && ["medium", "hard", "expert"].contains($0.level) },
        SudokuAward(id: "quickEasy", name: "Quick draw", desc: "Easy in under 5 minutes") { $0.level == "easy" && $0.time < 300 },
        SudokuAward(id: "quickMed", name: "Swift", desc: "Medium in under 8 minutes") { $0.level == "medium" && $0.time < 480 },
        SudokuAward(id: "quickHard", name: "Lightning", desc: "Hard in under 12 minutes") { $0.level == "hard" && $0.time < 720 },
        SudokuAward(id: "daily1", name: "First daily", desc: "Solve a daily puzzle") { $0.mode == "daily" },
        SudokuAward(id: "week", name: "Full week", desc: "7-day daily streak") { $0.dailyStreak >= 7 },
        SudokuAward(id: "faithful", name: "Faithful", desc: "30-day daily streak") { $0.dailyStreak >= 30 },
        SudokuAward(id: "ten", name: "Ten down", desc: "Solve 10 puzzles") { $0.total >= 10 },
        SudokuAward(id: "fifty", name: "Fifty", desc: "Solve 50 puzzles") { $0.total >= 50 },
        SudokuAward(id: "century", name: "Century", desc: "Solve 100 puzzles") { $0.total >= 100 },
        SudokuAward(id: "comeback", name: "Comeback", desc: "Solve after 3+ mistakes") { $0.mistakes >= 3 },
        SudokuAward(id: "early", name: "Early bird", desc: "Solve before 7 a.m.") { $0.hour < 7 && $0.hour >= 4 },
        SudokuAward(id: "owl", name: "Night owl", desc: "Solve after 11 p.m.") { $0.hour >= 23 || $0.hour < 4 },
    ]
}

// MARK: - The game

@MainActor @Observable
final class SudokuModel {
    enum Tab: String, CaseIterable { case play, kids, lb, ach, stats }

    /// A square's celebration: a finished row, column or box flashes green, a win ripples gold.
    struct Flash: Equatable { var run: Int; var delay: Double; var win: Bool }

    static let maxHelps = 5, maxReveals = 3 // above these, a solve doesn't count toward best times

    // the game on the board (its clock is kept apart, so a tick redraws only the clock)
    private(set) var game: SudokuGame?
    private(set) var time = 0
    var sel = -1
    var notesMode = false
    private(set) var help: SudokuHelp?
    private(set) var flashes: [Int: Flash] = [:]
    private var flashRun = 0

    // where we are
    private(set) var view: Tab = .play
    private(set) var busy = false
    private var makeTicket = 0
    /// The app is in front (the clock stops when it isn't).
    var active = true

    // options
    var autoNotes = false
    var showMistakes = true
    var soundOn: Bool { didSet { TGStore.set("sudoku-sound", soundOn) } }
    var printAnswers = true

    // stats and awards
    private(set) var stats: SudokuStatsAll
    var statMode: String?
    private(set) var earned: [String: Double]
    private(set) var awardsSeen: Int
    private(set) var dailyDoneToday = false

    let leaders = SudokuLeaders()

    /// Staged games (launch arguments, for checking screens) never post a score.
    private var staged = false
    #if DEBUG
    private var stagedTab: Tab?
    #endif

    var geom: SudokuGeom { SudokuGeom.of(game?.N ?? 9) }

    init() {
        soundOn = TGStore.get("sudoku-sound", as: Bool.self) ?? true
        stats = TGStore.get("sudoku-stats") ?? SudokuStatsAll()
        earned = TGStore.get("sudoku-ach") ?? [:]
        awardsSeen = TGStore.get("sudoku-ach-seen", as: Int.self) ?? 0
    }

    /// Opens the game that was last on the board (or Easy the first time).
    func start() {
        guard game == nil, !busy else { return }
        refreshDailyDot()
        leaders.syncPlayer()
        #if DEBUG
        if stage() { return }
        #endif
        openMode(TGStore.get("sudoku-mode", as: String.self) ?? "easy")
    }

    // MARK: Saving

    private func gameKey(_ mode: String) -> String { "sudoku-g-" + mode }

    func save() {
        guard var g = game else { return }
        g.time = time
        TGStore.set(gameKey(g.mode), g)
        if g.mode == "daily" { dailyDoneToday = g.daily == TGDay.today() && g.done }
    }

    private func refreshDailyDot() {
        struct Saved: Decodable { var daily: String?; var done: Bool? }
        let saved: Saved? = TGStore.get(gameKey("daily"))
        dailyDoneToday = saved?.daily == TGDay.today() && saved?.done == true
    }

    private func putStats() { TGStore.set("sudoku-stats", stats) }

    func dailyStreakNow(_ st: SudokuStats) -> Int {
        guard let last = st.lastDate else { return 0 }
        let t = TGDay.today()
        return last == t || last == TGDay.before(t) ? st.streak : 0
    }

    // MARK: Opening and making games

    private func activate(_ newGame: SudokuGame) {
        var g = newGame
        let G = SudokuGeom.of(g.N)
        help = nil
        if g.started == nil { g.started = g.time > 0 || g.counted }
        if sel < 0 || sel >= G.C || g.given[sel] { sel = g.vals.firstIndex(of: 0) ?? -1 }
        game = g
        time = g.time
        TGStore.set("sudoku-mode", g.mode)
        let group = SudokuModes.group(g.mode)
        if group != "daily" { TGStore.set("sudoku-last-" + group, g.mode) }
        if group != "kids" { TGStore.set("sudoku-last-play", g.mode) }
        showView(group == "kids" ? .kids : .play)
        autoNotes = false
        save()
        #if DEBUG
        if let tab = stagedTab { stagedTab = nil; showView(tab) }
        #endif
    }

    /// Switch to a mode, resuming its saved game if there is one.
    func openMode(_ mode: String) {
        guard SudokuModes.all.contains(mode) else { return openMode("easy") }
        save()
        if let saved: SudokuGame = TGStore.get(gameKey(mode)), saved.valid,
           mode == "daily" ? saved.daily == TGDay.today() : (!saved.done && saved.touched) {
            makeTicket += 1
            busy = false
            activate(saved)
            return
        }
        make(mode)
    }

    /// Start over in the current mode (counts as giving up if the game was started).
    func newGame() {
        guard let g = game, g.mode != "daily" else { return }
        if !g.done && g.counted { stats[g.mode].streak = 0; putStats() }
        make(g.mode)
    }

    /// Makes a puzzle off the main thread, with "Making a puzzle…" over the screen meanwhile.
    private func make(_ mode: String) {
        makeTicket += 1
        let ticket = makeTicket
        busy = true
        let day = TGDay.today()
        Task {
            let puzzle = await Task.detached(priority: .userInitiated) {
                mode == "daily" ? SudokuEngine.daily(day) : SudokuEngine.generate(mode, timeMs: 2500)
            }.value
            guard ticket == makeTicket else { return }
            busy = false
            activate(SudokuGame(mode: mode, puzzle: puzzle))
        }
    }

    /// The win banner's button: another puzzle, or from the Daily on to Classic.
    func again() {
        guard let g = game else { return }
        if g.mode == "daily" { openMode(TGStore.get("sudoku-last-classic", as: String.self) ?? "easy") } else { newGame() }
    }

    /// Roll the Daily over at midnight if the app stays open.
    func cameToFront() {
        active = true
        refreshDailyDot()
        if let g = game, g.mode == "daily", g.daily != TGDay.today(), !busy { openMode("daily") }
    }

    // MARK: The clock

    /// Called once a second.
    func tick() {
        guard let g = game, g.started == true, !g.done, active, !busy, view == .play || view == .kids else { return }
        time += 1
        if time % 5 == 0 { save() }
    }

    private func startClock() {
        guard let g = game, g.started != true, !g.done else { return }
        game?.started = true
        save()
    }

    private func snapshot() {
        guard let g = game else { return }
        game?.hist.append(.init(v: g.vals, n: g.notes))
        if g.hist.count >= 200 { game?.hist.removeFirst() }
    }

    private func markPlayed() {
        guard let g = game, !g.counted else { return }
        game?.counted = true
        stats[g.mode].played += 1
        putStats()
    }

    /// Every d is on the board, and right.
    func isComplete(_ d: Int) -> Bool {
        guard let g = game else { return false }
        var n = 0
        for i in g.vals.indices where g.vals[i] == d && g.sol[i] == d { n += 1 }
        return n >= g.N
    }

    // MARK: Moves

    func select(_ i: Int) {
        sel = i
        startClock()
    }

    func place(_ d: Int, asNote: Bool = false) {
        guard let g = game, !g.done, sel >= 0, sel < g.vals.count, !g.given[sel], g.vals[sel] != g.sol[sel], d <= g.N else { return }
        if isComplete(d) { return }
        startClock()
        if asNote || notesMode {
            if g.vals[sel] != 0 { return }
            snapshot()
            game?.notes[sel] ^= 1 << d
            game?.usedNotes = true
        } else {
            if g.vals[sel] == d { return }
            help = nil
            markPlayed()
            snapshot()
            game?.vals[sel] = d
            game?.notes[sel] = 0
            if d != g.sol[sel] {
                game?.mistakes += 1
                sound(.bad)
            } else {
                for p in geom.PEERS[sel] { game?.notes[p] &= ~(1 << d) }
                afterCorrect(sel)
            }
        }
        save()
    }

    func erase() {
        guard let g = game, !g.done, sel >= 0, sel < g.vals.count, !g.given[sel], g.vals[sel] != g.sol[sel] else { return }
        if g.vals[sel] == 0 && g.notes[sel] == 0 { return }
        help = nil
        snapshot()
        game?.vals[sel] = 0
        game?.notes[sel] = 0
        save()
    }

    func undo() {
        guard let g = game, !g.done, let h = g.hist.last else { return }
        help = nil
        game?.hist.removeLast()
        game?.vals = h.v
        game?.notes = h.n
        save()
    }

    /// Reveal: fills in the selected square (or, if it's already right, one picked at random).
    func reveal() {
        guard let g = game, !g.done else { return }
        var i = sel
        if i < 0 || i >= g.vals.count || g.given[i] || g.vals[i] == g.sol[i] {
            let open = g.vals.indices.filter { g.vals[$0] != g.sol[$0] }
            guard let pick = open.randomElement() else { return }
            i = pick
            sel = i
        }
        help = nil
        startClock()
        game?.hints += 1
        markPlayed()
        snapshot()
        game?.vals[i] = g.sol[i]
        game?.notes[i] = 0
        for p in geom.PEERS[i] { game?.notes[p] &= ~(1 << g.sol[i]) }
        afterCorrect(i)
        save()
    }

    /// Help: shows why a square must be a number. Tapping it again puts it away.
    func toggleHelp() {
        guard let g = game, !g.done else { return }
        if help != nil { help = nil; return }
        startClock()
        let h = SudokuHelp.find(G: geom, vals: g.vals, sol: g.sol, given: g.given, sel: sel)
        help = h
        if h.target >= 0 { sel = h.target }
        if h.kind != .wrong && h.kind != .none {
            game?.helps = (g.helps ?? 0) + 1
            markPlayed()
            save()
        }
    }

    func closeHelp() { help = nil }

    /// "Fill all notes": every number each open square could still be. Turning it off clears the notes.
    func setAutoNotes(_ on: Bool) {
        autoNotes = on
        guard let g = game else { return }
        if on {
            if g.done { return }
            snapshot()
            game?.usedNotes = true
            let G = geom
            for i in 0..<G.C {
                if g.vals[i] != 0 { game?.notes[i] = 0; continue }
                var m = G.FULL
                for p in G.PEERS[i] where g.vals[p] != 0 { m &= ~(1 << g.vals[p]) }
                game?.notes[i] = m
            }
        } else {
            snapshot()
            game?.notes = [Int](repeating: 0, count: g.notes.count)
        }
        save()
    }

    /// Arrow keys on a keyboard: move the selection, wrapping at the edges.
    func move(rows dr: Int, cols dc: Int) {
        guard let g = game else { return }
        let G = geom
        if sel < 0 { sel = 0; return }
        let r = (G.ROW[sel] + dr + g.N) % g.N, c = (G.COL[sel] + dc + g.N) % g.N
        sel = r * g.N + c
    }

    // MARK: Celebrations

    private func sound(_ s: TGSound) { if soundOn { s.play() } }

    private func afterCorrect(_ i: Int) {
        guard let g = game else { return }
        if g.vals == g.sol { win(i); return }
        let G = geom
        var flashed = 0
        for u in [G.rows[G.ROW[i]], G.cols[G.COL[i]], G.boxes[G.BOX[i]]] where u.allSatisfy({ g.vals[$0] == g.sol[$0] }) {
            flash(u, from: i, win: false)
            flashed += 1
        }
        if flashed > 0 { sound(flashed > 1 ? .goodTwice : .good) }
    }

    private func flash(_ squares: [Int], from origin: Int, win: Bool) {
        if UIAccessibility.isReduceMotionEnabled { return }
        let G = geom
        flashRun += 1
        for k in squares {
            let dist = abs(G.ROW[k] - G.ROW[origin]) + abs(G.COL[k] - G.COL[origin])
            flashes[k] = Flash(run: flashRun, delay: Double(dist) * (win ? 0.055 : 0.045), win: win)
        }
    }

    // MARK: Winning

    private func win(_ origin: Int) {
        guard var g = game else { return }
        g.done = true
        g.time = time
        var st = stats[g.mode]
        // more than 5 Helps or 3 Reveals: still a solve, but the time can't be a best time
        let bestOk = (g.helps ?? 0) <= Self.maxHelps && g.hints <= Self.maxReveals
        let prev = st.best
        let isBest = bestOk && (prev == nil || g.time < prev!)
        st.solved += 1
        st.time += g.time
        if isBest { st.best = g.time }
        let perfect = g.mistakes == 0 && g.hints == 0 && (g.helps ?? 0) == 0
        if perfect { st.perfect += 1 }
        if g.mode == "daily", let d = g.daily {
            st.streak = st.lastDate == TGDay.before(d) ? st.streak + 1 : (st.lastDate == d ? st.streak : 1)
            st.lastDate = d
        } else {
            st.streak += 1
        }
        if st.streak > st.bestStreak { st.bestStreak = st.streak }
        stats[g.mode] = st
        putStats()
        g.isBest = isBest; g.prevBest = prev; g.bestOk = bestOk
        game = g
        save()
        flash(Array(0..<geom.C), from: origin, win: true)
        sound(.win)
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            TGToasts.shared.confetti()
        }
        UIAccessibility.post(notification: .announcement, argument: g.mode == "daily" ? "Daily solved" : "Solved")
        checkAwards(g)
        reportScore(g)
    }

    private func checkAwards(_ g: SudokuGame) {
        let total = SudokuModes.all.reduce(0) { $0 + stats[$1].solved }
        let solve = SudokuAward.Solve(mode: g.mode, level: g.level, time: g.time, mistakes: g.mistakes,
            perfect: g.mistakes == 0 && g.hints == 0 && (g.helps ?? 0) == 0, usedNotes: g.usedNotes,
            total: total, dailyStreak: dailyStreakNow(stats["daily"]), hour: Calendar.current.component(.hour, from: Date()))
        let fresh = SudokuAward.all.filter { earned[$0.id] == nil && $0.test(solve) }
        guard !fresh.isEmpty else { return }
        for a in fresh { earned[a.id] = (Date().timeIntervalSince1970 * 1000).rounded() }
        TGStore.set("sudoku-ach", earned)
        for (k, a) in fresh.enumerated() {
            Task {
                try? await Task.sleep(for: .milliseconds(900 + k * 1400))
                TGToasts.shared.achievement(a.name)
            }
        }
    }

    var awardsNew: Bool { earned.count > awardsSeen }

    private func reportScore(_ g: SudokuGame) {
        guard !staged, let p = TGPlayer.current else { return }
        let body: [String: any Sendable] = [
            "name": p.name, "id": p.id, "mode": g.mode, "level": g.level, "date": g.daily ?? TGDay.today(),
            "time": g.time, "mistakes": g.mistakes, "hints": g.hints + (g.helps ?? 0), "helps": g.helps ?? 0, "reveals": g.hints,
        ]
        Task {
            guard (try? await TGLeaderboard.post(game: "sudoku", path: "/score", body: body)) != nil else { return }
            leaders.load()
        }
    }

    // MARK: Stats

    /// Clears one mode's stats (a game under way still counts as played).
    func resetStats(_ mode: String) {
        var blank = SudokuStats()
        if let g = game, mode == g.mode, g.counted, !g.done { blank.played = 1 }
        stats[mode] = blank
        putStats()
    }

    // MARK: Views and tabs

    func showView(_ v: Tab) {
        view = v
        switch v {
        case .lb: leaders.load()
        case .ach:
            awardsSeen = earned.count
            TGStore.set("sudoku-ach-seen", awardsSeen)
        case .stats: statMode = game?.mode
        default: break
        }
    }

    /// A tap on the tab bar.
    func tapTab(_ v: Tab) {
        guard !busy else { return }
        let group = SudokuModes.group(game?.mode ?? "easy")
        switch v {
        case .kids:
            showView(.kids)
            if group != "kids" { openMode(TGStore.get("sudoku-last-kids", as: String.self) ?? "k4") }
        case .play:
            showView(.play)
            if group == "kids" { openMode(TGStore.get("sudoku-last-play", as: String.self) ?? "easy") }
        default:
            showView(v)
        }
    }

    /// The hidden admin gesture: hold the four corner squares of the 9×9 board.
    func enterAdmin() {
        leaders.enterAdmin()
        TGToasts.shared.notice("Admin mode", "Leaderboard management is on")
        showView(.lb)
        leaders.loadPlayers()
    }

    // MARK: Printing

    /// Makes nine puzzles of the current level for the print sheet.
    func printPuzzles() {
        guard let g = game, g.mode != "daily", !busy else { return }
        let level = g.level, answers = printAnswers
        busy = true
        Task {
            let items = await Task.detached(priority: .userInitiated) {
                (0..<9).map { _ in SudokuEngine.generate(level, timeMs: 600) }
            }.value
            busy = false
            SudokuPrint.present(level: level, puzzles: items, answers: answers)
        }
    }

    // MARK: Staged screens (launch arguments, for checking the app in the simulator)

    #if DEBUG
    /// -sudoku-stage notes | nearly | win | help | kids | daily | script | fill | unit | tabs | print, -sudoku-view lb | ach | stats, -sudoku-admin
    private func stage() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let what = value("-sudoku-stage"), tab = value("-sudoku-view"), admin = args.contains("-sudoku-admin")
        guard what != nil || tab != nil || admin else { return false }
        staged = true
        if admin { stagedTab = .lb } else if let tab { stagedTab = Tab(rawValue: tab) }
        func seeded(_ level: String, _ seed: UInt32) -> SudokuGame {
            var rnd = Mulberry32(seed: seed)
            return SudokuGame(mode: level, puzzle: SudokuEngine.generate(level, rnd: &rnd))
        }
        switch what {
        case "notes", "help":
            var g = seeded("medium", 11)
            let open = g.vals.indices.filter { g.vals[$0] == 0 }
            for i in open.prefix(14) { g.vals[i] = g.sol[i] }
            let G = SudokuGeom.of(9)
            for i in open.dropFirst(14).prefix(22) {
                var m = G.FULL
                for p in G.PEERS[i] where g.vals[p] != 0 { m &= ~(1 << g.vals[p]) }
                g.notes[i] = m
            }
            if what == "notes" {
                let wrong = open[40]
                g.vals[wrong] = g.sol[wrong] % 9 + 1
                g.mistakes = 1
                sel = open[3]
            }
            g.usedNotes = true; g.time = 125; g.counted = true; g.started = true
            activate(g)
            if what == "help" { toggleHelp() }
        case "nearly", "win":
            var g = seeded("easy", 5)
            let open = g.vals.indices.filter { g.vals[$0] == 0 }
            for i in open.dropLast() { g.vals[i] = g.sol[i] }
            g.time = 200; g.counted = true; g.started = true
            sel = open.last ?? -1
            activate(g)
            if what == "win" {
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if let last = open.last { self.sel = last; self.place(g.sol[last]) }
                }
            }
        case "script":
            // a few moves through the same calls the buttons make
            let g = seeded("medium", 21)
            let open = g.vals.indices.filter { g.vals[$0] == 0 }
            activate(g)
            select(open[0]); place(g.sol[open[0]] % 9 + 1)        // a wrong number: one mistake
            erase(); place(g.sol[open[0]])                         // erased, then the right one
            notesMode = true
            select(open[1]); place(1); place(2); place(3)          // three notes
            undo()                                                 // takes the 3 back
            notesMode = false
            select(open[2]); place(g.sol[open[2]]); undo()         // placed and taken back: empty again
            sel = open[5]; reveal()                                // a reveal
            select(open[7])
        case "fill":
            let g = seeded("hard", 4)
            activate(g)
            setAutoNotes(true)
        case "unit":
            var g = seeded("easy", 5)
            let G = SudokuGeom.of(9)
            let open = g.vals.indices.filter { g.vals[$0] == 0 }
            let last = open.last { G.ROW[$0] == 4 } ?? open[0]
            for i in open where i != last && (G.ROW[i] == 4 || G.BOX[i] == G.BOX[last]) { g.vals[i] = g.sol[i] }
            g.time = 90; g.counted = true; g.started = true
            sel = last
            activate(g)
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                self.sel = last; self.place(g.sol[last])
            }
        case "tabs":
            activate(seeded("medium", 21))
            tapTab(.stats); tapTab(.kids)                          // on to Kids: makes a 4×4
        case "print":
            activate(seeded("easy", 5))
            printPuzzles()
        case "kids":
            var g = seeded("k6", 3)
            let open = g.vals.indices.filter { g.vals[$0] == 0 }
            for i in open.prefix(5) { g.vals[i] = g.sol[i] }
            for i in open.dropFirst(5).prefix(6) { g.notes[i] = (1 << g.sol[i]) | (1 << (g.sol[i] % 6 + 1)) }
            g.usedNotes = true; g.time = 42; g.counted = true; g.started = true
            activate(g)
        case "daily":
            openMode("daily")
        default:
            openMode(TGStore.get("sudoku-mode", as: String.self) ?? "easy")
        }
        if admin { enterAdmin() }
        return true
    }
    #endif
}
