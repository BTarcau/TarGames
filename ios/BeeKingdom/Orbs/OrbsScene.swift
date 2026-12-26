import SceneKit
import SwiftUI
import simd

// Orbs' cube in 3D: a faint 4 x 4 x 4 lattice, a glowing globe in each filled space, a bright rod
// through every line of three, and the cursor (a ring, a ghost orb in the player's color and the
// three lattice lines through it lit up, to show where it sits in depth).

@MainActor
final class OrbsScene {
    let scene = SCNScene()
    let camera = SCNNode()
    static let backdrop = UIColor(red: 0.035, green: 0.05, blue: 0.085, alpha: 1)
    static let colors = [UIColor(red: 1, green: 0.22, blue: 0.27, alpha: 1), UIColor(red: 0.25, green: 0.52, blue: 1, alpha: 1)]

    private let cube = SCNNode()
    private var orbs: [Int: SCNNode] = [:]
    private var rods: [Int: SCNNode] = [:]
    private let cursor = SCNNode()
    private let ring = SCNNode()
    private let ghost = SCNNode()
    private var ghostOrbs: [SCNNode] = []
    private let guides = SCNNode()
    private var guideMaterials: [SCNMaterial] = []
    private let orbGeometry: [(core: SCNGeometry, halo: SCNGeometry)]
    private let rodMaterials: [SCNMaterial]

    var spin = simd_quatf(angle: 0, axis: [0, 1, 0]) { didSet { cube.simdOrientation = spin } }

    init() {
        scene.background.contents = UIColor.clear
        let lens = SCNCamera()
        lens.fieldOfView = 34
        lens.zNear = 1
        lens.zFar = 40
        lens.wantsHDR = true
        // a steady picture: without this the camera slowly brightens a dark scene until the orbs wash out
        lens.wantsExposureAdaptation = false
        lens.bloomIntensity = 0.45
        lens.bloomThreshold = 0.75
        lens.bloomBlurRadius = 14
        camera.camera = lens
        camera.position = SCNVector3(0, 0, 10.6)
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(cube)

        orbGeometry = Self.colors.map { (Self.core($0), Self.halo($0)) }
        rodMaterials = Self.colors.map { Self.flat($0.withAlphaComponent(1)) }
        cube.addChildNode(Self.lattice())
        buildCursor()
    }

    private static func at(_ cell: Int) -> SIMD3<Float> {
        let p = OrbsLines.place(cell)
        return SIMD3(Float(p.x) - 1.5, Float(p.y) - 1.5, Float(p.z) - 1.5)
    }

    // MARK: Building blocks

    private static func flat(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        return m
    }

    /// The globe itself: its color, hotter toward the middle and darker at the rim.
    private static func core(_ color: UIColor) -> SCNGeometry {
        let sphere = SCNSphere(radius: 0.2)
        sphere.segmentCount = 36
        let m = flat(color)
        m.shaderModifiers = [.fragment: """
        float f = clamp(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0, 1.0);
        _output.color.rgb = _output.color.rgb * (0.55 + 0.45 * f) + vec3(0.22) * pow(f, 6.0);
        """]
        sphere.materials = [m]
        return sphere
    }

