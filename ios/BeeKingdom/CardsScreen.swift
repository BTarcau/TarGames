import SwiftUI
import BeeKingdomCore

/// The collection: the five hives, the Paper Nest and all 40 meadow cards, two to a row, with a filter.
/// Tap a card to see it full size, in a deck to swipe through.
struct CardsScreen: View {
    @Environment(GameData.self) private var data
    @State private var filter: Filter = .all
    @State private var open: CollectionCard?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", hives = "Hives", nectar = "Nectar", pollen = "Pollen"
        var id: Self { self }
    }

    /// What's shown: the hives first, then the meadows in card order.
    private var cards: [CollectionCard] {
        let hives = filter == .all || filter == .hives ? data.cards.hives.map(CollectionCard.hive) + [.nest(data.cards.paperNest)] : []
        let meadows = data.cards.meadows.filter {
            switch filter {
            case .all: true
            case .hives: false
            case .nectar: $0.res == .nectar
            case .pollen: $0.res == .pollen
            }
        }
        return hives + meadows.map(CollectionCard.meadow)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let spacing: CGFloat = 12
                // Two to a row on the phone; on the iPad as many as fit at a size you can read.
                let across = max(2, Int((geo.size.width - 32 + spacing) / (220 + spacing)))
                let cardWidth = floor((geo.size.width - 32 - spacing * CGFloat(across - 1)) / CGFloat(across))
                ScrollView {
                    VStack(spacing: 16) {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 520)

                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: across), spacing: spacing) {
                            ForEach(cards) { card in
                                Button { open = card } label: {
                                    CollectionCardView(card: card, start: data.cards.start, startBees: data.cards.levels[0].bees, width: cardWidth, compact: cardWidth < 220)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(Theme.background)
            .navigationTitle("Cards")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(cards.count) cards")
                        .font(.custom(Fell.italic, size: 15, relativeTo: .subheadline))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .fullScreenCover(item: $open) { m in
            CardViewer(cards: cards, start: data.cards.start, startBees: data.cards.levels[0].bees, opened: m) { open = nil }
        }
    }
}

/// The cards full size over a dimmed page, as a deck to swipe through sideways, opened on the
/// card that was tapped. The (i) on a card explains its power; tap outside a card, or the cross,
/// to close.
private struct CardViewer: View {
    let cards: [CollectionCard]
    let start: Start
    let startBees: Int
    let opened: CollectionCard
    let close: () -> Void
    @State private var front: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let width = max(200, min(geo.size.width - 76, (geo.size.height - 110) * 5 / 7))
            VStack(spacing: 14) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 10) {
                            ForEach(cards) { card in
                                CollectionCardView(card: card, start: start, startBees: startBees, width: width, compact: false)
                                    .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                        content
                                            .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                            .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -22), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                                            .opacity(phase.isIdentity ? 1 : 0.6)
                                    }
                                    .id(card.id)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.vertical, 24)
                    }
                    .contentMargins(.horizontal, max(0, (geo.size.width - width) / 2), for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $front)
                    .scrollIndicators(.hidden)
                    .frame(height: width * 7 / 5 + 48)
                    .onAppear {
                        front = opened.id
                        proxy.scrollTo(opened.id, anchor: .center)
                    }
                }
                if let k = cards.firstIndex(where: { $0.id == (front ?? opened.id) }) {
                    Text("\(k + 1) of \(cards.count) · swipe for more")
                        .font(.custom(Fell.italic, size: 16, relativeTo: .subheadline))
                        .foregroundStyle(.white.opacity(0.9))
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Color(red: 0.12, green: 0.09, blue: 0.03).opacity(0.6)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
        }
        .overlay(alignment: .topTrailing) {
            Button("Close", systemImage: "xmark.circle.fill", action: close)
                .labelStyle(.iconOnly)
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 44, height: 44)
                .padding(.trailing, 8)
        }
        .presentationBackground(.clear)
        .accessibilityAction(.escape, close)
    }
}

/// A card in the collection: a hive, the wasps' Paper Nest, or a meadow.
enum CollectionCard: Identifiable, Hashable {
    case hive(Hive)
    case nest(PaperNest)
    case meadow(Meadow)

    var id: String {
        switch self {
        case .hive(let h): "hive-\(h.id)"
        case .nest: "paper-nest"
        case .meadow(let m): "meadow-\(m.num)"
        }
    }
}

private struct CollectionCardView: View {
    let card: CollectionCard
    let start: Start
    /// The bees a hive starts with (its first level's).
    let startBees: Int
    let width: CGFloat
    let compact: Bool

    var body: some View {
        switch card {
        case .hive(let h): HiveCardView(hive: h, start: start, startBees: startBees, width: width, compact: compact)
        case .nest(let n): HiveCardView(nest: n, width: width, compact: compact)
        case .meadow(let m): MeadowCardView(meadow: m, width: width, compact: compact)
        }
    }
}
