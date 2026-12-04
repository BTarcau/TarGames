import SwiftUI
import UIKit

// Trail's game state and rules, ported from the script in trail/index.html. Saved data keeps the
// web's key names and JSON shapes: trail-g-<mode>, trail-next-<mode>, trail-stats, trail-ach,
// trail-ach-seen, trail-mode, trail-last-level, trail-sound.

enum TrailMode: String, Codable, CaseIterable, Sendable {
    case daily, easy, hard

    var name: String {
        switch self {
        case .daily: "Daily"
        case .easy: "Easy"
        case .hard: "Hard"
        }
    }

    var N: Int { TrailEngine.levels[rawValue]?.N ?? 6 }
}

/// One game, in progress or finished: the web's `S`. `path` is the list of squares on the trail
/// so far, starting at the 1.
struct TrailGame: Codable, Equatable, Sendable {
    var mode: TrailMode
    var N: Int
    var nums: [Int]
    var sol: [Int]
    var K: Int
    var walls: [[Int]]
    var daily: String?
    var path: [Int] = []
    var hist: [[Int]] = []
    var hints = 0
    var time = 0
    var started = false
    var done = false
    var counted = false
    var isBest: Bool?
    var prevBest: Int?
    var bestOk: Bool?

    var cells: Int { N * N }
    var head: Int? { path.last }
    /// The number the trail has to reach next.
    var nextNumber: Int { path.reduce(1) { nums[$1] != 0 ? $0 + 1 : $0 } }
}

struct TrailStats: Codable, Equatable, Sendable {
    var played = 0
    var solved = 0
    var time = 0
    var perfect = 0
    var best: Int?
    var streak = 0
    var bestStreak = 0
    var lastDate: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        played = (try? c.decode(Int.self, forKey: .played)) ?? 0
        solved = (try? c.decode(Int.self, forKey: .solved)) ?? 0
        time = (try? c.decode(Int.self, forKey: .time)) ?? 0
        perfect = (try? c.decode(Int.self, forKey: .perfect)) ?? 0
        best = try? c.decode(Int.self, forKey: .best)
        streak = (try? c.decode(Int.self, forKey: .streak)) ?? 0
        bestStreak = (try? c.decode(Int.self, forKey: .bestStreak)) ?? 0
        lastDate = try? c.decode(String.self, forKey: .lastDate)
    }

    /// The daily streak as of today: it lapses when a day is missed.
    var dailyStreakNow: Int {
        guard let lastDate else { return 0 }
        let t = TGDay.today()
        return (lastDate == t || lastDate == TGDay.before(t)) ? streak : 0
    }
}

struct TrailAward: Identifiable, Sendable {
    struct Solve: Sendable { var mode: TrailMode; var time: Int; var hints: Int; var total: Int; var dailyStreak: Int }
    var id: String
    var name: String
    var desc: String
    var test: @Sendable (Solve) -> Bool

    static let all: [TrailAward] = [
        TrailAward(id: "first", name: "First trail", desc: "Solve any puzzle") { _ in true },
        TrailAward(id: "easy", name: "Warm-up", desc: "Solve an Easy puzzle") { $0.mode == .easy },
        TrailAward(id: "hard", name: "Long way round", desc: "Solve a Hard puzzle") { $0.mode == .hard },
        TrailAward(id: "daily1", name: "First daily", desc: "Solve a daily puzzle") { $0.mode == .daily },
        TrailAward(id: "clean", name: "No help needed", desc: "Solve without hints") { $0.hints == 0 },
        TrailAward(id: "cleanHard", name: "Pathfinder", desc: "Hard without hints") { $0.mode == .hard && $0.hints == 0 },
        TrailAward(id: "quickEasy", name: "Quick feet", desc: "Easy in under 1 minute") { $0.mode == .easy && $0.time < 60 },
        TrailAward(id: "quickHard", name: "Sprinter", desc: "Hard in under 3 minutes") { $0.mode == .hard && $0.time < 180 },
        TrailAward(id: "week", name: "Full week", desc: "7-day daily streak") { $0.dailyStreak >= 7 },
        TrailAward(id: "ten", name: "Ten trails", desc: "Solve 10 puzzles") { $0.total >= 10 },
        TrailAward(id: "fifty", name: "Fifty trails", desc: "Solve 50 puzzles") { $0.total >= 50 }
    ]
}

