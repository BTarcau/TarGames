import SwiftUI

// Orbs: tic-tac-toe in a 4 x 4 x 4 cube, with glowing red and blue orbs. Rules: OrbsEngine.swift.
// The cube is on top. Under it, the left pad spins the cube and the right pad moves the cursor
// (a swipe, read against the cube as it's turned now) and places an orb (rest a finger on it).

struct OrbsRoot: View {
    @State private var model = OrbsModel()
    @State private var asking = false
    @State private var lastSpin = CGSize.zero
    /// The zoom when the pinch began; nil when no pinch is on.
    @State private var pinchFrom: Double?

    private static let page = Color(uiColor: OrbsScene.backdrop)

    var body: some View {
        GeometryReader { box in
            if model.game == nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        TGHeader("Orbs")
                        OrbsSetup(model: model)
                    }
                    .frame(width: min(TGPad.isPad ? 640 : 520, box.size.width - 32))
                    .tgPadText()
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if box.size.width > box.size.height * 1.15 {
                // on its side (an iPad, the Mac): the cube as tall as the screen, the rest beside it
                let side = min(460, max(300, box.size.width * 0.36))
                HStack(spacing: 20) {
                    cube.frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        OrbsScores(model: model)
                        Spacer(minLength: 0)
                        pads.frame(height: min(300, box.size.height * 0.45))
                    }
                    .frame(width: side)
                    .tgPadText()
                }
                .padding(12)
            } else {
                VStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 10) {
                        header
                        OrbsScores(model: model)
                    }
                    .padding(.horizontal, 16)
                    cube
                        .frame(maxWidth: .infinity)
                        .frame(height: max(220, min(box.size.width, box.size.height - 400)))
                    pads
                        .frame(maxWidth: 560, maxHeight: 340)
                        .padding(.horizontal, 12)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .padding(.bottom, 8)
            }
        }
        .background(Self.page.ignoresSafeArea())
        // dark whatever the phone's setting: the orbs are lights in the dark
        .environment(\.colorScheme, .dark)
        .confirmationDialog("Leave this game?", isPresented: $asking, titleVisibility: .visible) {
            Button("New game", role: .destructive) { model.leave() }
            Button("Keep playing", role: .cancel) {}
        }
    }

    private var header: some View {
        TGHeader("Orbs") {
            Button { if model.isOver { model.leave() } else { asking = true } } label: {
                Text("New game")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(TGTheme.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// The cube. A finger on it spins it too; two fingers pinch it closer or farther.
    private var cube: some View {
        OrbsCubeView(scene: model.scene)
            .accessibilityElement()
            .accessibilityLabel("The cube")
            .accessibilityValue(summary)
            .contentShape(Rectangle())
            .gesture(spinGesture)
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { pinch in
                        if pinchFrom == nil { pinchFrom = model.zoom }
                        model.zoom(to: (pinchFrom ?? 1) * pinch.magnification)
                    }
                    .onEnded { _ in pinchFrom = nil }
            )
            .overlay(alignment: .topTrailing) {
                if model.viewMoved {
                    Button { model.resetView() } label: {
                        Label("Reset view", systemImage: "arrow.counterclockwise")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(TGTheme.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Color.white.opacity(0.10), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 12)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: model.viewMoved)
    }

    private var spinGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { drag in
                // while two fingers pinch, the cube doesn't also spin
                if pinchFrom == nil {
                    model.spin(by: CGSize(width: drag.translation.width - lastSpin.width, height: drag.translation.height - lastSpin.height))
                }
                lastSpin = drag.translation
            }
            .onEnded { _ in lastSpin = .zero }
    }

    private var summary: String {
        guard let game = model.game else { return "" }
        return "\(game.filled) of 64 spaces filled. \(model.name(0)) \(game.score(0)), \(model.name(1)) \(game.score(1))."
    }

    private var pads: some View {
        HStack(spacing: 10) {
            OrbsPad {
                VStack(spacing: 8) {
                    Image(systemName: "rotate.3d").font(.system(size: 34, weight: .light))
                    Text("Swipe to spin").font(.footnote)
                }
                .foregroundStyle(TGTheme.muted)
            }
            .gesture(spinGesture)
            .accessibilityElement()
            .accessibilityLabel("Spin the cube")
            .accessibilityHint("Swipe here to turn the cube")

            if model.isOver {
                OrbsResult(model: model)
            } else {
                OrbsMovePad(model: model)
            }
        }
    }
}

/// A pad's frame: a soft panel a finger can work in.
private struct OrbsPad<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
            .overlay { content.allowsHitTesting(false) }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// The right pad: swipe to move the cursor, rest a finger to place the orb.
private struct OrbsMovePad: View {
    var model: OrbsModel
    /// Where the finger was when the cursor last stepped; nil until the touch turns into a swipe.
    @State private var from: CGPoint?
    @State private var down = false

    private var tint: Color { Color(uiColor: OrbsScene.colors[model.game?.turn ?? 0]) }

    var body: some View {
        OrbsPad {
            ZStack {
                compass
                VStack {
                    Spacer()
                    Text(prompt)
                        .font(.footnote)
                        .foregroundStyle(TGTheme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 10)
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !down {
                        down = true
                        model.beginHold()
                    }
                    if let last = from {
                        let move = CGVector(dx: drag.location.x - last.x, dy: drag.location.y - last.y)
                        if (move.dx * move.dx + move.dy * move.dy).squareRoot() >= 34 {
                            model.swipe(move)
                            from = drag.location
                        }
                    } else if abs(drag.translation.width) + abs(drag.translation.height) > 14 {
                        // the finger is moving: a swipe, not a hold
                        model.cancelHold()
                        from = drag.startLocation
                    }
                }
                .onEnded { drag in
                    model.cancelHold()
                    // a quick flick ends before it has gone a full step: it still counts as one
                    let last = from ?? drag.startLocation
                    let move = CGVector(dx: drag.location.x - last.x, dy: drag.location.y - last.y)
                    if (move.dx * move.dx + move.dy * move.dy).squareRoot() >= 16 { model.swipe(move) }
                    down = false
                    from = nil
                }
        )
        .accessibilityElement()
        .accessibilityLabel("Move and place")
        .accessibilityHint("Swipe to move the cursor. Rest a finger for two seconds to place your orb.")
    }

    private var prompt: String {
        if model.thinking { return "The computer is choosing" }
        if !model.canPlace { return "Taken. Swipe to move" }
        return model.charging ? "Keep holding" : "Swipe to move, hold to place"
    }

    /// The ways the cursor can go, drawn as the cube lies now, round an orb that fills as you hold.
    private var compass: some View {
        GeometryReader { box in
            let mid = CGPoint(x: box.size.width / 2, y: box.size.height / 2 - 10)
            let reach = min(box.size.width, box.size.height - 30) / 2 - 8
            ZStack {
                Canvas { context, _ in
                    for arrow in model.arrows {
                        let far = 30 + (reach - 30) * arrow.flat
                        let a = CGPoint(x: mid.x + arrow.way.dx * 32, y: mid.y + arrow.way.dy * 32)
                        let b = CGPoint(x: mid.x + arrow.way.dx * far, y: mid.y + arrow.way.dy * far)
                        var path = Path()
                        path.move(to: a)
                        path.addLine(to: b)
                        // the arrowhead
                        let back = CGVector(dx: -arrow.way.dx * 9, dy: -arrow.way.dy * 9)
                        let across = CGVector(dx: -arrow.way.dy * 6, dy: arrow.way.dx * 6)
                        path.move(to: CGPoint(x: b.x + back.dx + across.dx, y: b.y + back.dy + across.dy))
                        path.addLine(to: b)
                        path.addLine(to: CGPoint(x: b.x + back.dx - across.dx, y: b.y + back.dy - across.dy))
                        context.stroke(path, with: .color(.white.opacity(0.25 + 0.3 * arrow.flat)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                }
                if model.canPlace {
                    Circle()
                        .fill(RadialGradient(colors: [tint.opacity(0.95), tint.opacity(0.25)], center: .center, startRadius: 0, endRadius: 20))
                        .frame(width: 34, height: 34)
                        .scaleEffect(model.charging ? 1.25 : 0.8)
                        .animation(model.charging ? .linear(duration: OrbsModel.holdSeconds) : .easeOut(duration: 0.15), value: model.charging)
                        .position(mid)
                    Circle()
                        .trim(from: 0, to: model.charging ? 1 : 0)
                        .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 52, height: 52)
                        .animation(model.charging ? .linear(duration: OrbsModel.holdSeconds) : .easeOut(duration: 0.15), value: model.charging)
                        .position(mid)
                }
            }
        }
    }
}

/// The two scores, the player to move lit up.
private struct OrbsScores: View {
    var model: OrbsModel

    var body: some View {
        HStack(spacing: 10) {
            chip(0)
            chip(1)
        }
    }

    private func chip(_ player: Int) -> some View {
        let color = Color(uiColor: OrbsScene.colors[player])
        let game = model.game
        let turn = game.map { !$0.isOver && $0.turn == player } ?? false
        let score = game?.score(player) ?? 0
        return HStack(spacing: 8) {
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.9), color], center: .center, startRadius: 0, endRadius: 9))
                .frame(width: 18, height: 18)
                .shadow(color: color.opacity(0.9), radius: turn ? 7 : 2)
            Text(model.name(player)).font(.subheadline.weight(.medium)).foregroundStyle(TGTheme.ink).lineLimit(1)
            Spacer(minLength: 4)
            if let flash = model.flash, flash.player == player {
                Text("+\(flash.points)").font(.subheadline.weight(.bold)).foregroundStyle(color).transition(.opacity)
            }
            Text("\(score)").font(TGFont.display(.title3)).monospacedDigit().foregroundStyle(TGTheme.ink)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color.white.opacity(turn ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(turn ? color : Color.white.opacity(0.1), lineWidth: turn ? 2 : 1))
        .animation(.easeOut(duration: 0.2), value: model.flash?.points)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name(player)), \(score) points\(turn ? ", to move" : "")")
    }
}

/// When the cube is full: who won, and another game.
private struct OrbsResult: View {
    var model: OrbsModel

    var body: some View {
        let winner = model.game?.winner
        VStack(spacing: 12) {
            Text(title(winner))
                .font(TGFont.display(.title3))
                .foregroundStyle(winner.map { Color(uiColor: OrbsScene.colors[$0]) } ?? TGTheme.ink)
                .multilineTextAlignment(.center)
            Text("\(model.game?.score(0) ?? 0) to \(model.game?.score(1) ?? 0)")
                .font(.subheadline).monospacedDigit().foregroundStyle(TGTheme.muted)
            Button { model.start() } label: {
                Text("Play again")
                    .font(.headline)
                    .foregroundStyle(TGTheme.onAccent)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(TGTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }

    private func title(_ winner: Int?) -> String {
        guard let winner else { return "A tie" }
        let name = model.name(winner)
        return name == "You" ? "You win" : "\(name) wins"
    }
}

/// The New game screen: the rules in a few lines, and who to play.
private struct OrbsSetup: View {
    @Bindable var model: OrbsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TGPanel("How to play") {
                VStack(alignment: .leading, spacing: 8) {
                    line("Take turns putting a glowing orb in any empty space of the cube.")
                    line("Three of yours side by side in a straight line is a point: along the cube, across a layer, or slanting through the middle. Four in a row is two points.")
                    line("When all 64 spaces are full, the most points wins.")
                    line("Swipe the cube or the left pad to spin it, and pinch the cube to zoom. Swipe the right pad to move the cursor, the way the cube is turned on your screen. Rest a finger on the right pad for two seconds to place your orb.")
                }
            }
            TGSeg(options: [(true, "Play the computer"), (false, "Two players")], selection: $model.computer)
            Button { model.start() } label: {
                Text("Start")
                    .font(.headline)
                    .foregroundStyle(TGTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(TGTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(TGTheme.ink).fixedSize(horizontal: false, vertical: true)
    }
}
