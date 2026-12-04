import SceneKit
import SwiftUI
import UIKit
import BeeKingdomCore

/// One throw of the dice in 3D: they burst out of the tray in every direction, bang off the edges
/// of the screen, tumble across the table, roll to a stop showing the faces the engine already rolled, wait a
/// moment, then slide down into their places in the tray, where the flat dice take over.
/// Positions are in window points.
struct DiceThrow: Equatable {
    struct Die: Equatable {
        var face: Face
        /// Where the die starts and where it ends up (centers, window points).
        var from: CGPoint
        var to: CGPoint
    }
    var id = UUID()
    var dice: [Die]
    /// Size of a flat die in the tray.
    var size: CGFloat
    /// The walls the dice bounce off: the edges of the phone's screen (window points).
    var table: CGRect
    /// Where the dice may come to rest: above the tray, below the top bar (window points).
    var rest: CGRect
}

/// Plays a `DiceThrow` over the whole screen. Doesn't take touches.
struct DiceThrowView: UIViewRepresentable {
    let toss: DiceThrow
    let onLanded: () -> Void

    func makeCoordinator() -> DiceThrowPlayer { DiceThrowPlayer() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 120
        view.rendersContinuously = true
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let player = context.coordinator
        guard player.tossID != toss.id else { return }
        player.tossID = toss.id
        // The window size is what the throw was planned in.
        let screen = view.window?.bounds.size ?? UIScreen.main.bounds.size
        player.start(toss, screen: screen, in: view, onLanded: onLanded)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: DiceThrowPlayer) {
        coordinator.stop()
    }
}

/// Builds the scene, works the whole throw out ahead of time, then plays it frame by frame.
final class DiceThrowPlayer: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    @MainActor var tossID: UUID?
    @MainActor private var onLanded: (() -> Void)?
    private let lock = NSLock()
    private var nodes: [SCNNode] = []
    private var edge: Float = 52
    private var frames: [[DiceSim.Pose]] = []
    private var startTime: TimeInterval?
    private var restFrame = 0
    private var finished = false

    @MainActor
    func start(_ toss: DiceThrow, screen: CGSize, in view: SCNView, onLanded: @escaping () -> Void) {
        var sim = DiceSim(toss: toss, screen: screen)
        let scene = SCNScene()
        scene.background.contents = UIColor.clear

        let camera = SCNNode()
        camera.camera = SCNCamera()
        // Straight down and without perspective, so a resting die looks exactly like a flat one
        // wherever it is on screen. Height shows as size instead (see `apply`).
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.orthographicScale = Double(screen.height / 2)
        camera.camera?.zNear = 10
        camera.camera?.zFar = Double(sim.cameraHeight) * 2
        camera.simdPosition = SIMD3(0, Float(sim.cameraHeight), 0)
        // Looking straight down, with the top of the screen towards -z.
        camera.simdLook(at: .zero, up: SIMD3(0, 0, -1), localFront: SIMD3(0, 0, -1))
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 785
        sun.light?.castsShadow = true
        sun.light?.shadowMode = .deferred
        sun.light?.shadowColor = UIColor(red: 0.24, green: 0.16, blue: 0, alpha: 0.32)
        sun.light?.shadowRadius = 6
        sun.light?.shadowSampleCount = 8
        sun.light?.orthographicScale = Double(max(screen.width, screen.height))
        sun.light?.automaticallyAdjustsShadowProjection = true
        sun.simdEulerAngles = SIMD3(-Float.pi / 2.4, -Float.pi / 7, 0)
        scene.rootNode.addChildNode(sun)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 425
        fill.light?.color = UIColor(red: 1, green: 0.96, blue: 0.88, alpha: 1)
        scene.rootNode.addChildNode(fill)

        // An invisible table that only catches the dice's shadows.
        let floor = SCNNode(geometry: SCNPlane(width: screen.width * 3, height: screen.height * 3))
        floor.eulerAngles.x = -.pi / 2
        let shadowOnly = SCNMaterial()
        shadowOnly.lightingModel = .shadowOnly
        floor.geometry?.materials = [shadowOnly]
        scene.rootNode.addChildNode(floor)

        let materials = DiceFaces.materials()
        nodes = toss.dice.map { _ in
            let e = CGFloat(sim.edge)
            let box = SCNBox(width: e, height: e, length: e, chamferRadius: e * 0.09)
            box.chamferSegmentCount = 4
            box.materials = materials
            let node = SCNNode(geometry: box)
            node.castsShadow = true
            scene.rootNode.addChildNode(node)
            return node
        }
        let planned = sim.run()
        edge = sim.edge
        lock.lock()
        frames = planned
        restFrame = sim.restFrame
        startTime = nil
        finished = false
        lock.unlock()
        self.onLanded = onLanded
        apply(frame: 0)
        view.scene = scene
        view.isPlaying = true
        Haptics.schedule(sim.impacts)
        Sound.dice(sim.impacts)
    }

    /// Testing: `-slowDice` plays the throw at a twelfth of the speed.
    #if DEBUG
    private static let speed = ProcessInfo.processInfo.arguments.contains("-slowDice") ? 1.0 / 12 : 1
    private static let freeze = ProcessInfo.processInfo.arguments.contains("-freezeDice")
    private static let freezeEnd = ProcessInfo.processInfo.arguments.contains("-freezeDiceEnd")
    #else
    private static let speed = 1.0
    #endif

    func stop() {
        lock.lock(); finished = true; lock.unlock()
    }

    private func apply(frame k: Int) {
        for (i, node) in nodes.enumerated() where frames.indices.contains(i) {
            let poses = frames[i]
            let pose = poses[min(k, poses.count - 1)]
            node.simdPosition = pose.position
            node.simdOrientation = pose.orientation
            // Nearer the camera looks bigger: a die high in the air is drawn larger.
            node.simdScale = SIMD3(repeating: pose.scale * (1 + max(0, pose.position.y - edge * pose.scale / 2) / 650))
        }
    }

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished, let count = frames.first?.count else { return }
        if startTime == nil { startTime = time }
        var k = Int((time - startTime!) * DiceSim.rate * Self.speed)
        #if DEBUG
        // Testing: `-freezeDice` stops the throw where the dice come to rest.
        if Self.freeze { k = min(k, restFrame) }
        if Self.freezeEnd { k = min(k, count - 2) }
        #endif
        apply(frame: k)
        if k >= count - 1 {
            finished = true
            DispatchQueue.main.async { MainActor.assumeIsolated { self.onLanded?() } }
        }
    }
}