enum TrailTab: String, CaseIterable { case play, lb, ach, stats }
enum TrailBoardTab: String { case daily, best }

@MainActor @Observable
final class TrailModel {
    static let game = "trail"
    /// More hints than this: the solve can't be a best time.
    static let maxHints = 3

    // MARK: State

    private(set) var game: TrailGame?
    private(set) var stats: [TrailMode: TrailStats] = [:]
    private(set) var earned: [String: Double] = [:]
    private(set) var awardsSeen = 0
    private(set) var dailyDoneToday = false
    private(set) var busy = false
    var tab: TrailTab = .play { didSet { if tab != oldValue { tabChanged() } } }
    var statMode: TrailMode = .easy
    var soundOn = true { didSet { TGStore.set("trail-sound", soundOn) } }

    // leaderboard
    var player: TGPlayer?
    var boardTab: TrailBoardTab = .daily
    private(set) var admin = false
    var boardDate: String?
    /// Goes up whenever the leaderboard should be read again.
    private(set) var boardReload = 0

    /// Set by the test launch arguments: never send a score.
    private var noPost = false
    private var wallSet: Set<Int> = []
    private var openCount = 0
    @ObservationIgnored private var nextTasks: [TrailMode: Task<Void, Never>] = [:]

    // one drag is one stroke, and one Undo step
    private var dragging = false
    private var multi = false
    private var stroke: (path: [Int], histLen: Int)?

    @ObservationIgnored private let tapHaptic = UIImpactFeedbackGenerator(style: .light)
    @ObservationIgnored private let numberHaptic = UIImpactFeedbackGenerator(style: .rigid)

    init() {
        soundOn = TGStore.get("trail-sound", as: Bool.self) ?? true
        stats = Self.readStats()
        earned = TGStore.get("trail-ach") ?? [:]
        awardsSeen = TGStore.get("trail-ach-seen", as: Int.self) ?? 0
        player = TGPlayer.current
        refreshDailyDot()
    }

    // MARK: Saved data

    private static func key(_ mode: TrailMode) -> String { "trail-g-" + mode.rawValue }
    private static func nextKey(_ mode: TrailMode) -> String { "trail-next-" + mode.rawValue }

    func save() {
        guard let game else { return }
        TGStore.set(Self.key(game.mode), game)
        if game.mode == .daily { refreshDailyDot() }
    }

    private static func readStats() -> [TrailMode: TrailStats] {
        let saved: [String: TrailStats] = TGStore.get("trail-stats") ?? [:]
        var all: [TrailMode: TrailStats] = [:]
        for m in TrailMode.allCases { all[m] = saved[m.rawValue] ?? TrailStats() }
        return all
    }

    private func putStats() {
        var out: [String: TrailStats] = [:]
        for (m, s) in stats { out[m.rawValue] = s }
        TGStore.set("trail-stats", out)
    }

    private func refreshDailyDot() {
        let d: TrailGame? = TGStore.get(Self.key(.daily))
        dailyDoneToday = d?.daily == TGDay.today() && d?.done == true
    }

    // MARK: Opening and making games

