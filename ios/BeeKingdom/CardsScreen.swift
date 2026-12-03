import SwiftUI
import BeeKingdomCore

/// All 40 meadow cards, two to a row, with a Nectar / Pollen filter. Tap a card to see it full size.
struct CardsScreen: View {
    @Environment(GameData.self) private var data
    @State private var filter: Filter = .all
    @State private var open: Meadow?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", nectar = "Nectar", pollen = "Pollen"
        var id: Self { self }
    }

    private var meadows: [Meadow] {
        data.cards.meadows.filter {
            switch filter {
            case .all: true
            case .nectar: $0.res == .nectar
            case .pollen: $0.res == .pollen
            }
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let spacing: CGFloat = 12
                let cardWidth = floor((geo.size.width - 32 - spacing) / 2)
                ScrollView {
                    VStack(spacing: 16) {
                        Picker("Show", selection: $filter) {
                            ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        LazyVGrid(columns: [GridItem(.fixed(cardWidth), spacing: spacing), GridItem(.fixed(cardWidth))], spacing: spacing) {
                            ForEach(meadows) { m in
                                Button { open = m } label: {
                                    MeadowCardView(meadow: m, width: cardWidth, compact: cardWidth < 220)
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
            .navigationTitle("Meadows")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(meadows.count) meadows")
                        .font(.custom(Fell.italic, size: 15, relativeTo: .subheadline))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .fullScreenCover(item: $open) { m in
            CardViewer(meadow: m) { open = nil }
        }
    }
}

/// One card full size over a dimmed page; tap anywhere to close.
private struct CardViewer: View {
    let meadow: Meadow
    let close: () -> Void

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 14) {
                MeadowCardView(meadow: meadow, width: min(geo.size.width - 32, (geo.size.height - 70) * 5 / 7))
                Text("Tap anywhere to close")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(red: 0.12, green: 0.09, blue: 0.03).opacity(0.6))
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
        .presentationBackground(.clear)
        .accessibilityAction(.escape, close)
    }
}
