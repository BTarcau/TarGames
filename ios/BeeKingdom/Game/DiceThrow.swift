import SceneKit
import SwiftUI
import UIKit
import BeeKingdomCore

/// One throw of the dice in 3D: they fly up out of the tray, bounce on the table, come to rest
/// on the faces the engine already rolled, wait a moment, then slide down into their places in
/// the tray, where the flat dice take over. Positions are in window points.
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
    /// The part of the screen the dice bounce around in (window points).
    var table: CGRect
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
        sun.light?.intensity = 750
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
        fill.light?.intensity = 520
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
            let box = SCNBox(width: e, height: e, length: e, chamferRadius: e * 0.2)
            box.chamferSegmentCount = 6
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
        startTime = nil
        finished = false
        lock.unlock()
        self.onLanded = onLanded
        apply(frame: 0)
        view.scene = scene
        view.isPlaying = true
        Haptics.schedule(sim.impacts)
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
            node.simdScale = SIMD3(repeating: 1 + max(0, pose.position.y - edge / 2) / 650)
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
        if Self.freeze { k = min(k, DiceSim.restFrame) }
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

/// A small rigid-body simulation of the dice, good enough to look like a real throw, steered at
/// the end so each die lands on its rolled face. World units are screen points: x across, z down
/// the screen, y up towards the camera above the table.
struct DiceSim {
    struct Pose { var position: SIMD3<Float>; var orientation: simd_quatf }

    static let rate: Double = 120
    /// The frame where the dice are at rest, just before they slide into the tray.
    static let restFrame = Int(1.35 * rate) + Int(0.32 * rate) + 2
    let toss: DiceThrow
    let screen: CGSize
    /// The camera looks straight down from here; the screen's height fits its view at table level.
    let cameraHeight: Float = 1600
    /// The dice are the size of the flat ones (the camera has no perspective).
    var edge: Float { Float(toss.size) }
    /// When each die hits the table, and how hard (0–1): for the haptics.
    private(set) var impacts: [(time: Double, strength: Double)] = []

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

    mutating func run() -> [[Pose]] {
        var rng = SystemRandomNumberGenerator()
        func r(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &rng) }
        let e = edge, h = e / 2
        let n = toss.dice.count
        let dt: Float = Float(1 / Self.rate)
        let g: Float = 5200
        let flight = Int(1.35 * Self.rate)          // tumbling and bouncing
        let settle = Int(0.32 * Self.rate)          // easing onto the rolled face
        let hold = Int(0.05 * Self.rate)            // 50 ms at rest
        let pull = Int(0.38 * Self.rate)            // sliding down into the tray
        let table = toss.table
        let lo = world(CGPoint(x: table.minX, y: table.minY), height: e)
        let hi = world(CGPoint(x: table.maxX, y: table.maxY), height: e)

        var p = toss.dice.map { d -> SIMD3<Float> in let w = world(d.from, height: e); return SIMD3(w.x, h + 4, w.y) }
        var v = toss.dice.map { _ in SIMD3<Float>(r(-260, 260), r(650, 950), -r(1500, 2100)) }
        var q = toss.dice.map { _ in simd_quatf(angle: r(0, .pi * 2), axis: simd_normalize(SIMD3(r(-1, 1), r(-1, 1), r(-1, 1)) + 0.001)) }
        var w = toss.dice.map { _ in SIMD3<Float>(r(-24, 24), r(-10, 10), r(-24, 24)) }
        var entered = Array(repeating: false, count: n)
        var poses = Array(repeating: [Pose](), count: n)
        let corners: [SIMD3<Float>] = [-1, 1].flatMap { x in [-1, 1].flatMap { y in [-1, 1].map { z in SIMD3<Float>(x, y, z) * h } } }