    /// Called once when the screen appears.
    func start() async {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        // Test arguments (see TrailRoot.swift for the list). Any of them also stops scores being sent.
        noPost = args.contains { $0.hasPrefix("-trail-") }
        if args.contains("-trail-reset") {
            for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix("trail-") { TGStore.remove(k) }
            stats = Self.readStats(); earned = [:]; awardsSeen = 0; refreshDailyDot()
        }
        let saved = TGStore.get("trail-mode", as: String.self).flatMap(TrailMode.init(rawValue:))
        let mode = value("-trail-mode").flatMap(TrailMode.init(rawValue:)) ?? saved ?? .easy
        if let seed = value("-trail-seed").flatMap(UInt32.init), mode != .daily {
            busy = true
            if let p = await Task.detached(operation: { try? TrailEngine.generate(mode.rawValue, seed: seed) }).value {
                TGStore.remove(Self.key(mode))
                TGStore.set(Self.nextKey(mode), p)
            }
        }
        await openMode(mode)
        if let stage = value("-trail-stage") { await applyStage(stage) }
        if let t = value("-trail-tab").flatMap(TrailTab.init(rawValue:)) { tab = t }
        if args.contains("-trail-admin") { enterAdmin() }
        // a rename done in admin mode reaches the renamed person's phone here
        if player != nil { syncPlayers() }
    }

    private func applyStage(_ stage: String) async {
        guard var g = game else { return }
        g.done = false; g.hints = 0; g.hist = []; g.isBest = nil; g.prevBest = nil; g.bestOk = nil
        switch stage {
        case "half": g.path = Array(g.sol.prefix(g.cells / 2))
        case "almost", "win": g.path = Array(g.sol.prefix(g.cells - 1))
        default: g.path = []
        }
        g.time = 47
        game = g
        startClock()
        save()
        if stage == "draw" {
            // one stroke, as a finger would make it: out along the answer, then back a few squares
            pointerDown(g.sol[0])
            for c in g.sol[1...12] { pointerMove(c) }
            pointerMove(g.sol[8])
            endDrag()
        }
        if stage == "win", let last = g.sol.last {
            try? await Task.sleep(for: .seconds(1.2))
            pointerDown(last)
            endDrag()
        }
    }

    func openMode(_ mode: TrailMode) async {
        save()
        openCount += 1
        let mine = openCount
        if let g: TrailGame = TGStore.get(Self.key(mode)), !g.sol.isEmpty, g.nums.count == g.N * g.N,
           mode == .daily ? g.daily == TGDay.today() : (!g.done && !g.path.isEmpty && g.N == mode.N) {
            activate(g)
            return
        }
        busy = true
        let g = await makeGame(mode)
        guard mine == openCount else { return }
        busy = false
        if let g { activate(g) }
    }

    /// Easy and Hard: the next puzzle is made in the background and kept as trail-next-<mode>, so
    /// nobody waits for one. Without one ready, it's made now, off the main thread.
    private func makeGame(_ mode: TrailMode) async -> TrailGame? {
        var p: TrailEngine.Puzzle?
        if mode != .daily {
            if let making = nextTasks[mode] { await making.value }
            if let n: TrailEngine.Puzzle = TGStore.get(Self.nextKey(mode)), n.N == mode.N, n.nums.count == n.N * n.N,
               (n.walls?.isEmpty ?? true) == !(TrailEngine.levels[mode.rawValue]?.walls ?? false) { p = n }
            TGStore.remove(Self.nextKey(mode))
        }
        if p == nil {
            let day = TGDay.today()
            p = await Task.detached(priority: .userInitiated) {
                mode == .daily ? try? TrailEngine.daily(day) : try? TrailEngine.generate(mode.rawValue)
            }.value
        }
        guard let p else { return nil }
        return TrailGame(mode: mode, N: p.N, nums: p.nums, sol: p.sol, K: p.K, walls: p.walls ?? [], daily: p.daily)
    }

    private func makeNext(_ mode: TrailMode) {
        guard mode != .daily, nextTasks[mode] == nil, TGStore.get(Self.nextKey(mode), as: TrailEngine.Puzzle.self) == nil else { return }
        nextTasks[mode] = Task { [weak self] in
            let p = await Task.detached(priority: .utility) { try? TrailEngine.generate(mode.rawValue) }.value
            if let p { TGStore.set(Self.nextKey(mode), p) }
            self?.nextTasks[mode] = nil
        }
    }

