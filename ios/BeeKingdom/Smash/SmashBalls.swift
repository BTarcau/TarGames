import Foundation

// Brick Smash's special balls. Each one is a small struct that says what it's called, how it
// looks and breaks bricks, and what it does differently. Only what differs from a normal ball
// needs writing: everything else comes from the defaults in the SmashBallKind extension.
//
// To add a ball:
//   1. Write a struct that conforms to SmashBallKind (copy one below as a start).
//   2. Add it to SmashBalls.all.
// It then drops as a power-up from bricks, shows on the How to play page and in the power-up
// chips beside the field, draws with its own colors, trail, shape and break animation, and
// plays its own sounds (its voice).
// ios/check-smash.sh plays every level with each ball caught, to catch a ball that hangs the game.
//
// The engine helpers a ball may call: hit(_:by:) to damage a brick, smash(_:) to break any brick
// (steel too), blast(x:y:reach:) to break the bricks around a point, dust(_:color:) for a bit of
// trail, roll(_:_:) for a random number, speed, pollenZoneTop, and events (for sounds).

/// How a ball looks. Colors are 0xRRGGBB, so this file needs no SwiftUI.
struct SmashBallLook: Sendable {
    enum Shape: Sendable {
        case round
        /// A capsule about twice as long as wide that tumbles (uses Ball.tumble).
        case pill
    }
    var core: UInt32 = 0xFFFFFF
    var glow: UInt32 = 0xBFD4FF
    var trail: UInt32 = 0xFFFFFF
    /// The trail's width, as a share of the ball's width.
    var trailWidth = 0.7
    var shape: Shape = .round
    var breakStyle: SmashBreakStyle = .crumble
}

/// How a ball sounds: its brick, crack and paddle sounds and its pick-up jingle are made from this.
struct SmashBallVoice: Sendable, Hashable {
    enum Wave: Sendable, Hashable { case square, sine, saw, triangle }
    var wave: Wave = .square
    /// × the normal pitch.
    var pitch = 1.0
    /// The pitch at the end of each note, × its start (1: steady; 0.5: drops an octave).
    var bend = 1.0
    /// × the normal note length.
    var length = 1.0
    /// 0…1 of crackly noise mixed in.
    var crackle = 0.0
}

/// What a ball does when it touches a brick.
enum SmashTouch: Sendable {
    /// Bounce off it and hit it (the usual).
    case bounce
    /// Break it and keep going without turning.
    case breakThrough
    /// Break it even if it can't be broken (steel, locks, bumpers) and keep going.
    case flatten
}

protocol SmashBallKind: Sendable {
    /// Short and unique, never changed once used: saved games and drops refer to it.
    var id: String { get }
    var name: String { get }
    var about: String { get }
    /// SF Symbol on the falling capsule and the chip beside the field.
    var symbol: String { get }
    /// Seconds it lasts. nil: until a ball is lost or another ball power-up is caught.
    var duration: Double? { get }
    /// How often it drops, against the power-ups (Wide paddle is 12, Extra ball 3).
    var weight: Int { get }
    var look: SmashBallLook { get }
    var voice: SmashBallVoice { get }
    var radius: Double { get }
    /// Hits it deals to a brick it bounces off.
    var damage: Int { get }

    func touch(_ brick: SmashBrick) -> SmashTouch
    /// After bouncing off brick `j`, touching it at (x, y).
    func bounced(off j: Int, x: Double, y: Double, ball: inout SmashEngine.Ball, in e: SmashEngine)
    /// After coming off the paddle.
    func leftPaddle(_ ball: inout SmashEngine.Ball, in e: SmashEngine)
    /// Each step, before the usual movement. Return true to move the ball yourself this step.
    func move(_ ball: inout SmashEngine.Ball, dt: Double, in e: SmashEngine) -> Bool
    /// Whether a tap would do something now (shows "Tap!" beside the field).
    func canTap(_ e: SmashEngine) -> Bool
    /// A tap while no ball is waiting on the paddle.
    func tapped(_ e: SmashEngine)
}

extension SmashBallKind {
    var duration: Double? { 10 }
    var weight: Int { 6 }
    var look: SmashBallLook { SmashBallLook() }
    var voice: SmashBallVoice { SmashBallVoice() }
    var radius: Double { SmashField.ballR }
    var damage: Int { 1 }
    func touch(_ brick: SmashBrick) -> SmashTouch { .bounce }
    func bounced(off j: Int, x: Double, y: Double, ball: inout SmashEngine.Ball, in e: SmashEngine) {}
    func leftPaddle(_ ball: inout SmashEngine.Ball, in e: SmashEngine) {}
    func move(_ ball: inout SmashEngine.Ball, dt: Double, in e: SmashEngine) -> Bool { false }
    func canTap(_ e: SmashEngine) -> Bool { false }
    func tapped(_ e: SmashEngine) {}
}