// MARK: - The throw, worked out ahead of time

/// A rigid-body simulation of the dice as real cubes: they shoot out of the tray in every
/// direction, hit the table on their corners and edges, tumble, knock into each other and roll
/// to a stop on whatever side they happen to land on. The pictures are then put on the cube so
/// that the side on top is the face the engine rolled, which looks the same as a real throw.
/// World units are screen points: x across, z down the screen, y up towards the camera.
struct DiceSim {
    struct Pose {
        var position: SIMD3<Float>, orientation: simd_quatf
        /// Drawn at this times the thrown size; shrinks to the tray's size on the way down.
        var scale: Float = 1
    }

    static let rate: Double = 120
    /// The dice have all stopped by this long after the throw.
    static let longestRoll = 1.6
    let toss: DiceThrow
    let screen: CGSize
    /// The camera looks straight down from here; the screen's height fits its view at table level.
    let cameraHeight: Float = 1600
    /// Thrown dice are bigger than the flat ones in the tray, and shrink to their size as they
    /// slide down into it (the camera has no perspective, so drawn size is real size).
    static let enlarge: Float = 1.2
    var edge: Float { Float(toss.size) * Self.enlarge }
    /// When each die hits the table, and how hard (0–1): for the haptics.
    private(set) var impacts: [(time: Double, strength: Double)] = []
    /// The frame where the dice are all at rest, just before they slide into the tray.
    private(set) var restFrame = 0

    init(toss: DiceThrow, screen: CGSize) {
        self.toss = toss
        self.screen = screen
    }

    /// A window point as a spot on the table.
    func world(_ p: CGPoint, height: Float = 0) -> SIMD2<Float> {
        SIMD2(Float(p.x - screen.width / 2), Float(p.y - screen.height / 2))
    }

    /// Each face of the box in SceneKit's material order, with the direction the top of its
    /// picture points.
    static let faceNormals: [SIMD3<Float>] = [[0, 0, 1], [1, 0, 0], [0, 0, -1], [-1, 0, 0], [0, 1, 0], [0, -1, 0]]
    static let faceUps: [SIMD3<Float>] = [[0, 1, 0], [0, 1, 0], [0, 1, 0], [0, 1, 0], [0, 0, -1], [0, 0, 1]]

