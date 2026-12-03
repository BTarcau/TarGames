import SwiftUI
import BeeKingdomCore

/// Final scores, every mission revealed, and the winner.
struct EndScreen: View {
    @Bindable var session: GameSession
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let s = session.state
        if let result = s.result {
            let order = s.players.indices.sorted {
                (result.winners.contains($0) ? 1 : 0, result.scores[$0]) > (result.winners.contains($1) ? 1 : 0, result.scores[$1])
            }
            ScrollView {
                VStack(spacing: 16) {
                    winnerBanner(result)
                    ForEach(order, id: \.self) { seat in row(seat, result: result) }
                    if result.wonOnTiebreak || result.winners.count > 1 {
                        Text(tiebreakNote(result))
                            .font(.fellItalic(16, .footnote))
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    Button(action: onDone) { Text("Back to the start").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .padding(.top, 8)
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .onAppear {
                if reduceMotion { appeared = true } else { withAnimation(.spring(duration: 0.6)) { appeared = true } }
            }
        }
    }

    private func winnerBanner(_ result: GameResult) -> some View {
        let names = result.winners.map { session.names[$0] }
        let title = names.count == 1 ? "\(names[0]) wins!" : "\(ListFormatter.localizedString(byJoining: names)) share the win!"
        return VStack(spacing: 10) {
            HStack(spacing: -10) {
                ForEach(result.winners, id: \.self) { BeeToken(color: session.color($0), size: 64) }
            }
            .scaleEffect(appeared ? 1 : 0.4)
            .rotationEffect(.degrees(appeared ? 0 : -20))
            Text(title)
                .font(Fell.title(38, relativeTo: .largeTitle))
                .foregroundStyle(result.winners.count == 1 ? session.color(result.winners[0]) : Theme.ink)
                .multilineTextAlignment(.center)
            Text("after \((session.state.turn + session.state.players.count - 1) / session.state.players.count) rounds")
                .font(.fellItalic(17, .subheadline))
                .foregroundStyle(Theme.muted)
        }
        .padding(.top, 24)
        .accessibilityElement(children: .combine)
    }

    private func row(_ seat: Int, result: GameResult) -> some View {
        let s = session.state
        let p = s.players[seat]
        let missionPts = result.missionPoints[seat]
        let levelPts = session.cards.levels[p.level].points
        let tablePts = session.engine.score(p)
        let isWinner = result.winners.contains(seat)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BeeToken(color: session.color(seat), size: 30)
                Text(session.names[seat]).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                if isWinner {
                    Image(systemName: "crown.fill").foregroundStyle(Theme.honey).accessibilityLabel("Winner")
                }
                Spacer()
                Text("\(result.scores[seat])")
                    .font(.fellCaps(32, .title))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
            Text("Hive (\(session.describer.levelName(p.level))) \(levelPts) + meadows (\(p.claimed.count)) \(tablePts - levelPts) + mission \(missionPts)")
                .font(.fell(15, .subheadline))
                .foregroundStyle(Theme.muted)
            if let m = p.mission {
                let mission = session.cards.missions[m]
                let met = result.missionsMet[seat]
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: met ? "checkmark.seal.fill" : "xmark.seal")
                        .foregroundStyle(met ? Theme.Card.buzz : Theme.muted)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        let tied = met && session.engine.missionResult(m, by: seat, in: s) == .tied
                Text("\(mission.name) — \(tied ? "tied for it" : met ? "met" : "not met")").font(.fellCaps(18))
                        Text(mission.goal).font(.fell(15, .subheadline)).foregroundStyle(Theme.muted)
                    }
                }
                .foregroundStyle(Theme.ink)
            }
            Text("Left over: \(p.nectar) Nectar, \(p.pollen) Pollen")
                .font(.fellItalic(14, .footnote))
                .foregroundStyle(Theme.muted)
        }
        .paperPanel(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isWinner ? session.color(seat) : .clear, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    private func tiebreakNote(_ result: GameResult) -> String {
        if result.winners.count > 1 {
            return "Tied on points, meadows claimed, and Nectar and Pollen left, so the win is shared."
        }
        return "Tied on points: the tiebreaker went to \(session.names[result.winners[0]]), with the most meadows claimed (then the most Nectar and Pollen left)."
    }
}
