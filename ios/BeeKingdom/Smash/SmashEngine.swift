import Foundation

// Brick Smash's rules and physics: a ball, a paddle and a wall of bricks, on a wide (landscape)
// field. Pure Swift with no UIKit, so ios/check-smash.sh can play every level headless.
//
// The field is 560 × 330 units; the view scales it to fit. Physics runs in fixed steps
// (SmashEngine.stepLength) so play is the same at 60 or 120 frames a second.

// MARK: - Random numbers

/// SplitMix64: small, fast and the same everywhere, so a seed always makes the same board.
struct SmashRandom: Codable, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
    mutating func int(_ n: Int) -> Int { n <= 1 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Double) -> Bool { unit() < p }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }

    /// FNV-1a of a string, for seeds made from a date.
    static func seed(_ text: String) -> UInt64 {
        var h: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        return h
    }
}

// MARK: - The field

enum SmashField {
    static let width = 560.0
    static let height = 330.0
    static let cols = 16
    static let maxRows = 10
    static let brickW = 33.0
    static let brickH = 14.0
    static let left = (width - Double(cols) * brickW) / 2
    static let top = 24.0
    /// The top of the paddle.
    static let paddleY = height - 24
    static let paddleH = 8.0
    static let netY = height - 8
    static let ballR = 4.5
    static let megaR = 8.0
    static let paddleW = 66.0
}

// MARK: - Bricks

enum SmashBrickKind: String, Codable, Sendable, CaseIterable {
    /// One hit, in one of eight colors.
    case plain
    /// Two hits / three hits.
    case tough, hard
    /// Never breaks.
    case steel
    /// Blows up, breaking every brick around it (and setting off other TNT).
    case tnt
    /// Breaks at a touch without turning the ball.
    case glass
    /// Always drops a good power-up.
    case gift
    /// Slides along its row.
    case mover
    /// Grows back a few seconds after it breaks, unless the board is cleared first.
    case regrow
    /// Two of a kind are joined: a ball that goes into one comes out of the other.
    case portal
    /// Breaking it opens every lock.
    case key
    /// Steel until the key breaks, then a plain brick.
    case lock
    /// Invisible until the first hit, then breaks on the second.
    case ghost
    /// A round post that never breaks; the ball rebounds off it.
    case bumper
    /// Breaking it lets out another ball.
    case cage
    /// Lights a burn that runs along every fuse brick touching it, one after another (and sets
    /// off TNT at the end of the line).
    case fuse
    /// Materials that take several hits and show their damage: sandstone 2, ice 2, stone 3, marble 4.
    case sandstone, ice, stone, marble
    /// Breaks every plain brick of its own color (the color around it) wherever they are.
    case prism
    /// Shut until a brick beside it breaks; then a plain brick.
    case crate
    /// Shut until the ball has come off the paddle as many times as its number; then a plain brick.
    case countdown

    /// Must be broken to clear the board.
    var counts: Bool { self != .steel && self != .portal && self != .bumper }

    var hits: Int {
        switch self {
        case .tough, .ghost, .sandstone, .ice: 2
        case .hard, .stone: 3
        case .marble: 4
        // the number on it (a level can ask for 4 to 9)
        case .countdown: 5
        default: 1
        }
    }

    /// Starts shut (`locked`): nothing breaks it until it opens. Locks do too, on a board with a key.
    var startsShut: Bool { self == .crate || self == .countdown }

    var points: Int {
        switch self {
        case .tough: 20
        case .hard: 30
        case .tnt: 25
        case .gift, .key, .cage: 40
        case .mover, .regrow, .ghost: 25
        case .fuse: 15
        case .sandstone, .ice: 20
        case .stone: 30
        case .marble: 45
        case .prism: 40
        case .crate, .countdown: 20
        default: 10
        }
    }

    var name: String {
        switch self {
        case .plain: "Brick"
        case .tough: "Tough brick"
        case .hard: "Hard brick"
        case .steel: "Steel"
        case .tnt: "TNT"
        case .glass: "Glass"
        case .gift: "Gift"
        case .mover: "Slider"
        case .regrow: "Regrower"
        case .portal: "Portal"
        case .key: "Key"
        case .lock: "Lock"
        case .ghost: "Ghost"
        case .bumper: "Bumper"
        case .cage: "Ball cage"
        case .fuse: "Fuse"
        case .sandstone: "Sandstone"
        case .ice: "Ice"
        case .stone: "Stone"
        case .marble: "Marble"
        case .prism: "Prism"
        case .crate: "Crate"
        case .countdown: "Countdown"
        }
    }

    var about: String {
        switch self {
        case .plain: "Breaks in one hit."
        case .tough: "Takes two hits."
        case .hard: "Takes three hits."
        case .steel: "Never breaks. Doesn't need to."
        case .tnt: "Blows up the bricks around it, and other TNT."
        case .glass: "Shatters without turning the ball."
        case .gift: "Always drops a good power-up."
        case .mover: "Slides along its row."
        case .regrow: "Grows back after 9 seconds."
        case .portal: "Sends the ball to its twin."
        case .key: "Opens every lock."
        case .lock: "Steel until you break the key."
        case .ghost: "Invisible until the first hit. Breaks up into static."
        case .bumper: "Round post that bounces the ball."
        case .cage: "Lets out an extra ball."
        case .fuse: "Break one and the burn runs along the fuse to any TNT."
        case .sandstone: "Takes two hits, and crumbles."
        case .ice: "Takes two hits. Cracks on the first."
        case .stone: "Takes three hits."
        case .marble: "Takes four hits."
        case .prism: "Breaks every brick of its color."
        case .crate: "Opens when a brick beside it breaks."
        case .countdown: "Counts down each time the ball comes off the paddle. Opens at zero."
        }
    }

    /// Takes several hits and shows its damage, with its own hit and break sounds.
    var isMaterial: Bool {
        switch self {
        case .sandstone, .ice, .stone, .marble: true
        default: false
        }
    }
}

struct SmashBrick: Codable, Sendable {
    var kind: SmashBrickKind
    var row: Int
    var col: Int
    var x: Double
    var y: Double
    var hits: Int
    /// Plain bricks: 0 red … 7 pink. Portals: which pair.
    var color: Int
    var alive = true
    var revealed = false
    /// Shut: nothing breaks it for now (a lock before its key, a crate, a countdown).
    var locked = false
    var regrowAt: Double?
    var vx = 0.0
    var partner = -1
    var flash = 0.0
    /// A fuse (or TNT) the burn has reached: the clock time it goes up.
    var burnAt: Double?

    var w: Double { SmashField.brickW }
    var h: Double { SmashField.brickH }
    var cx: Double { x + w / 2 }
    var cy: Double { y + h / 2 }
    var bumperR: Double { h * 0.62 }
}

// MARK: - Power-ups

/// Power-ups that aren't balls (each special ball is its own SmashBallKind in SmashBalls.swift).
///
/// Power-ups fill two slots: one paddle power-up and one ball power-up can run together, and
/// catching another of the same slot replaces the one there. Special balls take the ball slot.
/// Split ball is the one ball power-up that doubles up: it adds balls of whatever kind is in play.
/// The rest (slow, fast, extra ball, net, bomb, +500) take no slot.
enum SmashPower: String, Codable, Sendable, CaseIterable {
    case wide, shrink, laser, sticky, rubber, rocket, magnet, cannon, split, slow, fast, life, net, bomb, points

    enum Slot: Sendable { case paddle, none }

    var slot: Slot {
        switch self {
        case .wide, .shrink, .laser, .sticky, .rubber, .rocket, .magnet, .cannon: .paddle
        default: .none
        }
    }

    var good: Bool { self != .shrink && self != .fast }

    var name: String {
        switch self {
        case .wide: "Wide paddle"
        case .shrink: "Small paddle"
        case .laser: "Lasers"
        case .sticky: "Sticky paddle"
        case .rubber: "Rubber paddle"
        case .rocket: "Rockets"
        case .magnet: "Magnet"
        case .cannon: "Side cannons"
        case .split: "Split ball"
        case .slow: "Slow ball"
        case .fast: "Fast ball"
        case .life: "Extra ball"
        case .net: "Safety net"
        case .bomb: "Bomb"
        case .points: "Bonus 500"
        }
    }

    var about: String {
        switch self {
        case .wide: "The paddle grows for 20 s."
        case .shrink: "The paddle shrinks for 15 s."
        case .laser: "The paddle fires lasers for 10 s."
        case .sticky: "Catch the ball, tap to let go. 15 s."
        case .rubber: "Slide the paddle as the ball lands to curve it. Faster slide, more spin. 20 s."
        case .rocket: "\(SmashEngine.rocketLoad) rockets: tap to fire one straight up. It blows up the first brick it hits and its neighbors."
        case .magnet: "Pulls a falling ball toward the paddle. 20 s."
        case .cannon: "Guns on the paddle fire a pellet every 0.6 s. 12 s."
        case .split: "Every ball splits into three."
        case .slow: "The ball slows down for 12 s."
        case .fast: "The ball speeds up for 10 s."
        case .life: "One more ball. In the Daily, takes back a lost ball."
        case .net: "A net under the paddle saves one ball."
        case .bomb: "The next brick you break blows up."
        case .points: "500 points."
        }
    }

