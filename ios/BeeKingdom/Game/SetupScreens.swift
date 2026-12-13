import SwiftUI
import BeeKingdomCore

/// New game: how many players, a name and a hive for each.
struct NewGameView: View {
    let cards: CardSet
    /// The players, and whether to follow with watch tokens.
    let onStart: ([(name: String, hive: String)], Bool) -> Void
    let onCancel: () -> Void

    @AppStorage("localWatches") private var watches = false
    @State private var count = 2
    @State private var names: [String] = ["", "", "", ""]
    /// A hive for each of the four seats, always four different ones (picking one swaps it with
    /// whoever had it, shown or not), so the players shown never clash.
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
                        Text("Pass-and-play: everyone shares this \(Device.name) and passes it on when the screen says so.")
                            .font(.fellItalic(16, .footnote))
                            .foregroundStyle(Theme.muted)
                    }

                    ForEach(0..<count, id: \.self) { seat in
                        playerRow(seat)
                    }
                    followChoice

                    Button {
                        OwnerName.remember(names[0])
                        onStart((0..<count).map { (name: displayName($0), hive: hives[$0]) }, watches)
                    } label: {
                        Text("Start the game").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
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
            // The device's owner is usually player 1.
            if names[0].isEmpty { names[0] = OwnerName.suggestion }
        }
    }

    /// Following after each die, as at the table, or with watch tokens.
    private var followChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Following")
            Picker("Following", selection: $watches) {
                Text("After each die").tag(false)
                Text("Watches").tag(true)
            }
            .pickerStyle(.segmented)
            Text(watches
                 ? "Each hive sets a watch: a face and what to do with it. It goes off by itself whenever another hive uses that face, for \(Rules().followCost) Pollen. Change it any time."
                 : "As at the table: after every die, the others may pay \(Rules().followCost) Pollen to copy it.")
                .font(.fellItalic(16, .footnote))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .paperPanel()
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
                        // Another player's hive can still be picked (the two swap), so it isn't
                        // greyed: it says whose it is.
                        let holder = hives.prefix(count).enumerated().first { $0.offset != seat && $0.element == hive.id }?.offset
                        let selected = hives[safe: seat] == hive.id
                        Button {
                            if let other = hives.firstIndex(of: hive.id), other != seat {
                                hives[other] = hives[seat]   // swap with whoever had it
                            }
                            hives[seat] = hive.id
                        } label: {
                            HStack(spacing: 6) {
                                BeeToken(color: Color(hexString: hive.color), size: 22)
                                Text(hive.name).font(.fellCaps(16, .subheadline))
                                if let holder {
                                    Text(displayName(holder)).font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(minHeight: 44)
                            .foregroundStyle(Theme.ink)
                            .background(selected ? Color(hexString: hive.color).opacity(0.18) : Theme.background, in: Capsule())
                            .overlay(Capsule().strokeBorder(selected ? Color(hexString: hive.color) : Theme.line, lineWidth: selected ? 2 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hive.name)
                        .accessibilityValue(selected ? "chosen" : holder.map { "\(displayName($0))'s; picking it swaps" } ?? "")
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

/// Solo against the Paper Nest: your name, your hive, and how strong the nest is.
struct SoloSetupView: View {
    let cards: CardSet
    let onStart: (_ name: String, _ hive: String, _ strength: Int) -> Void
    let onCancel: () -> Void

    @AppStorage("soloName") private var name = ""
    @AppStorage("soloHive") private var hive = "amber"
    @AppStorage("soloStrength") private var strength = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        WaspToken(size: 44)
                        Text("Your hive against the Paper Nest. The wasps take their own turns, raid your meadows, and win if their nest reaches the top.")
                            .font(.fell(17))
                            .foregroundStyle(Theme.ink)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(title: "You")
                        HStack(spacing: 10) {
                            BeeToken(color: Color(hexString: cards.hives.first { $0.id == hive }?.color ?? "#888888"), size: 30)
                            TextField("Your name", text: $name)
                                .font(.fell(20))
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Your name")
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(cards.hives) { h in
                                    let selected = h.id == hive
                                    Button { hive = h.id } label: {
                                        HStack(spacing: 6) {
                                            BeeToken(color: Color(hexString: h.color), size: 22)
                                            Text(h.name).font(.fellCaps(16, .subheadline))
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(minHeight: 44)
                                        .foregroundStyle(Theme.ink)
                                        .background(selected ? Color(hexString: h.color).opacity(0.18) : Theme.background, in: Capsule())
                                        .overlay(Capsule().strokeBorder(selected ? Color(hexString: h.color) : Theme.line, lineWidth: selected ? 2 : 1))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(h.name)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        }
                    }
                    .paperPanel()

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel(title: "The nest", note: "how hard the wasps play")
                        ForEach(cards.paperNest.strengths.indices, id: \.self) { i in
                            let st = cards.paperNest.strengths[i]
                            let selected = i == strength
                            Button { strength = i } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(selected ? Theme.accent : Theme.muted)
                                        .font(.title3)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(st.name).font(.fellCaps(20, .headline))
                                        Text("Grows when its store of \(st.store) fills · up to \(st.levels.last?.points ?? 0) points from its level · \(st.levels.first?.dice ?? 0)–\(st.levels.last?.dice ?? 0) dice")
                                            .font(.fell(15, .subheadline))
                                            .foregroundStyle(Theme.muted)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(Theme.ink)
                                .padding(10)
                                .frame(minHeight: 44)
                                .background(selected ? Theme.wasp.opacity(0.18) : Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Theme.wasp : Theme.line, lineWidth: selected ? 2 : 1))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                    .paperPanel()

                    Button {
                        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        OwnerName.remember(n)
                        onStart(n.isEmpty ? "You" : String(n.prefix(16)), hive, min(strength, cards.paperNest.strengths.count - 1))
                    } label: {
                        Text("Start against the wasps").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Solo vs. wasps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            }
        }
        .onAppear {
            if name.isEmpty { name = OwnerName.suggestion }
        }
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
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        Group {
            if hSize == .regular {
                // The iPad has the room for everything bigger, held together in the middle: as big
                // as fits, smaller for a long reason, and scrolling only if even that doesn't fit.
                ViewThatFits(in: .vertical) {
                    padContent(1)
                    padContent(0.8)
                    padContent(0.65)
                    ScrollView { padContent(0.65).padding(.vertical, 24) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Already big: the accessibility sizes would push it off the screen.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                VStack(spacing: 22) {
                    Spacer()
                    BeeToken(color: color, size: 76)
                    Text("Hand the \(Device.name) to")
                        .font(.fellItalic(22, .title3))
                        .foregroundStyle(Theme.muted)
                    Text(name)
                        .font(Fell.title(44, relativeTo: .largeTitle))
                        .foregroundStyle(color)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                    Text(reason)
                        .font(.fell(19))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                    Spacer()
                    buttons(1)
                    Spacer().frame(height: 12)
                }
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .accessibilityElement(children: .contain)
    }

    /// The iPad's hand-off, everything at `k` times its full size.
    private func padContent(_ k: CGFloat) -> some View {
        VStack(spacing: 28 * k) {
            BeeToken(color: color, size: 150 * k)
            Text("Hand the \(Device.name) to")
                .font(.fellItalic(34 * k, .title3))
                .foregroundStyle(Theme.ink.opacity(0.75))
            Text(name)
                .font(Fell.title(84 * k, relativeTo: .largeTitle))
                .foregroundStyle(color)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(reason)
                .font(.fell(30 * k))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
            buttons(k).padding(.top, 24 * k)
        }
        .frame(maxWidth: 760)
        .padding(.vertical, 16)
    }

    @ViewBuilder private func buttons(_ k: CGFloat) -> some View {
        let big = hSize == .regular
        VStack(spacing: 12) {
            Button(action: onReady) {
                Text("I'm \(name) — show me").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .primary, fontSize: big ? 26 * k : 18))
            if let passLabel {
                Button(action: onPass) {
                    Text(passLabel).frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .outline, fontSize: big ? 24 * k : 18))
                .accessibilityHint("Skips following without handing the \(Device.name) over")
            }
        }
        .padding(.horizontal, 24)
    }
}

/// Keep one of the two missions dealt. Only the player holding the phone sees these.
struct MissionPickView: View {
    @Bindable var session: GameSession
    let seat: Int
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        let p = session.state.players[seat]
        // On the iPad the two missions sit side by side.
        let pair = hSize == .regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(session.names[seat]), keep one mission")
                    .font(Fell.title(30, relativeTo: .title))
                    .foregroundStyle(Theme.ink)
                Text("It stays secret until the end of the game, when it scores if you've met it. The other one goes back in the box.")
                    .font(.fell(18))
                    .foregroundStyle(Theme.muted)
                pair {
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
                        if hSize == .regular { Spacer(minLength: 0) }
                        Button {
                            session.apply(.keepMission(i), by: seat)
                        } label: {
                            Text("Keep \(mission.name)").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: hSize == .regular ? .infinity : nil, alignment: .topLeading)
                    .paperPanel(padding: 16)
                }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .padding(.top, hSize == .regular ? 40 : 0)
            .readingWidth(900)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