        for step in 0..<flight {
            for i in 0..<n {
                v[i].y -= g * dt
                p[i] += v[i] * dt
                let spin = simd_length(w[i])
                if spin > 0.0001 { q[i] = simd_normalize(simd_quatf(angle: spin * dt, axis: w[i] / spin) * q[i]) }

                // The table.
                let lowest = corners.map { q[i].act($0).y }.min()! + p[i].y
                if lowest < 0 {
                    p[i].y -= lowest
                    if v[i].y < -60 {
                        impacts.append((Double(step) / Self.rate, Double(min(1, -v[i].y / 900))))
                        v[i].y = -v[i].y * 0.42
                        v[i].x *= 0.78; v[i].z *= 0.78
                        w[i] = w[i] * 0.55 + SIMD3(r(-6, 6), r(-3, 3), r(-6, 6)) * min(1, simd_length(v[i]) / 600)
                    } else {
                        v[i].y = max(0, v[i].y)
                        v[i].x *= 0.94; v[i].z *= 0.94
                        w[i] *= 0.9
                    }
                }
                // The edges of the table area. The dice start in the tray below it, so its
                // bottom edge only counts once they're in.
                if p[i].z < hi.y { entered[i] = true }
                if p[i].x < lo.x + h { p[i].x = lo.x + h; v[i].x = abs(v[i].x) * 0.6 }
                if p[i].x > hi.x - h { p[i].x = hi.x - h; v[i].x = -abs(v[i].x) * 0.6 }
                if p[i].z < lo.y + h { p[i].z = lo.y + h; v[i].z = abs(v[i].z) * 0.6 }
                if entered[i], p[i].z > hi.y - h { p[i].z = hi.y - h; v[i].z = -abs(v[i].z) * 0.6 }
            }
            // Dice knocking into each other, as round-ish things.
            for i in 0..<n { for j in (i + 1)..<max(i + 1, n) {
                var d = SIMD2(p[i].x - p[j].x, p[i].z - p[j].z)
                let dist = simd_length(d)
                if dist < e * 1.05, dist > 0.001 {
                    d /= dist
                    let push = (e * 1.05 - dist) / 2
                    p[i].x += d.x * push; p[i].z += d.y * push
                    p[j].x -= d.x * push; p[j].z -= d.y * push
                    let rel = (v[i].x - v[j].x) * d.x + (v[i].z - v[j].z) * d.y
                    if rel < 0 {
                        v[i].x -= rel * d.x * 0.9; v[i].z -= rel * d.y * 0.9
                        v[j].x += rel * d.x * 0.9; v[j].z += rel * d.y * 0.9
                        w[i] += SIMD3(r(-4, 4), 0, r(-4, 4)); w[j] += SIMD3(r(-4, 4), 0, r(-4, 4))
                    }
                }
            } }
            for i in 0..<n { poses[i].append(Pose(position: p[i], orientation: q[i])) }
        }

        // Settle onto the rolled face, turned whichever way is closest to how the die lies.
        for i in 0..<n {
            let from = poses[i].last!
            let yaw = stride(from: Float(0), to: .pi * 2, by: .pi / 18).min { a, b in
                abs(simd_dot(Self.resting(toss.dice[i].face, yaw: a).vector, from.orientation.vector))
                    > abs(simd_dot(Self.resting(toss.dice[i].face, yaw: b).vector, from.orientation.vector))
            }!
            let rest = Self.resting(toss.dice[i].face, yaw: yaw)
            var drift = SIMD2(v[i].x, v[i].z) * dt
            var spot = SIMD2(from.position.x, from.position.z)
            for k in 1...settle {
                let t = Float(k) / Float(settle)
                let s = t * t * (3 - 2 * t)
                spot += drift; drift *= 0.9
                spot.x = min(max(spot.x, lo.x + h), hi.x - h)
                spot.y = min(max(spot.y, lo.y + h), hi.y - h)
                let bounce = sin(t * .pi) * 10 * (1 - t)
                poses[i].append(Pose(position: SIMD3(spot.x, from.position.y + (h - from.position.y) * s + bounce, spot.y),
                                     orientation: simd_slerp(from.orientation, rest, s)))
            }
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
                poses[i].append(Pose(position: SIMD3(xz.x, h + lift, xz.y), orientation: simd_slerp(rested.orientation, upright, s)))
            }
        }
        return poses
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
            LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom)
            FaceIcon(face: face, size: side * 0.58)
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