    /// The orientation that shows `face` on top, picture upright on screen, turned `yaw` about the vertical.
    static func resting(_ face: Face, yaw: Float = 0) -> simd_quatf {
        let k = DiceFaces.order.firstIndex(of: face) ?? 0
        let n = faceNormals[k], u = faceUps[k]
        let source = simd_float3x3(columns: (n, u, simd_cross(n, u)))
        let target = simd_float3x3(columns: (SIMD3(0, 1, 0), SIMD3(0, 0, -1), simd_cross(SIMD3<Float>(0, 1, 0), SIMD3<Float>(0, 0, -1))))
        let base = simd_quatf(target * source.transpose)
        return simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)) * base
    }

    /// The turn of the cube onto itself that puts side `a` where side `b` was.
    static func turn(side a: Int, onto b: Int) -> simd_quatf {
        let from = faceNormals[a], to = faceNormals[b]
        let d = simd_dot(from, to)
        if d > 0.5 { return simd_quatf(angle: 0, axis: SIMD3(0, 1, 0)) }
        if d < -0.5 { return simd_quatf(angle: .pi, axis: abs(from.x) > 0.5 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)) }
        return simd_quatf(angle: .pi / 2, axis: simd_cross(from, to))
    }

    /// Which side of the box is on top, and how far off level it is (the cosine).
    static func sideOnTop(_ q: simd_quatf) -> (side: Int, level: Float) {
        var best = 0, level: Float = -2
        for k in 0..<6 {
            let y = q.act(faceNormals[k]).y
            if y > level { level = y; best = k }
        }
        return (best, level)
    }

    /// One die on its way.
    private struct Body {
        var p: SIMD3<Float>, v: SIMD3<Float>, q: simd_quatf, w: SIMD3<Float>
        var entered = false
        var calm = 0
        /// Set once it has stopped: when, and how it lay just before it was squared up.
        var asleep: (frame: Int, from: Pose)?
    }

    private struct Attempt {
        var poses: [[Pose]]
        var impacts: [(time: Double, strength: Double)]
        /// The frame each die stopped at; nil if it was still moving at the end.
        var stopped: [Int?]
        var allIn: Bool
        var good: Bool { allIn && !stopped.contains { $0 == nil } }
    }

    mutating func run() -> [[Pose]] {
        var rng = SystemRandomNumberGenerator()
        return run(using: &rng)
    }

    mutating func run<G: RandomNumberGenerator>(using rng: inout G) -> [[Pose]] {
        let e = edge, h = e / 2
        let n = toss.dice.count
        let hold = Int(0.05 * Self.rate)            // 50 ms at rest
        let pull = Int(0.38 * Self.rate)            // sliding down into the tray

        // Real dice sometimes roll on for longer than we want to wait, or end up leaning on each
        // other. Throw again (nobody sees these) until one comes to rest properly in time.
        var best = attempt(using: &rng)
        var tries = 1
        while !best.good, tries < 60 {
            let next = attempt(using: &rng)
            let unsettled = { (a: Attempt) in a.stopped.filter { $0 == nil }.count + (a.allIn ? 0 : n) }
            if next.good || unsettled(next) < unsettled(best) { best = next }
            tries += 1
        }
        var poses = best.poses
        impacts = best.impacts

        // Once the last die has stopped there's nothing more to watch.
        let flight = poses.first?.count ?? 0
        let last = best.stopped.map { $0 ?? flight }.max() ?? flight
        let keep = min(flight, last + Int(0.1 * Self.rate))
        for i in 0..<n {
            poses[i].removeLast(flight - keep)
            // A die that was still moving at the end is eased flat. Rare.
            if best.stopped[i] == nil, let end = poses[i].last {
                let flat = Self.squaredUp(end, half: h)
                let ease = min(keep - 1, Int(0.16 * Self.rate))
                for k in 0...ease {
                    let t = Float(k) / Float(max(1, ease)), s = t * t * (3 - 2 * t)
                    let at = keep - 1 - ease + k
                    poses[i][at] = Pose(position: SIMD3(poses[i][at].position.x * (1 - s) + flat.position.x * s,
                                                        poses[i][at].position.y * (1 - s) + flat.position.y * s,
                                                        poses[i][at].position.z * (1 - s) + flat.position.z * s),
                                        orientation: simd_slerp(poses[i][at].orientation, flat.orientation, s))
                }
            }
        }
        restFrame = keep + 2

        for i in 0..<n {
            // Put the rolled face on whichever side ended up on top.
            let landed = Self.sideOnTop(poses[i].last!.orientation).side
            let wanted = DiceFaces.order.firstIndex(of: toss.dice[i].face) ?? 0
            let relabel = Self.turn(side: wanted, onto: landed)
            for k in poses[i].indices { poses[i][k].orientation = poses[i][k].orientation * relabel }

            let rested = poses[i].last!
            for _ in 0..<hold { poses[i].append(rested) }
            // Down into the tray, straightening up on the way.
            let target = world(toss.dice[i].to, height: e)
            let upright = Self.resting(toss.dice[i].face)
            for k in 1...pull {
                let t = Float(k) / Float(pull)
                let s = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
                let xz = SIMD2(rested.position.x, rested.position.z) * (1 - s) + target * s
                let lift = sin(s * .pi) * e * 0.6
                let size = 1 + (1 / Self.enlarge - 1) * s
                poses[i].append(Pose(position: SIMD3(xz.x, h * size + lift, xz.y), orientation: simd_slerp(rested.orientation, upright, s), scale: size))
            }
        }
        return poses
    }

    /// The same pose with the side on top made exactly level, sitting on the table.
    private static func squaredUp(_ pose: Pose, half h: Float) -> Pose {
        let top = pose.orientation.act(faceNormals[sideOnTop(pose.orientation).side])
        let level = simd_quatf(from: simd_normalize(top), to: SIMD3(0, 1, 0))
        return Pose(position: SIMD3(pose.position.x, h, pose.position.z), orientation: simd_normalize(level * pose.orientation))
    }

    /// One throw, start to finish.
    private func attempt<G: RandomNumberGenerator>(using rng: inout G) -> Attempt {
        func r(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &rng) }
        let e = edge, h = e / 2
        let n = toss.dice.count
        let frames = Int(Self.longestRoll * Self.rate)
        let substeps = 4
        let dt = Float(1 / Self.rate) / Float(substeps)
        let g: Float = 11000
        let inertia = e * e / 6                     // a cube of mass 1
        let grip: Float = 0.55                      // friction on the table
        let table = toss.table
        let lo = world(CGPoint(x: table.minX, y: table.minY), height: e)
        let hi = world(CGPoint(x: table.maxX, y: table.maxY), height: e)
        let restLo = world(CGPoint(x: toss.rest.minX, y: toss.rest.minY), height: e)
        let restHi = world(CGPoint(x: toss.rest.maxX, y: toss.rest.maxY), height: e)
        let up = SIMD3<Float>(0, 1, 0)
        let corners: [SIMD3<Float>] = [-1, 1].flatMap { x in [-1, 1].flatMap { y in [-1, 1].map { z in SIMD3<Float>(x, y, z) * h } } }

        // Out of the tray like a handful slammed from a cup: each die its own way, hard enough to
        // hit the sides of the phone, its own speed, its own spin.
        var dice = toss.dice.map { d -> Body in
            let start = world(d.from, height: e)
            let heading = r(-1.35, 1.35)            // up to about 77° either side of straight up the screen
            let speed = r(2200, 3800)
            return Body(p: SIMD3(start.x, h + 4, start.y),
                        v: SIMD3(sin(heading) * speed, r(1500, 2500), -cos(heading) * speed),
                        q: simd_quatf(angle: r(0, .pi * 2), axis: simd_normalize(SIMD3(r(-1, 1), r(-1, 1), r(-1, 1)) + 0.001)),
                        w: SIMD3(r(-40, 40), r(-20, 20), r(-40, 40)))
        }
        var poses = Array(repeating: [Pose](), count: n)
        var hits: [(time: Double, strength: Double)] = []

        for frame in 0..<frames {
            for _ in 0..<substeps {
                for i in 0..<n where dice[i].asleep == nil {
                    var d = dice[i]
                    d.v.y -= g * dt
                    d.p += d.v * dt
                    let spin = simd_length(d.w)
                    if spin > 0.0001 { d.q = simd_normalize(simd_quatf(angle: spin * dt, axis: d.w / spin) * d.q) }

                    // The table, met corner by corner.
                    let turned = simd_float3x3(d.q)
                    let arms = corners.map { turned * $0 }
                    var touching = false
                    for pass in 0..<2 {
                        for arm in arms where d.p.y + arm.y < 0 {
                            touching = true
                            let u = d.v + simd_cross(d.w, arm)
                            guard u.y < 0 else { continue }
                            let lever = simd_cross(arm, up)
                            let bounce: Float = pass == 0 && u.y < -260 ? 0.36 : 0
                            let jn = -(1 + bounce) * u.y / (1 + simd_length_squared(lever) / inertia)
                            var impulse = up * jn
                            let slide = SIMD3(u.x, 0, u.z), sliding = simd_length(slide)
                            if sliding > 0.001 {
                                let along = slide / sliding
                                let leverAlong = simd_cross(arm, along)
                                impulse -= along * min(grip * jn, sliding / (1 + simd_length_squared(leverAlong) / inertia))
                            }
                            d.v += impulse
                            d.w += simd_cross(arm, impulse) / inertia
                            if pass == 0, u.y < -320 {
                                hits.append((Double(frame) / Self.rate, Double(min(1, -u.y / 1800))))
                            }
                        }
                    }
                    if touching {
                        let lowest = arms.map(\.y).min()! + d.p.y
                        if lowest < 0 { d.p.y -= lowest }
                        // Rolling and sliding wear the die down.
                        d.w *= 1 - 2.2 * dt
                        d.v.x *= 1 - 1.4 * dt; d.v.z *= 1 - 1.4 * dt
                    }

                    // Over the tray the table tips gently up the screen, so the dice roll off
                    // it and come to rest above it.
                    if touching, d.p.z > restHi.y - h { d.v.z -= 1400 * dt }
                    if d.p.z < restHi.y - h { d.entered = true }

                    // The walls are the edges of the phone: the dice bang off them and fly back.
                    var knock: Float = 0
                    if d.p.x < lo.x + h { d.p.x = lo.x + h; knock = max(knock, -d.v.x); d.v.x = abs(d.v.x) * 0.78 }
                    if d.p.x > hi.x - h { d.p.x = hi.x - h; knock = max(knock, d.v.x); d.v.x = -abs(d.v.x) * 0.78 }
                    if d.p.z < lo.y + h { d.p.z = lo.y + h; knock = max(knock, -d.v.z); d.v.z = abs(d.v.z) * 0.78 }
                    if d.p.z > hi.y - h { d.p.z = hi.y - h; knock = max(knock, d.v.z); d.v.z = -abs(d.v.z) * 0.78 }
                    if knock > 0 {
                        // Knocked into a fresh tumble, harder the harder it hit.
                        let jolt = min(1, knock / 1500) * 16 + 4
                        d.w = d.w * 0.6 + SIMD3(r(-jolt, jolt), r(-jolt / 2, jolt / 2), r(-jolt, jolt))
                        if knock > 150 { hits.append((Double(frame) / Self.rate, Double(min(1, knock / 2000)))) }
                    }

                    // Lying flat and all but still: it has stopped.
                    let calm = touching && simd_length(d.v) < 28 && simd_length(d.w) < 0.9 && Self.sideOnTop(d.q).level > 0.9975
                    d.calm = calm ? d.calm + 1 : 0
                    let resting = d.p.x > restLo.x && d.p.x < restHi.x && d.p.z > restLo.y + h * 0.5 && d.p.z < restHi.y - h
                    if d.calm >= 6, resting {
                        let lying = Pose(position: d.p, orientation: d.q)
                        let flat = Self.squaredUp(lying, half: h)
                        d.asleep = (frame, lying)
                        d.p = flat.position; d.q = flat.orientation
                        d.v = .zero; d.w = .zero
                    }
                    dice[i] = d
                }

                // Dice knocking into each other, as round-ish things.
                for i in 0..<n { for j in (i + 1)..<max(i + 1, n) {
                    if dice[i].asleep != nil, dice[j].asleep != nil { continue }
                    guard abs(dice[i].p.y - dice[j].p.y) < e else { continue }
                    var gap = SIMD2(dice[i].p.x - dice[j].p.x, dice[i].p.z - dice[j].p.z)
                    let dist = simd_length(gap)
                    guard dist < e * 1.08, dist > 0.001 else { continue }
                    gap /= dist
                    let push = (e * 1.08 - dist) / 2
                    dice[i].p.x += gap.x * push; dice[i].p.z += gap.y * push
                    dice[j].p.x -= gap.x * push; dice[j].p.z -= gap.y * push
                    let closing = (dice[i].v.x - dice[j].v.x) * gap.x + (dice[i].v.z - dice[j].v.z) * gap.y
                    if closing < 0 {
                        let kick = closing * 0.85
                        dice[i].v.x -= kick * gap.x; dice[i].v.z -= kick * gap.y
                        dice[j].v.x += kick * gap.x; dice[j].v.z += kick * gap.y
                        let jolt = min(1, -closing / 500)
                        dice[i].w += SIMD3(r(-7, 7), r(-3, 3), r(-7, 7)) * jolt
                        dice[j].w += SIMD3(r(-7, 7), r(-3, 3), r(-7, 7)) * jolt
                        if closing < -40 { hits.append((Double(frame) / Self.rate, Double(min(1, -closing / 1800)))) }
                    }
                    // A die that was lying still gets going again.
                    if closing < -25 || push > 0.6 {
                        dice[i].asleep = nil; dice[i].calm = 0
                        dice[j].asleep = nil; dice[j].calm = 0
                    }
                } }
            }
            for i in 0..<n {
                let now = Pose(position: dice[i].p, orientation: dice[i].q)
                if let rest = dice[i].asleep {
                    // Squared up over a few frames, too little to see.
                    let t = min(1, Float(frame - rest.frame + 1) / 8)
                    poses[i].append(Pose(position: rest.from.position + (now.position - rest.from.position) * t,
                                         orientation: simd_slerp(rest.from.orientation, now.orientation, t)))
                } else {
                    poses[i].append(now)
                }
            }
        }
        return Attempt(poses: poses, impacts: hits, stopped: dice.map { $0.asleep?.frame }, allIn: !dice.contains { !$0.entered })
    }
}

