import SwiftUI
import BeeKingdomCore

/// Final scores, every mission revealed, and the winner.
struct EndScreen: View {
    @Bindable var session: GameSession
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    /// The room across, for as many hives side by side as fit.
    @State private var across: CGFloat = 0

    var body: some View {
        let s = session.state
        if let result = s.result {
            let order = s.players.indices.sorted {
                (result.winners.contains($0) ? 1 : 0, result.scores[$0]) > (result.winners.contains($1) ? 1 : 0, result.scores[$1])
            }
            ScrollView {
                VStack(spacing: 16) {
                    winnerBanner(result)
                    if !session.newAwards.isEmpty { newAwards }
                    // One hive to a row on a phone; side by side where there's room.
                    // The hives share the width: no empty column beside them.
                    let columns = max(1, min(order.count, Int((across + 16) / (340 + 16))))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: columns), spacing: 16) {
                        ForEach(order, id: \.self) { seat in row(seat, result: result) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { across = $0 }
                    if result.wonOnTiebreak || result.winners.count > 1 {
                        Text(tiebreakNote(result))
                            .font(.fellItalic(16, .footnote))
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    Button(action: onDone) { Text("Back to the start").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .frame(maxWidth: 480)
                        .padding(.top, 8)
                }
                .padding(16)
                .readingWidth(1100)
            }
            .background(Theme.background.ignoresSafeArea())
            .overlay {
                // Confetti for a hive's win (not for the wasps').
                if !reduceMotion, !result.nestWon {
                    Confetti(colors: result.winners.filter { !session.isNest($0) }.map { session.color($0) } + [Theme.Card.honey, Theme.Card.dance])
                        .ignoresSafeArea()
                }
            }
            .onAppear {
                if reduceMotion { appeared = true } else { withAnimation(.spring(duration: 0.6)) { appeared = true } }
            }
        }
    }

    private func winnerBanner(_ result: GameResult) -> some View {
        let names = result.winners.map { session.names[$0] }
        var title = names.count == 1 ? "\(names[0]) wins!" : "\(ListFormatter.localizedString(byJoining: names)) share the win!"
        if result.solo != nil {
            title = result.nestWon ? "The wasps win" : result.winners.count > 1 ? "A draw with the wasps" : "You beat the wasps!"
        }
        return VStack(spacing: 10) {
            HStack(spacing: -10) {
                ForEach(result.winners, id: \.self) { HiveToken(session: session, seat: $0, size: 64) }
            }
            .scaleEffect(appeared ? 1 : 0.4)
            .rotationEffect(.degrees(appeared ? 0 : -20))
            Text(title)
                .font(Fell.title(38, relativeTo: .largeTitle))
                .foregroundStyle(result.nestWon ? Theme.waspInk : result.winners.count == 1 ? session.color(result.winners[0]) : Theme.ink)
                .multilineTextAlignment(.center)
            if let end = result.solo {
                Text(soloReason(end, result))
                    .font(.fell(19))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
            }
            Text("after \((session.state.turn + session.state.players.count - 1) / session.state.players.count) rounds")
                .font(.fellItalic(17, .subheadline))
                .foregroundStyle(Theme.muted)
        }
        .padding(.top, 24)
        .accessibilityElement(children: .combine)
    }

    /// The awards the device's owner earned for the first time in this game.
    private var newAwards: some View {
        let awards = session.newAwards.compactMap { id in session.cards.awards.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 10) {
            Text(awards.count == 1 ? "New award" : "\(awards.count) new awards")
                .font(.fellCaps(22, .title3))
                .foregroundStyle(Theme.ink)
            ForEach(Array(awards.enumerated()), id: \.element.id) { i, award in
                HStack(spacing: 12) {
                    AwardBadge(earned: true)
                        .frame(width: 30, height: 34)
                        .scaleEffect(appeared ? 1 : 0.2)
                        .animation(reduceMotion ? nil : .spring(duration: 0.5).delay(0.3 + Double(i) * 0.15), value: appeared)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(award.name).font(.fellCaps(19, .headline)).foregroundStyle(Theme.ink)
                        Text(award.desc).font(.fell(15, .subheadline)).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPanel(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.Card.honeyLine, lineWidth: 2))
    }

    private func row(_ seat: Int, result: GameResult) -> some View {
        let s = session.state
        let p = s.players[seat]
        let missionPts = result.missionPoints[seat]
        let tablePts = session.engine.score(p)
        let levelPts = tablePts - p.claimed.reduce(0) { $0 + session.engine.value($1) }
        let isWinner = result.winners.contains(seat)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HiveToken(session: session, seat: seat, size: 30)
                Text(session.names[seat]).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if isWinner {
                    Image(systemName: "crown.fill").foregroundStyle(Theme.honey).accessibilityLabel("Winner")
                }
                Spacer()
                Text("\(result.scores[seat])")
                    .font(.fellCaps(32, .title))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
            // Where the points came from, in labelled parts; the hive's stage is named once, below.
            HStack(alignment: .top, spacing: 18) {
                scorePart(p.isNest ? "Nest" : "Hive", levelPts)
                scorePart("Meadows", tablePts - levelPts)
                if !p.isNest { scorePart("Mission", missionPts) }
            }
            Text("\(session.describer.levelName(seat: seat)) · \(p.claimed.count == 1 ? "1 meadow" : "\(p.claimed.count) meadows") claimed")
                .font(.fellItalic(15, .subheadline))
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPanel(padding: 14)
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isWinner ? session.color(seat) : .clear, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    /// One part of a score: its name in small caps over its points.
    private func scorePart(_ label: String, _ points: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.fellCaps(14, .caption)).foregroundStyle(Theme.muted)
            Text("\(points)").font(.fell(20, .body)).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func soloReason(_ end: SoloEnd, _ result: GameResult) -> String {
        let you = session.soloPlayer
        let target = session.cards.target
        switch end {
        case .nestTopped: return "The nest grew past its top level and the swarm flew out."
        case .nestReachedTarget: return "The nest reached \(target) points first."
        case .youReachedTarget: return "You reached \(target) points first, with \(result.scores[you]) in all."
        case .outOfMeadows:
            return result.nestWon ? "The meadows ran out, and the nest had more points than your \(result.scores[you])."
                : "The meadows ran out, and your \(result.scores[you]) points beat the nest."
        }
    }

    private func tiebreakNote(_ result: GameResult) -> String {
        if result.winners.count > 1 {
            return "Tied on points, meadows claimed, hive level, and Nectar and Pollen left, so the win is shared."
        }
        return "Tied on points: the tiebreaker went to \(session.names[result.winners[0]]), with the most meadows claimed (then the highest hive level, then the most Nectar and Pollen left)."
    }
}