    private func activate(_ g: TrailGame) {
        game = g
        dragging = false; multi = false; stroke = nil
        wallSet = Set(g.walls.map { TrailEngine.edgeKey($0[0], $0[1]) })
        TGStore.set("trail-mode", g.mode.rawValue)
        tab = .play
        save()
        // Both levels keep one ready, so switching between them never waits.
        makeNext(.easy)
        makeNext(.hard)
    }

    func pickLevel(_ mode: TrailMode) {
        guard mode != game?.mode, !busy else { return }
        if mode != .daily { TGStore.set("trail-last-level", mode.rawValue) }
        Task { await openMode(mode) }
    }

    func newGame() {
        guard let g = game, g.mode != .daily, !busy else { return }
        if !g.done && g.counted {
            stats[g.mode, default: TrailStats()].streak = 0
            putStats()
        }
        openCount += 1
        let mine = openCount
        busy = true
        Task {
            let fresh = await makeGame(g.mode)
            guard mine == openCount else { return }
            busy = false
            if let fresh { activate(fresh) }
        }
    }

    /// The banner's button after a win: a Daily offers Easy or Hard, the others a new puzzle.
    func playAgain() {
        guard let g = game else { return }
        if g.mode == .daily {
            let last = TGStore.get("trail-last-level", as: String.self).flatMap(TrailMode.init(rawValue:)) ?? .easy
            Task { await openMode(last) }
        } else { newGame() }
    }

    /// Back from the background: a Daily left open overnight gives way to today's.
    func cameToFront() {
        refreshDailyDot()
        if let g = game, g.mode == .daily, g.daily != TGDay.today() { Task { await openMode(.daily) } }
    }

    // MARK: The clock

    /// Once a second, while the game is on screen.
    func tick() {
        guard var g = game, g.started, !g.done, tab == .play, !busy else { return }
        g.time += 1
        game = g
        if g.time % 5 == 0 { save() }
    }

    private func startClock() {
        guard var g = game else { return }
        g.started = true
        if !g.counted {
            g.counted = true
            stats[g.mode, default: TrailStats()].played += 1
            putStats()
        }
        game = g
    }

    // MARK: Trail rules

    /// Next to each other, with no wall between.
    private func canStep(_ g: TrailGame, _ a: Int, _ b: Int) -> Bool {
        TrailEngine.adjacent(g.N, a, b) && !wallSet.contains(TrailEngine.edgeKey(a, b))
    }

    private func canAdd(_ g: TrailGame, _ c: Int) -> Bool {
        if g.path.contains(c) { return false }
        guard let h = g.head else { return g.nums[c] == 1 }
        if g.nums[h] == g.K { return false } // the last number ends the trail
        if !canStep(g, h, c) { return false }
        return g.nums[c] == 0 || g.nums[c] == g.nextNumber
    }

    private func snapshot(_ g: inout TrailGame) {
        g.hist.append(g.path)
        if g.hist.count > 200 { g.hist.removeFirst() }
    }

    private func checkWin() {
        guard let g = game, !g.done, g.path.count == g.cells, let h = g.head, g.nums[h] == g.K else { return }
        win()
    }

    // MARK: Dragging the trail

    /// Move the trail's end toward square c: step back along the trail, or forward into free
    /// squares (a straight run along the row or column fills in).
    private func stepToward(_ g: inout TrailGame, _ c: Int) -> Bool {
        var moved = false
        let N = g.N
        for _ in 0..<(N * 2) {
            guard let h = g.head, c != h else { break }
            if let idx = g.path.firstIndex(of: c) { // dragging back over the trail cuts it back to there
                g.path.removeSubrange((idx + 1)...)
                moved = true
                break
            }
            let nxt: Int
            if TrailEngine.adjacent(N, h, c) { nxt = c } else {
                let hr = h / N, hc = h % N, cr = c / N, cc = c % N
                if hr == cr { nxt = h + (cc - hc).signum() } else if hc == cc { nxt = h + N * (cr - hr).signum() } else { break }
            }
            if g.path.count >= 2 && nxt == g.path[g.path.count - 2] && canStep(g, h, nxt) {
                g.path.removeLast()
                moved = true
                continue
            }
            if !canAdd(g, nxt) { break }
            g.path.append(nxt)
            moved = true
        }
        return moved
    }

