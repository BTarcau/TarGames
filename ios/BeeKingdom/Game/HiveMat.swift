import SwiftUI
import BeeKingdomCore

/// Your hive: level, bees at home, Nectar and Pollen, claimed meadows, mission, and growing.
struct HiveMat: View {
    @Bindable var session: GameSession
    let seat: Int
    @Binding var missionShown: Bool
    /// Opens a meadow big, from the row of a bee out on it.
    var onMeadow: ((Int) -> Void)? = nil
    /// Opens this hive's watch, in a watch game where it can be changed from here.
    var onWatch: (() -> Void)? = nil
    /// iPad: a bigger card with bigger, darker words, so the hive's painting has room to show.
    var large = false
    /// The last thing this hive did. The iPad has the log beside it, so it isn't said twice there.
    var showsLastMove = true
    /// The store the die in hand gathers into (Sip Nectar or Dust Pollen): it glows, so how much
    /// is already there, and how much room is left, is seen before the die is used.
    var gathering: Resource? = nil
    static let storesID = "hive-stores"

    /// A font size, bigger on the iPad's card.
    private func z(_ size: CGFloat) -> CGFloat { large ? (size * 1.2).rounded() : size }
    /// The quieter words: darker on the iPad's card, where they sit over the painting.
    private var soft: Color { large ? Theme.ink.opacity(0.82) : Theme.muted }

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

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BeeToken(color: session.color(seat), size: large ? 44 : 34)
                VStack(alignment: .leading, spacing: 0) {
                    // The name on a line of its own, smaller rather than broken inside a word.
                    Text("\(session.names[seat])'s")
                        .font(.fellCaps(z(22), .title3))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(session.hive(seat).name)
                        .font(.fellCaps(z(22), .title3))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(d.stage(seat: seat, full: true))
                        .font(.fellItalic(z(15), .subheadline))
                        .foregroundStyle(soft)
                }
                Spacer(minLength: 4)
                // Your points, as big as the nest's on its panel.
                VStack(alignment: .trailing, spacing: 0) {
                    CountingNumber(value: points, anchor: .trailing).font(.fellCaps(z(30), .title)).foregroundStyle(Theme.ink)
                    Text(large ? "of \(session.cards.target) points" : "of \(session.cards.target)").font(.fellItalic(z(13), .caption)).foregroundStyle(soft)
                }
                .shadow(color: Theme.panel, radius: 3)
                .shadow(color: Theme.panel, radius: 5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(session.names[seat])'s \(session.hive(seat).name): \(points) of \(session.cards.target) points. \(d.stage(seat: seat, full: true)), \(levels[p.level].dice) dice")

            // Where the points come from: the hive's stage and the meadows claimed.
            HStack(spacing: 8) {
                pointsPart("\(levelPoints)", "Hive", symbol: "crown")
                pointsPart("\(meadowPoints)", p.claimed.count == 1 ? "1 meadow" : "\(p.claimed.count) meadows", symbol: "seal")
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(levelPoints) points from the hive, \(meadowPoints) from \(p.claimed.count) meadows claimed. The mission is added at the end.")

            if showsLastMove, let line = lastMove {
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

            VStack(alignment: .leading, spacing: 2) {
                // Each bee and where it is: at home, on a flower, or partway up a claim track.
                HStack(spacing: 4) {
                    Text("Bees").font(.fellCaps(z(16), .subheadline)).foregroundStyle(soft).padding(.trailing, 4)
                    ForEach(0..<home, id: \.self) { _ in
                        BeeToken(color: session.color(seat), size: large ? 26 : 22)
                    }
                    Text(home == 0 ? "none at home" : "\(home) at home")
                        .font(.fell(z(15), .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.leading, 2)
                }
                .frame(minHeight: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(beesSpoken)
                ForEach(Array(out.enumerated()), id: \.offset) { _, spot in
                    beeRow(spot)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }

            // Side by side when they fit, else one above the other.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 34) { stores(p) }
                VStack(alignment: .leading, spacing: 6) { stores(p) }
            }
            // For the iPad's hive panel to scroll to, when a die in hand gathers into them.
            .id(HiveMat.storesID)

            if s.usesWatches { watchRow(s) }

            if !p.claimed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Claimed").font(.fellCaps(z(16), .subheadline)).foregroundStyle(soft)
                    FlowText(items: p.claimed.map { m in
                        let meadow = session.engine.meadow(m)
                        return (meadow.name, meadow.power)
                    }, large: large)
                }
            }

            missionRow(p)

            if p.level + 1 < levels.count, let cost = session.engine.growCost(seat, s) {
                Text("Next: \(levels[p.level + 1].name), worth \(levels[p.level + 1].points) \(levels[p.level + 1].points == 1 ? "point" : "points") with \(levels[p.level + 1].dice) dice, for \(cost) Nectar or \(cost) Pollen and a Tend the Garden die.")
                    .font(.fellItalic(z(15), .subheadline))
                    .foregroundStyle(soft)
            }
        }
        // iPad: a paper glow behind every word, so the words read over the painting at full strength.
        .modifier(PaperGlow(on: large))
        .frame(maxWidth: .infinity, minHeight: large ? 470 : nil, alignment: .topLeading)
        // The hive's painting, faint, down the right side of the card behind everything.
        .background { HiveWatermark(hive: session.hive(seat).id, large: large).padding(large ? -18 : -14) }
        .paperPanel(padding: large ? 18 : 14)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(session.color(seat).opacity(0.55), lineWidth: 1.5))
        .animation(.spring(duration: 0.45 * Pace.slow, bounce: 0.2), value: p.bees)
        .animation(.spring(duration: 0.45 * Pace.slow, bounce: 0.2), value: lastMove?.id)
    }

