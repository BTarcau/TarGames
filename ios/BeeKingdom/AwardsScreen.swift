import SwiftUI
import BeeKingdomCore

/// The 15 awards. Earned ones fill with honey; none can be earned until the game is playable.
struct AwardsScreen: View {
    @Environment(GameData.self) private var data
    private let earned: Set<String> = []

    var body: some View {
        NavigationStack {
            List(data.cards.awards) { award in
                HStack(spacing: 12) {
                    AwardBadge(earned: earned.contains(award.id))
                        .frame(width: 30, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(award.name)
                            .font(.custom(Fell.smallCaps, size: 18, relativeTo: .headline))
                            .foregroundStyle(Theme.ink)
                        Text(award.desc)
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                }
                .padding(.vertical, 4)
                .listRowBackground(Theme.panel)
                .accessibilityElement(children: .combine)
                .accessibilityValue(earned.contains(award.id) ? "Earned" : "Not earned yet")
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Awards")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(earned.count) of \(data.cards.awards.count)")
                        .font(.custom(Fell.italic, size: 15, relativeTo: .subheadline))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

/// A hexagon badge: a dashed outline until earned, then filled with honey.
struct AwardBadge: View {
    let earned: Bool
    var body: some View {
        ZStack {
            if earned {
                Hexagon().fill(Theme.Card.honey)
                Hexagon().stroke(Theme.Card.honeyLine, lineWidth: 1.6).padding(0.8)
                Hexagon().stroke(Theme.Card.honeyInner, lineWidth: 0.8).padding(5)
            } else {
                Hexagon().stroke(Theme.muted, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2.5])).padding(0.8)
            }
        }
    }
}
