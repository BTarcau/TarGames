import SwiftUI
import BeeKingdomCore

/// A die's watches, picked on the cards they're about: each meadow a bee could climb on or fly
/// to, as on the table (with the bees on it), and the hive card for flying home. A watch that
/// isn't about a place (gather, grow) is a button with its Nectar or Pollen beside it.
struct WatchCards: View {
    let session: GameSession
    let seat: Int
    /// The watches open for this die, and how each reads.
    let rows: [(watch: Watch, text: String)]
    let current: Watch?
    let onPick: (Watch) -> Void

    @State private var room: CGFloat = 0
    /// For Fly, when bees in more than one place could go: where the bee picked first is ("home",
    /// "m3"), so its card can come before the places it can fly to.
    @State private var bee: String?

    private var d: Describer { session.describer }

    /// One card and the watches on it.
    private struct Card: Identifiable {
        let id: String
        /// nil: the hive (flying home).
        let meadow: Int?
        var watches: [(watch: Watch, text: String)] = []
    }

    /// The meadow a watch is about, or nil for home (a flight home); absent when it's no place at all.
    private func place(_ w: Watch) -> Int?? {
        switch w.effect {
        case .advance: return w.meadow.map { .some($0) }
        case .fly(_, let to, _):
            switch to {
            case .flower(let m), .track(let m): return .some(m)
            case .home: return .some(nil)
            }
        default: return nil
        }
    }

    /// Where a bee is: "home", or its meadow's id ("m3"), with the meadow.
    private func spot(_ b: Int) -> (id: String, meadow: Int?) {
        let s = session.shown
        guard s.players.indices.contains(seat), s.players[seat].bees.indices.contains(b) else { return ("home", nil) }
        switch s.players[seat].bees[b] {
        case .home: return ("home", nil)
        case .flower(let m), .track(let m, _): return ("m\(m)", m)
        }
    }

    private func flyingBee(_ w: Watch) -> Int? {
        if case .fly(let b, _, _) = w.effect { return b }
        return nil
    }

    /// The places bees could fly from, when there's more than one: the cards to pick the bee on.
    private var sources: [Card] {
        var out: [Card] = []
        for row in rows {
            guard let b = flyingBee(row.watch) else { continue }
            let at = spot(b)
            if let i = out.firstIndex(where: { $0.id == at.id }) { out[i].watches.append(row) } else {
                out.append(Card(id: at.id, meadow: at.meadow, watches: [row]))
            }
        }
        return out.count > 1 ? out : []
    }

    /// The watches still open: for Fly, only the picked bee's.
    private var open: [(watch: Watch, text: String)] {
        guard let bee else { return rows }
        return rows.filter { flyingBee($0.watch).map { spot($0).id == bee } ?? true }
    }

