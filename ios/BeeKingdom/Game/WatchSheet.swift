import SwiftUI
import BeeKingdomCore

/// Setting a hive's watch: a face, and what to do when another hive uses it. Watches are on the
/// table for everyone to see, so any player can open this for their own hive at any time (passing
/// one phone, without handing it over).
struct WatchSheet: View {
    let session: GameSession
    let seat: Int
    let onDone: () -> Void

    private var d: Describer { session.describer }
    private var current: Watch? { session.state.watch(of: seat) }

    private struct Row: Identifiable {
        let watch: Watch
        let text: String
        var id: String { text }
    }

    /// Climbing first (the watches that threaten a claim), Fly last (a row for every meadow).
    private static let order: [Face] = [.dance, .buzz, .garden, .nectar, .pollen, .fly]

    /// The options grouped by face. Options that read the same (two bees at home) are one row.
    /// Only watches that could go off now are listed (none without Pollen, no grow they can't
    /// afford), so the list never offers a move that couldn't happen.
    private var groups: [(face: Face, rows: [Row])] {
        let options = session.engine.watchesThatCanGoOff(session.engine.watchOptions(for: seat, in: session.state),
                                                         seat: seat, in: session.state)
        return Self.order.compactMap { face in
            var seen = Set<String>()
            let rows = options.filter { $0.face == face }.compactMap { w -> Row? in
                let text = d.watchAction(w, seat: seat)
                return seen.insert(text).inserted ? Row(watch: w, text: text) : nil
            }
            return rows.isEmpty ? nil : (face, rows)
        }
    }

    /// Whether a watch is wanted, and which face it's on, while the sheet is open. Nothing changes
    /// until a move is picked, or the switch is turned off.
    @State private var watching: Bool?
    @State private var face: Face?

    var body: some View {
        let groups = groups
        let on = watching ?? (current != nil)
        let shown = face ?? current?.face ?? groups.first?.face
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            HiveToken(session: session, seat: seat, size: 26)
                            Text(current.map { d.watchText($0, seat: seat) } ?? "No watch set")
                                .font(.fellCaps(19, .headline))
                                .foregroundStyle(Theme.ink)
                        }
                        Text(explainer)
                            .font(.fellItalic(16, .footnote))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                        // A watch is paid in Pollen and some go off on what's at home.
                        HoldingsStrip(player: session.state.players[seat], session: session)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.panel)
                    // With no watch that could go off, there's nothing to turn on: the switch
                    // only shows to take a watch away.
                    if !groups.isEmpty || current != nil {
                    Toggle(isOn: Binding(get: { on }, set: { want in
                        watching = want
                        // Off takes the watch away at once; on waits for a move to be picked.
                        if !want, current != nil { session.setWatch(nil, for: seat); onDone() }
                    })) {
                        Text("Keep a watch").font(.fell(17)).foregroundStyle(Theme.ink)
                    }
                    .tint(Theme.accent)
                    .listRowBackground(Theme.panel)
                    }
                }
                if on {
                    if groups.isEmpty {
                        Text("No other watch could go off right now.")
                            .font(.fellItalic(16))
                            .foregroundStyle(Theme.muted)
                            .listRowBackground(Theme.panel)
                    } else {
                        Section {
                            HStack(spacing: 6) {
                                ForEach(groups, id: \.face) { g in
                                    Button { face = g.face } label: {
                                        VStack(spacing: 3) {
                                            DieView(face: g.face, size: 40, highlighted: g.face == shown)
                                            Text(DieStepRow.shortName(g.face))
                                                .font(.fell(12, .caption))
                                                .foregroundStyle(Theme.ink)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.7)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(d.faceName(g.face))
                                    .accessibilityAddTraits(g.face == shown ? .isSelected : [])
                                }
                            }
                            .listRowBackground(Theme.panel)
                        } header: {
                            Text("The die to watch").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.ink)
                        }
                        if let g = groups.first(where: { $0.face == shown }) {
                            Section {
                                ForEach(g.rows) { row in
                                    Button {
                                        session.setWatch(row.watch, for: seat)
                                        onDone()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(upperFirst(row.text))
                                                .font(.fell(17))
                                                .foregroundStyle(Theme.ink)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            if row.watch == current {
                                                Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                                            }
                                        }
                                        .frame(minHeight: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(row.watch == current ? .isSelected : [])
                                    .listRowBackground(Theme.panel)
                                }
                            } header: {
                                Text("When another hive uses \(d.faceName(g.face))")
                                    .font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.ink)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(seat == session.viewer || session.isOnline ? "Your watch" : "\(session.names[seat])'s watch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) } }
        }
    }

    private var explainer: String {
        let cost = session.engine.rules.followCost
        let pollen = session.state.players[seat].pollen
        var text = "Goes off by itself every time another hive uses this face, for \(cost) Pollen each time. It stays set until you change it."
        if pollen < cost { text += " Without \(cost) Pollen no watch can go off: gather some first." }
        if seat != session.state.active {
            text += " A change counts at once, even in the middle of \(session.names[session.state.active])'s turn."
        }
        return text
    }

    private func upperFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
