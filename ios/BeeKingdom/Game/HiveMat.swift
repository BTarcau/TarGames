import SwiftUI
import BeeKingdomCore

/// Your hive: level, bees at home, Nectar and Pollen, claimed meadows, mission, and growing.
struct HiveMat: View {
    @Bindable var session: GameSession
    let seat: Int
    @Binding var missionShown: Bool

    var body: some View {
        let s = session.shown
        let p = s.players[seat]
        let d = session.describer
        let levels = session.cards.levels
        let home = p.bees.filter { $0 == .home }.count
        let out = p.bees.filter { $0 != .home }
        let points = session.engine.score(p)
        let levelPoints = levels[p.level].points
        let meadowPoints = points - levelPoints
        let beesSpoken = "\(p.bees.count) bees: \(home) at home" + out.map { ", one " + d.spot($0) }.joined()

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                BeeToken(color: session.color(seat), size: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(session.names[seat])'s \(session.hive(seat).name)")
                        .font(.fellCaps(22, .title3))
                        .foregroundStyle(Theme.ink)
                    Text("\(d.levelName(p.level)) · level \(p.level + 1) of \(levels.count) · \(levels[p.level].dice) dice")
                        .font(.fellItalic(15, .subheadline))
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 4)
                // Your points, as big as the nest's on its panel.
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(points)").font(.fellCaps(30, .title)).monospacedDigit().foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(points)))
                    Text("of \(session.cards.target)").font(.fellItalic(13, .caption)).foregroundStyle(Theme.muted)
                }
                .shadow(color: Theme.panel, radius: 3)
                .shadow(color: Theme.panel, radius: 5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.names[seat])'s \(session.hive(seat).name): \(points) of \(session.cards.target) points. \(d.levelName(p.level)), level \(p.level + 1) of \(levels.count), \(levels[p.level].dice) dice")

            // Where the points come from: the hive's stage and the meadows claimed.
            HStack(spacing: 8) {
                pointsPart("\(levelPoints)", "\(d.levelName(p.level)) hive", symbol: "crown")
                pointsPart("\(meadowPoints)", p.claimed.count == 1 ? "1 meadow" : "\(p.claimed.count) meadows", symbol: "seal")
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(levelPoints) points from the \(d.levelName(p.level)) hive, \(meadowPoints) from \(p.claimed.count) meadows claimed. The mission is added at the end.")

            if let line = lastMove {
                // The last thing this hive did, so a move's result is in front of you.
                Label(line.text, systemImage: "sparkles")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    // A glow of paper behind the words, so they read over the hive's painting.
                    .shadow(color: Theme.panel, radius: 2)
                    .shadow(color: Theme.panel, radius: 3)
                    .shadow(color: Theme.panel, radius: 5)
                    .id(line.id)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Bees").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.muted)
                // Each bee and where it is: at home, on a flower, or partway up a claim track.
                HStack(spacing: 4) {
                    ForEach(0..<home, id: \.self) { _ in
                        BeeToken(color: session.color(seat), size: 24)
                    }
                    Text(home == 0 ? "None at home" : "\(home) at home")
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.leading, 4)
                }
                ForEach(Array(out.enumerated()), id: \.offset) { _, spot in
                    HStack(spacing: 6) {
                        BeeToken(color: session.color(seat), size: 20)
                        Text("Out \(d.spot(spot))")
                            .font(.fell(15, .subheadline))
                            .foregroundStyle(Theme.ink)
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(beesSpoken)

            GainRow(resource: .nectar, amount: p.nectar, max: session.cards.maxResource)
            GainRow(resource: .pollen, amount: p.pollen, max: session.cards.maxResource)

            if !p.claimed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Claimed").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.muted)
                    FlowText(items: p.claimed.map { m in
                        let meadow = session.engine.meadow(m)
                        return (meadow.name, meadow.power)
                    })
                }
            }

            missionRow(p)

            if p.level + 1 < levels.count, let cost = session.engine.growCost(seat, s) {
                Text("Next: \(levels[p.level + 1].name), worth \(levels[p.level + 1].points) \(levels[p.level + 1].points == 1 ? "point" : "points") with \(levels[p.level + 1].dice) dice, for \(cost) Nectar or \(cost) Pollen and a Tend the Garden die.")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The hive's painting, faint, down the right side of the card behind everything.
        .background { HiveWatermark(hive: session.hive(seat).id).padding(-14) }
        .paperPanel(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(session.color(seat).opacity(0.55), lineWidth: 1.5))
        .animation(.spring(duration: 0.45, bounce: 0.2), value: p.bees)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: lastMove?.id)
    }