// MARK: - The faces

/// The dice's faces, drawn the same way as the flat dice.
@MainActor
enum DiceFaces {
    /// Which face goes on which side of the box (SceneKit's order: front, right, back, left, top, bottom).
    nonisolated static let order: [Face] = [.fly, .nectar, .dance, .pollen, .buzz, .garden]
    private static var cached: [SCNMaterial]?

    static func materials() -> [SCNMaterial] {
        if let cached { return cached }
        let made = order.map { face -> SCNMaterial in
            let m = SCNMaterial()
            // Satin, not gloss: a shine would wash the pictures out under the light.
            m.lightingModel = .blinn
            m.diffuse.contents = image(face)
            m.specular.contents = UIColor(white: 0.18, alpha: 1)
            m.shininess = 0.35
            return m
        }
        cached = made
        return made
    }

    private static func image(_ face: Face) -> UIImage {
        let side: CGFloat = 120
        let view = ZStack {
            // Darker, warmer ivory than the cards, so the dice don't wash out under the light.
            LinearGradient(colors: [Color(hex: 0xf5ebd4), Color(hex: 0xe8d7b5)], startPoint: .top, endPoint: .bottom)
            FaceIcon(face: face, size: side * 0.64)
        }
        .frame(width: side, height: side)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage ?? UIImage()
    }
}

// MARK: - Haptics

@MainActor
enum Haptics {
    /// A tap for each time a die hits the table, firmer for harder knocks.
    static func schedule(_ impacts: [(time: Double, strength: Double)]) {
        let generator = UIImpactFeedbackGenerator(style: .rigid)
        generator.prepare()
        var last = -1.0
        for hit in impacts.sorted(by: { $0.time < $1.time }) where hit.time - last > 0.035 {
            last = hit.time
            DispatchQueue.main.asyncAfter(deadline: .now() + hit.time) {
                generator.impactOccurred(intensity: max(0.25, hit.strength))
            }
        }
    }
}

// MARK: - Shaking the phone

extension Notification.Name {
    static let deviceShaken = Notification.Name("BeeKingdomDeviceShaken")
}

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceShaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}
