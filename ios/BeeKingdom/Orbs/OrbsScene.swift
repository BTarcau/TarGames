import SceneKit
import SwiftUI
import simd

// Orbs' cube in 3D: a cube cut into 4 x 4 x 4 small cubes by thin lines, a glowing globe inside
// each filled one, a bright rod through every line of three, and the cursor (the small cube's
// edges lit up, a ghost orb in the player's color and the three rows through it, to show where it
// sits in depth). Everything dims with distance from the eye, so the near side stands out.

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
    private let box = SCNNode()
    private let boxMaterial = OrbsScene.flat(.white, fades: false)
    private let ghost = SCNNode()
    private var ghostOrbs: [SCNNode] = []
    private let guides = SCNNode()
    private var guideMaterials: [SCNMaterial] = []
    private let orbGeometry: [(core: SCNGeometry, halo: SCNGeometry)]
    private let rodMaterials: [SCNMaterial]

    var spin = simd_quatf(angle: 0, axis: [0, 1, 0]) { didSet { cube.simdOrientation = spin } }
    /// 1 shows the whole cube; bigger looks closer (a longer lens, so the dimming with depth stays put).
    var zoom = 1.0 { didSet { camera.camera?.fieldOfView = 34 / zoom } }

    /// Glides back to a spin and zoom.
    func glide(spin: simd_quatf, zoom: Double) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.35
        self.spin = spin
        self.zoom = zoom
        SCNTransaction.commit()
    }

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
        camera.position = SCNVector3(0, 0, Self.eye)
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

    /// How far the eye is from the middle of the cube.
    private static let eye: Float = 12.6

    /// Dims a surface the farther it is from the eye: full strength at the cube's near corner,
    /// nearly dark at its far one. `what` is the part of the color to dim.
    private static func fade(_ what: String = "_output.color.rgb") -> String {
        """
        float orbsFar = clamp((-_surface.position.z - \(eye - 3.0)) / 6.0, 0.0, 1.0);
        \(what) *= 0.07 + 0.93 * pow(1.0 - orbsFar, 1.7);
        """
    }

    private static func flat(_ color: UIColor, fades: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        if fades { m.shaderModifiers = [.fragment: fade()] }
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
        """ + "\n" + fade()]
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
        """ + "\n" + fade("_output.color")]
        sphere.materials = [m]
        return sphere
    }

    private func makeOrb(_ player: Int) -> SCNNode {
        let node = SCNNode(geometry: orbGeometry[player].core)
        node.addChildNode(SCNNode(geometry: orbGeometry[player].halo))
        return node
    }

    /// The cube's lines: the edges of the 64 small cubes the orbs sit inside.
    private static func lattice() -> SCNNode {
        var points: [SCNVector3] = []
        for a in 0...4 { for b in 0...4 {
            let u = Float(a) - 2, v = Float(b) - 2
            points += [SCNVector3(-2, u, v), SCNVector3(2, u, v)]
            points += [SCNVector3(u, -2, v), SCNVector3(u, 2, v)]
            points += [SCNVector3(u, v, -2), SCNVector3(u, v, 2)]
        } }
        let lines = SCNGeometry(sources: [SCNGeometrySource(vertices: points)],
                                elements: [SCNGeometryElement(indices: (0..<Int32(points.count)).map { $0 }, primitiveType: .line)])
        lines.materials = [flat(UIColor(red: 0.56, green: 0.67, blue: 0.88, alpha: 1))]
        return SCNNode(geometry: lines)
    }

    private func buildCursor() {
        // the three rows of small cubes through the cursor
        for axis in 0..<3 {
            let bar = SCNCylinder(radius: 0.012, height: 4)
            bar.radialSegmentCount = 8
            let m = Self.flat(.white)
            bar.materials = [m]
            guideMaterials.append(m)
            let node = SCNNode(geometry: bar)
            if axis == 0 { node.eulerAngles.z = .pi / 2 } else if axis == 2 { node.eulerAngles.x = .pi / 2 }
            guides.addChildNode(node)
        }
        cube.addChildNode(guides)

        // the edges of the small cube the cursor is in, always bright
        let edge = SCNCylinder(radius: 0.016, height: 1)
        edge.radialSegmentCount = 8
        edge.materials = [boxMaterial]
        for axis in 0..<3 { for u in [-0.5, 0.5] as [Float] { for v in [-0.5, 0.5] as [Float] {
            let node = SCNNode(geometry: edge)
            switch axis {
            case 0: node.eulerAngles.z = .pi / 2; node.simdPosition = [0, u, v]
            case 1: node.simdPosition = [u, 0, v]
            default: node.eulerAngles.x = .pi / 2; node.simdPosition = [u, v, 0]
            }
            box.addChildNode(node)
        } } }
        cursor.addChildNode(box)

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
        boxMaterial.diffuse.contents = player == nil ? UIColor(white: 0.85, alpha: 1) : UIColor(red: 0.5 + r * 0.5, green: 0.5 + g * 0.5, blue: 0.5 + b * 0.5, alpha: 1)
        // a dim shade of the player's color, so the rows don't glow like a scored line
        for m in guideMaterials { m.diffuse.contents = UIColor(red: r * 0.5, green: g * 0.5, blue: b * 0.5, alpha: 1) }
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