    private func feel(from before: [Int], to after: [Int], nums: [Int]) {
        guard after.count != before.count else { return }
        if after.count > before.count, let h = after.last, nums[h] != 0 { numberHaptic.impactOccurred(intensity: 0.8) }
        else { tapHaptic.impactOccurred(intensity: after.count > before.count ? 0.7 : 0.4) }
    }

    /// A finger (the first one) comes down on square c.
    func pointerDown(_ c: Int) {
        guard var g = game, !g.done, !multi, !busy, c >= 0, c < g.cells else { return }
        let idx = g.path.firstIndex(of: c)
        if idx == nil && g.path.isEmpty && g.nums[c] != 1 { return } // a trail starts at 1
        let before = g.path
        stroke = (g.path, g.hist.count)
        snapshot(&g)
        if let idx { g.path.removeSubrange((idx + 1)...) }
        else if g.path.isEmpty { g.path.append(c) }
        else { _ = stepToward(&g, c) }
        game = g
        feel(from: before, to: g.path, nums: g.nums)
        startClock()
        dragging = true
        save()
        checkWin()
    }

    /// The drawing finger moves over square c (-1 when it is off the board).
    func pointerMove(_ c: Int) {
        guard dragging, !multi, var g = game, !g.done, c >= 0, c < g.cells else { return }
        let before = g.path
        if stepToward(&g, c) {
            game = g
            feel(from: before, to: g.path, nums: g.nums)
            checkWin()
        }
    }

    func endDrag() {
        guard dragging, var g = game else { return }
        dragging = false
        stroke = nil
        // drop an undo step that changed nothing
        if let h = g.hist.last, h == g.path { g.hist.removeLast() }
        game = g
        save()
    }

    /// Two or more fingers are down (the admin gesture): drawing stops and the stroke in progress
    /// is put back as it was.
    func secondFinger() {
        guard !multi else { return }
        multi = true
        if let stroke, var g = game, !g.done {
            g.path = stroke.path
            g.hist.removeSubrange(min(stroke.histLen, g.hist.count)...)
            game = g
            save()
        }
        stroke = nil
        dragging = false
    }

    func allFingersUp() { multi = false }

    /// VoiceOver: move the end of the trail one square (dx, dy), or start it at the 1.
    func nudge(dx: Int, dy: Int) -> Bool {
        guard let g = game, !g.done else { return false }
        guard let h = g.head else {
            guard let one = g.nums.firstIndex(of: 1) else { return false }
            pointerDown(one); endDrag()
            return true
        }
        let r = h / g.N + dy, c = h % g.N + dx
        guard r >= 0, c >= 0, r < g.N, c < g.N else { return false }
        let before = g.path
        pointerDown(r * g.N + c); endDrag()
        return game?.path != before
    }

    // MARK: Tools

    var canUndo: Bool { game.map { !$0.done && !$0.hist.isEmpty } ?? false }
    var canClear: Bool { game.map { !$0.done && !$0.path.isEmpty } ?? false }
    var canHint: Bool { game.map { !$0.done } ?? false }

    func undo() {
        guard var g = game, !g.done, let last = g.hist.popLast() else { return }
        g.path = last
        game = g
        save()
    }

    func clear() {
        guard var g = game, !g.done, !g.path.isEmpty else { return }
        snapshot(&g)
        g.path = []
        game = g
        save()
    }

    /// Hint: cut the trail back to where it last matched the answer, then add the next three squares.
    func hint() {
        guard var g = game, !g.done else { return }
        var k = 0
        while k < g.path.count && g.path[k] == g.sol[k] { k += 1 }
        snapshot(&g)
        g.hints += 1
        g.path = Array(g.sol.prefix(min(g.cells, max(k, 1) + 3)))
        game = g
        startClock()
        save()
        checkWin()
    }