enum SmashBalls {
    static let normal: any SmashBallKind = NormalBall()

    /// Every special ball, in the order the How to play page lists them.
    static let all: [any SmashBallKind] = [
        FireBall(),
        MegaBall(),
        PollenBall(),
        PowerBall(),
        PillBall(),
    ]

    static func named(_ id: String) -> (any SmashBallKind)? { all.first { $0.id == id } }
}

// MARK: - Normal

struct NormalBall: SmashBallKind {
    let id = "normal"
    let name = "Ball"
    let about = "Bounces off bricks and breaks them."
    let symbol = "circle.fill"
}

// MARK: - Fireball

struct FireBall: SmashBallKind {
    let id = "fire"
    let name = "Fireball"
    let about = "Burns straight through bricks without bouncing. Steel still turns it. 8 s."
    let symbol = "flame.fill"
    var duration: Double? { 8 }
    var voice: SmashBallVoice { SmashBallVoice(wave: .saw, pitch: 0.8, bend: 0.7, length: 1.3, crackle: 0.55) }
    var look: SmashBallLook {
        SmashBallLook(core: 0xFFE08A, glow: 0xFF7A1A, trail: 0xFF6A00, trailWidth: 1.1, breakStyle: .burn)
    }
    func touch(_ brick: SmashBrick) -> SmashTouch {
        brick.kind.counts && !(brick.kind == .lock && brick.locked) ? .breakThrough : .bounce
    }
}

// MARK: - Mega ball

struct MegaBall: SmashBallKind {
    let id = "mega"
    let name = "Mega ball"
    let about = "A big ball that hits twice as hard. 10 s."
    let symbol = "circle.circle.fill"
    var voice: SmashBallVoice { SmashBallVoice(wave: .triangle, pitch: 0.5, bend: 0.8, length: 1.6) }
    var look: SmashBallLook {
        SmashBallLook(core: 0xE8EEFF, glow: 0x7FA8FF, trail: 0xA8C4FF, trailWidth: 0.9, breakStyle: .crush)
    }
    var radius: Double { SmashField.megaR }
    var damage: Int { 2 }
}

// MARK: - Pollen ball

/// After it comes off the paddle, one tap while it's below the lowest brick makes it loop once
/// and shoot off at a random upward angle, leaving pollen behind it.
struct PollenBall: SmashBallKind {
    let id = "pollen"
    let name = "Pollen ball"
    let about = "Each time it leaves the paddle you get one tap, any time and anywhere: it loops and shoots off into the bricks. Lasts until you lose the ball or catch another ball power-up."
    let symbol = "camera.macro"
    var duration: Double? { nil }
    var weight: Int { 8 }
    var voice: SmashBallVoice { SmashBallVoice(wave: .sine, pitch: 1.5, bend: 1.12, length: 1.8) }
    var look: SmashBallLook {
        SmashBallLook(core: 0xFFD93B, glow: 0xFFB300, trail: 0xFFC83D, trailWidth: 0.8, breakStyle: .bloom)
    }

    static let loopTime = 0.5
    static let loopRadius = 15.0

    func leftPaddle(_ ball: inout SmashEngine.Ball, in e: SmashEngine) { ball.armed = true }

    /// One tap for each time the ball leaves the paddle, anywhere on the field (Ben, 2026-12-18:
    /// no longer only below the bricks). While rockets are held, the loop only takes the tap
    /// while the ball is rising through the clear space below the bricks; elsewhere a tap fires
    /// a rocket, so the two don't fight over every tap.
    private func loopable(_ b: SmashEngine.Ball, in e: SmashEngine) -> Bool {
        guard b.armed && !b.stuck && b.loop == nil && b.y < SmashField.paddleY else { return false }
        return e.rockets == 0 || (b.vy < 0 && b.y > e.pollenZoneTop)
    }

    func canTap(_ e: SmashEngine) -> Bool {
        e.phase == .playing && e.balls.contains { loopable($0, in: e) }
    }