    var symbol: String {
        switch self {
        case .wide: "arrow.left.and.right"
        case .shrink: "arrow.right.and.line.vertical.and.arrow.left"
        case .laser: "bolt.fill"
        case .sticky: "hand.raised.fill"
        // the three below draw their own icons (SmashDraw.powerIcon); these are stand-ins
        case .rubber: "tropicalstorm"
        case .rocket: "arrowshape.up.fill"
        case .magnet: "dot.radiowaves.up.forward"
        case .cannon: "smallcircle.filled.circle"
        case .split: "circle.grid.3x3.fill"
        case .slow: "tortoise.fill"
        case .fast: "hare.fill"
        case .life: "heart.fill"
        case .net: "rectangle.split.3x1"
        case .bomb: "burst.fill"
        case .points: "star.fill"
        }
    }

    var duration: Double? {
        switch self {
        case .wide: 20
        case .shrink: 15
        case .laser: 10
        case .sticky: 15
        case .rubber: 20
        case .magnet: 20
        case .cannon: 12
        case .slow: 12
        case .fast: 10
        default: nil
        }
    }

    var weight: Int {
        switch self {
        case .wide, .split: 12
        // bonus capsules (SmashPickup.bonus) drop in its place now
        case .points: 0
        case .laser, .sticky, .slow, .rubber: 8
        case .net, .shrink, .fast, .magnet, .cannon: 7
        case .bomb, .rocket: 6
        case .life: 3
        }
    }
}

/// Anything that drops from a brick: a power-up, a special ball, a mystery capsule or bonus points.
enum SmashPickup: Hashable, Sendable {
    case power(SmashPower)
    case ball(String)
    /// "?": turns into a random paddle or ball power-up when caught.
    case mystery
    /// Bonus points, worth the number on the capsule. Drops on its own table (SmashEngine.bonusValues).
    case bonus(Int)

    var kind: (any SmashBallKind)? { if case .ball(let id) = self { SmashBalls.named(id) } else { nil } }

    var name: String {
        switch self {
        case .power(let p): p.name
        case .ball: kind?.name ?? ""
        case .mystery: "Mystery"
        case .bonus(let n): "+\(n)"
        }
    }
    var about: String {
        switch self {
        case .power(let p): p.about
        case .ball: kind?.about ?? ""
        case .mystery: "Turns into a random paddle or ball power-up. Could be a bad one!"
        case .bonus(let n): "\(n) points."
        }
    }
    var symbol: String {
        switch self {
        case .power(let p): p.symbol
        case .ball: kind?.symbol ?? "circle.fill"
        case .mystery: "questionmark"
        case .bonus: "star.fill"
        }
    }
    var good: Bool { switch self { case .power(let p): p.good; default: true } }
    var weight: Int {
        switch self {
        case .power(let p): p.weight
        case .ball: kind?.weight ?? 0
        case .mystery: 8
        case .bonus: 0
        }
    }
    var duration: Double? { switch self { case .power(let p): p.duration; case .ball: kind?.duration; default: nil } }
    /// Takes the paddle slot or the ball slot (what a mystery capsule can turn into).
    var slotted: Bool {
        switch self {
        case .power(let p): p.slot == .paddle || p == .split
        case .ball: true
        default: false
        }
    }

    /// Everything that can drop from the power-up table, power-ups first.
    static var all: [SmashPickup] { SmashPower.allCases.map { .power($0) } + SmashBalls.all.map { .ball($0.id) } + [.mystery] }
}

// MARK: - How bricks break

/// The animation a brick plays as it breaks. Each ball kind picks one; TNT and lasers have their own.
enum SmashBreakStyle: String, Sendable, CaseIterable {
    /// Falls apart in little chips (the normal ball).
    case crumble
    /// Glows, chars and lets off rising embers (fireball).
    case burn
    /// Splits into shards that fly on along the ball's path (power ball).
    case shatter
    /// Swells and pops with a ring (pill ball).
    case pop
    /// Bursts into petals and pollen (pollen ball).
    case bloom
    /// Squashes flat with dust (mega ball).
    case crush
    /// Flashes white and flies apart (TNT and bombs).
    case blast
    /// Sliced by a laser: thin glowing halves.
    case zap
    /// Flares bright and fizzes away in sparks (a burning fuse).
    case spark
    /// Flickers into TV static, then shuts off to a line (ghost bricks).
    case staticTV
    /// Tumbles down off the board (cut loose on a hanging board).
    case fall

    /// How long the brick's own animation lasts.
    var life: Double {
        switch self {
        case .crumble: 0.25
        case .burn: 0.5
        case .shatter: 0.45
        case .pop: 0.3
        case .bloom: 0.45
        case .crush: 0.3
        case .blast: 0.35
        case .zap: 0.3
        case .spark: 0.35
        case .staticTV: 0.45
        case .fall: 0.8
        }
    }
}

// MARK: - A level, as rows of letters

/// One board: up to 10 rows of 16 letters.
///   . empty       r o y g c b p w  plain bricks in eight colors
///   2 tough       3 hard           # steel          T TNT
///   G glass       * gift           M slider         R regrower
///   O Q portals (each letter twice)                 K key   L lock
///   I ghost       U bumper         X ball cage
///   F fuse        S sandstone      E ice            N stone   A marble
///   P prism (takes the color of the plain bricks touching it)
///   C crate       4 to 9 countdown, opening after that many paddle hits
struct SmashLevel: Sendable {
    var name: String
    var rows: [String]
    var speed: Double = 220
    /// A line shown before the first launch, on boards that bring in something new.
    var hint: String?
    /// The bricks hang from the top row: any cut off from it fall.
    var hangs = false
    /// The whole wall sinks a row every this many seconds, stopping well above the paddle.
    var sinkEvery: Double?
    /// The first this many rows start above the field and come in as the wall sinks (on top of the usual 10).
    var hidden = 0
    /// The most pinwheels in the air at once.
    var pinwheels = 0
}
// MARK: - The engine

final class SmashEngine {
    enum Mode: String, Codable, Sendable { case level, daily }
    enum Phase: String, Codable, Sendable { case ready, playing, cleared, over }

    /// One ball. The fields after `portalWait` are for special balls to use as they need.
    struct Ball {
        var x: Double
        var y: Double
        var vx = 0.0
        var vy = 0.0
        var stuck = true
        var offset = 0.0
        var portalWait = 0.0
        /// Pollen: it has just come off the paddle, so a tap now makes it loop.
        var armed = false
        /// Pollen: seconds left in a loop, and the loop's centre, start angle and direction.
        var loop: Double?
        var loopX = 0.0
        var loopY = 0.0
        var loopA = 0.0
        var loopTurn = 1.0
        /// Seconds of dust trail left.
        var dust = 0.0
        /// Pill: its tumble angle, and which way it turns.
        var tumble = 0.0
        var tumbleTurn = 1.0
        /// Spin from the rubber paddle, in radians a second that the ball's path turns
        /// (positive curves right while going up), and the angle the ball's stripe has turned.
        var spin = 0.0
        var spinAngle = 0.0
        /// The magnet paddle has this ball in its pull (so its hum plays once a fall).
        var pulled = false
        /// Where the ball has just been, newest last: every ball draws a fading trail.
        var trail: [Point] = []
    }
    struct Point: Sendable { var x: Double; var y: Double }
    struct Drop { var x: Double; var y: Double; var item: SmashPickup; var spin = 0.0 }
    /// Words that float up from the paddle for a moment: "+250", or what a mystery capsule became.
    struct Callout { var x: Double; var y: Double; var text: String; var color: UInt32; var age = 0.0; static let life = 1.1 }
    struct Shot { var x: Double; var y: Double }
    /// A rocket from the rocket paddle: flies straight up until it hits a brick. `age` is for its flame.
    struct Rocket { var x: Double; var y: Double; var age = 0.0 }
    /// A particle. `color` 0…7 is a brick color; the named constants below are special.
    struct Bit { var x, y, vx, vy, life, maxLife, size: Double; var color: Int; var spin = 0.0; var gravity = 1.0 }
    /// A pinwheel: drifts down from the top, turning any ball that hits it. Gone at a hit.
    struct Pinwheel { var x: Double; var y: Double; var age = 0.0; var sway = 0.0; static let r = 9.0 }
    /// A brick playing its break animation.
    struct Fade {
        var brick: SmashBrick
        var style: SmashBreakStyle
        var age = 0.0
        /// The ball's direction when it broke, for shards.
        var dx = 0.0
        var dy = -1.0
        var t: Double { min(1, age / style.life) }
    }

    enum Event: Equatable {
        case launch, paddle, rubber, wall, brick(row: Int), crack, steel, boom, portal, newBall, loop, pill
        /// A rocket goes up / a rocket blows up / a ball comes into the magnet's pull / the side cannons fire.
        case rocket, rocketBoom, magnet, cannon
        case pickup(SmashPickup), ballLost, cleared, over
        /// A material brick hit but not broken, and one breaking.
        case chip(SmashBrickKind), rubble(SmashBrickKind)
        /// A fuse brick burning, and a ghost going to static.
        case fizz, tvStatic
        /// A prism breaking; bricks cut loose and falling; a crate or countdown opening; the wall sinking a row.
        case prism, fall, opened, sink
    }

