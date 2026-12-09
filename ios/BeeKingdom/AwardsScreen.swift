import SwiftUI
import GameKit
import BeeKingdomCore

/// Your stats over every Bee Kingdom game on this device, then the 15 awards, earned ones first.
struct AwardsScreen: View {
    @Environment(GameData.self) private var data
    private var store: RecordStore { RecordStore.shared }
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        let record = store.record
        let awards = data.cards.awards
        let earned = awards.filter { record.earned[$0.id] != nil }
        let rest = awards.filter { record.earned[$0.id] == nil }
        NavigationStack {
          // On the iPad your games sit beside the awards, so there's less to scroll.
          let page = hSize == .regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
          page {
            List {
                Section {
                    StatsPanel(record: record, hives: data.cards.hives)
                        .listRowBackground(Theme.panel)
                    if GKLocalPlayer.local.isAuthenticated {
                        Button {
                            GKAccessPoint.shared.trigger(state: .leaderboards) {}
                        } label: {
                            Label("Leaderboards and achievements", systemImage: "trophy")
                                .font(.fell(17))
                                .foregroundStyle(Theme.accent)
                        }
                        .listRowBackground(Theme.panel)
                    }
                } header: {
                    sectionTitle("Your games")
                }
                if hSize != .regular { awardsSection(earned + rest, record: record) }
            }
            .scrollContentBackground(.hidden)
            .frame(maxWidth: hSize == .regular ? 460 : nil)
            if hSize == .regular {
                List { awardsSection(earned + rest, record: record) }
                    .scrollContentBackground(.hidden)
            }
          }
            .background(Theme.background)
            .navigationTitle("Awards")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text("\(earned.count) of \(awards.count)")
                        .font(.custom(Fell.italic, size: 15, relativeTo: .subheadline))
                        .foregroundStyle(Theme.muted)
                }
            }
            .task { await store.reportToGameCenter() }
        }
    }

    private func awardsSection(_ awards: [Award], record: PlayerRecord) -> some View {
        Section {
            ForEach(awards) { award in
                AwardRow(award: award, earnedOn: record.earned[award.id])
                    .listRowBackground(Theme.panel)
            }
        } header: {
            sectionTitle("Awards")
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.fellCaps(19, .headline))
            .foregroundStyle(Theme.muted)
            .textCase(nil)
    }
}

/// Games, wins and the rest, in a grid of small figures.
private struct StatsPanel: View {
    let record: PlayerRecord
    let hives: [Hive]

    var body: some View {
        if record.games == 0 {
            Text("Finish a game and your wins, best score and favorite hive show up here.")
                .font(.fellItalic(16, .subheadline))
                .foregroundStyle(Theme.muted)
                .padding(.vertical, 6)
        } else {
            let favorite = record.favoriteHive.flatMap { id in hives.first { $0.id == id } }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    figure("\(record.games)", "games")
                    figure("\(record.wins)", record.wins == 1 ? "win" : "wins")
                    figure("\(record.games > 0 ? record.wins * 100 / record.games : 0)%", "won")
                }
                GridRow {
                    figure("\(record.bestScore)", "best score")
                    figure("\(record.totalScore / max(record.games, 1))", "average")
                    figure("\(record.bestStreak)", "best run of wins")
                }
                GridRow {
                    figure("\(record.meadowsClaimed)", "meadows claimed")
                    figure("\(record.soloWins)/\(record.soloGames)", "wasps beaten")
                    figure("\(record.onlineWins)/\(record.onlineGames)", "online wins")
                }
            }
            .padding(.vertical, 6)
            if let favorite {
                HStack(spacing: 8) {
                    BeeToken(color: Color(hexString: favorite.color), size: 22)
                    Text("Favorite hive: \(favorite.name)")
                        .font(.fell(16, .subheadline))
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.fellCaps(24, .title2))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.fellItalic(13, .caption))
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct AwardRow: View {
    let award: Award
    let earnedOn: Date?

    var body: some View {
        HStack(spacing: 12) {
            AwardBadge(earned: earnedOn != nil)
                .frame(width: 30, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(award.name)
                    .font(.custom(Fell.smallCaps, size: 18, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                Text(award.desc)
                    .font(.fell(15, .subheadline))
                    .foregroundStyle(Theme.muted)
                if let earnedOn {
                    Text("Earned \(earnedOn.formatted(date: .abbreviated, time: .omitted))")
                        .font(.fellItalic(13, .caption))
                        .foregroundStyle(Theme.Card.honeyLine)
                } else if award.id == Awards.targamesChampion {
                    Text("Comes once Sudoku and Trail are in the app.")
                        .font(.fellItalic(13, .caption))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue(earnedOn != nil ? "Earned" : "Not earned yet")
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
