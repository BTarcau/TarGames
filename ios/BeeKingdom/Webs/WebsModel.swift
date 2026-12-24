import SwiftUI
import UIKit
import GameKit

/// Everything Webs' screens show: the webs, the one being played, the letters under the finger, the
/// points kept for each web, and the Game Center leaderboards.
@MainActor @Observable
final class WebsModel {
    enum Screen: Equatable { case home, level(WebsLevel), play }

    struct Note: Equatable {
        enum Kind { case theme, bridge, dew, plain }
        var text: String
        var kind: Kind
        let id = UUID()
    }

    let puzzles: [WebsLevel: [WebsPuzzle]]
    var screen: Screen = .home
    private(set) var puzzle: WebsPuzzle?
    private(set) var game: WebsGame?
    /// The first solve of each web, by id.
    private(set) var scores: [String: WebsScore]
    /// The letters picked so far, in order.
    private(set) var path: [Int] = []
    /// The letter under a finger that hasn't moved yet.
    private(set) var pressed: Int?
    private(set) var note: Note?
    /// True while a sheet covers the board: the clock waits.
    var covered = false
    var soundOn: Bool { didSet { TGStore.set("webs-sound", soundOn) } }

    private var dragging = false
    private let checker = UITextChecker()
    /// Any -webs- launch argument is a test: nothing goes to Game Center.
    private let testing = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-webs-") }

    init() {
        guard let url = Bundle.main.url(forResource: "webs", withExtension: "json"),
              let all = try? JSONDecoder().decode([WebsPuzzle].self, from: Data(contentsOf: url)) else {
            fatalError("webs.json is missing or damaged: run design/webs/make.sh")
        }
        puzzles = Dictionary(grouping: all, by: \.level)
        if ProcessInfo.processInfo.arguments.contains("-webs-reset") {
            for p in all { TGStore.remove(Self.key(p)) }
            TGStore.remove("webs-scores")
        }
        scores = TGStore.get("webs-scores") ?? [:]
        soundOn = TGStore.get("webs-sound") ?? true
        openFromArguments(all)
    }

    // MARK: Levels

    func webs(_ level: WebsLevel) -> [WebsPuzzle] { puzzles[level] ?? [] }
    func solved(_ level: WebsLevel) -> Int { webs(level).count { scores[$0.id] != nil } }
    func points(_ level: WebsLevel) -> Int { webs(level).compactMap { scores[$0.id]?.points }.reduce(0, +) }
    func number(_ p: WebsPuzzle) -> Int { (webs(p.level).firstIndex { $0.id == p.id } ?? 0) + 1 }

    /// The webs that can be opened: every one solved, and the next three, so one hard theme never
    /// stops a level.
    func open(_ level: WebsLevel) -> [WebsPuzzle] {
        var ahead = 3
        return webs(level).filter { p in
            if scores[p.id] != nil { return true }
            ahead -= 1
            return ahead >= 0
        }
    }

    func next(_ level: WebsLevel) -> WebsPuzzle? { webs(level).first { scores[$0.id] == nil } }

    /// The next web after this one still to solve; or, after the last, one that was skipped.
    var following: WebsPuzzle? {
        guard let puzzle else { return nil }
        let rest = open(puzzle.level).filter { scores[$0.id] == nil && $0.id != puzzle.id }
        return rest.first { number($0) > number(puzzle) } ?? rest.first
    }

    func started(_ p: WebsPuzzle) -> Bool {
        guard scores[p.id] == nil, let g: WebsGame = TGStore.get(Self.key(p)) else { return false }
        return !g.found.isEmpty || !g.others.isEmpty
    }

    // MARK: Opening and leaving

    private static func key(_ p: WebsPuzzle) -> String { "webs-g-" + p.id }

    func play(_ p: WebsPuzzle) {
        save()
        warmWordList()
        TGToasts.shared.stopConfetti()
        puzzle = p
        var g: WebsGame = TGStore.get(Self.key(p)) ?? WebsGame(p)
        // a word list changed by an update: drop what's no longer in it
        g.found.removeAll { name in !p.all.contains { $0.text == name } }
        if let h = g.hint, !p.all.contains(where: { $0.text == h.word }) { g.hint = nil }
        game = g
        clearPath()
        note = nil
        screen = .play
    }

    /// Plays a solved web again. The points of the first solve stay as they are.
    func again() {
        guard let puzzle else { return }
        TGToasts.shared.stopConfetti()
        game = WebsGame(puzzle)
        note = nil
        clearPath()
        save()
    }