    static let stepLength = 1.0 / 240
    /// The most spin the rubber paddle gives, and how fast spin wears off (a share a second).
    static let maxSpin = 1.3
    static let spinFade = 0.95
    static let regrowDelay = 10.0
    static let maxBalls = 12
    /// Rockets the rocket paddle gives; how far above the paddle the magnet pulls, and how hard;
    /// seconds between side-cannon shots.
    static let rocketLoad = 8
    static let magnetReach = 90.0
    static let magnetPull = 480.0
    static let cannonEvery = 0.6
    static let trailLength = 9
    /// Bonus capsules: how often one drops from a brick that dropped nothing else, and the values
    /// with their weights (small ones common; a whole board of them is worth far less than clearing it).
    static let bonusChance = 0.14
    static let bonusValues: [(points: Int, weight: Int)] = [(50, 45), (100, 30), (250, 17), (500, 8)]
    static let pollenColor = 100, emberColor = 101, petalColor = 102, sparkColor = 103, dustColor = 104, shardColor = 105
    static let sandColor = 106, iceColor = 107, stoneColor = 108, marbleColor = 109, staticColor = 110
    /// Seconds the burn takes to go from one fuse brick to the next.
    static let fuseDelay = 0.1
    /// A sinking wall stops when its lowest brick would pass this, and how fast it slides.
    static let sinkFloor = 220.0
    static let sinkSpeed = 45.0
    /// Seconds between pinwheels.
    static let pinwheelEvery = 7.0

    let mode: Mode
    let level: SmashLevel
    var bricks: [SmashBrick] = []
    var balls: [Ball] = []
    var drops: [Drop] = []
    var shots: [Shot] = []
    var rocketsFlying: [Rocket] = []
    var pellets: [Shot] = []
    var bits: [Bit] = []
    var fades: [Fade] = []
    var callouts: [Callout] = []
    private(set) var pinwheels: [Pinwheel] = []

    /// Where the player wants the paddle (its centre); the paddle goes there each step.
    var paddleTarget = SmashField.width / 2
    private(set) var paddleX = SmashField.width / 2
    private(set) var paddleW = SmashField.paddleW
    /// How fast the paddle is sliding (units a second, smoothed): the rubber paddle's spin.
    private(set) var paddleSpeed = 0.0

    var phase: Phase = .ready
    var lives = 3
    var score = 0
    /// Balls lost this game (the Daily's penalty count).
    var lost = 0
    /// Seconds of play (only while a ball is moving).
    var time = 0.0
    /// Seconds since the engine started, for timers.
    private(set) var clock = 0.0
    /// Seconds since the board was cleared, for the fade to dark.
    private(set) var clearedAge = 0.0
    /// Seconds since this engine was made, counting every step: the view fades the board in.
    private(set) var age = 0.0
    /// Timed power-up → the clock time it runs out.
    private(set) var effects: [SmashPower: Double] = [:]
    /// The kind every ball is now, and when it goes back to normal (nil: until lost or replaced).
    private(set) var ballKind: any SmashBallKind = SmashBalls.normal
    private(set) var ballUntil: Double?
    private(set) var netOn = false
    private(set) var bombs = 0
    private(set) var combo = 0
    private var speedBase: Double
    private var laserWait = 0.0
    private var cannonWait = 0.0
    private var pinwheelWait = 3.0
    /// Seconds until the wall sinks again, how far it still has to slide, and how far it has come in all.
    private var sinkWait = 0.0
    private var sinkLeft = 0.0
    private var sunk = 0.0
    private var rocketsLeft = 0
    private var rng: SmashRandom
    private var spare = 0.0
    private var trailWait = 0.0
    /// The break animation for what's breaking bricks right now.
    private var breakStyle: SmashBreakStyle = .crumble
    private var breakDir = (0.0, -1.0)

    // Records for awards.
    private(set) var maxCombo = 0
    private(set) var maxBallsAtOnce = 1
    private(set) var bestChain = 0
    private(set) var caught = 0

    var events: [Event] = []

    init(level: SmashLevel, mode: Mode, seed: UInt64) {
        self.level = level
        self.mode = mode
        speedBase = level.speed
        rng = SmashRandom(seed: seed)
        bricks = Self.build(level)
        sinkWait = level.sinkEvery ?? 0
        serve()
    }

    /// Lays out a level's letters as bricks.
    static func build(_ level: SmashLevel) -> [SmashBrick] {
        var out: [SmashBrick] = []
        var firstOf: [Character: Int] = [:]
        let colors: [Character: Int] = ["r": 0, "o": 1, "y": 2, "g": 3, "c": 4, "b": 5, "p": 6, "w": 7]
        for (r, line) in level.rows.prefix(SmashField.maxRows + level.hidden).enumerated() {
            for (c, ch) in Array(line).prefix(SmashField.cols).enumerated() {
                let kind: SmashBrickKind
                var color = r % 8
                switch ch {
                case ".", " ": continue
                case "2": kind = .tough
                case "3": kind = .hard
                case "#": kind = .steel
                case "T": kind = .tnt
                case "G": kind = .glass
                case "*": kind = .gift
                case "M": kind = .mover
                case "R": kind = .regrow
                case "O", "Q": kind = .portal; color = ch == "O" ? 0 : 1
                case "K": kind = .key
                case "L": kind = .lock
                case "I": kind = .ghost
                case "U": kind = .bumper
                case "X": kind = .cage
                case "F": kind = .fuse
                case "S": kind = .sandstone
                case "E": kind = .ice
                case "N": kind = .stone
                case "A": kind = .marble
                case "P": kind = .prism
                case "C": kind = .crate
                case "4", "5", "6", "7", "8", "9": kind = .countdown
                default: kind = .plain; color = colors[ch] ?? r % 8
                }
                var b = SmashBrick(kind: kind, row: r, col: c,
                                   x: SmashField.left + Double(c) * SmashField.brickW,
                                   y: SmashField.top + Double(r - level.hidden) * SmashField.brickH,
                                   hits: kind.hits, color: color)
                b.locked = kind.startsShut
                if kind == .countdown { b.hits = ch.wholeNumberValue ?? kind.hits }
                if kind == .mover { b.vx = r % 2 == 0 ? 46 : -46 }
                if kind == .portal {
                    if let first = firstOf[ch] {
                        b.partner = first
                        out[first].partner = out.count
                        firstOf[ch] = nil
                    } else {
                        firstOf[ch] = out.count
                    }
                }
                out.append(b)
            }
        }
        let hasKey = out.contains { $0.kind == .key }
        for i in out.indices where out[i].kind == .lock { out[i].locked = hasKey }
        // a prism is the color most of the plain bricks touching it are
        for i in out.indices where out[i].kind == .prism {
            var count = [Int](repeating: 0, count: 8)
            for o in out where o.kind == .plain && abs(o.row - out[i].row) <= 1 && abs(o.col - out[i].col) <= 1 { count[o.color] += 1 }
            out[i].color = count.indices.max { count[$0] < count[$1] } ?? 0
        }
        return out
    }

    // MARK: Reading the state

    func active(_ p: SmashPower) -> Bool { (effects[p] ?? 0) > clock }
    /// Seconds left of a timed power-up (0 for Rockets, which last until they're used up).
    func remaining(_ p: SmashPower) -> Double { p.duration == nil ? 0 : max(0, (effects[p] ?? 0) - clock) }
    /// Seconds left of the special ball, or nil when it lasts until lost (or there is none).
    var ballRemaining: Double? { ballUntil.map { max(0, $0 - clock) } }

    /// One bar over the field for a running power-up: what it is, and the share of its time left
    /// (nil: lasts until something happens, such as a pollen ball until it's lost).
    struct Timer { var item: SmashPickup; var left: Double?; var seconds: Double? }
    /// The bars over the field: the paddle slot, then the ball slot, then slow or fast ball.
    var timers: [Timer] {
        var out: [Timer] = []
        for p in SmashPower.allCases where p.slot == .paddle && active(p) {
            // Rockets have no clock: a full bar that doesn't blink
            out.append(Timer(item: .power(p), left: p.duration.map { remaining(p) / $0 }, seconds: p.duration == nil ? nil : remaining(p)))
        }
        if isSpecialBall {
            let r = ballRemaining
            out.append(Timer(item: .ball(ballKind.id), left: r.flatMap { r in ballKind.duration.map { min(1, r / $0) } }, seconds: r))
        }
        for p in [SmashPower.slow, .fast] where active(p) {
            out.append(Timer(item: .power(p), left: p.duration.map { remaining(p) / $0 }, seconds: remaining(p)))
        }
        return out
    }
    var isSpecialBall: Bool { ballKind.id != SmashBalls.normal.id }
    /// What's caught now, for the chips beside the field: the special ball first.
    var activePickups: [SmashPickup] {
        (isSpecialBall ? [.ball(ballKind.id)] : []) + SmashPower.allCases.filter { active($0) }.map { .power($0) }
    }
    var ballR: Double { ballKind.radius }
    var bricksLeft: Int { bricks.filter { $0.alive && $0.kind.counts }.count }
    var bricksTotal: Int { bricks.filter { $0.kind.counts }.count }
    var hasStuckBall: Bool { balls.contains { $0.stuck } }
    /// A tap would do something special now (beyond launching).
    var canTap: Bool { !hasStuckBall && ballKind.canTap(self) }
    /// Rockets left to fire (0 unless the rocket paddle is on).
    var rockets: Int { active(.rocket) ? rocketsLeft : 0 }
    /// A tap would fire a rocket now.
    var canFire: Bool { phase == .playing && !hasStuckBall && rockets > 0 }

