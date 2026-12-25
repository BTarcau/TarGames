import SwiftUI
import UIKit

// Brick Smash's game state around the engine: which board is open, saving, level progress,
// the Daily and its family leaderboard score, awards and sound. Saved data, all under "smash-":
//   smash-g-daily     today's Daily: {daily, done, time, lost, score, board?}
//   smash-g-level     the level being played: {level, board?}
//   smash-progress    {unlocked, best: {level number: score}}
//   smash-stats       {dailies: [days finished], levelsCleared, perfect}
//   smash-ach, smash-ach-seen, smash-sound
//
// Launch arguments for testing (any of them also stops scores being sent to the leaderboard):
//   -smash-reset             forget every saved Brick Smash game, level and award first
//   -smash-level <n>         open level n (counting from 1), unlocking it
//   -smash-daily             open today's Daily
//   -smash-auto              the paddle plays by itself (for screenshots)
//   -smash-power <name>      start the board with that power-up or ball caught (wide, pollen, pill, mystery…)
//   -smash-menu <tab>        open the menu on play | leaders | awards | help

enum SmashMenuTab: String, CaseIterable, Sendable { case play, leaders, awards, help }
enum SmashBoardTab: Hashable, Sendable { case daily, best }

struct SmashDailySave: Codable, Equatable, Sendable {
    var daily: String
    var done = false
    var time = 0
    var lost = 0
    var score = 0
    var board: SmashEngine.Saved?

    static func == (a: Self, b: Self) -> Bool { a.daily == b.daily && a.done == b.done && a.time == b.time && a.lost == b.lost }
}

struct SmashLevelSave: Codable, Sendable {
    var level: Int
    var board: SmashEngine.Saved?
}

struct SmashProgress: Codable, Sendable {
    /// Levels open, counting from 1 (level 1 is always open).
    var unlocked = 1
    var best: [String: Int] = [:]
}

struct SmashStats: Codable, Sendable {
    var dailies: [String] = []
    var levelsCleared = 0
    var perfect = 0
}

struct SmashAward: Identifiable, Sendable {
    var id: String
    var name: String
    var desc: String

    static let all: [SmashAward] = [
        SmashAward(id: "first", name: "First Smash", desc: "Clear level 1"),
        SmashAward(id: "five", name: "Warming Up", desc: "Clear 5 levels"),
        SmashAward(id: "twelve", name: "On a Roll", desc: "Clear 12 levels"),
        SmashAward(id: "half", name: "Halfway Hero", desc: "Clear \(SmashLevels.all.count / 2) levels"),
        SmashAward(id: "all", name: "Brick Master", desc: "Clear all \(SmashLevels.all.count) levels"),
        SmashAward(id: "daily", name: "Daily Smasher", desc: "Clear a Daily"),
        SmashAward(id: "streak", name: "Three in a Row", desc: "Clear the Daily 3 days running"),
        SmashAward(id: "clean", name: "Clean Sweep", desc: "Clear a board without losing a ball"),
        SmashAward(id: "chain", name: "Chain Reaction", desc: "Set off 3 TNT in one blast"),
        SmashAward(id: "crowd", name: "Ball Pit", desc: "Have 6 balls in play at once"),
        SmashAward(id: "combo", name: "Combo 25", desc: "Break 25 bricks between paddle hits"),
        SmashAward(id: "loop", name: "Pollinator", desc: "Make 10 pollen loops in one board"),
        SmashAward(id: "collector", name: "Collector", desc: "Catch 8 power-ups in one board"),
    ]
}

/// What the result card shows after a board ends.
struct SmashResult: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case cleared, over }
    var kind: Kind
    var daily: Bool
    var practice: Bool
    var level: Int
    var score: Int
    var time: Int
    var lost: Int
    var newBest: Bool
    var hasNext: Bool
}

@MainActor @Observable
final class SmashModel {
    static let game = "smash"

    // Which screen
    var menuTab: SmashMenuTab = .play { didSet { if menuTab == .awards { seeAwards() } } }
    var playing = false
    var paused = false
    var result: SmashResult?

    // The board
    @ObservationIgnored private(set) var engine: SmashEngine?
    var frame = 0
    private(set) var isDaily = false
    private(set) var practice = false
    private(set) var levelNumber = 1