    func leave() {
        save()
        TGToasts.shared.stopConfetti()
        clearPath()
        screen = .level(puzzle?.level ?? .easy)
    }

    func save() {
        guard let puzzle, let game else { return }
        TGStore.set(Self.key(puzzle), game)
    }

    /// Once a second while the app is in front.
    func tick() {
        guard screen == .play, !covered, game?.done == false else { return }
        game?.time += 1
        if let t = game?.time, t % 10 == 0 { save() }
    }

    // MARK: Picking letters: drag through them, or tap them one by one

    var traced: String {
        guard let puzzle else { return "" }
        let letters = Array(puzzle.letters)
        return String(path.map { letters[$0] })
    }

    func down(_ c: Int?) {
        dragging = false
        pressed = nil
        guard game?.done == false, let c else { return }
        pressed = c
        note = nil
        WebsHaptics.tick()
    }

    func move(_ c: Int) {
        guard let start = pressed, let puzzle, c != start || dragging else { return }
        if !dragging {
            dragging = true
            if path.last != start { path = [start] }   // else carry on from the letters tapped
        }
        guard c != path.last else { return }
        if path.count >= 2, c == path[path.count - 2] {
            path.removeLast()
            WebsHaptics.tick()
        } else if !path.contains(c), let last = path.last, puzzle.grid.touching(last, c) {
            path.append(c)
            WebsHaptics.tick()
        }
    }

    func up() {
        guard let start = pressed else { return }
        pressed = nil
        if dragging {
            dragging = false
            if path.count > 1 { submit() } else { path = [] }
        } else {
            tap(start)
        }
    }

    /// A tap adds a letter; tapping the last one again finishes the word.
    func tap(_ c: Int) {
        guard game?.done == false, let puzzle else { return }
        note = nil
        if let last = path.last {
            if c == last {
                if path.count > 1 { submit() } else { path = [] }
            } else if let at = path.firstIndex(of: c) {
                path.removeSubrange((at + 1)...)
            } else if puzzle.grid.touching(last, c) {
                path.append(c)
            } else {
                path = [c]
            }
        } else {
            path = [c]
        }
    }

    func clearPath() {
        path = []
        pressed = nil
        dragging = false
    }

    // MARK: Words and hints

    private var wordListWarm = false

