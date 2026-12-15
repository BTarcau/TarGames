import SwiftUI
import BeeKingdomCore

/// Where a bee goes, picked on the cards themselves: each meadow it can go to, as on the table,
/// with what it can do there under the card (land on its flower, join its claim track), and the
/// hive card when it can fly home. Only the cards with somewhere to go are shown.
struct PlacePicker: View {
    let keys: [String]
    let session: GameSession
    /// What a move brings, to say under its button; nil when there's more to choose after it.
    var detail: (String) -> String? = { _ in nil }
    let onPick: (String) -> Void

    /// Each key's place, when every key is one ("Land on the Borage Bed flower", "Join the Borage
    /// Bed claim track", "Fly home"); nil when any isn't, or there's only one.
    static func places(_ keys: [String], session: GameSession) -> [String: Destination]? {
        guard keys.count > 1 else { return nil }
        let d = session.describer
        var known: [String: Destination] = [d.destination(.home): .home]
        for m in session.shown.table {
            known[d.destination(.flower(m))] = .flower(m)
            known[d.destination(.track(m))] = .track(m)
        }
        var out: [String: Destination] = [:]
        for key in keys {
            guard case .text(let words) = Step(key), let to = known[words] else { return nil }
            out[key] = to
        }
        return out
    }

    private struct Place: Identifiable {
        let id: String
        let meadow: Int?
        var land: String?
        var join: String?
        var home: String?
    }

    private var places: [Place] {
        guard let found = Self.places(keys, session: session) else { return [] }
        var out: [Place] = []
        func add(_ id: String, _ meadow: Int?, _ fill: (inout Place) -> Void) {
            if let i = out.firstIndex(where: { $0.id == id }) { fill(&out[i]) } else {
                var p = Place(id: id, meadow: meadow)
                fill(&p)
                out.append(p)
            }
        }
        for key in keys {
            switch found[key] {
            case .home: add("home", nil) { $0.home = key }
            case .flower(let m): add("m\(m)", m) { $0.land = key }
            case .track(let m): add("m\(m)", m) { $0.join = key }
            case nil: break
            }
        }
        // Home first, then the meadows in the order they lie on the table.
        let table = session.shown.table
        func rank(_ p: Place) -> Int { p.meadow.flatMap { table.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 }
        return out.sorted { rank($0) < rank($1) }
    }

    /// Three cards across, as on the table.
    private var width: CGFloat {
        let screen = min(UIScreen.main.bounds.width, 520) - 32
        return floor((screen - 16) / 3)
    }

    /// Who is choosing: their hive card stands for home.
    private var seat: Int { session.shown.decider ?? session.viewer ?? session.shown.active }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 8, alignment: .top), count: 3),
                  alignment: .leading, spacing: 14) {
            ForEach(places) { place in
                VStack(spacing: 6) {
                    Group {
                        if let m = place.meadow {
                            MeadowSlot(session: session, meadow: m, width: width)
                        } else {
                            homeCard
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    // A card with one way to go: the whole card goes there.
                    .contentShape(Rectangle())
                    .onTapGesture {
                        let ways = [place.land, place.join, place.home].compactMap { $0 }
                        if ways.count == 1 { onPick(ways[0]) }
                    }
                    if let key = place.land { button(key, title: "Land", primary: true) }
                    if let key = place.join { button(key, title: "Join track", primary: place.land == nil) }
                    if let key = place.home { button(key, title: "Fly home", primary: true) }
                }
            }
        }
    }

    private func button(_ key: String, title: String, primary: Bool) -> some View {
        Button { onPick(key) } label: {
            VStack(spacing: 0) {
                Text(title)
                if let more = detail(key), !more.isEmpty {
                    Text(more)
                        .font(.fellItalic(11, .caption2))
                        .opacity(0.85)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PaperButtonStyle(kind: primary ? .primary : .outline, corner: 12, fontSize: 14))
        .accessibilityLabel(Step.words(key))
        .accessibilityValue(detail(key) ?? "")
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
}

/// Where the bee goes, over the table: the cards in a panel from the bottom, as for which bee.
struct PlaceLayer: View {
    let keys: [String]
    let session: GameSession
    var detail: (String) -> String? = { _ in nil }
    /// The key picked, or nil for Cancel.
    let onDone: (String?) -> Void
    @State private var shown = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(shown ? 0.28 : 0)
                    .ignoresSafeArea()
                    .onTapGesture { close(nil) }
                    .accessibilityHidden(true)
                panel
                    .frame(maxWidth: 560)
                    .frame(maxHeight: geo.size.height * 0.86)
                    .offset(y: shown ? 0 : geo.size.height)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea(edges: .bottom)
        .presentationBackground(.clear)
        .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.12)) { shown = true } }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Text("Where to?").font(.fellCaps(20, .headline)).foregroundStyle(Theme.ink)
                HStack {
                    Spacer()
                    CloseButton(hint: "Back to the card") { close(nil) }
                }
            }
            if let me = holder {
                HoldingsStrip(player: me, session: session, size: 15)
            }
            Text("Tap where the bee goes")
                .font(.fellItalic(15, .subheadline))
                .foregroundStyle(Theme.muted)
            ScrollView {
                PlacePicker(keys: keys, session: session, detail: detail) { close($0) }
                    .padding(.bottom, 30)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 2)
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    private var holder: PlayerState? {
        let s = session.shown
        guard let seat = s.decider, s.players.indices.contains(seat), !s.players[seat].isNest else { return nil }
        return s.players[seat]
    }

    private func close(_ key: String?) {
        withAnimation(.easeIn(duration: 0.22)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { onDone(key) }
    }
}