    // The numbers beside the field, copied from the engine when they change
    private(set) var score = 0
    private(set) var lives = 3
    private(set) var lost = 0
    private(set) var seconds = 0
    private(set) var phase: SmashEngine.Phase = .ready
    private(set) var powers: [SmashPickup] = []
    private(set) var canLoop = false
    /// Rockets left to fire, for the row of rockets beside the field.
    private(set) var rockets = 0
    /// The field has faded to dark after a clear (or wasn't cleared): the result card can show.
    private(set) var endFaded = true
    /// Whole seconds left on each timed power-up or ball, for the chips beside the field.
    private(set) var powerTimes: [SmashPickup: Int] = [:]

    // Saved
    private(set) var progress: SmashProgress
    private(set) var daily: SmashDailySave
    private(set) var stats: SmashStats
    private(set) var earned: [String: String]
    private var awardsSeen: Int
    var soundOn: Bool { didSet { TGStore.set("smash-sound", soundOn) } }

    // Leaderboard
    var player: TGPlayer? = TGPlayer.current
    var boardTab: SmashBoardTab = .daily
    var boardReload = 0

    @ObservationIgnored private var loopsThisBoard = 0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private let noPost: Bool
    @ObservationIgnored private let auto: Bool
    @ObservationIgnored private var autoAim = 0.0
    @ObservationIgnored private var startPower: SmashPickup?

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-smash-reset") {
            for key in ["smash-g-daily", "smash-g-level", "smash-progress", "smash-stats", "smash-ach", "smash-ach-seen"] { TGStore.remove(key) }
        }
        noPost = args.contains { $0.hasPrefix("-smash-") }
        auto = args.contains("-smash-auto")
        var prog: SmashProgress = TGStore.get("smash-progress") ?? SmashProgress()
        // New levels added after the last one: a player who cleared the old last level gets the
        // next one open, rather than having to clear it again.
        if prog.unlocked < SmashLevels.all.count, prog.best["\(prog.unlocked)"] != nil {
            prog.unlocked += 1
            TGStore.set("smash-progress", prog)
        }
        progress = prog
        stats = TGStore.get("smash-stats") ?? SmashStats()
        earned = TGStore.get("smash-ach") ?? [:]
        awardsSeen = TGStore.get("smash-ach-seen") ?? 0
        soundOn = TGStore.get("smash-sound") ?? true
        let today = TGDay.today()
        let saved: SmashDailySave? = TGStore.get("smash-g-daily")
        daily = saved?.daily == today ? saved! : SmashDailySave(daily: today)

        if let i = args.firstIndex(of: "-smash-power"), i + 1 < args.count {
            let name = args[i + 1]
            startPower = name == "mystery" ? .mystery
                : SmashPower(rawValue: name).map { .power($0) } ?? SmashBalls.named(name).map { .ball($0.id) }
        }
        if let i = args.firstIndex(of: "-smash-menu"), i + 1 < args.count, let tab = SmashMenuTab(rawValue: args[i + 1]) { menuTab = tab }
        if let i = args.firstIndex(of: "-smash-level"), i + 1 < args.count, let n = Int(args[i + 1]), (1...SmashLevels.all.count).contains(n) {
            progress.unlocked = max(progress.unlocked, n)
            startLevel(n)
        } else if args.contains("-smash-daily") {
            startDaily()
        }
        sendPendingScore()
    }

    // MARK: Starting and leaving boards

    var dailyDoneToday: Bool { daily.daily == TGDay.today() && daily.done }
    var dailyInProgress: Bool { daily.daily == TGDay.today() && !daily.done && daily.board != nil }
    var levelSave: SmashLevelSave? { TGStore.get("smash-g-level") }

    func startDaily(practice: Bool = false) {
        let today = TGDay.today()
        if daily.daily != today { daily = SmashDailySave(daily: today) }
        let e = SmashEngine(level: SmashLevels.daily(today), mode: .daily, seed: SmashRandom.seed(today) &+ (practice ? UInt64(Date().timeIntervalSince1970) : 0))
        if !practice, !daily.done, let board = daily.board { e.restore(board) }
        isDaily = true
        self.practice = practice || daily.done
        open(e)
    }

    func startLevel(_ n: Int) {
        let e = SmashEngine(level: SmashLevels.all[n - 1], mode: .level, seed: UInt64(n) &* 7919 &+ UInt64(Date().timeIntervalSince1970))
        if let s = levelSave, s.level == n, let board = s.board { e.restore(board) }
        isDaily = false
        practice = false
        levelNumber = n
        TGStore.set("smash-g-level", SmashLevelSave(level: n, board: e.saved))
        open(e)
    }

    private func open(_ e: SmashEngine) {
        engine = e
        if let p = startPower { e.apply(p); e.events.removeAll() }
        loopsThisBoard = 0
        result = nil
        // a board put back with the ball in flight waits for Go on
        paused = e.phase == .playing
        if paused { e.skipFadeIn() }
        playing = true
        if soundOn { SmashSound.warm(voice: e.ballKind.voice) }
        sync()
        startClock()
    }

    /// Back to the menu, keeping the board to come back to.
    func leave() {
        save()
        stopClock()
        playing = false
        paused = false
        result = nil
        engine = nil
        boardReload += 1
    }

    func save() {
        guard let e = engine, result == nil, e.phase == .ready || e.phase == .playing else { return }
        if isDaily {
            guard !practice else { return }
            daily.time = Int(e.time)
            daily.lost = e.lost
            daily.score = e.score
            daily.board = e.saved
            TGStore.set("smash-g-daily", daily)
        } else {
            TGStore.set("smash-g-level", SmashLevelSave(level: levelNumber, board: e.saved))
        }
    }

    func retry() {
        if isDaily { startDaily(practice: true) } else {
            TGStore.remove("smash-g-level")
            startLevel(levelNumber)
        }
    }

    func nextLevel() {
        guard levelNumber < SmashLevels.all.count else { leave(); return }
        TGStore.remove("smash-g-level")
        startLevel(levelNumber + 1)
    }

    func togglePause() {
        guard result == nil else { return }
        paused.toggle()
        if paused { save() }
        lastTick = 0
    }

    /// A tap outside the field. It only ever pauses: going on again takes the button, so a second
    /// stray tap can't start the ball.
    func tappedOutside() {
        if !paused { togglePause() }
    }

    func cameToFront() { lastTick = 0 }
    func wentToBack() {
        if playing && result == nil { paused = true }
        save()
    }

    // MARK: Input

    /// Not while paused: the paddle would jump on Go on, and the rubber paddle would read the
    /// jump as a huge slide.
    func movePaddle(to x: Double) {
        guard !paused else { return }
        engine?.paddleTarget = x
    }

    /// An arrow key held down on the Mac: -1 slides the paddle left, 1 right, 0 leaves it alone.
    @ObservationIgnored var keySlide = 0.0
    /// The paddle crosses the field in about a second.
    private static let keySpeed = SmashField.width * 1.1
    var paddleX: Double { engine?.paddleX ?? SmashField.width / 2 }

    func tap() {
        guard let e = engine, !paused, result == nil else { return }
        e.tap()
    }

    // MARK: The clock

    private func startClock() {
        guard link == nil else { return }
        let l = CADisplayLink(target: Tick(self), selector: #selector(Tick.fire(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
        lastTick = 0
    }

    private func stopClock() {
        link?.invalidate()
        link = nil
    }

    /// The display link holds this, not the model, so the model can go away.
    @MainActor private final class Tick: NSObject {
        weak var model: SmashModel?
        init(_ model: SmashModel) { self.model = model }
        @objc func fire(_ link: CADisplayLink) { model?.tick(link.timestamp) }
    }

    private func tick(_ now: CFTimeInterval) {
        defer { lastTick = now }
        guard let e = engine, lastTick > 0 else { return }
        let dt = min(0.05, now - lastTick)
        if !paused && result == nil {
            if keySlide != 0 {
                e.paddleTarget = max(0, min(SmashField.width, e.paddleX + keySlide * Self.keySpeed * dt))
            }
            if auto { autoplay(e) }
            e.advance(dt)
            handle(e)
        } else if !paused && e.phase == .cleared {
            // the last bricks finish breaking as the field fades to dark
            e.advance(dt)
            e.events.removeAll()
        } else {
            e.advance(0)
        }
        sync()
        // nothing moves while paused or once the result card is up: no need to redraw
        if !paused && !(result != nil && endFaded) { frame &+= 1 }
    }

    private func autoplay(_ e: SmashEngine) {
        if e.hasStuckBall && e.clock.truncatingRemainder(dividingBy: 1) < 0.02 { e.tap() }
        if e.canTap && Int(e.clock * 10) % 7 == 0 { e.tap() }
        // rockets: one about every 1.5 s, when nothing else wants the tap
        if e.canFire && !e.canTap && Int(e.clock * 10) % 15 == 0 && e.clock.truncatingRemainder(dividingBy: 0.1) < 0.02 { e.tap() }
        let falling = e.balls.filter { $0.vy > 0 && !$0.stuck }
        if let b = (falling.isEmpty ? e.balls : falling).max(by: { $0.y < $1.y }) { e.paddleTarget = b.x + autoAim }
        if e.events.contains(where: { $0 == .paddle || $0 == .rubber }) { autoAim = Double.random(in: -24...24) }
    }

    private func sync() {
        guard let e = engine else { return }
        if score != e.score { score = e.score }
        if lives != e.lives { lives = e.lives }
        if lost != e.lost { lost = e.lost }
        if seconds != Int(e.time) { seconds = Int(e.time) }
        if phase != e.phase { phase = e.phase }
        let p = e.activePickups
        if powers != p { powers = p }
        if canLoop != e.canTap { canLoop = e.canTap }
        if rockets != e.rockets { rockets = e.rockets }
        let faded = e.phase != .cleared || e.clearedAge >= SmashDraw.fadeOut
        if endFaded != faded { endFaded = faded }
        var times: [SmashPickup: Int] = [:]
        for item in p {
            switch item {
            case .power(let x): if x.duration != nil { times[item] = Int(e.remaining(x).rounded(.up)) }
            case .ball: if let r = e.ballRemaining { times[item] = Int(r.rounded(.up)) }
            case .mystery, .bonus: break
            }
        }
        if powerTimes != times { powerTimes = times }
    }

    // MARK: What happened this frame

    private func handle(_ e: SmashEngine) {
        let events = e.events
        e.events.removeAll(keepingCapacity: true)
        let voice = e.ballKind.voice
        for ev in events {
            switch ev {
            case .launch: SmashSound.play(.launch, on: soundOn)
            case .paddle: SmashSound.play(.paddle, on: soundOn, voice: voice); SmashSound.buzz(.paddle)
            case .rubber: SmashSound.play(.rubber, on: soundOn); SmashSound.buzz(.paddle)
            case .wall: SmashSound.play(.wall, on: soundOn)
            case .brick(let row): SmashSound.play(.brick(row), on: soundOn, voice: voice)
            case .crack: SmashSound.play(.crack, on: soundOn, voice: voice)
            case .steel: SmashSound.play(.steel, on: soundOn)
            case .boom: SmashSound.play(.boom, on: soundOn); SmashSound.buzz(.boom)
            case .portal: SmashSound.play(.portal, on: soundOn)
            case .newBall: SmashSound.play(.launch, on: soundOn)
            case .loop:
                loopsThisBoard += 1
                SmashSound.play(.loop, on: soundOn); SmashSound.buzz(.loop)
            case .pill: SmashSound.play(.boom, on: soundOn, voice: voice)
            case .rocket: SmashSound.play(.rocket, on: soundOn); SmashSound.buzz(.rocket)
            case .rocketBoom: SmashSound.play(.rocketBoom, on: soundOn); SmashSound.buzz(.rocketBoom)
            case .magnet: SmashSound.play(.magnet, on: soundOn)
            case .cannon: SmashSound.play(.cannon, on: soundOn)
            case .pickup(.bonus(let n)):
                SmashSound.play(.coin(n), on: soundOn)
                SmashSound.buzz(.paddle)
            case .pickup(.mystery):
                // the reveal; what it turned into follows as its own pick-up
                SmashSound.play(.mystery, on: soundOn)
            case .pickup(let item):
                // a ball's jingle is in its own voice
                SmashSound.play(item.good ? .good : .bad, on: soundOn, voice: item.kind?.voice ?? SmashBallVoice())
                SmashSound.buzz(.good)
            case .ballLost:
                SmashSound.play(.lost, on: soundOn); SmashSound.buzz(.lost)
                save()
            case .chip(let m): SmashSound.play(.chip(m), on: soundOn)
            case .rubble(let m): SmashSound.play(.rubble(m), on: soundOn)
            case .fizz: SmashSound.play(.fizz, on: soundOn)
            case .tvStatic: SmashSound.play(.tvStatic, on: soundOn)
            case .prism: SmashSound.play(.prism, on: soundOn)
            case .fall: SmashSound.play(.fall, on: soundOn); SmashSound.buzz(.good)
            case .opened: SmashSound.play(.opened, on: soundOn)
            case .sink: SmashSound.play(.sink, on: soundOn)
            case .cleared: finish(e, cleared: true)
            case .over: finish(e, cleared: false)
            }
        }
        // awards that can come mid-board
        if e.bestChain >= 3 { award("chain") }
        if e.maxBallsAtOnce >= 6 { award("crowd") }
        if e.maxCombo >= 25 { award("combo") }
        if loopsThisBoard >= 10 { award("loop") }
        if e.caught >= 8 { award("collector") }
    }

    private func finish(_ e: SmashEngine, cleared: Bool) {
        let time = max(1, Int(e.time.rounded()))
        if cleared {
            SmashSound.play(.cleared, on: soundOn)
            SmashSound.buzz(.cleared)
            TGToasts.shared.confetti()
            if e.lost == 0 { award("clean"); stats.perfect += 1 }
        }
        var newBest = false
        if isDaily {
            if cleared && !practice {
                daily.done = true
                daily.time = time
                daily.lost = e.lost
                daily.score = e.score
                daily.board = nil
                TGStore.set("smash-g-daily", daily)
                if !stats.dailies.contains(daily.daily) { stats.dailies.append(daily.daily) }
                stats.dailies = Array(stats.dailies.suffix(60))
                award("daily")
                if streak(endingOn: daily.daily) >= 3 { award("streak") }
                reportScore(time: time, lost: e.lost)
            }
        } else {
            TGStore.remove("smash-g-level")
            if cleared {
                stats.levelsCleared += 1
                progress.unlocked = min(SmashLevels.all.count, max(progress.unlocked, levelNumber + 1))
                let key = String(levelNumber)
                newBest = e.score > (progress.best[key] ?? 0)
                if newBest { progress.best[key] = e.score }
                TGStore.set("smash-progress", progress)
                let clearedLevels = progress.best.count
                if levelNumber >= 1 { award("first") }
                if clearedLevels >= 5 { award("five") }
                if clearedLevels >= 12 { award("twelve") }
                if clearedLevels >= SmashLevels.all.count / 2 { award("half") }
                if clearedLevels >= SmashLevels.all.count { award("all") }
            }
        }
        TGStore.set("smash-stats", stats)
        result = SmashResult(kind: cleared ? .cleared : .over, daily: isDaily, practice: practice, level: levelNumber,
                             score: e.score, time: time, lost: e.lost, newBest: newBest,
                             hasNext: !isDaily && cleared && levelNumber < SmashLevels.all.count)
    }

    /// Days in a row the Daily was cleared, ending on `day`.
    private func streak(endingOn day: String) -> Int {
        var n = 0, d = day
        while stats.dailies.contains(d) { n += 1; d = TGDay.before(d) }
        return n
    }

    var dailyStreak: Int {
        let today = TGDay.today()
        return stats.dailies.contains(today) ? streak(endingOn: today) : streak(endingOn: TGDay.before(today))
    }

    // MARK: Awards

    private func award(_ id: String) {
        guard earned[id] == nil, let a = SmashAward.all.first(where: { $0.id == id }) else { return }
        earned[id] = TGDay.today()
        TGStore.set("smash-ach", earned)
        TGToasts.shared.achievement(a.name)
    }

    var awardsDot: Bool { earned.count > awardsSeen }

    private func seeAwards() {
        awardsSeen = earned.count
        TGStore.set("smash-ach-seen", awardsSeen)
    }

    // MARK: Family leaderboard

    /// The Daily's time goes to the family leaderboard. Each ball lost past the first 3 adds 30 s
    /// there (the server's rule for mistakes).
    /// A run that couldn't be sent yet (offline, or not signed in to Game Center) is kept and
    /// sent the next time Brick Smash opens.
    struct PendingScore: Codable { var date: String; var time: Int; var lost: Int }

    private func reportScore(time: Int, lost: Int) {
        guard !noPost else { return }
        let run = PendingScore(date: daily.daily, time: time, lost: lost)
        TGStore.set("smash-pending-score", run)
        send(run)
    }

    /// Sends a kept run, if there is one.
    func sendPendingScore() {
        guard !noPost, let run: PendingScore = TGStore.get("smash-pending-score") else { return }
        send(run)
    }

    private func send(_ run: PendingScore) {
        guard let p = TGPlayer.fromGameCenter() else { return }
        let body: [String: any Sendable] = [
            "name": p.name, "id": p.id, "mode": "daily", "level": "daily",
            "date": run.date, "time": run.time, "mistakes": run.lost, "hints": 0, "helps": 0, "reveals": 0,
        ]
        Task {
            guard (try? await TGLeaderboard.post(game: Self.game, path: "/score", body: body)) != nil else { return }
            TGStore.remove("smash-pending-score")
            player = TGPlayer.current
            boardReload += 1
        }
    }

    func join(as name: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !n.isEmpty else { return }
        player = TGPlayer.set(name: n)
        boardReload += 1
    }
}