    /// The balls' speed now.
    var speed: Double {
        speedBase * (active(.slow) ? 0.7 : 1) * (active(.fast) ? 1.3 : 1)
    }

    /// The bottom of the lowest brick still standing.
    var pollenZoneTop: Double {
        bricks.filter { $0.alive && $0.kind != .portal }.map { $0.y + $0.h }.max() ?? SmashField.top
    }

    /// A random number from a to b (the engine's own, so a seed replays the same).
    func roll(_ a: Double, _ b: Double) -> Double { rng.range(a, b) }

    // MARK: Input

    /// A tap: launch the ball (or let go of a caught one); otherwise whatever the ball does (a pollen
    /// loop comes first while it's ready), or else fire a rocket.
    func tap() {
        if hasStuckBall { launch() } else if phase == .playing {
            if !ballKind.canTap(self) && rockets > 0 { fireRocket() } else { ballKind.tapped(self) }
        }
    }

    /// Fires one rocket straight up from the middle of the paddle.
    func fireRocket() {
        guard canFire else { return }
        rocketsFlying.append(Rocket(x: paddleX, y: SmashField.paddleY - 4))
        rocketsLeft -= 1
        if rocketsLeft <= 0 { effects[.rocket] = nil }
        events.append(.rocket)
    }

    func launch() {
        guard phase == .ready || phase == .playing else { return }
        var any = false
        for i in balls.indices where balls[i].stuck {
            let rel = max(-1, min(1, balls[i].offset / (paddleW / 2)))
            let angle = (balls[i].offset == 0 ? rng.range(-0.25, 0.25) : rel * 1.0)
            balls[i].vx = speed * sin(angle)
            balls[i].vy = -speed * cos(angle)
            balls[i].stuck = false
            ballKind.leftPaddle(&balls[i], in: self)
            any = true
        }
        if any {
            phase = .playing
            events.append(.launch)
        }
    }

    // MARK: Time

    /// Moves time on by `dt` seconds, in fixed steps.
    /// Shows the field at once, without its fade in from dark. For a board that opens paused:
    /// nothing advances while paused, so the fade would never run and the field would stay dark.
    func skipFadeIn() { age = max(age, 1) }

    func advance(_ dt: Double) {
        spare += min(dt, 0.1)
        while spare >= Self.stepLength {
            spare -= Self.stepLength
            step(Self.stepLength)
        }
    }

    func step(_ dt: Double) {
        updateBits(dt)
        updateFades(dt)
        updateCallouts(dt)
        age += dt
        if phase == .cleared { clearedAge += dt }
        for i in bricks.indices where bricks[i].flash > 0 { bricks[i].flash -= dt }
        guard phase == .ready || phase == .playing else { return }
        clock += dt
        burnFuses()
        if phase == .playing { time += dt }
        for (p, until) in effects where until <= clock { effects[p] = nil }
        if let until = ballUntil, until <= clock { setBall(SmashBalls.normal, until: nil) }

        let wantW = active(.wide) ? 100 : active(.shrink) ? 42 : SmashField.paddleW
        paddleW += (wantW - paddleW) * min(1, dt * 10)
        let oldX = paddleX
        paddleX = max(paddleW / 2, min(SmashField.width - paddleW / 2, paddleTarget))
        // smoothed over about a twentieth of a second, so one jerky frame doesn't count
        paddleSpeed += ((paddleX - oldX) / dt - paddleSpeed) * min(1, dt * 20)

        moveSliders(dt)
        sinkWall(dt)
        movePinwheels(dt)
        regrow()
        fireLasers(dt)
        fireCannons(dt)
        moveRockets(dt)
        moveBalls(dt)
        recordTrails(dt)
        moveDrops(dt)

        // .ready too: a fuse can burn the last bricks while the ball waits on the paddle
        if (phase == .playing || phase == .ready) && !bricks.contains(where: { $0.alive && $0.kind.counts }) {
            phase = .cleared
            if mode == .level { score += 1000 + 500 * lives }
            events.append(.cleared)
        }
    }

    // MARK: Balls

    private func serve() {
        balls = [Ball(x: paddleX, y: SmashField.paddleY - ballR)]
    }

    private func setBall(_ kind: any SmashBallKind, until: Double?) {
        ballKind = kind
        ballUntil = until
        for i in balls.indices {
            balls[i].armed = false
            balls[i].loop = nil
            balls[i].dust = 0
        }
    }

    private func moveBalls(_ dt: Double) {
        let r = ballR
        let s = speed
        let kind = ballKind
        var i = 0
        while i < balls.count {
            var b = balls[i]
            if b.stuck {
                b.x = max(r, min(SmashField.width - r, paddleX + b.offset))
                b.y = SmashField.paddleY - r
                balls[i] = b
                i += 1
                continue
            }
            if kind.move(&b, dt: dt, in: self) {
                balls[i] = b
                i += 1
                continue
            }
            // spin curves the path, and wears off
            if b.spin != 0 {
                let a = b.spin * dt
                let vx = b.vx * cos(a) - b.vy * sin(a)
                b.vy = b.vx * sin(a) + b.vy * cos(a)
                b.vx = vx
                b.spinAngle += b.spin * 6 * dt
                b.spin *= 1 - Self.spinFade * dt
                if abs(b.spin) < 0.02 { b.spin = 0 }
            }
            // the magnet steers a falling ball sideways toward the paddle as it comes close
            if active(.magnet), b.vy > 0, b.y < SmashField.paddleY, SmashField.paddleY - b.y < Self.magnetReach {
                let near = 1 - (SmashField.paddleY - b.y) / Self.magnetReach
                let dx = paddleX - b.x
                b.vx += max(-1, min(1, dx / 50)) * Self.magnetPull * (0.35 + 0.65 * near) * dt
                if !b.pulled && abs(dx) > paddleW / 2 { b.pulled = true; events.append(.magnet) }
            } else if b.vy < 0 {
                b.pulled = false
            }
            // keep the speed, and never let the ball run nearly flat
            let v = max(1, (b.vx * b.vx + b.vy * b.vy).squareRoot())
            b.vx *= s / v
            b.vy *= s / v
            if abs(b.vy) < s * 0.24 {
                b.vy = (b.vy < 0 ? -1 : 1) * s * 0.24
                b.vx = (b.vx < 0 ? -1 : 1) * (s * s - b.vy * b.vy).squareRoot()
            }
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.portalWait -= dt

            if b.x < r { b.x = r; b.vx = abs(b.vx); b.spin *= 0.6; events.append(.wall) }
            if b.x > SmashField.width - r { b.x = SmashField.width - r; b.vx = -abs(b.vx); b.spin *= 0.6; events.append(.wall) }
            if b.y < r { b.y = r; b.vy = abs(b.vy); events.append(.wall) }

            // paddle: where it lands sets the angle, up to 62° from straight up
            let py = SmashField.paddleY
            if b.vy > 0, b.y + r >= py, b.y - r <= py + SmashField.paddleH, abs(b.x - paddleX) <= paddleW / 2 + r {
                let rel = max(-1, min(1, (b.x - paddleX) / (paddleW / 2)))
                let angle = rel * 62 * .pi / 180
                b.vx = s * sin(angle)
                b.vy = -s * cos(angle)
                b.y = py - r
                combo = 0
                countDown()
                if active(.rubber) {
                    // a rubber bat: the slide puts spin on the ball, and pushes it a little that way
                    b.spin = max(-Self.maxSpin, min(Self.maxSpin, paddleSpeed / 700))
                    b.vx += paddleSpeed * 0.12
                    events.append(.rubber)
                } else {
                    b.spin = 0
                    events.append(.paddle)
                }
                if active(.sticky) {
                    b.stuck = true
                    b.offset = b.x - paddleX
                } else {
                    kind.leftPaddle(&b, in: self)
                }
            }
            if netOn, b.vy > 0, b.y + r >= SmashField.netY {
                b.y = SmashField.netY - r
                b.vy = -abs(b.vy)
                netOn = false
                events.append(.paddle)
                kind.leftPaddle(&b, in: self)
            }

            collide(&b, r: r, kind: kind)

            if b.y - r > SmashField.height {
                balls.remove(at: i)
                continue
            }
            balls[i] = b
            i += 1
        }
        maxBallsAtOnce = max(maxBallsAtOnce, balls.count)
        if balls.isEmpty && phase == .playing { ballLost() }
    }