    private var cards: [Card] {
        var out: [Card] = []
        for row in open {
            guard let where_ = place(row.watch) else { continue }
            let id = where_.map { "m\($0)" } ?? "home"
            if let i = out.firstIndex(where: { $0.id == id }) { out[i].watches.append(row) } else {
                out.append(Card(id: id, meadow: where_, watches: [row]))
            }
        }
        // Home first, then the meadows in the order they lie on the table.
        let table = session.shown.table
        func rank(_ c: Card) -> Int { c.meadow.flatMap { table.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 }
        return out.sorted { rank($0) < rank($1) }
    }

    private var others: [(watch: Watch, text: String)] { open.filter { place($0.watch) == nil } }

    /// Three cards across, as on the table.
    private var width: CGFloat { max(80, floor((room - 16) / 3)) }

    var body: some View {
        let sources = sources
        let cards = cards
        VStack(alignment: .leading, spacing: 14) {
            if bee == nil, !sources.isEmpty {
                // Fly, with bees in more than one place: which bee first, on the card it's on.
                Text("Which bee? Tap where it is now")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 8, alignment: .top), count: 3),
                          alignment: .leading, spacing: 14) {
                    ForEach(sources) { card in sourceView(card) }
                }
            } else if !cards.isEmpty {
                if bee != nil {
                    Button { withAnimation(.easeOut(duration: 0.2)) { bee = nil } } label: {
                        Label("Another bee", systemImage: "chevron.left")
                            .font(.fellItalic(15, .subheadline))
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
                Text(cards.count == 1 ? "Tap the card" : "Tap a card")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 8, alignment: .top), count: 3),
                          alignment: .leading, spacing: 14) {
                    ForEach(cards) { card in cardView(card) }
                }
            }
            if bee != nil || sources.isEmpty {
                ForEach(others, id: \.text) { row in plainButton(row) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
    }

    /// A place bees could fly from: tapped, its bee is the one that flies.
    private func sourceView(_ card: Card) -> some View {
        let picked = card.watches.contains { $0.watch == current }
        return Button { withAnimation(.easeOut(duration: 0.2)) { bee = card.id } } label: {
            VStack(spacing: 6) {
                Group {
                    if let m = card.meadow {
                        MeadowSlot(session: session, meadow: m, width: width, table: session.shown)
                    } else {
                        homeCard
                    }
                }
                .overlay {
                    if picked {
                        RoundedRectangle(cornerRadius: width * 0.07, style: .continuous)
                            .strokeBorder(Theme.accent, lineWidth: 3)
                            .padding(.bottom, card.meadow == nil ? MeadowSlot.trackHeight : 0)
                    }
                }
                Text(card.meadow == nil ? "The bee at home" : "The bee here")
                    .font(.fellItalic(14, .footnote))
                    .foregroundStyle(Theme.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.meadow.map { "The bee on \(d.meadowName($0))" } ?? "The bee at home")
    }

    private func cardView(_ card: Card) -> some View {
        let picked = card.watches.contains { $0.watch == current }
        return VStack(spacing: 6) {
            Group {
                if let m = card.meadow {
                    MeadowSlot(session: session, meadow: m, width: width, table: session.shown)
                } else {
                    homeCard
                }
            }
            .overlay {
                if picked {
                    RoundedRectangle(cornerRadius: width * 0.07, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 3)
                        .padding(.bottom, card.meadow == nil ? MeadowSlot.trackHeight : 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // A card with one watch on it: the whole card sets it.
            .contentShape(Rectangle())
            .onTapGesture { if card.watches.count == 1 { onPick(card.watches[0].watch) } }
            ForEach(Array(card.watches.enumerated()), id: \.element.text) { k, row in
                Button { onPick(row.watch) } label: {
                    Text(label(row.watch, on: card))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: row.watch == current || (k == 0 && current == nil) ? .primary : .outline,
                                              corner: 12, fontSize: 14))
                .accessibilityLabel(upperFirst(row.text))
                .accessibilityAddTraits(row.watch == current ? .isSelected : [])
            }
        }
    }

    /// What tells the watches on one card apart: "Climb", "Land", "Join track", and where the bee
    /// comes from when more than one could go there.
    private func label(_ w: Watch, on card: Card) -> String {
        switch w.effect {
        case .advance: return "Climb"
        case .fly(let b, let to, _):
            let what: String = switch to {
            case .home: "Fly home"
            case .flower: "Land"
            case .track: "Join track"
            }
            let sources = Set(card.watches.compactMap { r -> String? in
                if case .fly(let b, _, _) = r.watch.effect { return from(b) }
                return nil
            })
            return sources.count > 1 ? "\(what) · \(from(b))" : what
        default: return upperFirst(d.watchAction(w, seat: seat))
        }
    }

    /// Where a bee is now, in a word or two: "from home", "from Lilac Bush".
    private func from(_ b: Int) -> String {
        let s = session.shown
        guard s.players.indices.contains(seat), s.players[seat].bees.indices.contains(b) else { return "a bee" }
        switch s.players[seat].bees[b] {
        case .home: return "from home"
        case .flower(let m), .track(let m, _): return "from \(d.meadowName(m))"
        }
    }

    /// Gather or grow: a button with the Nectar or Pollen it's about.
    private func plainButton(_ row: (watch: Watch, text: String)) -> some View {
        let resource: Resource? = switch row.watch.effect {
        case .grow(let r): r
        case .gather: row.watch.face == .nectar ? .nectar : row.watch.face == .pollen ? .pollen : nil
        default: nil
        }
        return Button { onPick(row.watch) } label: {
            HStack(spacing: 8) {
                if let resource { ResourceIcon(resource: resource, size: 18) }
                Text(upperFirst(row.text))
                if row.watch == current { Image(systemName: "checkmark") }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PaperButtonStyle(kind: row.watch == current ? .primary : .outline))
        .accessibilityAddTraits(row.watch == current ? .isSelected : [])
    }

    @ViewBuilder private var homeCard: some View {
        let s = session.shown
        let hive = s.players.indices.contains(seat) ? session.engine.cards.hives.first { $0.id == s.players[seat].hive } : nil
        VStack(spacing: 4) {
            if let hive {
                HiveCardView(hive: hive, start: session.engine.cards.start, startBees: session.engine.cards.levels.first?.bees, width: width, compact: true)
            } else {
                RoundedRectangle(cornerRadius: width * 0.06, style: .continuous)
                    .fill(Theme.Card.paperMid)
                    .frame(width: width, height: width * 7 / 5)
            }
            Color.clear.frame(height: MeadowSlot.trackHeight)
        }
    }

    private func upperFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