    // MARK: Winning

    private func win() {
        guard var g = game else { return }
        g.done = true
        dragging = false
        var st = stats[g.mode] ?? TrailStats()
        let bestOk = g.hints <= Self.maxHints, prev = st.best
        let isBest = bestOk && (prev == nil || g.time < prev!)
        st.solved += 1
        st.time += g.time
        if isBest { st.best = g.time }
        if g.hints == 0 { st.perfect += 1 }
        if g.mode == .daily, let d = g.daily {
            st.streak = st.lastDate == TGDay.before(d) ? st.streak + 1 : (st.lastDate == d ? st.streak : 1)
            st.lastDate = d
        } else { st.streak += 1 }
        if st.streak > st.bestStreak { st.bestStreak = st.streak }
        stats[g.mode] = st
        putStats()
        g.isBest = isBest; g.prevBest = prev; g.bestOk = bestOk
        game = g
        save()
        if soundOn { TGSound.win.play() }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            TGToasts.shared.confetti()
        }
        checkAwards(g)
        reportScore(g)
    }

    private func checkAwards(_ g: TrailGame) {
        let total = stats.values.reduce(0) { $0 + $1.solved }
        let solve = TrailAward.Solve(mode: g.mode, time: g.time, hints: g.hints, total: total,
                                     dailyStreak: stats[.daily]?.dailyStreakNow ?? 0)
        var fresh: [TrailAward] = []
        for a in TrailAward.all where earned[a.id] == nil && a.test(solve) {
            earned[a.id] = (Date().timeIntervalSince1970 * 1000).rounded()
            fresh.append(a)
        }
        guard !fresh.isEmpty else { return }
        TGStore.set("trail-ach", earned)
        for (k, a) in fresh.enumerated() {
            Task {
                try? await Task.sleep(for: .milliseconds(900 + k * 1400))
                TGToasts.shared.achievement(a.name)
            }
        }
    }

    /// Earned awards not yet looked at: the gold dot on the Awards tab.
    var awardsDot: Bool { earned.count > awardsSeen }

    private func tabChanged() {
        switch tab {
        case .play: break
        case .lb: boardReload += 1
        case .ach:
            awardsSeen = earned.count
            TGStore.set("trail-ach-seen", awardsSeen)
        case .stats: statMode = game?.mode ?? .easy
        }
    }

    // MARK: Family leaderboard

    private func reportScore(_ g: TrailGame) {
        guard !noPost, let p = TGPlayer.current else { return }
        let body: [String: any Sendable] = [
            "name": p.name, "id": p.id, "mode": g.mode.rawValue, "level": g.mode.rawValue,
            "date": g.daily ?? TGDay.today(), "time": max(1, g.time), "mistakes": 0, "hints": g.hints,
            "helps": 0, "reveals": g.hints
        ]
        Task {
            guard (try? await TGLeaderboard.post(game: Self.game, path: "/score", body: body)) != nil else { return }
            player = TGPlayer.current
            if tab == .lb { boardReload += 1 }
        }
    }

    func reloadBoard() { boardReload += 1 }

    func join(as name: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !n.isEmpty else { return }
        player = TGPlayer.set(name: n)
        boardReload += 1
    }

    func syncPlayers() {
        Task {
            _ = try? await TGLeaderboard.players()
            player = TGPlayer.current
        }
    }

    /// Admin mode (hold the four corner squares of the board): remove a daily score or best time
    /// for Trail, and rename or remove players (that applies to every game).
    func enterAdmin() {
        admin = true
        boardDate = TGDay.today()
        boardTab = .daily
        TGToasts.shared.notice("Admin mode", "Leaderboard management is on")
        if tab == .lb { boardReload += 1 } else { tab = .lb }
    }

    func exitAdmin() {
        admin = false
        boardDate = nil
        boardReload += 1
    }
}