    func tapped(_ e: SmashEngine) {
        let r = radius, R = Self.loopRadius, top = 0.0
        var any = false
        for i in e.balls.indices where loopable(e.balls[i], in: e) {
            var b = e.balls[i]
            let v = max(1, (b.vx * b.vx + b.vy * b.vy).squareRoot())
            let dx = b.vx / v, dy = b.vy / v
            // the loop's centre is to one side of the ball, toward the middle of the field
            var nx = -dy, ny = dx
            if (b.x < SmashField.width / 2) != (nx > 0) { nx = -nx; ny = -ny }
            let cx = max(R + r, min(SmashField.width - R - r, b.x + nx * R))
            let cy = max(top + R + r, min(SmashField.paddleY - R - r - 2, b.y + ny * R))
            b.loopX = cx
            b.loopY = cy
            b.loopA = atan2(b.y - cy, b.x - cx)
            // go round the way the ball was already heading
            b.loopTurn = -sin(b.loopA) * dx + cos(b.loopA) * dy >= 0 ? 1 : -1
            b.loop = Self.loopTime
            b.armed = false
            e.balls[i] = b
            any = true
        }
        if any { e.events.append(.loop) }
    }

    func move(_ b: inout SmashEngine.Ball, dt: Double, in e: SmashEngine) -> Bool {
        guard let left = b.loop else {
            if b.dust > 0 {
                b.dust -= dt
                e.dust(b, color: SmashEngine.pollenColor)
            }
            return false
        }
        let t = left - dt
        let a = b.loopA + b.loopTurn * 2 * .pi * (1 - max(0, t) / Self.loopTime)
        let nx = b.loopX + Self.loopRadius * cos(a), ny = b.loopY + Self.loopRadius * sin(a)
        // a loop that runs into a brick ends there: the ball goes on the way it was heading and
        // hits the brick as usual, rather than passing through it
        let r = e.ballR
        if e.bricks.contains(where: { $0.alive && $0.kind != .portal
            && nx + r > $0.x && nx - r < $0.x + $0.w && ny + r > $0.y && ny - r < $0.y + $0.h }) {
            b.loop = nil
            let tx = -sin(a) * b.loopTurn, ty = cos(a) * b.loopTurn
            b.vx = e.speed * tx
            b.vy = e.speed * ty
            b.dust = 1.2
            return false
        }
        b.x = nx
        b.y = ny
        e.dust(b, color: SmashEngine.pollenColor)
        if t <= 0 {
            b.loop = nil
            let angle = e.roll(-55, 55) * .pi / 180
            b.vx = e.speed * sin(angle)
            b.vy = -e.speed * cos(angle)
            b.dust = 1.2
        } else {
            b.loop = t
        }
        return true
    }
}

// MARK: - Power ball

/// Never bounces off a brick: flattens everything in its path, steel too.
struct PowerBall: SmashBallKind {
    let id = "power"
    let name = "Power ball"
    let about = "Never bounces off a brick: flattens every block in its path, even steel. 6 s."
    let symbol = "sun.max.fill"
    var duration: Double? { 6 }
    var weight: Int { 4 }
    var voice: SmashBallVoice { SmashBallVoice(wave: .saw, pitch: 0.7, bend: 0.45, length: 1.4, crackle: 0.2) }
    var look: SmashBallLook {
        SmashBallLook(core: 0xFFFFFF, glow: 0xFF3DF2, trail: 0xFF7AF5, trailWidth: 1.3, breakStyle: .shatter)
    }
    var radius: Double { 5.5 }
    func touch(_ brick: SmashBrick) -> SmashTouch { .flatten }
}

// MARK: - Pill ball

/// A capsule that tumbles end over end. Each brick it hits takes the bricks around it too,
/// then it tumbles the other way.
struct PillBall: SmashBallKind {
    let id = "pill"
    let name = "Pill ball"
    let about = "Tumbles end over end. Each hit clears the bricks in a circle around it, then it tumbles the other way. 12 s."
    let symbol = "capsule.fill"
    var duration: Double? { 12 }
    var weight: Int { 7 }
    var voice: SmashBallVoice { SmashBallVoice(wave: .sine, pitch: 0.9, bend: 1.6, length: 1.5) }
    var look: SmashBallLook {
        SmashBallLook(core: 0x7DF9E0, glow: 0x18C8A8, trail: 0x40E8C8, trailWidth: 0.8, shape: .pill, breakStyle: .pop)
    }
    var radius: Double { 5 }

    static let reach = 36.0

    func move(_ b: inout SmashEngine.Ball, dt: Double, in e: SmashEngine) -> Bool {
        b.tumble += b.tumbleTurn * 11 * dt
        return false
    }

    func bounced(off j: Int, x: Double, y: Double, ball: inout SmashEngine.Ball, in e: SmashEngine) {
        if e.bricks[j].kind != .bumper {
            e.events.append(.pill)
            e.blast(x: x, y: y, reach: Self.reach)
        }
        ball.tumbleTurn = -ball.tumbleTurn
    }
}
