import SwiftUI
import BeeKingdomCore

/// The Paper Nest on the table (solo): its score, the nest track it climbs, its Nectar and Pollen
/// store, the wasps still at home, and what a raid does at its level.
struct NestPanel: View {
    let session: GameSession
    let waspSpace: Namespace.ID
    @State private var showRules = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The nest track's width, to size its level names to fit.
    @State private var trackWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 12

    var body: some View {
        let s = session.shown
        if let solo = s.solo, let strength = session.engine.nestStrength(s) {
            let p = s.players[solo.nest]
            let d = Describer(engine: session.engine, state: s, names: session.names)
            let points = session.engine.score(p)
            let home = p.bees.indices.filter { p.bees[$0] == .home }
            let isActive = s.active == solo.nest

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    WaspToken(size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.names[solo.nest]).font(.fellCaps(22, .title3)).foregroundStyle(Theme.ink)
                        Text("\(strength.name) · \(strength.levels[p.level].dice) dice")
                            .font(.fellItalic(15, .subheadline))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 0) {
                        CountingNumber(value: points, anchor: .trailing).font(.fellCaps(30, .title)).foregroundStyle(Theme.ink)
                        Text("of \(session.cards.target)").font(.fellItalic(13, .caption)).foregroundStyle(Theme.muted)
                    }
                    Button("How the wasps play", systemImage: "info.circle") { showRules = true }
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                }
                .accessibilityElement(children: .contain)

                track(strength: strength, level: p.level, d: d)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { stores(p, strength) }
                    VStack(alignment: .leading, spacing: 6) { stores(p, strength) }
                }

                HStack(spacing: 4) {
                    Text("At the nest").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.muted)
                    ForEach(home, id: \.self) { w in
                        WaspToken(size: 24).matchedGeometryEffect(id: w, in: waspSpace)
                    }
                    Text(home.count == p.bees.count ? "all \(home.count)" : home.isEmpty ? "none, all \(p.bees.count) out" : "\(home.count), \(p.bees.count - home.count) out")
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.leading, 2)
                }
                .frame(minHeight: 28)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(home.count) of \(p.bees.count) wasps at the nest")

                Text("A raid now: \(strength.levels[p.level].text)")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .paperPanel(padding: 14)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(isActive ? Theme.wasp : .clear, lineWidth: 2))
            .sheet(isPresented: $showRules) {
                NestRulesSheet(session: session, strength: strength)
                    .presentationDetents([.large])
                    .presentationBackground(Theme.background)
            }
        }
    }

    @ViewBuilder
    private func stores(_ p: PlayerState, _ strength: NestStrength) -> some View {
        StorePips(resource: .nectar, amount: p.nectar, max: strength.store)
            .accessibilityLabel("Nest Nectar \(p.nectar) of \(strength.store). When it's full at the end of the wasps' turn, the nest grows.")
        StorePips(resource: .pollen, amount: p.pollen, max: strength.store)
            .accessibilityLabel("Nest Pollen \(p.pollen) of \(strength.store). When it's full at the end of the wasps' turn, the swarm comes out.")
    }

    /// The nest track: a cell per level with its points, then the top, which wins for the wasps.
    private func track(strength: NestStrength, level: Int, d: Describer) -> some View {
        let names = session.cards.paperNest.levelNames
        let columns = typeSize.isAccessibilitySize ? 3 : strength.levels.count + 1
        // Every name at one size: the size the longest fits its cell at (about half a point a
        // letter per point of size).
        let cell = (trackWidth - CGFloat(columns - 1) * 3) / CGFloat(columns) - 6
        let longest = CGFloat((names + [session.cards.paperNest.topName]).map(\.count).max() ?? 6)
        let nameSize = trackWidth > 0 ? min(labelSize, max(8, cell / (longest * 0.5))) : labelSize
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 3) {
            ForEach(strength.levels.indices, id: \.self) { i in
                let here = i == level
                VStack(spacing: 0) {
                    Text("\(strength.levels[i].points)")
                        .font(.fellCaps(18, .headline))
                        .monospacedDigit()
                    Text(names.indices.contains(i) ? names[i] : "\(i + 1)")
                        .font(.custom(Fell.roman, fixedSize: nameSize))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(here ? Color(hex: 0x2a1f08) : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(here ? Theme.wasp : (i < level ? Theme.wasp.opacity(0.25) : Theme.background),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.line))
            }
            VStack(spacing: 0) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 15))
                Text(session.cards.paperNest.topName).font(.custom(Fell.roman, fixedSize: nameSize)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(Color(hex: 0x8c2f1c), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trackWidth = $0 }
        .animation(.spring(duration: 0.5 * Pace.slow), value: level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Nest track: \(d.nestLevelName(level)), level \(level + 1) of \(strength.levels.count), worth \(strength.levels[level].points) points. Past the last level the wasps win.")
    }
}

/// The solo rules in short, for the info button on the nest.
struct NestRulesSheet: View {
    let session: GameSession
    let strength: NestStrength
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let nest = session.cards.paperNest
        let d = session.describer
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    rule("You go first. Your turns are as usual, but the wasps never follow your dice.")
                    rule("On the wasps' turn they roll one die at a time, as many as their level shows, and each does its wasp action. A die that would do nothing is put aside.")
                    rule("Before a wasp die acts you may pay \(d.waspRerollPrice) to make it roll again, as often as you can pay.")
                    rule("You may follow one of the first \(nest.followFirst) wasp dice to act each turn, for \(nest.followCost) Pollen.")
                    SectionLabel(title: "Wasp dice")
                    ForEach(Face.allCases, id: \.self) { f in
                        HStack(alignment: .top, spacing: 10) {
                            FaceIcon(face: f, size: 24)
                            Text("\(d.faceName(f)): ").font(.fellCaps(17)) + Text(f == .garden ? "A raid, which depends on the nest's level (below)." : d.waspFaceText(f)).font(.fell(17))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    SectionLabel(title: "\(strength.name)", note: "store \(strength.store)")
                    ForEach(strength.levels.indices, id: \.self) { i in
                        let level = strength.levels[i]
                        Text("\(d.nestLevelName(i)) · \(level.points) points · \(level.dice) dice — \(level.text)")
                            .font(.fell(16, .subheadline))
                    }
                    rule("At the end of the wasps' turn: full Nectar grows the nest a level (from the last level, it reaches the top and the wasps win). Full Pollen sends out the swarm: \(strength.swarm.map(d.faceName).joined(separator: ", ")).")
                    rule("The first to \(session.cards.target) points wins at once: you, or the nest (its level plus the meadows it has claimed). If the meadows run out, the higher score wins; your mission counts.")
                }
                .foregroundStyle(Theme.ink)
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("How the wasps play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func rule(_ text: String) -> some View {
        Text(text).font(.fell(17)).fixedSize(horizontal: false, vertical: true)
    }
}

/// The nest's Nectar or Pollen store: small pips and "3/7".
private struct StorePips: View {
    let resource: Resource
    let amount: Int
    let max: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max, id: \.self) { i in
                ResourcePip(resource: resource, filled: i < amount, size: 14, empty: Theme.background)
            }
            Text("\(amount)/\(max)")
                .font(.fellCaps(16, .body))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
    }
}