    @ViewBuilder
    private func stores(_ p: PlayerState) -> some View {
        GainRow(resource: .nectar, amount: p.nectar, max: session.cards.maxResource, large: large, glows: gathering == .nectar)
        GainRow(resource: .pollen, amount: p.pollen, max: session.cards.maxResource, large: large, glows: gathering == .pollen)
    }

    /// A bee out on a meadow: the meadow's Nectar drop or Pollen grain (it gathers there, on the
    /// flower or the track), the track's sign and climbs for a bee on a track. Tapping it opens
    /// the meadow big.
    @ViewBuilder
    private func beeRow(_ spot: Spot) -> some View {
        let d = session.describer
        let m = spot.meadow
        let meadow = m.map { session.engine.meadow($0) }
        let row = HStack(spacing: 6) {
            BeeToken(color: session.color(seat), size: 20)
            if let meadow {
                ResourceIcon(resource: meadow.res, size: 14)
                if case .track = spot { TrackIcon(isDance: meadow.track == .waggleDance, size: 18).accessibilityHidden(true) }
            }
            Text("Out \(d.spot(spot))")
                .font(.fell(z(15), .subheadline))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if onMeadow != nil, m != nil {
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
        let spoken = "Bee \(d.spot(spot))" + (meadow.map { ", \(d.resourceName($0.res)) meadow" } ?? "")
        if let m, let onMeadow {
            Button { onMeadow(m) } label: { row }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityHint("Shows the card")
                .accessibilityAddTraits(.isButton)
        } else {
            row
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    /// The hive's watches, in a watch game: what they're set to, and a tap to change them.
    @ViewBuilder
    private func watchRow(_ s: GameState) -> some View {
        let d = session.describer
        // Another player's watches are secret: no row, or at one table only a way in to set them.
        let secret = !session.showsWatches(of: seat)
        let list = secret ? [] : s.watches(of: seat)
        let w: String? = list.isEmpty ? nil : list.map { d.watchText($0, seat: seat) }.joined(separator: " · ")
        let row = HStack(spacing: 6) {
            Image(systemName: secret ? "eye.trianglebadge.exclamationmark" : w == nil ? "eye.slash" : "eye").accessibilityHidden(true)
            Text(secret ? "Watches kept secret · tap to see or set them"
                 : w.map { (list.count == 1 ? "Watch: " : "\(list.count) watches: ") + $0 } ?? (onWatch != nil ? "No watch · tap to set one" : "No watch"))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if onWatch != nil { Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true) }
        }
        .font(.fellItalic(z(15), .subheadline))
        .foregroundStyle(w == nil ? soft : Theme.ink)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        let spoken = secret ? "Watches kept secret" : w.map { "Watching \($0)" } ?? "No watch set"
        if secret && onWatch == nil {
            EmptyView()
        } else if let onWatch {
            Button(action: onWatch) { row }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
                .accessibilityHint("Sets this hive's watches")
                .accessibilityAddTraits(.isButton)
        } else {
            row.accessibilityElement(children: .ignore).accessibilityLabel(spoken)
        }
    }

    /// One source of points: "Hive +1".
    private func pointsPart(_ points: String, _ what: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.footnote).foregroundStyle(Theme.Card.honeyLine).accessibilityHidden(true)
            Text(what).font(.fell(z(15), .subheadline)).foregroundStyle(soft)
            Text("+" + points).font(.fellCaps(z(20), .headline)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.background.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
    }

    /// The last thing this hive did (not a line that only says its turn began, ended or was skipped).
    private var lastMove: GameSession.LogLine? {
        session.visibleLog.last { $0.seat == seat && $0.skipped != true && !$0.text.contains("turn (round") && !$0.text.contains("ended the turn") }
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
                                .font(.fellCaps(z(17)))
                        }
                        if missionShown {
                            Text(mission.goal).font(.fell(z(16), .subheadline))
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
                    Text(missionTitle(mission)).font(.fellCaps(z(17)))
                    Text(mission.goal).font(.fell(z(16), .subheadline))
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

/// A glow of paper behind the words, so they read over the hive's painting.
private struct PaperGlow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content
                .shadow(color: Theme.panel, radius: 1.5)
                .shadow(color: Theme.panel, radius: 3)
                .shadow(color: Theme.panel.opacity(0.8), radius: 6)
        } else {
            content
        }
    }
}

/// The hive's painting as a watermark: faint, on the hive card from top to bottom, strongest on
/// the right and fading slowly across the whole painting to nothing at its left edge.
private struct HiveWatermark: View {
    let hive: String
    /// The iPad's card. (Any card taller than it is wide, the iPad's or one grown long in a game,
    /// has its painting sized by its width, as on a near-square card, at its top: so the same
    /// part of it always meets the right edge.)
    var large = false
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
                let tall = geo.size.height > geo.size.width
                let height = tall ? geo.size.width : geo.size.height
                let width = min(geo.size.width * 0.72, max(height, geo.size.width * 0.5))
                let whole = max(width, height)
                Group {
                    if scheme == .dark {
                        // On dark paper the painting is laid over dimly, in its own colors. (Multiplying
                        // would vanish into the dark, and turning it into pale lines made a negative:
                        // Clover's white box became a black hole.) It runs off the card on three
                        // sides and fades out on the fourth, so its white paper shows no edge.
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: whole, height: height)
                            .scaleEffect(Self.closeUp[hive]?.zoom ?? 1, anchor: Self.closeUp[hive]?.on ?? .center)
                            .clipped()
                            .saturation(0.85)
                            .opacity(Self.dimmed)
                    } else {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: whole, height: height)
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
                // On the iPad's tall card it fades out downward too, so it has no bottom edge.
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: tall ? 0.7 : 1),
                                           .init(color: tall ? .clear : .black, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .offset(x: width * (Self.pastTheEdge[hive] ?? 0) + (whole - width) / 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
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
    var large = false
    /// Pulses with a soft glow while a die that gathers into it is in hand.
    var glows = false
    @State private var change = 0
    @State private var showing = false
    @State private var tick = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(resource == .nectar ? "Nectar" : "Pollen")
                .font(.fellCaps(large ? 19 : 16, .subheadline))
                .foregroundStyle(large ? Theme.ink.opacity(0.82) : Theme.muted)
                .accessibilityHidden(true)
            ResourceTrack(resource: resource, amount: amount, max: max)
                .scaleEffect(showing && !reduceMotion ? 1.06 : 1, anchor: .leading)
                .modifier(StoreGlow(on: glows, color: resource == .nectar ? Theme.Card.nectarTop : Theme.Card.pollenTop))
        }
        // The gain floats just past the row's end, so the row keeps its width (and Nectar and
        // Pollen stay side by side) while it shows.
        .overlay(alignment: .trailing) {
            // A zero-width post at the row's end; the gain hangs off its right side, clear of
            // the count while the row swells.
            Color.clear.frame(width: 0).overlay(alignment: .leading) {
                if showing {
                    Text("\(change > 0 ? "+" : "−")\(abs(change))")
                        .font(.fellCaps(20, .headline))
                        .foregroundStyle(change > 0 ? Theme.Card.buzz : Theme.Card.pollenBottom)
                        .fixedSize()
                        .padding(.leading, 26)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                        .accessibilityHidden(true)
                }
            }
        }
        .onChange(of: amount) { old, new in
            change = new - old
            tick += 1
            let mine = tick
            withAnimation(.spring(duration: 0.4 * Pace.slow, bounce: 0.35)) { showing = true }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.2 * Pace.slow))
                if mine == tick { withAnimation(.easeOut(duration: 0.4)) { showing = false } }
            }
        }
    }
}