    /// The phone loads its word list the first time a word is checked, which can stall the
    /// finish of the first dewdrop word. Check one as a web opens instead, before any letter
    /// is picked. (The checker only works on the main thread.)
    private func warmWordList() {
        guard !wordListWarm else { return }
        wordListWarm = true
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            _ = isWord("spider")
        }
    }

    private func isWord(_ word: String) -> Bool {
        let w = word.lowercased()
        return checker.rangeOfMisspelledWord(in: w, range: NSRange(location: 0, length: w.utf16.count),
                                             startingAt: 0, wrap: false, language: "en_US").location == NSNotFound
    }

    private func submit() {
        guard let puzzle, var g = game else { return }
        let out = g.submit(path, in: puzzle, isWord: isWord)
        game = g
        path = []
        switch out {
        case .theme(let word):
            say(word, .theme, sound: .good)
            WebsHaptics.found()
        case .bridge(let word):
            say(word + ", the bridge!", .bridge, sound: .goodTwice)
            WebsHaptics.found()
        case .dew(let word):
            say(word + ": a dewdrop", .dew, sound: nil)
            WebsHaptics.tick()
        case .again(let word): say("You've had " + word, .plain, sound: nil)
        case .short: say("Four letters or more", .plain, sound: nil)
        case .unknown(let word):
            say(word + " isn't in the word list", .plain, sound: nil)
            WebsHaptics.no()
        }
        if g.done { finished(g, puzzle) }
        save()
    }

    private func say(_ text: String, _ kind: Note.Kind, sound: TGSound?) {
        let n = Note(text: text, kind: kind)
        note = n
        if soundOn { sound?.play() }
        UIAccessibility.post(notification: .announcement, argument: text)
        Task {
            try? await Task.sleep(for: .seconds(2.4))
            if note?.id == n.id { note = nil }
        }
    }

    func hint() {
        guard let puzzle, game?.useHint(in: puzzle) == true, let h = game?.hint else { return }
        clearPath()
        note = nil
        if soundOn { TGSound.good.play() }
        UIAccessibility.post(notification: .announcement, argument: h.ordered ? "The hint now shows the order" : "Hint: \(h.word.count) letters are ringed")
        save()
    }

    private func finished(_ g: WebsGame, _ p: WebsPuzzle) {
        if scores[p.id] == nil {
            scores[p.id] = WebsScore(points: g.points, time: g.time, hints: g.hintsUsed)
            TGStore.set("webs-scores", scores)
            Task { await report() }
        }
        if soundOn { TGSound.win.play() }
        TGToasts.shared.confetti()
    }

    // MARK: Game Center

    /// Sends each level's total. Game Center keeps the best, so sending it again is harmless, and
    /// it catches up on webs solved while signed out.
    func report() async {
        guard !testing, GKLocalPlayer.local.isAuthenticated else { return }
        for level in WebsLevel.allCases where points(level) > 0 {
            do {
                // the context carries how many webs the total comes from, for the leaderboard to show
                try await GKLeaderboard.submitScore(points(level), context: solved(level), player: GKLocalPlayer.local, leaderboardIDs: [level.leaderboardID])
            } catch {
                print("Webs leaderboard: \(error.localizedDescription)")
            }
        }
    }

    // MARK: Testing

    /// What follows a launch argument, if it was given.
    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        return args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }

    /// Launch arguments, with -game webs:
    ///   -webs-reset                    forget every web first
    ///   -webs-open easy|medium|hard    open that level
    ///   -webs-solved 63                show the first 63 webs of every level as solved (not saved until one is finished)
    ///   -webs-leaders 5                a made-up leaderboard with that many players
    ///   -webs-play easy-3              open that level's third web
    ///   -webs-stage half|hint|almost|win   with some words found, a hint showing, one word left, or finished
    private func openFromArguments(_ all: [WebsPuzzle]) {
        let value = Self.argument
        if let n = value("-webs-solved").flatMap(Int.init), n > 0 {
            for level in WebsLevel.allCases {
                for p in webs(level).prefix(n) { scores[p.id] = WebsScore(points: 100, time: 75, hints: 0) }
            }
        }
        if let level = value("-webs-open").flatMap(WebsLevel.init(rawValue:)) { screen = .level(level) }
        guard let parts = value("-webs-play")?.split(separator: "-"), parts.count == 2,
              let level = WebsLevel(rawValue: String(parts[0])), let n = Int(parts[1]), webs(level).indices.contains(n - 1) else { return }
        let p = webs(level)[n - 1]
        play(p)
        guard let stage = value("-webs-stage") else { return }
        var g = WebsGame(p)
        g.time = 75
        let words = p.words + [p.bridge]
        let count = switch stage { case "half", "hint": words.count / 2; case "almost": words.count - 1; default: words.count }
        for w in (stage == "half" ? [p.bridge] + p.words : words).prefix(count) { _ = g.submit(w.cells, in: p) { _ in false } }
        if stage == "hint" { g.drops = 7; g.useHint(in: p) }
        game = g
        if g.done { finished(g, p) }
        save()
    }
}

@MainActor
enum WebsHaptics {
    private static let select = UISelectionFeedbackGenerator()
    /// Wakes the Taptic Engine as a finger lands, so the first letters' ticks don't wait for it.
    static func prepare() { select.prepare(); soft.prepare() }
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let note = UINotificationFeedbackGenerator()
    static func tick() { select.selectionChanged() }
    static func found() { soft.impactOccurred() }
    static func no() { note.notificationOccurred(.warning) }
}

/// Starting Webs over, from Settings on the home screen (TGSettings.swift), while Webs is shut.
enum WebsProgress {
    /// How many webs there are in all, read from webs.json.
    static let total: Int = {
        struct Only: Decodable { var id: String }
        guard let url = Bundle.main.url(forResource: "webs", withExtension: "json"),
              let all = try? JSONDecoder().decode([Only].self, from: Data(contentsOf: url)) else { return 0 }
        return all.count
    }()

    static var solved: Int { (TGStore.get("webs-scores") as [String: WebsScore]? ?? [:]).count }

    /// Forgets every solved web, in all three levels, so each can be solved, and scored, again.
    /// Game Center keeps the best totals it was sent, so the leaderboards don't move until new
    /// totals pass them.
    static func startOver() {
        let scores: [String: WebsScore] = TGStore.get("webs-scores") ?? [:]
        for id in scores.keys { TGStore.remove("webs-g-" + id) }
        TGStore.remove("webs-scores")
    }
}
