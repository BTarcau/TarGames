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
        let grows = session.legal(for: seat).filter { if case .grow = $0 { true } else { false } }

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
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 6) {
                Text("Bees").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.muted)
                HStack(spacing: 4) {
                    ForEach(0..<p.bees.count, id: \.self) { b in
                        BeeToken(color: session.color(seat), size: 24)
                            .opacity(p.bees[b] == .home ? 1 : 0.3)
                    }
                    Text("\(home) at home, \(p.bees.count - home) out")
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.ink)
                        .padding(.leading, 4)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(p.bees.count) bees: \(home) at home, \(p.bees.count - home) out in the meadows")
            }

            ResourceTrack(resource: .nectar, amount: p.nectar, max: session.cards.maxResource)
            ResourceTrack(resource: .pollen, amount: p.pollen, max: session.cards.maxResource)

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

            if !grows.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(grows.enumerated()), id: \.offset) { _, action in
                        if case .grow(let r) = action {
                            let after = session.preview(action, by: seat)
                            let outcome = after.map { d.outcome(for: seat, from: s, to: $0) } ?? ""
                            Button {
                                session.apply(action, by: seat)
                            } label: {
                                VStack(spacing: 0) {
                                    Text("Grow, paying \(d.resourceName(r))")
                                    if !outcome.isEmpty {
                                        Text(outcome).font(.fellItalic(14, .footnote))
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(PaperButtonStyle(kind: .primary))
                            .disabled(seat != s.active || s.phase != .playing)
                        }
                    }
                }
            } else if p.level + 1 < levels.count, let cost = levels[p.level + 1].cost {
                Text("Next: \(levels[p.level + 1].name) costs \(cost) Nectar or \(cost) Pollen.")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPanel(padding: 14)
    }

    @ViewBuilder
    private func missionRow(_ p: PlayerState) -> some View {
        if let index = p.mission {
            let mission = session.cards.missions[index]
            Button {
                withAnimation { missionShown.toggle() }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Image(systemName: missionShown ? "eye.slash" : "eye")
                        Text(missionShown ? "Your mission: \(mission.name) (\(mission.bonusText(players: session.state.players.count)))" : "Show my secret mission")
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

    var body: some View {
        let s = session.state
        let unused = s.dice.indices.filter { !s.dice[$0].used }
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
                        DieView(face: s.dice[i].face, size: 52, highlighted: picked.contains(i))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Die: \(session.describer.faceName(s.dice[i].face))")
                    .accessibilityAddTraits(picked.contains(i) ? .isSelected : [])
                }
            }
            HStack {
                Button("All") { picked = Set(unused) }.buttonStyle(PaperButtonStyle(kind: .quiet))
                Spacer()
                Button("Cancel", action: onDone).buttonStyle(PaperButtonStyle(kind: .outline))
                Button {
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

// MARK: - Meadow detail and the log

struct MeadowDetail: View {
    let session: GameSession
    let meadow: Meadow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let s = session.state
        let d = session.describer
        GeometryReader { geo in
        ScrollView {
            VStack(spacing: 16) {
                // As big as the screen allows, leaving room for the track line and Close below.
                MeadowCardView(meadow: meadow, width: max(260, min(geo.size.width - 32, (geo.size.height - 200) * 5 / 7)))
                    .padding(.top, 12)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Claim track: \(session.engine.length(meadow.num)) steps, moved up by \(meadow.track.name).")
                    ForEach(s.players.indices, id: \.self) { seat in
                        ForEach(Array(s.players[seat].bees.enumerated()), id: \.offset) { _, spot in
                            if spot.meadow == meadow.num {
                                HStack(spacing: 8) {
                                    BeeToken(color: session.color(seat), size: 20)
                                    Text("\(session.names[seat]): \(d.spot(spot))")
                                }
                            }
                        }
                    }
                }
                .font(.fell(17))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperPanel()
                Button("Close") { dismiss() }.buttonStyle(PaperButtonStyle(kind: .outline))
            }
            .padding(16)
        }
        }
    }
}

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