/// A soft glow that swells and fades, over and over, while `on`. Held steady with Reduce Motion.
private struct StoreGlow: ViewModifier {
    let on: Bool
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func band(_ strength: Double) -> some View {
        Capsule().fill(color.opacity(strength)).padding(.horizontal, -8).padding(.vertical, -4)
    }

    func body(content: Content) -> some View {
        if !on {
            content
        } else if reduceMotion {
            content.background(band(0.3))
        } else {
            content.phaseAnimator([false, true]) { view, bright in
                view
                    .background(band(bright ? 0.42 : 0.1).shadow(color: color.opacity(bright ? 0.8 : 0), radius: bright ? 10 : 0))
                    .scaleEffect(bright ? 1.05 : 1, anchor: .leading)
            } animation: { _ in .easeInOut(duration: 0.75) }
        }
    }
}

/// Short names with their power, one per line.
private struct FlowText: View {
    let items: [(String, String?)]
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "seal.fill").font(.caption2).foregroundStyle(Theme.Card.honeyLine).accessibilityHidden(true)
                    Text(item.0).font(.fell(large ? 19 : 16)).foregroundStyle(Theme.ink)
                    if let power = item.1 {
                        Text(power).font(.fellItalic(large ? 17 : 14, .footnote)).foregroundStyle(large ? Theme.ink.opacity(0.82) : Theme.muted)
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
    /// iPad: bigger words and dice, and the sheet only as tall as what's in it.
    var big = false
    let onDone: () -> Void
    @State private var picked: Set<Int> = []
    /// The faces as they were when Reroll was tapped: the sheet keeps showing them while it slides
    /// away, so the new roll isn't seen until the dice are thrown.
    @State private var before: [Face]?

    var body: some View {
        let s = session.state
        let unused = s.dice.indices.filter { !s.dice[$0].used }
        let faces = before ?? s.dice.map(\.face)
        // With no die picked the button rolls them all: one tap for the usual case. A lone die
        // needs no picking at all.
        let rolling = picked.isEmpty ? unused : picked.sorted()
        let all = rolling.count == unused.count
        let action = Action.reroll(rolling)
        let legal = !rolling.isEmpty && session.engine.isLegal(action, in: s, for: seat)
        let price = session.engine.rerollPrice(s)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Reroll").font(.fellCaps(big ? 36 : 26, .title2)).foregroundStyle(Theme.ink)
                    Text(price == 0 ? "Your first reroll this turn is free." : "This reroll costs \(price) Nectar.")
                        .font(.fell(big ? 22 : 17)).foregroundStyle(big ? Theme.ink.opacity(0.8) : Theme.muted)
                }
                Spacer(minLength: 8)
                CloseButton(hint: "Keeps the dice as they are", action: onDone)
                    .padding(.top, -8)
                    .padding(.trailing, -10)
            }
            HoldingsStrip(player: s.players[seat], session: session, size: big ? 21 : 15)
            HStack(spacing: big ? 12 : 8) {
                ForEach(unused, id: \.self) { i in
                    Button {
                        if picked.contains(i) { picked.remove(i) } else { picked.insert(i) }
                    } label: {
                        DieView(face: faces[i], size: big ? 76 : 52, highlighted: picked.contains(i) || unused.count == 1)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Die: \(session.describer.faceName(faces[i]))")
                    .accessibilityAddTraits(picked.contains(i) || unused.count == 1 ? .isSelected : [])
                    .allowsHitTesting(unused.count > 1)
                }
                Spacer(minLength: 0)
            }
            if unused.count > 1 {
                Text(picked.isEmpty ? "Tap dice to roll only those." : "Rolling the \(session.describer.count(picked.count, "die", "dice")) picked.")
                    .font(.fellItalic(big ? 20 : 16))
                    .foregroundStyle(Theme.muted)
            }
            if !big { Spacer(minLength: 0) }
            if legal {
                Button {
                    before = s.dice.map(\.face)
                    session.apply(action, by: seat)
                    onDone()
                } label: {
                    let what = unused.count == 1 ? "Reroll" : all ? "Roll all" : "Roll \(picked.count)"
                    Text(price > 0 ? "\(what) · \(price) Nectar" : "\(what) · free").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary, fontSize: big ? 24 : 18))
                .padding(.top, big ? 8 : 0)
                .transition(.opacity)
            }
        }
        .padding(big ? 28 : 20)
        .frame(maxHeight: big ? nil : .infinity, alignment: .top)
    }
}