    /// One source of points: "Cell hive +1".
    private func pointsPart(_ points: String, _ what: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.footnote).foregroundStyle(Theme.Card.honeyLine).accessibilityHidden(true)
            Text(what).font(.fell(15, .subheadline)).foregroundStyle(Theme.muted)
            Text("+" + points).font(.fellCaps(20, .headline)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.background.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
    }

    /// The last thing this hive did (not the line that only says its turn began).
    private var lastMove: GameSession.LogLine? {
        session.visibleLog.last { $0.seat == seat && !$0.text.contains("turn (round") && !$0.text.contains("ended the turn") }
    }

    @ViewBuilder
    private func missionRow(_ p: PlayerState) -> some View {
        if let index = p.mission {
            let mission = session.cards.missions[index]
            if session.sharesDevice {
                // Passing one phone: hidden until you tap, so the others don't see it.
                Button {
                    withAnimation { missionShown.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Image(systemName: missionShown ? "eye.slash" : "eye")
                            Text(missionShown ? missionTitle(mission) : "Show my secret mission")
                                .font(.fellCaps(17))
                        }
                        if missionShown {
                            Text(mission.goal).font(.fell(16, .subheadline))
                        }
                    }
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(missionShown ? "Hides it" : "Only you should look")
            } else {
                // Your own phone (online or solo): nobody else sees this screen, so it's always shown.
                VStack(alignment: .leading, spacing: 2) {
                    Text(missionTitle(mission)).font(.fellCaps(17))
                    Text(mission.goal).font(.fell(16, .subheadline))
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func missionTitle(_ mission: Mission) -> String {
        "Your mission: \(mission.name) (\(mission.bonusText(players: session.state.players.count)))"
    }
}

/// The hive's painting as a watermark: faint, on the hive card from top to bottom, strongest on
/// the right and fading slowly across the whole painting to nothing at its left edge.
private struct HiveWatermark: View {
    let hive: String
    @Environment(\.colorScheme) private var scheme

    /// How far each painting is pushed off the card's right edge, as a share of its width, so
    /// its main shape sits clear of the words. Heather and Amber: about a fifth of the skep's
    /// body, or the oak's trunk, is past the edge. Clover: the box just crosses it. Bluebell's
    /// wall fills its painting, so it moves as far as Heather. Rosehip's comb is already clear.
    private static let pastTheEdge: [String: CGFloat] = ["heather": 0.23, "amber": 0.33, "clover": 0.18, "bluebell": 0.23]
    /// How strongly each painting shows on light paper, set by eye: Bluebell's wall is dense, so
    /// it's the lightest; the pale box of Clover and the straw of Heather need the most.
    private static let strength = 0.6
    /// How strongly every painting shows on dark paper.
    private static let dimmed = 0.29
    private static let strengths: [String: Double] = ["bluebell": 0.46, "clover": 0.78, "heather": 0.78]
    /// Bluebell's stone wall is dense all over, so it's shown closer in, on the comb in the gap
    /// between the stones.
    private static let closeUp: [String: (zoom: CGFloat, on: UnitPoint)] = ["bluebell": (1.45, UnitPoint(x: 0.5, y: 0.22))]

    var body: some View {
        if let image = Paintings.image("art/hives/\(hive).jpg") {
            GeometryReader { geo in
                // `width` is the part of the painting the shifts are measured in; the whole square
                // painting is drawn, so the picture carries on to the left of it across the card.
                let width = min(geo.size.width * 0.72, max(geo.size.height, geo.size.width * 0.5))
                let whole = max(width, geo.size.height)
                Group {
                    if scheme == .dark {
                        // On dark paper the painting is laid over dimly, in its own colors. (Multiplying
                        // would vanish into the dark, and turning it into pale lines made a negative:
                        // Clover's white box became a black hole.) It runs off the card on three
                        // sides and fades out on the fourth, so its white paper shows no edge.
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: whole, height: geo.size.height)
                            .scaleEffect(Self.closeUp[hive]?.zoom ?? 1, anchor: Self.closeUp[hive]?.on ?? .center)
                            .clipped()
                            .saturation(0.85)
                            .opacity(Self.dimmed)
                    } else {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: whole, height: geo.size.height)
                            .scaleEffect(Self.closeUp[hive]?.zoom ?? 1, anchor: Self.closeUp[hive]?.on ?? .center)
                            .clipped()
                            .blendMode(.multiply)
                            .opacity(Self.strengths[hive] ?? Self.strength)
                    }
                }
                // A slow fade across the whole painting: nothing at its left edge, full by its right.
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.92)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .offset(x: width * (Self.pastTheEdge[hive] ?? 0) + (whole - width) / 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Nectar or Pollen on the hive card. When the amount changes, the gain or loss floats up beside
/// it and the row swells for a moment, so a move's result is seen where it lands.
private struct GainRow: View {
    let resource: Resource
    let amount: Int
    let max: Int
    @State private var change = 0
    @State private var showing = false
    @State private var tick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            ResourceTrack(resource: resource, amount: amount, max: max)
                .scaleEffect(showing && !reduceMotion ? 1.06 : 1, anchor: .leading)
            if showing {
                Text("\(change > 0 ? "+" : "−")\(abs(change))")
                    .font(.fellCaps(20, .headline))
                    .foregroundStyle(change > 0 ? Theme.Card.buzz : Theme.Card.pollenBottom)
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .onChange(of: amount) { old, new in
            change = new - old
            tick += 1
            let mine = tick
            withAnimation(.spring(duration: 0.4, bounce: 0.35)) { showing = true }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.2))
                if mine == tick { withAnimation(.easeOut(duration: 0.4)) { showing = false } }
            }
        }
    }
}

/// Short names with their power, one per line.
private struct FlowText: View {
    let items: [(String, String?)]
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "seal.fill").font(.caption2).foregroundStyle(Theme.Card.honeyLine).accessibilityHidden(true)
                    Text(item.0).font(.fell(16)).foregroundStyle(Theme.ink)
                    if let power = item.1 {
                        Text(power).font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }
}

// MARK: - Reroll and Honey Press

/// Pick unused dice to roll again.
struct RerollSheet: View {
    @Bindable var session: GameSession
    let seat: Int
    let onDone: () -> Void
    @State private var picked: Set<Int> = []
    /// The faces as they were when Roll was tapped: the sheet keeps showing them while it slides
    /// away, so the new roll isn't seen until the dice are thrown.
    @State private var before: [Face]?

    var body: some View {
        let s = session.state
        let unused = s.dice.indices.filter { !s.dice[$0].used }
        let faces = before ?? s.dice.map(\.face)
        let action = Action.reroll(picked.sorted())
        let legal = !picked.isEmpty && session.engine.isLegal(action, in: s, for: seat)
        let cost = legal ? session.preview(action, by: seat).map { s.players[seat].nectar - $0.players[seat].nectar } : nil
        VStack(alignment: .leading, spacing: 14) {
            Text("Reroll").font(.fellCaps(26, .title2)).foregroundStyle(Theme.ink)
            Text("Tap the dice to roll again.").font(.fell(17)).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                ForEach(unused, id: \.self) { i in
                    Button {
                        if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
                    } label: {
                        DieView(face: faces[i], size: 52, highlighted: picked.contains(i))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Die: \(session.describer.faceName(faces[i]))")
                    .accessibilityAddTraits(picked.contains(i) ? .isSelected : [])
                }
            }
            HStack {
                Button("All") { picked = Set(unused) }.buttonStyle(PaperButtonStyle(kind: .quiet))
                Spacer()
                Button("Cancel", action: onDone).buttonStyle(PaperButtonStyle(kind: .outline))
                Button {
                    before = s.dice.map(\.face)
                    session.apply(action, by: seat)
                    onDone()
                } label: {
                    Text(cost.map { $0 > 0 ? "Roll · \($0) Nectar" : "Roll · free" } ?? "Roll")
                }
                .buttonStyle(PaperButtonStyle(kind: .primary))
                .disabled(!legal)
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// The Honey Press: two dice in, a third set to any face.
struct PressSheet: View {
    @Bindable var session: GameSession
    let seat: Int
    let onDone: () -> Void
    @State private var spend: [Int] = []
    @State private var target: Int?
    @State private var face: Face?

    var body: some View {
        let s = session.state
        let d = session.describer
        let unused = s.dice.indices.filter { !s.dice[$0].used }
        let action = target.flatMap { t in face.map { Action.press(spend: spend, die: t, face: $0) } }
        let legal = action.map { session.engine.isLegal($0, in: s, for: seat) } ?? false
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Honey Press").font(.fellCaps(26, .title2)).foregroundStyle(Theme.ink)
                Text("Once a turn: put two dice in the press to turn a third to any face.")
                    .font(.fell(17)).foregroundStyle(Theme.muted)

                Text("1. Two dice to put in").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                diceRow(unused, selected: Set(spend)) { i in
                    if let k = spend.firstIndex(of: i) { spend.remove(at: k) }
                    else if spend.count < 2 { spend.append(i) }
                    if target == i { target = nil }
                }

                Text("2. The die to turn").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                diceRow(unused.filter { !spend.contains($0) }, selected: target.map { [$0] } ?? []) { i in target = i }

                Text("3. Its new face").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], spacing: 8) {
                    ForEach(Face.allCases, id: \.self) { f in
                        Button { face = f } label: {
                            VStack(spacing: 4) {
                                DieView(face: f, size: 44, highlighted: face == f)
                                Text(d.faceName(f)).font(.fell(14, .footnote)).foregroundStyle(Theme.ink)
                            }
                            .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(target.map { s.dice[$0].face == f } ?? false)
                        .accessibilityLabel(d.faceName(f))
                        .accessibilityAddTraits(face == f ? .isSelected : [])
                    }
                }

                HStack {
                    Spacer()
                    Button("Cancel", action: onDone).buttonStyle(PaperButtonStyle(kind: .outline))
                    Button("Press") {
                        if let action { session.apply(action, by: seat) }
                        onDone()
                    }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                    .disabled(!legal)
                }
            }
            .padding(20)
        }
    }

    private func diceRow(_ dice: [Int], selected: Set<Int>, tap: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(dice, id: \.self) { i in
                Button { tap(i) } label: {
                    DieView(face: session.state.dice[i].face, size: 48, highlighted: selected.contains(i))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Die: \(session.describer.faceName(session.state.dice[i].face))")
                .accessibilityAddTraits(selected.contains(i) ? .isSelected : [])
            }
        }
    }
}

// MARK: - The log

struct LogSheet: View {
    let session: GameSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(session.visibleLog.reversed()) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(session.color(line.seat)).frame(width: 9, height: 9).accessibilityHidden(true)
                    Text(line.text).font(.fell(16)).foregroundStyle(Theme.ink)
                }
                .listRowBackground(Theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("What happened")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
