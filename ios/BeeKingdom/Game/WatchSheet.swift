import SwiftUI
import BeeKingdomCore

/// Setting a hive's watches. At the top, the Pollen it has (each watch costs a follow's Pollen
/// when it goes off, so that's how many it may keep), then the watches set so far. Picking one
/// is as before: a die face from the row, then what it does on the cards. While there's Pollen
/// for another, Add picks one more: the same die and card again, or another.
///
/// Watches are secret: only their owner sees them here. Any player can open this for their own
/// hive at any time (passing one phone, without handing it over). Against the Paper Nest it also comes
/// up at the end of your turn (`endsTurn`), and its button ends the turn.
struct WatchSheet: View {
    let session: GameSession
    let seat: Int
    /// Solo, at the end of your turn: the button says End turn, and ends it.
    var endsTurn = false
    let onDone: () -> Void

    private var d: Describer { session.describer }
    private var engine: Engine { session.engine }
    private var state: GameState { session.state }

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
        let options = engine.watchesThatCanGoOff(engine.watchOptions(for: seat, in: state), seat: seat, in: state)
        return Self.order.compactMap { face in
            var seen = Set<String>()
            let rows = options.filter { $0.face == face }.compactMap { w -> Row? in
                let text = d.watchAction(w, seat: seat)
                return seen.insert(text).inserted ? Row(watch: w, text: text) : nil
            }
            return rows.isEmpty ? nil : (face, rows)
        }
    }

    /// The watches as they'll be saved (nil: as set now, nothing changed yet).
    @State private var draft: [Watch]?
    /// Picking a new watch: shown at first when none is set, and after Add.
    @State private var adding: Bool?
    /// The die face picked for the new watch.
    @State private var face: Face?

    private var current: [Watch] { state.watches(of: seat) }
    private var cost: Int { engine.watchCost(state) }
    private var pollen: Int { state.players[seat].pollen }
    private var most: Int { engine.maxWatches(for: seat, in: state) }

    var body: some View {
        let groups = groups
        let list = draft ?? current
        let expired = Set(engine.expiredWatches(of: seat, in: state))
        let room = list.count < most && !groups.isEmpty
        let picking = room && (adding ?? list.isEmpty)
        let shown = face ?? groups.first?.face
        NavigationStack {
            List {
                Section { header(list: list) }
                if !list.isEmpty {
                    Section {
                        ForEach(Array(list.enumerated()), id: \.offset) { i, w in
                            setRow(w, at: i, in: list, expired: expired.contains(w))
                        }
                    } header: {
                        sectionTitle(list.count == 1 ? "Your watch" : "Your \(list.count) watches")
                    } footer: {
                        if list.contains(where: expired.contains) {
                            Text("Struck out: its meadow was claimed, so it can't go off again. Tap \u{2715} to clear it.")
                                .font(.fellItalic(14, .footnote)).foregroundStyle(Theme.expired)
                        }
                    }
                }
                if picking {
                    Section {
                        faceRow(groups, shown: shown)
                    } header: {
                        sectionTitle(list.isEmpty ? "The die to watch" : "Another watch: the die")
                    }
                    if let g = groups.first(where: { $0.face == shown }) {
                        Section {
                            WatchCards(session: session, seat: seat, rows: g.rows.map { ($0.watch, $0.text) },
                                       current: nil) { w in
                                draft = list + [w]
                                adding = false
                            }
                            // A new die starts again from its first question.
                            .id("\(g.face)-\(list.count)")
                            .listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))
                            .listRowBackground(Theme.panel)
                        } header: {
                            sectionTitle("When another hive uses \(d.faceName(g.face))")
                        }
                    }
                } else if room {
                    // Pollen for one more: Add, and pick it as above.
                    Section {
                        Button { adding = true; face = nil } label: {
                            Label("Add a watch", systemImage: "plus.circle.fill")
                                .font(.fell(18))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                        .listRowBackground(Theme.panel)
                    } footer: {
                        Text("Pollen for \(most - list.count) more.")
                            .font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                    }
                } else if list.isEmpty {
                    Text(pollen < cost ? "Without \(cost) Pollen no watch can go off: gather some first."
                                       : "No watch could go off right now.")
                        .font(.fellItalic(16))
                        .foregroundStyle(Theme.muted)
                        .listRowBackground(Theme.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(seat == session.viewer || session.isOnline ? "Your watches" : "\(session.names[seat])'s watches")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onDone) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(endsTurn ? (list.isEmpty ? "End turn" : "Set watches") : "Done") { save(list) }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    /// Pollen at the top: what each watch costs, and how many it pays for.
    private func header(list: [Watch]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ResourceIcon(resource: .pollen, size: 26)
                Text("\(pollen) Pollen")
                    .font(.fellCaps(21, .headline))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text(most == 0 ? "no watches" : most == 1 ? "1 watch" : "up to \(most) watches")
                    .font(.fellItalic(16, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Theme.panel)
        .accessibilityElement(children: .combine)
    }

    /// A watch set so far, with a button to take it away. One that has expired (its meadow was
    /// claimed) is struck out in red with an X, for the player to clear.
    private func setRow(_ w: Watch, at i: Int, in list: [Watch], expired: Bool) -> some View {
        HStack(spacing: 10) {
            DieView(face: w.face, size: 34)
                .opacity(expired ? 0.45 : 1)
            Text(upperFirst(d.watchAction(w, seat: seat)))
                .font(.fell(17))
                .strikethrough(expired, color: Theme.expired)
                .foregroundStyle(expired ? Theme.expired : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                var less = list
                less.remove(at: i)
                draft = less
            } label: {
                Image(systemName: expired ? "xmark.circle.fill" : "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(expired ? Theme.expired : Theme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expired ? "Clear this expired watch" : "Take away this watch")
        }
        .listRowBackground(Theme.panel)
        .accessibilityElement(children: .contain)
        .accessibilityLabel((expired ? "Expired, its meadow was claimed: " : "") + d.watchText(w, seat: seat))
    }

    /// The die faces a watch could be on now, one button each.
    private func faceRow(_ groups: [(face: Face, rows: [Row])], shown: Face?) -> some View {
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
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.ink)
    }

    private func save(_ list: [Watch]) {
        if list != current { _ = session.setWatches(list, for: seat) }
        if endsTurn { session.apply(.endTurn, by: seat) }
        onDone()
    }

    private func upperFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