/// The Honey Press: two dice in, a third set to any face. Step by step, each step showing once the
/// one before is done, and only what leads somewhere: a die is offered to turn only if some new
/// face would give it a move now, and only those faces are offered.
struct PressSheet: View {
    @Bindable var session: GameSession
    let seat: Int
    let onDone: () -> Void
    @State private var spend: [Int] = []
    @State private var target: Int?
    @State private var face: Face?

    /// A face die `t` could be turned to, and what it would do then, in a few words.
    private struct Option: Hashable {
        let face: Face
        let note: String
    }

    var body: some View {
        let s = session.state
        let d = session.describer
        let unused = s.dice.indices.filter { !s.dice[$0].used }
        let ready = spend.count == 2
        // Worked out once the two dice are in: which dice could be turned, and to what.
        let options: [Int: [Option]] = ready ? Dictionary(uniqueKeysWithValues: unused.filter { !spend.contains($0) }.map { ($0, faces(for: $0)) }) : [:]
        let targets = unused.filter { !spend.contains($0) && !(options[$0] ?? []).isEmpty }
        let action = target.flatMap { t in face.map { Action.press(spend: spend, die: t, face: $0) } }
        let legal = action.map { session.engine.isLegal($0, in: s, for: seat) } ?? false
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        // The tray's button says Press; the sheet is named the same way.
                        Text("Press").font(.fellCaps(26, .title2)).foregroundStyle(Theme.ink)
                        Text("The Honey Press, once a turn: put two dice in to turn a third to any face.")
                            .font(.fell(17)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    CloseButton(hint: "Leaves the dice as they are", action: onDone)
                        .padding(.top, -8)
                        .padding(.trailing, -10)
                }
                HoldingsStrip(player: s.players[seat], session: session)

                Text("1. Two dice to put in").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                diceRow(unused, selected: Set(spend)) { i in
                    if let k = spend.firstIndex(of: i) { spend.remove(at: k) }
                    else if spend.count < 2 { spend.append(i) }
                    target = nil
                    face = nil
                }

                if ready {
                    Text("2. The die to turn").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                    if targets.isEmpty {
                        Text("No die left could be turned to a face it can use now. Put two others in.")
                            .font(.fellItalic(16)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        diceRow(targets, selected: target.map { [$0] } ?? []) { i in
                            target = i
                            face = nil
                        }
                    }
                }

                if ready, let t = target, let choices = options[t], !choices.isEmpty {
                    Text("3. Its new face").font(.fellCaps(18)).foregroundStyle(Theme.ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .top)], spacing: 10) {
                        ForEach(choices, id: \.self) { option in
                            let f = option.face
                            Button { face = f } label: {
                                VStack(spacing: 3) {
                                    DieView(face: f, size: 44, highlighted: face == f)
                                    Text(d.faceName(f)).font(.fell(14, .footnote)).foregroundStyle(Theme.ink)
                                    if !option.note.isEmpty {
                                        Text(option.note)
                                            .font(.fellItalic(13, .caption))
                                            .foregroundStyle(Theme.muted)
                                            .multilineTextAlignment(.center)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(d.faceName(f) + (option.note.isEmpty ? "" : ": " + option.note))
                            .accessibilityAddTraits(face == f ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
                        }
                    }
                }

                // Until the three steps are done there's nothing to press: a hint, not a dead button.
                if legal, let action {
                    Button {
                        session.apply(action, by: seat)
                        onDone()
                    } label: {
                        Text("Press").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                    .accessibilityLabel("Press the dice")
                    .padding(.top, 4)
                } else if !ready || !targets.isEmpty {
                    Text(!ready ? "Pick two dice to put in." : target == nil ? "Pick the die to turn." : "Pick its new face.")
                        .font(.fellItalic(17))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 46)
                }
            }
            .padding(20)
            .animation(.easeOut(duration: 0.2), value: spend)
            .animation(.easeOut(duration: 0.2), value: target)
        }
    }

    /// The faces die `t` could be pressed to (never the one it shows) that would give it a move
    /// right after the press, each with what it would do, if that's quick to say.
    private func faces(for t: Int) -> [Option] {
        let s = session.state
        guard spend.count == 2, s.dice.indices.contains(t) else { return [] }
        return Face.allCases.compactMap { f -> Option? in
            guard f != s.dice[t].face,
                  let after = session.preview(.press(spend: spend, die: t, face: f), by: seat) else { return nil }
            let moves = session.engine.legalActions(in: after, for: seat).compactMap { a -> Effect? in
                if case .useDie(let j, let e) = a, after.dice.indices.contains(j), after.dice[j].face == f { return e }
                return nil
            }
            guard !moves.isEmpty else { return nil }
            return Option(face: f, note: note(f, moves: moves, after: after))
        }
    }

    /// A few words on what a die pressed to `f` could do: "+2 Nectar", "Claim Thyme Rockery",
    /// "Grow"; nothing when there's no short way to say it.
    private func note(_ f: Face, moves: [Effect], after: GameState) -> String {
        let p = after.players[seat]
        switch f {
        case .nectar, .pollen:
            let r: Resource = f == .nectar ? .nectar : .pollen
            guard let i = after.dice.indices.first(where: { !after.dice[$0].used && after.dice[$0].face == f }),
                  let gathered = try? session.engine.apply(.useDie(i, .gather), by: seat, to: after) else { return "" }
            let n = gathered.players[seat].resource(r) - p.resource(r)
            return n > 0 ? "+\(n) \(r == .nectar ? "Nectar" : "Pollen")" : ""
        case .dance, .buzz:
            let claims = moves.compactMap { e -> Int? in
                guard case .advance(let b) = e, p.bees.indices.contains(b), case .track(let m, let step) = p.bees[b],
                      step + 1 >= session.engine.length(m) else { return nil }
                return m
            }
            if let m = claims.first { return "Claim \(session.engine.meadow(m).name)" }
            return moves.count == 1 ? "Climb a step" : "Climb a track"
        case .garden:
            if moves.contains(where: { if case .grow = $0 { true } else { false } }) { return "Grow your hive" }
            return "Use a meadow's power"
        case .fly:
            return ""
        }
    }

    private func diceRow(_ dice: [Int], selected: Set<Int>, tap: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(dice, id: \.self) { i in
                Button { tap(i) } label: {
                    DieView(face: session.state.dice[i].face, size: 48, highlighted: selected.contains(i))
                        .frame(minWidth: 44, minHeight: 44)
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
