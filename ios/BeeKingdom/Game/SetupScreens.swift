import SwiftUI
import BeeKingdomCore

/// New game: how many players, a name and a hive for each.
struct NewGameView: View {
    let cards: CardSet
    let onStart: ([(name: String, hive: String)]) -> Void
    let onCancel: () -> Void

    @State private var count = 2
    @State private var names: [String] = ["", "", "", ""]
    @State private var hives: [String] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(title: "Players")
                        Picker("Players", selection: $count) {
                            ForEach(2...4, id: \.self) { Text("\($0) players").tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Text("Pass-and-play: everyone shares this phone and passes it on when the screen says so.")
                            .font(.fellItalic(16, .footnote))
                            .foregroundStyle(Theme.muted)
                    }

                    ForEach(0..<count, id: \.self) { seat in
                        playerRow(seat)
                    }

                    Button {
                        onStart((0..<count).map { (name: displayName($0), hive: hives[$0]) })
                    } label: {
                        Text("Start the game").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
                    .disabled(Set(hives.prefix(count)).count < count)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("New game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            }
        }
        .onAppear {
            if hives.isEmpty { hives = cards.hives.prefix(4).map(\.id) }
        }
    }

    private func displayName(_ seat: Int) -> String {
        let n = names[seat].trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Player \(seat + 1)" : String(n.prefix(16))
    }

    private func playerRow(_ seat: Int) -> some View {
        let chosen = cards.hives.first { $0.id == hives[safe: seat] }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                BeeToken(color: Color(hexString: chosen?.color ?? "#888888"), size: 30)
                TextField("Player \(seat + 1)", text: $names[seat])
                    .font(.fell(20))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Name of player \(seat + 1)")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(cards.hives) { hive in
                        let takenByOther = hives.prefix(count).enumerated().contains { $0.offset != seat && $0.element == hive.id }
                        let selected = hives[safe: seat] == hive.id
                        Button {
                            if let other = hives.prefix(count).firstIndex(of: hive.id), other != seat {
                                hives[other] = hives[seat]   // swap with whoever had it
                            }
                            hives[seat] = hive.id
                        } label: {
                            HStack(spacing: 6) {
                                BeeToken(color: Color(hexString: hive.color), size: 22)
                                Text(hive.name).font(.fellCaps(16, .subheadline))
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .foregroundStyle(Theme.ink)
                            .background(selected ? Color(hexString: hive.color).opacity(0.18) : Theme.background, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color(hexString: hive.color) : Theme.line, lineWidth: selected ? 2 : 1))
                            .opacity(takenByOther ? 0.45 : 1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hive.name)
                        .accessibilityValue(selected ? "chosen" : takenByOther ? "taken by another player" : "")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            if let chosen {
                Text(chosen.text).font(.fellItalic(15, .footnote)).foregroundStyle(Theme.muted)
            }
        }
        .paperPanel()
    }
}

/// The screen between turns: the phone goes to the next player, so nobody sees another's missions.
struct HandoffView: View {
    let name: String
    let color: Color
    let reason: String
    /// Following isn't secret, so the player can say "pass" without taking the phone.
    var passLabel: String? = nil
    var onPass: () -> Void = {}
    let onReady: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            BeeToken(color: color, size: 76)
            Text("Hand the phone to")
                .font(.fellItalic(22, .title3))
                .foregroundStyle(Theme.muted)
            Text(name)
                .font(Fell.title(44, relativeTo: .largeTitle))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
            Text(reason)
                .font(.fell(19))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            Spacer()
            Button(action: onReady) {
                Text("I'm \(name) — show me").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .primary))
            .padding(.horizontal, 24)
            if let passLabel {
                Button(action: onPass) {
                    Text(passLabel).frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .outline))
                .padding(.horizontal, 24)
                .accessibilityHint("Skips following without handing the phone over")
            }
            Spacer().frame(height: 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
    }
}

/// Keep one of the two missions dealt. Only the player holding the phone sees these.
struct MissionPickView: View {
    @Bindable var session: GameSession
    let seat: Int

    var body: some View {
        let p = session.state.players[seat]
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(session.names[seat]), keep one mission")
                    .font(Fell.title(30, relativeTo: .title))
                    .foregroundStyle(Theme.ink)
                Text("It stays secret until the end of the game, when it scores if you've met it. The other one goes back in the box.")
                    .font(.fell(18))
                    .foregroundStyle(Theme.muted)
                ForEach(Array(p.missionChoices.enumerated()), id: \.offset) { i, index in
                    let mission = session.cards.missions[index]
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(mission.name).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(mission.bonusText(players: session.state.players.count))
                                .font(.fellCaps(24, .title2))
                                .foregroundStyle(Theme.Card.honeyLine)
                                .accessibilityLabel("\(mission.bonus ?? 0) points" + (mission.tieBonus != nil && session.state.players.count >= 3 ? ", \(mission.tieBonus!) if tied" : ""))
                        }
                        Text(mission.goal).font(.fell(19)).foregroundStyle(Theme.ink)
                        Text(mission.flavor).font(.fellItalic(16, .footnote)).foregroundStyle(Theme.muted)
                        Button {
                            session.apply(.keepMission(i), by: seat)
                        } label: {
                            Text("Keep \(mission.name)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .padding(.top, 4)
                    }
                    .paperPanel(padding: 16)
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