    private func collide(_ b: inout Ball, r: Double, kind: any SmashBallKind) {
        var bounced = false
        breakStyle = kind.look.breakStyle
        let v = max(1, (b.vx * b.vx + b.vy * b.vy).squareRoot())
        breakDir = (b.vx / v, b.vy / v)
        hitPinwheels(&b, r: r)
        for j in bricks.indices where bricks[j].alive {
            let br = bricks[j]
            let touching: Bool
            if br.kind == .bumper {
                let dx = b.x - br.cx, dy = b.y - br.cy
                touching = dx * dx + dy * dy < (r + br.bumperR) * (r + br.bumperR)
            } else {
                let qx = max(br.x, min(b.x, br.x + br.w)), qy = max(br.y, min(b.y, br.y + br.h))
                let dx = b.x - qx, dy = b.y - qy
                touching = dx * dx + dy * dy < r * r
            }
            guard touching else { continue }

            if br.kind == .portal {
                if b.portalWait <= 0, br.partner >= 0 {
                    let to = bricks[br.partner]
                    b.x = to.cx
                    b.y = to.cy
                    b.portalWait = 0.6
                    b.trail.removeAll()
                    events.append(.portal)
                    return
                }
                continue
            }

            let touch = kind.touch(br)
            if touch == .flatten { smash(j); continue }
            if br.kind == .glass || touch == .breakThrough {
                hit(j, by: br.kind == .glass ? kind.damage : 99)
                continue
            }

            if br.kind == .bumper {
                let dx = b.x - br.cx, dy = b.y - br.cy
                let d = (dx * dx + dy * dy).squareRoot()
                let nx = d > 0.001 ? dx / d : 0, ny = d > 0.001 ? dy / d : -1
                let reach = r + br.bumperR
                b.x = br.cx + nx * reach
                b.y = br.cy + ny * reach
                let dot = b.vx * nx + b.vy * ny
                if dot < 0 { b.vx -= 2 * dot * nx; b.vy -= 2 * dot * ny }
                bricks[j].flash = 0.2
                events.append(.steel)
                nudge(&b)
                if !bounced { kind.bounced(off: j, x: br.cx + nx * br.bumperR, y: br.cy + ny * br.bumperR, ball: &b, in: self) }
                bounced = true
                continue
            }

            if bounced {
                hit(j, by: kind.damage)
                continue
            }
            // push out along the shallower side, and turn the ball
            let qx = max(br.x, min(b.x, br.x + br.w)), qy = max(br.y, min(b.y, br.y + br.h))
            let overX = min(b.x + r - br.x, br.x + br.w - (b.x - r))
            let overY = min(b.y + r - br.y, br.y + br.h - (b.y - r))
            if overX < overY {
                let side: Double = b.x < br.cx ? -1 : 1
                b.x += side * overX
                if b.vx * side < 0 { b.vx = -b.vx }
            } else {
                let side: Double = b.y < br.cy ? -1 : 1
                b.y += side * overY
                if b.vy * side < 0 { b.vy = -b.vy }
            }
            bounced = true
            b.spin *= 0.7
            if br.kind == .steel || br.locked { nudge(&b) }
            hit(j, by: kind.damage)
            kind.bounced(off: j, x: qx, y: qy, ball: &b, in: self)
        }
    }

    /// Notes each ball's place 60 times a second for its trail (a caught ball has none).
    private func recordTrails(_ dt: Double) {
        trailWait -= dt
        guard trailWait <= 0 else { return }
        trailWait = 1.0 / 60
        for i in balls.indices {
            if balls[i].stuck { balls[i].trail.removeAll(); continue }
            balls[i].trail.append(Point(x: balls[i].x, y: balls[i].y))
            if balls[i].trail.count > Self.trailLength { balls[i].trail.removeFirst() }
        }
    }

    /// Turns the ball a few degrees at random off things that never break, so it can't get
    /// caught bouncing round the same path for ever.
    private func nudge(_ b: inout Ball) {
        let a = rng.range(-4, 4) * .pi / 180
        let vx = b.vx * cos(a) - b.vy * sin(a)
        b.vy = b.vx * sin(a) + b.vy * cos(a)
        b.vx = vx
    }

    private func ballLost() {
        // The last brick broke in this same step (a laser, a blast): the board is cleared, not lost.
        if !bricks.contains(where: { $0.alive && $0.kind.counts }) {
            phase = .ready
            serve()
            return
        }
        lost += 1
        events.append(.ballLost)
        effects.removeAll()
        setBall(SmashBalls.normal, until: nil)
        netOn = false
        bombs = 0
        combo = 0
        drops.removeAll()
        shots.removeAll()
        pellets.removeAll()
        rocketsFlying.removeAll()
        rocketsLeft = 0
        callouts.removeAll()
        if mode == .level {
            lives -= 1
            if lives <= 0 {
                phase = .over
                events.append(.over)
                return
            }
        }
        phase = .ready
        serve()
    }

    // MARK: Bricks

    /// Hits brick `j`: steel and locked locks shrug it off, a ghost shows itself, others lose
    /// `damage` hits and break at none.
    func hit(_ j: Int, by damage: Int) {
        bricks[j].flash = 0.15
        let br = bricks[j]
        switch br.kind {
        case .steel, .bumper:
            events.append(.steel)
            return
        case .portal:
            return
        case _ where br.locked:
            events.append(.steel)
            return
        case .ghost where !br.revealed:
            bricks[j].revealed = true
            bricks[j].hits = 1
            score += 5
            events.append(.crack)
            if damage < 2 { return }
        default:
            break
        }
        bricks[j].hits -= damage
        if bricks[j].hits <= 0 {
            destroy(j)
        } else {
            score += 5
            events.append(br.kind.isMaterial ? .chip(br.kind) : .crack)
            if br.kind.isMaterial { chips(br, count: 3) }
        }
    }

    /// Breaks brick `j` whatever it is, steel too. Bricks that count break the usual way.
    func smash(_ j: Int) {
        let br = bricks[j]
        guard br.alive, br.kind != .portal else { return }
        if br.kind.counts {
            bricks[j].locked = false
            bricks[j].revealed = true
            bricks[j].hits = 1
            hit(j, by: 99)
        } else {
            bricks[j].alive = false
            score += 15
            breakApart(br, style: breakStyle)
            events.append(.brick(row: br.row))
            dropLoose()
        }
    }

    /// Breaks every breakable brick whose middle is within `reach` of (x, y).
    func blast(x: Double, y: Double, reach: Double) {
        for n in bricks.indices where bricks[n].alive {
            let o = bricks[n]
            guard o.kind.counts, !o.locked else { continue }
            let dx = o.cx - x, dy = o.cy - y
            if dx * dx + dy * dy < reach * reach {
                bricks[n].revealed = true
                bricks[n].hits = 1
                hit(n, by: 99)
            }
        }
    }

    /// Breaks a brick, and everything a blast from it reaches.
    private func destroy(_ first: Int) {
        var queue = [(first, breakStyle)]
        var chain = 0
        while let (k, style) = queue.popLast() {
            guard bricks[k].alive else { continue }
            bricks[k].alive = false
            let br = bricks[k]
            combo += 1
            maxCombo = max(maxCombo, combo)
            score += br.kind.points * (1 + combo / 5)
            breakApart(br, style: br.kind == .tnt ? .blast : br.kind == .ghost ? .staticTV : br.kind == .fuse ? .spark : style)
            if br.kind.isMaterial {
                events.append(.rubble(br.kind))
                chips(br, count: 7)
            } else {
                events.append(.brick(row: br.row))
            }
            var boom = false
            switch br.kind {
            case .tnt:
                chain += 1
                boom = true
            case .fuse:
                events.append(.fizz)
                light(around: br)
            case .ghost:
                events.append(.tvStatic)
            case .key:
                for i in bricks.indices where bricks[i].kind == .lock && bricks[i].locked {
                    bricks[i].locked = false
                    bricks[i].flash = 0.4
                }
            case .cage:
                if balls.count < Self.maxBalls {
                    let a = rng.range(-0.6, 0.6)
                    var ball = Ball(x: br.cx, y: br.cy, vx: speed * sin(a), vy: speed * cos(a), stuck: false)
                    ball.tumbleTurn = rng.chance(0.5) ? 1 : -1
                    balls.append(ball)
                    events.append(.newBall)
                }
            case .gift:
                drop(at: br, item: randomPickup(goodOnly: true))
            case .prism:
                events.append(.prism)
                for n in bricks.indices where bricks[n].alive && bricks[n].color == br.color
                    && (bricks[n].kind == .plain || bricks[n].kind == .prism) { queue.append((n, .spark)) }
            case .regrow:
                bricks[k].regrowAt = clock + Self.regrowDelay
            default:
                if rng.chance(0.11) { drop(at: br, item: randomPickup(goodOnly: false)) }
                else if rng.chance(Self.bonusChance) { drop(at: br, item: randomBonus()) }
            }
            openCrates(beside: br)
            if !boom, bombs > 0, k == first {
                bombs -= 1
                boom = true
            }
            if boom {
                events.append(.boom)
                for n in bricks.indices where n != k && bricks[n].alive
                    && abs(bricks[n].cx - br.cx) < SmashField.brickW * 1.5
                    && abs(bricks[n].cy - br.cy) < SmashField.brickH * 1.5 {
                    let other = bricks[n]
                    if other.kind.counts && !other.locked { queue.append((n, .blast)) }
                }
            }
        }
        bestChain = max(bestChain, chain)
        dropLoose()
        openLastCrates()
    }