    /// The soft light round the globe: added over what's behind, fading to nothing at its edge.
    private static func halo(_ color: UIColor) -> SCNGeometry {
        let sphere = SCNSphere(radius: 0.42)
        sphere.segmentCount = 36
        let m = flat(color)
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.fragment: """
        float f = clamp(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0, 1.0);
        _output.color = _output.color * (pow(f, 3.0) * 0.4);
        """]
        sphere.materials = [m]
        return sphere
    }

    private func makeOrb(_ player: Int) -> SCNNode {
        let node = SCNNode(geometry: orbGeometry[player].core)
        node.addChildNode(SCNNode(geometry: orbGeometry[player].halo))
        return node
    }

    /// The lattice: thin lines along the cube through every space, and a small dot in each.
    private static func lattice() -> SCNNode {
        var points: [SCNVector3] = []
        for a in 0..<4 { for b in 0..<4 {
            let u = Float(a) - 1.5, v = Float(b) - 1.5
            points += [SCNVector3(-1.5, u, v), SCNVector3(1.5, u, v)]
            points += [SCNVector3(u, -1.5, v), SCNVector3(u, 1.5, v)]
            points += [SCNVector3(u, v, -1.5), SCNVector3(u, v, 1.5)]
        } }
        let lines = SCNGeometry(sources: [SCNGeometrySource(vertices: points)],
                                elements: [SCNGeometryElement(indices: (0..<Int32(points.count)).map { $0 }, primitiveType: .line)])
        lines.materials = [flat(UIColor(white: 1, alpha: 1).withAlphaComponent(1))]
        lines.firstMaterial?.diffuse.contents = UIColor(red: 0.2, green: 0.26, blue: 0.36, alpha: 1)
        let node = SCNNode(geometry: lines)
        let dot = SCNSphere(radius: 0.03)
        dot.segmentCount = 10
        dot.materials = [flat(UIColor(red: 0.34, green: 0.42, blue: 0.55, alpha: 1))]
        for cell in 0..<OrbsLines.count {
            let d = SCNNode(geometry: dot)
            d.simdPosition = at(cell)
            node.addChildNode(d)
        }
        return node
    }

    private func buildCursor() {
        // the three lattice lines through the cursor
        for axis in 0..<3 {
            let bar = SCNCylinder(radius: 0.014, height: 3)
            bar.radialSegmentCount = 8
            let m = Self.flat(.white)
            bar.materials = [m]
            guideMaterials.append(m)
            let node = SCNNode(geometry: bar)
            if axis == 0 { node.eulerAngles.z = .pi / 2 } else if axis == 2 { node.eulerAngles.x = .pi / 2 }
            guides.addChildNode(node)
        }
        cube.addChildNode(guides)

        // a white ring that always faces the screen
        let torus = SCNTorus(ringRadius: 0.31, pipeRadius: 0.013)
        torus.ringSegmentCount = 48
        torus.materials = [Self.flat(.white)]
        let hoop = SCNNode(geometry: torus)
        hoop.eulerAngles.x = .pi / 2
        ring.addChildNode(hoop)
        ring.constraints = [SCNBillboardConstraint()]
        cursor.addChildNode(ring)

        // the orb that would go here, see-through and breathing
        for player in 0..<2 {
            let orb = makeOrb(player)
            orb.opacity = 0.55
            orb.isHidden = true
            ghostOrbs.append(orb)
            ghost.addChildNode(orb)
        }
        cursor.addChildNode(ghost)
        cube.addChildNode(cursor)
        breathe()
    }

    private func breathe() {
        ghost.removeAllActions()
        ghost.scale = SCNVector3(0.7, 0.7, 0.7)
        let up = SCNAction.scale(to: 0.82, duration: 0.7), down = SCNAction.scale(to: 0.7, duration: 0.7)
        up.timingMode = .easeInEaseOut
        down.timingMode = .easeInEaseOut
        ghost.runAction(.repeatForever(.sequence([up, down])))
    }

    // MARK: Showing the game

    /// Brings the orbs and the lines of three in step with the game.
    func show(_ game: OrbsGame?, animated: Bool) {
        let cells = game?.cells ?? []
        for (cell, node) in orbs where cell >= cells.count || cells[cell] == 0 {
            node.removeFromParentNode()
            orbs[cell] = nil
        }
        for (cell, mark) in cells.enumerated() where mark != 0 && orbs[cell] == nil {
            let node = makeOrb(Int(mark) - 1)
            node.simdPosition = Self.at(cell)
            cube.addChildNode(node)
            orbs[cell] = node
            if animated {
                node.scale = SCNVector3(0.2, 0.2, 0.2)
                let pop = SCNAction.sequence([.scale(to: 1.25, duration: 0.18), .scale(to: 1, duration: 0.16)])
                node.runAction(pop)
            }
        }
        var wanted: [Int: Int] = [:]
        if let game { for player in 0..<2 { for k in game.lines(of: player) { wanted[k] = player } } }
        for (k, node) in rods where wanted[k] == nil {
            node.removeFromParentNode()
            rods[k] = nil
        }
        for (k, player) in wanted where rods[k] == nil {
            let line = OrbsLines.all[k]
            let a = Self.at(line[0]), b = Self.at(line[2])
            let bar = SCNCylinder(radius: 0.026, height: CGFloat(simd_length(b - a)))
            bar.radialSegmentCount = 12
            bar.materials = [rodMaterials[player]]
            let node = SCNNode(geometry: bar)
            node.simdPosition = (a + b) / 2
            node.simdOrientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(b - a))
            cube.addChildNode(node)
            rods[k] = node
            if animated {
                node.opacity = 0
                node.runAction(.sequence([.wait(duration: 0.15), .fadeIn(duration: 0.35)]))
            }
        }
    }

    /// Puts the cursor at a space. `player` is whose orb would go there; nil hides the ghost orb
    /// (the space is taken, or nobody can place now). `shown` false hides the whole cursor.
    func cursor(at cell: Int, player: Int?, shown: Bool) {
        cursor.isHidden = !shown
        guides.isHidden = !shown
        let p = Self.at(cell)
        cursor.simdPosition = p
        let bars = guides.childNodes
        bars[0].simdPosition = [0, p.y, p.z]
        bars[1].simdPosition = [p.x, 0, p.z]
        bars[2].simdPosition = [p.x, p.y, 0]
        for (i, orb) in ghostOrbs.enumerated() { orb.isHidden = i != player }
        let tint = player.map { Self.colors[$0] } ?? UIColor(white: 0.75, alpha: 1)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        tint.getRed(&r, green: &g, blue: &b, alpha: &a)
        // a dim shade of the player's color, so the lines don't glow like a scored line
        for m in guideMaterials { m.diffuse.contents = UIColor(red: r * 0.42, green: g * 0.42, blue: b * 0.42, alpha: 1) }
    }

    /// While the player holds to place: the ghost orb grows to full size over `seconds`.
    func charge(_ on: Bool, seconds: Double) {
        if on {
            ghost.removeAllActions()
            let grow = SCNAction.scale(to: 1.05, duration: seconds)
            grow.timingMode = .linear
            ghost.runAction(grow)
            for orb in ghostOrbs { orb.runAction(.fadeOpacity(to: 0.95, duration: seconds)) }
        } else {
            for orb in ghostOrbs { orb.removeAllActions(); orb.opacity = 0.55 }
            breathe()
        }
    }
}

/// The 3D view. Touches pass through to SwiftUI, which turns them into spins.
struct OrbsCubeView: UIViewRepresentable {
    let scene: OrbsScene

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene.scene
        view.pointOfView = scene.camera
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}
}
