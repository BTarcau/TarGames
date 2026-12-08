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
        let options = session.engine.watchOptions(for: seat, in: session.state)
            .filter { session.engine.watchCanGoOff($0, seat: seat, in: session.state) }
        return Self.order.compactMap { face in
            var seen = Set<String>()
            let rows = options.filter { $0.face == face }.compactMap { w -> Row? in
                let text = d.watchAction(w, seat: seat)
                return seen.insert(text).inserted ? Row(watch: w, text: text) : nil
            }
            return rows.isEmpty ? nil : (face, rows)
        }
    }

    var body: some View {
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
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.panel)
                    if current != nil {
                        Button(role: .destructive) {
                            session.setWatch(nil, for: seat)
                            onDone()
                        } label: {
                            Label("Stop watching", systemImage: "eye.slash")
                        }
                        .font(.fell(17))
                        .listRowBackground(Theme.panel)
                    }
                }
                ForEach(groups, id: \.face) { group in
                    Section {
                        ForEach(group.rows) { row in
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
                        HStack(spacing: 8) {
                            DieView(face: group.face, size: 26)
                            Text(d.faceName(group.face)).font(.fellCaps(16, .subheadline))
                        }
                        .foregroundStyle(Theme.ink)
                        .accessibilityElement(children: .combine)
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
        var text = "Goes off by itself every time another hive uses this face, for \(cost) Pollen each time (you have \(pollen)). It stays set until you change it."
        if pollen < cost { text += " With no Pollen, no watch can go off: gather some first." }
        if seat != session.state.active {
            text += " A change counts at once, even in the middle of \(session.names[session.state.active])'s turn."
        }
        return text
    }

    private func upperFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