    // MARK: Crates, countdowns, hanging and sinking boards, pinwheels

    private func open(_ j: Int) {
        bricks[j].locked = false
        bricks[j].hits = 1
        bricks[j].flash = 0.4
        events.append(.opened)
    }

    /// Opens the shut crates sharing a side with `br`.
    private func openCrates(beside br: SmashBrick) {
        for n in bricks.indices where bricks[n].kind == .crate && bricks[n].alive && bricks[n].locked {
            let dx = abs(bricks[n].cx - br.cx) / SmashField.brickW, dy = abs(bricks[n].cy - br.cy) / SmashField.brickH
            if (dx < 1.1 && dy < 0.5) || (dx < 0.5 && dy < 1.1) { open(n) }
        }
    }

    /// With nothing left but shut crates, no brick beside them can break: they all open.
    private func openLastCrates() {
        guard bricks.contains(where: { $0.kind == .crate && $0.alive && $0.locked }),
              !bricks.contains(where: { $0.alive && $0.kind.counts && !($0.kind == .crate && $0.locked) }) else { return }
        for n in bricks.indices where bricks[n].kind == .crate && bricks[n].alive { open(n) }
    }

    /// The ball came off the paddle: every countdown goes down by one.
    private func countDown() {
        for n in bricks.indices where bricks[n].kind == .countdown && bricks[n].alive && bricks[n].locked {
            bricks[n].hits -= 1
            if bricks[n].hits <= 0 { open(n) }
        }
    }

    /// On a hanging board, drops every brick no longer joined (side to side or up and down) to one
    /// in the top row. They score double; gifts still drop their capsule.
    private func dropLoose() {
        guard level.hangs else { return }
        var at: [Int: Int] = [:]
        for j in bricks.indices where bricks[j].alive { at[bricks[j].row * SmashField.cols + bricks[j].col] = j }
        var held = Set<Int>()
        var queue = at.values.filter { bricks[$0].row == 0 }
        held.formUnion(queue)
        while let j = queue.popLast() {
            let r = bricks[j].row, c = bricks[j].col
            for (nr, nc) in [(r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)] where nr >= 0 && nc >= 0 && nc < SmashField.cols {
                if let n = at[nr * SmashField.cols + nc], held.insert(n).inserted { queue.append(n) }
            }
        }
        var fell = 0
        for j in bricks.indices where bricks[j].alive && !held.contains(j) {
            bricks[j].alive = false
            let br = bricks[j]
            fades.append(Fade(brick: br, style: .fall))
            if br.kind.counts { fell += 1; score += br.kind.points * 2 }
            if br.kind == .gift { drop(at: br, item: randomPickup(goodOnly: true)) }
        }
        if fell > 0 { events.append(.fall) }
    }

    /// Slides a sinking wall down a row at a time. It waits while its lowest brick is at the
    /// floor, and comes straight down when nothing is left in sight.
    private func sinkWall(_ dt: Double) {
        guard let every = level.sinkEvery, phase == .playing else { return }
        if sinkLeft > 0 {
            let d = min(sinkLeft, Self.sinkSpeed * dt)
            sinkLeft -= d
            sunk += d
            for j in bricks.indices { bricks[j].y += d }
            return
        }
        sinkWait -= dt
        let left = bricks.filter { $0.alive && $0.kind.counts }
        guard let lowest = left.map({ $0.y + $0.h }).max() else { return }
        if lowest <= SmashField.brickH { sinkWait = 0 }
        guard sinkWait <= 0, lowest + SmashField.brickH <= Self.sinkFloor else { return }
        sinkLeft = SmashField.brickH
        sinkWait = every
        events.append(.sink)
    }

    private func movePinwheels(_ dt: Double) {
        guard level.pinwheels > 0, phase == .playing else { return }
        pinwheelWait -= dt
        if pinwheelWait <= 0 {
            pinwheelWait = Self.pinwheelEvery
            if pinwheels.count < level.pinwheels {
                pinwheels.append(Pinwheel(x: rng.range(60, SmashField.width - 60), y: -Pinwheel.r, sway: rng.range(0, 2 * .pi)))
            }
        }
        var i = 0
        while i < pinwheels.count {
            pinwheels[i].age += dt
            pinwheels[i].y += 24 * dt
            pinwheels[i].x += cos(pinwheels[i].age * 1.3 + pinwheels[i].sway) * 34 * dt
            let p = pinwheels[i]
            // a shot, pellet or rocket pops one too
            let shot = shots.firstIndex { hypot($0.x - p.x, $0.y - p.y) < Pinwheel.r + 1 }
            let pellet = pellets.firstIndex { hypot($0.x - p.x, $0.y - p.y) < Pinwheel.r + 2 }
            let rocket = rocketsFlying.firstIndex { hypot($0.x - p.x, $0.y - p.y) < Pinwheel.r + 3 }
            if let s = shot { shots.remove(at: s) }
            if let s = pellet { pellets.remove(at: s) }
            if let s = rocket { rocketsFlying.remove(at: s) }
            if shot != nil || pellet != nil || rocket != nil {
                popPinwheel(i, points: 100)
            } else if p.y + Pinwheel.r >= SmashField.paddleY {
                // harmless at the bottom
                popPinwheel(i, points: 0)
            } else { i += 1 }
        }
    }

    private func popPinwheel(_ i: Int, points: Int) {
        let p = pinwheels.remove(at: i)
        score += points
        if points > 0 { events.append(.crack) }
        guard bits.count < 500 else { return }
        for k in 0..<12 {
            let a = Double(k) / 12 * 2 * .pi
            bits.append(Bit(x: p.x, y: p.y, vx: cos(a) * 90, vy: sin(a) * 90, life: 0.45, maxLife: 0.45, size: 3, color: k % 4 * 2, gravity: 0.4))
        }
    }

    /// Turns a ball off any pinwheel it has run into, popping the pinwheel.
    private func hitPinwheels(_ b: inout Ball, r: Double) {
        guard let i = pinwheels.firstIndex(where: { hypot(b.x - $0.x, b.y - $0.y) < r + Pinwheel.r }) else { return }
        let p = pinwheels[i]
        let d = max(0.001, hypot(b.x - p.x, b.y - p.y))
        let nx = (b.x - p.x) / d, ny = (b.y - p.y) / d
        let dot = b.vx * nx + b.vy * ny
        if dot < 0 { b.vx -= 2 * dot * nx; b.vy -= 2 * dot * ny }
        popPinwheel(i, points: 100)
    }

    /// Lights every fuse and TNT touching `br` (sides and corners) that isn't burning yet.
    private func light(around br: SmashBrick) {
        for n in bricks.indices where bricks[n].alive && bricks[n].burnAt == nil
            && (bricks[n].kind == .fuse || bricks[n].kind == .tnt)
            && abs(bricks[n].row - br.row) <= 1 && abs(bricks[n].col - br.col) <= 1 {
            bricks[n].burnAt = clock + Self.fuseDelay
        }
    }

    /// Burns the fuse bricks (and TNT) whose time has come, each lighting the next.
    private func burnFuses() {
        for j in bricks.indices {
            guard let at = bricks[j].burnAt, clock >= at else { continue }
            bricks[j].burnAt = nil
            guard bricks[j].alive else { continue }
            breakStyle = .spark
            breakDir = (0, -1)
            bricks[j].hits = 1
            hit(j, by: 99)
        }
    }

    private func moveSliders(_ dt: Double) {
        let lo = SmashField.left, hi = SmashField.left + Double(SmashField.cols) * SmashField.brickW
        for j in bricks.indices where bricks[j].kind == .mover && bricks[j].alive {
            let oldX = bricks[j].x
            bricks[j].x += bricks[j].vx * dt
            let b = bricks[j]
            var blocked = b.x < lo || b.x + b.w > hi
            if !blocked {
                blocked = bricks.indices.contains { n in
                    n != j && bricks[n].alive && bricks[n].row == b.row && abs(bricks[n].x - b.x) < b.w
                }
            }
            if blocked {
                bricks[j].x = oldX
                bricks[j].vx = -bricks[j].vx
            }
        }
    }

    private func regrow() {
        for j in bricks.indices {
            guard let at = bricks[j].regrowAt, !bricks[j].alive, clock >= at else { continue }
            let br = bricks[j]
            let blocked = balls.contains { b in
                b.x + ballR > br.x && b.x - ballR < br.x + br.w && b.y + ballR > br.y && b.y - ballR < br.y + br.h
            }
            if blocked { bricks[j].regrowAt = clock + 0.5; continue }
            bricks[j].alive = true
            bricks[j].hits = 1
            bricks[j].regrowAt = nil
            bricks[j].flash = 0.4
        }
    }

    // MARK: Lasers

    private func fireLasers(_ dt: Double) {
        if active(.laser) && phase == .playing {
            laserWait -= dt
            if laserWait <= 0 {
                laserWait = 0.32
                shots.append(Shot(x: paddleX - paddleW / 2 + 5, y: SmashField.paddleY))
                shots.append(Shot(x: paddleX + paddleW / 2 - 5, y: SmashField.paddleY))
            }
        }
        var i = 0
        while i < shots.count {
            shots[i].y -= 520 * dt
            let s = shots[i]
            var gone = s.y < 0
            if !gone, let j = bricks.indices.first(where: { j in
                let b = bricks[j]
                return b.alive && b.kind != .portal && s.x >= b.x && s.x <= b.x + b.w && s.y >= b.y && s.y <= b.y + b.h
            }) {
                breakStyle = .zap
                breakDir = (0, -1)
                hit(j, by: 1)
                gone = true
            }
            if gone { shots.remove(at: i) } else { i += 1 }
        }
    }

    // MARK: Side cannons and rockets

    private func fireCannons(_ dt: Double) {
        if active(.cannon) && phase == .playing {
            cannonWait -= dt
            if cannonWait <= 0 {
                cannonWait = Self.cannonEvery
                let reach = paddleW / 2 + 3
                pellets.append(Shot(x: paddleX - reach, y: SmashField.paddleY - 5))
                pellets.append(Shot(x: paddleX + reach, y: SmashField.paddleY - 5))
                events.append(.cannon)
            }
        } else {
            cannonWait = 0.15
        }
        var i = 0
        while i < pellets.count {
            pellets[i].y -= 400 * dt
            let s = pellets[i]
            var gone = s.y < 0
            if !gone, let j = brickAt(x: s.x, y: s.y, pad: 2) {
                breakStyle = .crumble
                breakDir = (0, -1)
                hit(j, by: 1)
                gone = true
            }
            if gone { pellets.remove(at: i) } else { i += 1 }
        }
    }

    private func moveRockets(_ dt: Double) {
        var i = 0
        while i < rocketsFlying.count {
            rocketsFlying[i].y -= 330 * dt
            rocketsFlying[i].age += dt
            let r = rocketsFlying[i]
            if bits.count < 500, rng.chance(0.5) {
                let l = rng.range(0.15, 0.35)
                bits.append(Bit(x: r.x + rng.range(-1.5, 1.5), y: r.y + 7, vx: rng.range(-15, 15), vy: rng.range(40, 90),
                                life: l, maxLife: l, size: rng.range(1.5, 2.8), color: Self.emberColor, gravity: 0))
            }
            var gone = r.y < 0
            if !gone, let j = brickAt(x: r.x, y: r.y - 6, pad: 3) {
                rocketBlast(at: j)
                gone = true
            }
            if gone { rocketsFlying.remove(at: i) } else { i += 1 }
        }
    }

    /// The live brick (not a portal) at (x, y), allowing `pad` units either side.
    private func brickAt(x: Double, y: Double, pad: Double) -> Int? {
        bricks.indices.first { j in
            let b = bricks[j]
            return b.alive && b.kind != .portal && x >= b.x - pad && x <= b.x + b.w + pad && y >= b.y && y <= b.y + b.h
        }
    }

    /// A rocket blows up on brick `j`: it and the bricks touching it break. Steel, bumpers and
    /// locked locks shrug it off as usual.
    private func rocketBlast(at j: Int) {
        let hitBrick = bricks[j]
        events.append(.rocketBoom)
        breakStyle = .blast
        breakDir = (0, -1)
        var targets = [j]
        for n in bricks.indices where n != j && bricks[n].alive
            && abs(bricks[n].cx - hitBrick.cx) < SmashField.brickW * 1.2
            && abs(bricks[n].cy - hitBrick.cy) < SmashField.brickH * 1.2 {
            targets.append(n)
        }
        // which locks were shut before the blast, so a key in it doesn't open and break a lock
        // in the same blast only when the key happens to come first
        let shut = Set(targets.filter { bricks[$0].locked })
        for n in targets where bricks[n].alive {
            let o = bricks[n]
            if o.kind.counts && !shut.contains(n) {
                bricks[n].revealed = true
                bricks[n].hits = 1
                hit(n, by: 99)
            } else if n == j {
                hit(n, by: 1)   // steel and the like clang
            }
        }
        guard bits.count < 500 else { return }
        for k in 0..<14 {
            let a = Double(k) / 14 * 2 * .pi
            let l = rng.range(0.25, 0.45)
            bits.append(Bit(x: hitBrick.cx, y: hitBrick.cy, vx: cos(a) * 170, vy: sin(a) * 120,
                            life: l, maxLife: l, size: rng.range(2, 3.5), color: Self.sparkColor, gravity: 0.2))
        }
    }

    // MARK: Power-ups

    private func randomPickup(goodOnly: Bool) -> SmashPickup {
        // a gift is always good, so never a mystery that might turn bad
        let pool = SmashPickup.all.filter { (!goodOnly || ($0.good && $0 != .mystery)) && $0.weight > 0 }
        var roll = rng.int(pool.reduce(0) { $0 + $1.weight })
        for p in pool {
            roll -= p.weight
            if roll < 0 { return p }
        }
        return .power(.points)
    }

    private func randomBonus() -> SmashPickup {
        var roll = rng.int(Self.bonusValues.reduce(0) { $0 + $1.weight })
        for v in Self.bonusValues {
            roll -= v.weight
            if roll < 0 { return .bonus(v.points) }
        }
        return .bonus(50)
    }

    /// What a mystery capsule turns into: any paddle or ball power-up, good or bad, by the usual odds.
    private func mysteryPick() -> SmashPickup {
        let pool = SmashPickup.all.filter { $0.slotted && $0.weight > 0 }
        var roll = rng.int(pool.reduce(0) { $0 + $1.weight })
        for p in pool {
            roll -= p.weight
            if roll < 0 { return p }
        }
        return .power(.wide)
    }

    private func callout(_ text: String, color: UInt32) {
        callouts.append(Callout(x: max(30, min(SmashField.width - 30, paddleX)), y: SmashField.paddleY - 10, text: text, color: color))
        if callouts.count > 8 { callouts.removeFirst() }
    }

    private func drop(at br: SmashBrick, item: SmashPickup) {
        drops.append(Drop(x: br.cx, y: br.cy, item: item))
    }

    private func moveDrops(_ dt: Double) {
        var i = 0
        while i < drops.count {
            drops[i].y += 95 * dt
            drops[i].spin += dt
            let d = drops[i]
            if d.y + 7 >= SmashField.paddleY && d.y - 7 <= SmashField.paddleY + SmashField.paddleH
                && abs(d.x - paddleX) <= paddleW / 2 + 12 {
                drops.remove(at: i)
                apply(d.item)
                continue
            }
            if d.y > SmashField.height + 10 { drops.remove(at: i) } else { i += 1 }
        }
    }

    func apply(_ item: SmashPickup) {
        switch item {
        case .bonus(let n):
            // points only: no slot, and not a power-up for the Collector award
            score += n
            events.append(.pickup(item))
            callout("+\(n)", color: 0xFFD34D)
            return
        case .mystery:
            let got = mysteryPick()
            events.append(.pickup(.mystery))
            callout("? \(got.name)", color: got.good ? 0xC9B6FF : 0xFF8A8F)
            apply(got)
            return
        default:
            break
        }
        caught += 1
        score += 50
        events.append(.pickup(item))
        // a special ball takes the ball slot, replacing whichever ball was there
        if case .ball(let id) = item, let kind = SmashBalls.named(id) {
            setBall(kind, until: kind.duration.map { clock + $0 })
            return
        }
        guard case .power(let p) = item else { return }
        // one paddle power-up at a time: a new one takes the old one's place
        if p.slot == .paddle {
            for other in SmashPower.allCases where other.slot == .paddle && other != p { effects[other] = nil }
        }
        if let t = p.duration { effects[p] = clock + t }
        switch p {
        case .slow: effects[.fast] = nil
        case .fast: effects[.slow] = nil
        case .split:
            // every ball becomes three of the same kind; a ball on the paddle gets two beside it
            var more: [Ball] = []
            for b in balls {
                for turn in [-0.45, 0.45] where balls.count + more.count < Self.maxBalls {
                    var c = b
                    if b.stuck {
                        c.offset = b.offset + (turn < 0 ? -12 : 12)
                    } else {
                        c.vx = b.vx * cos(turn) - b.vy * sin(turn)
                        c.vy = b.vx * sin(turn) + b.vy * cos(turn)
                    }
                    c.trail.removeAll()
                    c.loop = nil
                    more.append(c)
                }
            }
            balls += more
        case .life:
            if mode == .level { lives = min(lives + 1, 9) } else { lost = max(0, lost - 1) }
        case .net: netOn = true
        case .rocket:
            effects[.rocket] = .infinity
            rocketsLeft = Self.rocketLoad
        case .bomb: bombs = min(bombs + 1, 3)
        case .points: score += 500
        default: break
        }
    }

    // MARK: Break animations and particles

    /// Starts a brick's break animation and throws out particles in the style given.
    private func breakApart(_ br: SmashBrick, style: SmashBreakStyle) {
        fades.append(Fade(brick: br, style: style, dx: breakDir.0, dy: breakDir.1))
        if fades.count > 120 { fades.removeFirst(fades.count - 120) }
        guard bits.count < 500 else { return }
        func bit(_ color: Int, count: Int, speed: Double, up: Double, life: ClosedRange<Double>, size: ClosedRange<Double>, gravity: Double) {
            for _ in 0..<count {
                let l = rng.range(life.lowerBound, life.upperBound)
                bits.append(Bit(x: br.x + rng.range(0, br.w), y: br.y + rng.range(0, br.h),
                                vx: rng.range(-speed, speed), vy: rng.range(-speed - up, speed - up),
                                life: l, maxLife: l, size: rng.range(size.lowerBound, size.upperBound),
                                color: color, spin: rng.range(-8, 8), gravity: gravity))
            }
        }
        switch style {
        case .crumble:
            bit(br.color, count: 8, speed: 80, up: 30, life: 0.35...0.7, size: 2...4.5, gravity: 1)
        case .burn:
            bit(Self.emberColor, count: 10, speed: 30, up: 60, life: 0.5...1.0, size: 1.5...3, gravity: -0.25)
            bit(Self.dustColor, count: 4, speed: 20, up: 25, life: 0.6...1.0, size: 3...5, gravity: -0.1)
        case .shatter:
            for _ in 0..<7 {
                let l = rng.range(0.4, 0.8)
                let sp = rng.range(120, 240)
                let a = rng.range(-0.5, 0.5)
                let dx = breakDir.0 * cos(a) - breakDir.1 * sin(a), dy = breakDir.0 * sin(a) + breakDir.1 * cos(a)
                bits.append(Bit(x: br.cx + rng.range(-br.w / 3, br.w / 3), y: br.cy, vx: dx * sp, vy: dy * sp,
                                life: l, maxLife: l, size: rng.range(3, 6), color: Self.shardColor, spin: rng.range(-14, 14), gravity: 0.3))
            }
            bit(br.color, count: 4, speed: 60, up: 0, life: 0.3...0.5, size: 2...3, gravity: 0.5)
        case .pop:
            for k in 0..<10 {
                let a = Double(k) / 10 * 2 * .pi
                let l = rng.range(0.3, 0.45)
                bits.append(Bit(x: br.cx, y: br.cy, vx: cos(a) * 140, vy: sin(a) * 140,
                                life: l, maxLife: l, size: 2.5, color: br.color, gravity: 0))
            }
        case .bloom:
            bit(Self.petalColor, count: 7, speed: 50, up: 20, life: 0.7...1.2, size: 3...4.5, gravity: 0.15)
            bit(Self.pollenColor, count: 6, speed: 35, up: 10, life: 0.4...0.8, size: 1.5...2.5, gravity: 0)
        case .crush:
            bit(Self.dustColor, count: 8, speed: 70, up: -10, life: 0.4...0.7, size: 3...5, gravity: 0.2)
            bit(br.color, count: 5, speed: 90, up: 10, life: 0.3...0.5, size: 2...3.5, gravity: 1.2)
        case .blast:
            bit(Self.sparkColor, count: 10, speed: 160, up: 20, life: 0.25...0.5, size: 1.5...3, gravity: 0.4)
            bit(br.color, count: 6, speed: 130, up: 40, life: 0.4...0.7, size: 2.5...4.5, gravity: 1)
        case .zap:
            bit(Self.sparkColor, count: 6, speed: 50, up: 30, life: 0.2...0.4, size: 1...2, gravity: 0)
        case .spark:
            bit(Self.sparkColor, count: 9, speed: 110, up: 50, life: 0.25...0.5, size: 1.2...2.4, gravity: 0.6)
            bit(Self.emberColor, count: 5, speed: 40, up: 40, life: 0.4...0.8, size: 1.5...2.5, gravity: -0.2)
            bit(Self.dustColor, count: 3, speed: 15, up: 30, life: 0.5...0.9, size: 3...5, gravity: -0.15)
        case .fall:
            break
        case .staticTV:
            bit(Self.staticColor, count: 8, speed: 25, up: 0, life: 0.15...0.4, size: 1...2, gravity: 0)
        }
    }

    /// Bits of a material brick's own stuff (sand, ice, stone, marble) knocked off it.
    private func chips(_ br: SmashBrick, count: Int) {
        guard bits.count < 500 else { return }
        let color: Int
        switch br.kind {
        case .sandstone: color = Self.sandColor
        case .ice: color = Self.iceColor
        case .stone: color = Self.stoneColor
        default: color = Self.marbleColor
        }
        for _ in 0..<count {
            let l = rng.range(0.3, 0.7)
            bits.append(Bit(x: br.x + rng.range(2, br.w - 2), y: br.y + br.h - 1,
                            vx: rng.range(-50, 50), vy: rng.range(-60, 10),
                            life: l, maxLife: l, size: rng.range(1.5, br.kind == .sandstone ? 2.5 : 3.5),
                            color: color, spin: rng.range(-10, 10), gravity: 1.1))
        }
    }

    /// A speck of trail behind a ball.
    func dust(_ b: Ball, color: Int) {
        guard bits.count < 500, rng.chance(0.55) else { return }
        let life = rng.range(0.3, 0.6)
        bits.append(Bit(x: b.x + rng.range(-2, 2), y: b.y + rng.range(-2, 2),
                        vx: rng.range(-12, 12), vy: rng.range(-12, 12),
                        life: life, maxLife: life, size: rng.range(1.5, 3), color: color, gravity: 0))
    }

    private func updateBits(_ dt: Double) {
        var i = 0
        while i < bits.count {
            bits[i].life -= dt
            if bits[i].life <= 0 { bits.remove(at: i); continue }
            bits[i].x += bits[i].vx * dt
            bits[i].y += bits[i].vy * dt
            bits[i].vy += 320 * bits[i].gravity * dt
            if bits[i].color == Self.petalColor { bits[i].vx += sin(bits[i].life * 9) * 40 * dt }
            i += 1
        }
    }

    private func updateCallouts(_ dt: Double) {
        var i = 0
        while i < callouts.count {
            callouts[i].age += dt
            callouts[i].y -= 28 * dt
            if callouts[i].age >= Callout.life { callouts.remove(at: i) } else { i += 1 }
        }
    }

    private func updateFades(_ dt: Double) {
        var i = 0
        while i < fades.count {
            fades[i].age += dt
            if fades[i].age >= fades[i].style.life { fades.remove(at: i) } else { i += 1 }
        }
    }

    // MARK: Saving a board part-way

    /// Bumped when the bricks change in a way an older save can't be put back onto.
    static let saveVersion = 2

    struct Saved: Codable, Sendable {
        struct Brick: Codable, Sendable {
            var alive: Bool; var hits: Int; var revealed: Bool; var locked: Bool; var x: Double
            /// Seconds until a lit fuse burns.
            var burn: Double?
        }
        struct Flying: Codable, Sendable { var x, y, vx, vy: Double }
        var bricks: [Brick]
        var lives: Int
        var score: Int
        var lost: Int
        var time: Double
        var version: Int?
        /// Balls in flight when it was saved (so leaving can't save a ball that was about to be
        /// lost), where the paddle was, and the random numbers, so the Daily goes on as it would.
        var flying: [Flying]?
        var paddleX: Double?
        var rng: SmashRandom?
        /// How far a sinking wall has come down.
        var sunk: Double?
    }

    var saved: Saved {
        let inFlight = phase == .playing ? balls.filter { !$0.stuck }.map { Saved.Flying(x: $0.x, y: $0.y, vx: $0.vx, vy: $0.vy) } : []
        return Saved(bricks: bricks.map { .init(alive: $0.alive, hits: $0.hits, revealed: $0.revealed, locked: $0.locked, x: $0.x,
                                                burn: $0.burnAt.map { max(0, $0 - clock) }) },
                     lives: lives, score: score, lost: lost, time: time, version: Self.saveVersion,
                     flying: inFlight, paddleX: paddleX, rng: rng, sunk: level.sinkEvery == nil ? nil : sunk + sinkLeft)
    }

    /// Puts a saved board back: balls that were flying fly on (the game opens paused), otherwise
    /// the ball waits on the paddle. Saves from before the bricks last changed are not used.
    func restore(_ s: Saved) {
        guard s.bricks.count == bricks.count, s.version == Self.saveVersion else { return }
        for (i, b) in s.bricks.enumerated() {
            bricks[i].alive = b.alive
            bricks[i].hits = b.hits
            bricks[i].revealed = b.revealed
            bricks[i].locked = b.locked
            bricks[i].x = b.x
            bricks[i].burnAt = b.alive ? b.burn.map { clock + $0 } : nil
            if !b.alive && bricks[i].kind == .regrow { bricks[i].regrowAt = 3 }
        }
        if let d = s.sunk {
            sunk = d
            for i in bricks.indices { bricks[i].y += d }
        }
        lives = s.lives
        score = s.score
        lost = s.lost
        time = s.time
        if let r = s.rng { rng = r }
        if let x = s.paddleX { paddleX = x; paddleTarget = x }
        if let f = s.flying, !f.isEmpty {
            balls = f.map { var b = Ball(x: $0.x, y: $0.y); b.vx = $0.vx; b.vy = $0.vy; b.stuck = false; return b }
            phase = .playing
        } else {
            phase = .ready
            serve()
        }
    }
}
