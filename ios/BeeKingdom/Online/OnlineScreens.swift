import SwiftUI
import UIKit
import GameKit
import BeeKingdomCore

/// Online play from the Play screen: start a game and send the code, join with a code, or carry
/// on with a game already going.
struct OnlineLobbyView: View {
    @Environment(OnlineHub.self) private var hub
    let cards: CardSet
    let onClose: () -> Void

    @AppStorage("onlineHive") private var hive = "amber"
    @AppStorage("onlinePlayers") private var players = 3
    @AppStorage("onlineFollowEachDie") private var followEachDie = true
    @AppStorage("onlineWatches") private var watches = false
    @State private var name = OnlineName.current
    @State private var codeText = ""
    /// The game found for the code typed, before joining it.
    @State private var found: BeeServer.Game?
    @State private var joinHive = ""
    @State private var working = false
    @State private var problem: String?
    @State private var removing: OnlineGame?

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
          ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.fell(16, .subheadline))
                            .foregroundStyle(Theme.ink)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.honey.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !hub.games.isEmpty { yourGames }
                    nameField
                    newGame
                    joinGame.id("join")
                    Text("Each player plays on their own \(Device.name), whenever it's their go. Start a game and send the others its code; it begins when everyone has joined. You get a notification when it's your turn, and you can nudge someone who's slow. Follows wait 5 hours and turns 24 hours before the game plays for that player. To stop a game, anyone can ask from the game menu: once everyone agrees, it closes and comes off everyone's list.")
                        .font(.fellItalic(15, .footnote))
                        .foregroundStyle(Theme.muted)
                }
                .padding(16)
                // Busy with the server: taps wait (`run` turns away a second one) without greying the page.
                .allowsHitTesting(!working)
            }
            .background(Theme.background)
            .navigationTitle("Play online")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if working || hub.loading { ProgressView() }
                }
                // Nothing here is a form to abandon: games start or join as their buttons are tapped.
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) }
            }
            .refreshable { await hub.refresh() }
            .task { await hub.refresh() }
            // Play online means notifications (your turn, invites) and, for invites, friends:
            // asked one after the other as the lobby opens (each only the first time).
            .task {
                await hub.requestNotifications()
                await hub.askForFriends()
            }
            // Opened from a friend's invite: straight into the game, in your usual hive if it's
            // free. If it can't join (full, no name yet), the game shows below to sort it out.
            .onChange(of: hub.invitedTo, initial: true) {
                guard let code = hub.invitedTo else { return }
                hub.invitedTo = nil
                codeText = code
                Task {
                    await run { try await lookUp() }
                    if let g = found, g.openSeats > 0 {
                        if cleanName.isEmpty, GKLocalPlayer.local.isAuthenticated { name = GKLocalPlayer.local.displayName }
                        let free = cards.hives.map(\.id).filter { h in !g.seats.contains { $0.hive == h } }
                        if !cleanName.isEmpty, let pick = free.contains(hive) ? hive : free.first {
                            await run { try await hub.join(code: g.code, name: cleanName, hive: pick) }
                            if hub.open?.id == g.code { return }
                        }
                    }
                    withAnimation { scroller.scrollTo("join", anchor: .bottom) }
                }
            }
          }
            .paperConfirm("Remove this game?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                          message: removing?.isFinished == false
                              ? "You leave the game for good and it goes from your list. Anyone else in it carries on, and the game plays for you."
                              : "It goes from your list of online games. This can't be undone.",
                          confirm: "Remove", cancel: "Keep it") {
                if let g = removing { Task { await hub.remove(g) } }
            }
        }
    }

    private var yourGames: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Your online games")
            ForEach(hub.games) { g in
                let line = g.summary
                let mine = g.waitsOnMe
                HStack(spacing: 10) {
                    Button { hub.open = g } label: {
                        HStack(spacing: 10) {
                            Image(systemName: g.isFinished ? "flag.checkered" : mine ? "bell.badge.fill" : "hourglass")
                                .foregroundStyle(mine ? Theme.accent : Theme.muted)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line.title).font(.fellCaps(18, .headline)).foregroundStyle(Theme.ink)
                                Text(line.detail).font(.fellItalic(15, .subheadline)).foregroundStyle(mine ? Theme.accent : Theme.muted)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(Theme.muted)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(line.title). \(line.detail)")
                    .accessibilityHint("Opens the game")
                    Button("Remove", systemImage: "trash") { removing = g }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44)
                }
                .padding(.horizontal, 10)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Your name")
            TextField("Your name", text: $name)
                .textContentType(.givenName)
                .font(.fell(20))
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
                .accessibilityHint("The others see you by this name")
        }
        .paperPanel()
    }

    private var newGame: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "New online game")
            Stepper(value: $players, in: 2...4) {
                Text("\(players) players").font(.fell(19)).foregroundStyle(Theme.ink)
            }
            .frame(minHeight: 44)
            HivePicker(cards: cards, hive: $hive)
            followChoice
            if cleanName.isEmpty {
                formHint("Type your name above to start a game.")
            } else {
                Button {
                    Task {
                        await run {
                            var new = BeeServer.NewGame(players: players, followEachDie: followEachDie, watches: watches, name: cleanName, hive: hive)
                            #if DEBUG
                            if ProcessInfo.processInfo.arguments.contains("-shortLimits") { new.followSeconds = 20; new.turnSeconds = 45 }
                            #endif
                            try await hub.start(new)
                        }
                    }
                } label: {
                    Label("Start a game", systemImage: "plus.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary))
                .accessibilityHint("Makes a code for the others to join with")
            }
        }
        .paperPanel()
    }

    /// How following works: watch tokens, or the others decide after each die (the table rule)
    /// or after the turn.
    private var followChoice: some View {
        let style = Binding<String>(
            get: { watches ? "watch" : followEachDie ? "die" : "turn" },
            set: { watches = $0 == "watch"; if $0 != "watch" { followEachDie = $0 == "die" } })
        return VStack(alignment: .leading, spacing: 6) {
            Text("Following").font(.fellCaps(18, .headline)).foregroundStyle(Theme.ink)
            Picker("Following", selection: style) {
                Text("Watches").tag("watch")
                Text("After each die").tag("die")
                Text("After the turn").tag("turn")
            }
            .pickerStyle(.segmented)
            Text(watches
                 ? "Nobody waits: each hive sets a watch, and it goes off by itself whenever someone uses that face. Change yours any time."
                 : followEachDie
                 ? "As at the table: the others decide after every die you use. More waiting between players."
                 : "Quicker online: you play your whole turn, then the others decide on all your dice at once.")
                .font(.fellItalic(15, .footnote))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var joinGame: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Join with a code")
            TextField("6-digit code", text: $codeText)
                .keyboardType(.numberPad)
                .font(.custom(Fell.smallCaps, size: 28, relativeTo: .title))
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
                .accessibilityLabel("Join code")
                .onChange(of: codeText) { found = nil }
            if let found {
                foundGame(found)
            } else if JoinCode.parse(codeText) == nil {
                formHint("Type the 6-digit code the others sent you.")
            } else {
                Button {
                    Task { await run { try await lookUp() } }
                } label: {
                    Text("Find the game").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary))
            }
        }
        .paperPanel()
    }

    /// Who's in the game found (and in which hive), and the hives still free to pick. A full game
    /// says so in its heading and offers nothing to pick.
    @ViewBuilder private func foundGame(_ g: BeeServer.Game) -> some View {
        let taken = Set(g.seats.map(\.hive))
        let free = cards.hives.filter { !taken.contains($0.id) }
        VStack(alignment: .leading, spacing: 10) {
            Text("\(ListFormatter.localizedString(byJoining: g.seats.map(\.name)))'s game · \(g.players) players" + (g.openSeats == 0 ? " · full" : ""))
                .font(.fell(18)).foregroundStyle(Theme.ink)
            // Who's in already, as information: their hives aren't offered below.
            ForEach(Array(g.seats.enumerated()), id: \.offset) { _, seat in
                let color = cards.hives.first { $0.id == seat.hive }.map { Color(hexString: $0.color) } ?? Theme.muted
                let hiveName = cards.hives.first { $0.id == seat.hive }?.name ?? seat.hive
                HStack(spacing: 8) {
                    BeeToken(color: color, size: 20)
                    Text("\(seat.name) · \(hiveName)").font(.fell(16, .subheadline)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(seat.name), \(hiveName) hive")
            }
            if g.openSeats > 0, !free.isEmpty {
                Text("Pick your hive").font(.fellCaps(16, .subheadline)).foregroundStyle(Theme.muted)
                HivePicker(cards: cards, hive: $joinHive, only: free.map(\.id))
                if cleanName.isEmpty {
                    formHint("Type your name above to join.")
                } else if free.map(\.id).contains(joinHive) {
                    Button {
                        Task { await run { try await hub.join(code: g.code, name: cleanName, hive: joinHive) } }
                    } label: {
                        Text("Join the game").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
                }
            }
        }
        .onAppear { if !free.map(\.id).contains(joinHive) { joinHive = free.first { $0.id == hive }?.id ?? free.first?.id ?? "" } }
    }

    private func lookUp() async throws {
        guard let code = JoinCode.parse(codeText) else { return }
        found = try await hub.lookUp(code)
    }

    /// In place of a button that can't be used until the form is filled in.
    private func formHint(_ text: String) -> some View {
        Text(text)
            .font(.fellItalic(16, .subheadline))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 46)
    }

    private func run(_ work: () async throws -> Void) async {
        guard !working else { return }
        working = true
        defer { working = false }
        OnlineName.current = cleanName
        do { try await work(); problem = nil } catch { problem = error.localizedDescription }
    }
}

/// Join codes: six digits, made by the server.
enum JoinCode {
    static func parse(_ s: String) -> String? {
        let digits = s.filter(\.isNumber)
        return digits.count == 6 ? digits : nil
    }

    static func spoken(_ code: String) -> String { code.map(String.init).joined(separator: " ") }
}

/// Choose a hive color.
struct HivePicker: View {
    let cards: CardSet
    @Binding var hive: String
    /// Only these hives (the ones still free), or all of them.
    var only: [String]? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cards.hives.filter { only?.contains($0.id) ?? true }) { h in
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
                    .accessibilityLabel("\(h.name) hive")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: - On the table

/// Online: who the game is waiting on, how long they have, and ways to nudge them.
struct OnlineBar: View {
    let game: OnlineGame
    @State private var reminded: Set<Int> = []
    @State private var invitingFriends = false

    var body: some View {
        let s = game.session.state
        VStack(alignment: .leading, spacing: 8) {
            if let problem = game.problem {
                HStack(spacing: 8) {
                    Label(problem, systemImage: "wifi.exclamationmark")
                        .font(.fell(15, .subheadline))
                    Spacer(minLength: 0)
                    Button("Retry") { game.retry() }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                }
            } else if let notice = game.notice {
                HStack(spacing: 8) {
                    Label(notice, systemImage: "arrow.clockwise")
                        .font(.fell(15, .subheadline))
                    Spacer(minLength: 0)
                    Button("OK") { game.dismissNotice() }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                }
            }
            if let vote = game.endVote { endVoteRow(vote) }
            if !game.isSetUp {
                Label(game.openSeats.count == 1 ? "Waiting for 1 more player to join" : "Waiting for \(game.openSeats.count) more players to join",
                      systemImage: "hourglass").font(.fell(16, .subheadline))
            } else if let seat = s.decider, seat != game.localSeat {
                let name = game.session.names[seat]
                // One row: who it's waiting on, then Remind and Text as round buttons.
                HStack(alignment: .center, spacing: 8) {
                    HStack(alignment: .center, spacing: 8) {
                        BeeToken(color: game.session.color(seat), size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(waitingText(seat, name, s)).font(.fell(17, .body))
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                            if let deadline = game.deadline, !game.openSeats.contains(seat) {
                                Countdown(deadline: deadline, prefix: "Played for them in")
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if !game.openSeats.contains(seat) {
                        // Once reminded, the bell goes: a plain tick says it's sent.
                        if reminded.contains(seat) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(Theme.muted)
                                .frame(width: 44, height: 44)
                                .accessibilityLabel("Reminded")
                        } else {
                            Button {
                                Task { if await game.remind(seat) { reminded.insert(seat) } }
                            } label: {
                                RoundIcon(systemImage: "bell")
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remind")
                            .accessibilityHint("Sends \(name) a notification that the game is waiting")
                        }
                        ShareLink(item: "\(name), it's your go in Bee Kingdom!") {
                            RoundIcon(systemImage: "message")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Text")
                        .accessibilityHint("Write \(name) a message that it's their go")
                    }
                }
            } else if s.decider == game.localSeat, let deadline = game.deadline, s.phase.isFollowing || s.phase == .playing {
                Countdown(deadline: deadline, prefix: s.phase.isFollowing ? "Your follows pass in" : "Your turn ends by itself in")
            }
            if game.isSetUp, !game.isLive, game.problem == nil {
                Label("Checking for moves every few seconds", systemImage: "antenna.radiowaves.left.and.right.slash")
                    .font(.fellItalic(14, .footnote))
                    .foregroundStyle(Theme.muted)
            }
            if !game.openSeats.isEmpty, let code = game.joinCode {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Join code").font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                        Text(code).font(.custom(Fell.smallCaps, size: 30, relativeTo: .title))
                            .accessibilityLabel("Join code \(JoinCode.spoken(code))")
                    }
                    Spacer(minLength: 0)
                    ShareLink(item: "Join my Bee Kingdom game: open Play online, tap Join with a code, and type \(code).") {
                        Label("Send", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                }
                Button("Invite friends", systemImage: "person.2") { invitingFriends = true }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                    .accessibilityHint("Pick friends or people you've played with to get a notification that puts them in this game")
                    .sheet(isPresented: $invitingFriends) { FriendInviteView(game: game) }
            }
            if !game.openSeats.isEmpty {
                Text("The game starts when everyone has joined. Send the others the code (they tap Play online, then Join with a code), or invite friends: one tap on their notification puts them in the game.")
                    .font(.fellItalic(14, .footnote))
                    .foregroundStyle(Theme.muted)
            }
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPanel()
    }

    /// Someone asked to end the game: this player's answer, or who it's still waiting on.
    @ViewBuilder private func endVoteRow(_ vote: EndVote) -> some View {
        let names = game.session.names
        let asker = vote.proposer == game.localSeat ? "You" : names[vote.proposer]
        VStack(alignment: .leading, spacing: 8) {
            if game.endVoteWaitsOnMe {
                Label("\(asker) asked to end this game. If everyone agrees, it closes for everyone.", systemImage: "flag.slash")
                    .font(.fell(17, .body))
                HStack(spacing: 8) {
                    Button("Agree to end", systemImage: "checkmark") { game.answerEnd(agree: true) }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                        .accessibilityHint("If everyone agrees, the game ends with no winner")
                    Button("Keep playing", systemImage: "arrow.uturn.backward") { game.answerEnd(agree: false) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .accessibilityHint("The game carries on and the request is dropped")
                }
            } else {
                let waiting = game.endVoteWaitingOn.map { $0 == game.localSeat ? "you" : names[$0] }
                Label("\(asker) asked to end this game. Waiting for \(ListFormatter.localizedString(byJoining: waiting)) to agree.",
                      systemImage: "flag.slash")
                    .font(.fell(16, .subheadline))
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.honey.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
    }

    private func waitingText(_ seat: Int, _ name: String, _ s: GameState) -> String {
        if game.openSeats.contains(seat) { return "Waiting for a player to join seat \(seat + 1)" }
        if s.phase.isFollowing { return "\(name) is deciding on follows" }
        if case .choosingMission = s.phase { return "\(name) is picking a mission" }
        return "Waiting for \(name)"
    }
}

/// Time left, ticking each second (each minute when it's more than an hour away).
struct Countdown: View {
    let deadline: Date
    let prefix: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, deadline.timeIntervalSince(context.date))
            Text("\(prefix) \(Self.format(left))")
                .font(.fellItalic(15, .subheadline))
                .monospacedDigit()
                .foregroundStyle(left < 600 ? Theme.accent : Theme.muted)
                .accessibilityLabel("\(prefix) \(Self.spoken(left))")
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t)
        if s >= 3600 { return "\(s / 3600)h \(String(format: "%02d", (s % 3600) / 60))m" }
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func spoken(_ t: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .full
        f.allowedUnits = t >= 3600 ? [.hour, .minute] : [.minute, .second]
        return f.string(from: t) ?? ""
    }
}

/// Online, while the others pick their missions (each picks on their own device).
struct OnlineWaitingView: View {
    let game: OnlineGame
    let onLeave: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("Back to the Play screen", systemImage: "chevron.left", action: onLeave)
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44)
                    Spacer()
                }
                Text("Picking missions")
                    .font(Fell.title(32, relativeTo: .title))
                    .foregroundStyle(Theme.ink)
                Text("Everyone keeps one secret mission, in seat order. The game starts when the last player has picked.")
                    .font(.fell(18))
                    .foregroundStyle(Theme.muted)
                OnlineBar(game: game)
                ForEach(game.session.state.players.indices, id: \.self) { seat in
                    let picked = seat == game.localSeat ? game.session.state.players[seat].mission != nil
                        : { if case .choosingMission(let s) = game.session.state.phase { return seat < s } else { return true } }()
                    let presence = game.presence(seat)
                    HStack(spacing: 10) {
                        BeeToken(color: game.session.color(seat), size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(game.session.names[seat]).font(.fellCaps(19, .headline))
                            Label(presence.text, systemImage: presence.symbol).font(.fell(14, .caption)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Image(systemName: picked ? "checkmark.seal.fill" : "seal")
                            .foregroundStyle(picked ? Theme.accent : Theme.muted)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(game.session.names[seat]), \(presence.text), \(picked ? "mission picked" : "still picking")")
                }
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}



/// Game Center friends to invite to a game that still has open seats. Each gets a notification
/// that opens the lobby with this game, ready to pick a hive. Only people who can be invited are
/// listed: friends whose device has the app (and allowed notifications), not already in the game.
/// Those already invited are named above the list, not offered again.
struct FriendInviteView: View {
    let game: OnlineGame
    @Environment(\.dismiss) private var dismiss
    @Environment(OnlineHub.self) private var hub
    @State private var friends: [GKPlayer] = []
    @State private var reachable: Set<String> = []
    @State private var picked: Set<String> = []
    @State private var invited: [String: String] = [:]
    @State private var problem: String?
    @State private var loading = true
    @State private var sending = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.fell(16, .subheadline))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.honey.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !invited.isEmpty {
                        Label("Invited: " + ListFormatter.localizedString(byJoining: invited.values.sorted()), systemImage: "checkmark.circle.fill")
                            .font(.fell(16, .subheadline))
                            .foregroundStyle(Theme.muted)
                    }
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(30)
                    } else if invitableFriends.isEmpty, recent.isEmpty {
                        if problem == nil {
                            Text(invited.isEmpty ? "None of your friends can be invited from here yet. Send them the join code instead."
                                 : "Nobody else to invite from here. Send the join code to anyone else.")
                                .font(.fellItalic(17, .body)).foregroundStyle(Theme.muted)
                        }
                        if let code = game.joinCode {
                            ShareLink(item: "Join my Bee Kingdom game: open Play online, tap Join with a code, and type \(code).") {
                                Label("Send the code", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PaperButtonStyle(kind: .honey))
                        }
                    } else {
                        if picked.isEmpty {
                            Text("Tap the people to invite, then Invite.")
                                .font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
                        }
                        if !recent.isEmpty {
                            SectionLabel(title: "Played with before")
                            ForEach(recent) { p in row(id: p.player, name: p.name, photo: nil) }
                            if !invitableFriends.isEmpty { SectionLabel(title: "Game Center friends").padding(.top, 8) }
                        }
                        ForEach(invitableFriends, id: \.teamPlayerID) { friend in row(id: friend.teamPlayerID, name: friend.displayName, photo: friend) }
                        Text("Friends missing? Game Center only lists those who've opened Play online in this version and allowed it to see their friends, and they need to have allowed notifications. Seats go to whoever joins first.")
                            .font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                    }
                }
                .foregroundStyle(Theme.ink)
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Invite friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Cancel drops the people picked; once invites have gone and nothing more is picked,
                // there's nothing to drop and the sheet closes with Done.
                ToolbarItem(placement: .cancellationAction) {
                    if !picked.isEmpty || invited.isEmpty { Button("Cancel") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else if !picked.isEmpty {
                        Button("Invite \(picked.count)") { Task { await send() } }
                    } else if !invited.isEmpty {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .task { await load() }
        }
        .presentationBackground(Theme.background)
    }

    /// Players already in this game.
    private var seated: Set<String> { Set(game.game.seats.compactMap(\.player)) }

    /// Whether this person can be invited now: their device can take it, they're not in the game
    /// and haven't been invited from here already.
    private func invitable(_ id: String) -> Bool {
        reachable.contains(id) && !seated.contains(id) && invited[id] == nil
    }

    private var invitableFriends: [GKPlayer] { friends.filter { invitable($0.teamPlayerID) } }

    /// People played with before who can be invited and aren't Game Center friends (they're listed there).
    private var recent: [RecentPlayer] {
        let friendIDs = Set(friends.map(\.teamPlayerID))
        return candidates.filter { !friendIDs.contains($0.player) && invitable($0.player) }
    }

    /// Everyone played with before who isn't in this game: whose devices to ask the server about.
    private var candidates: [RecentPlayer] { hub.recentPlayers.filter { !seated.contains($0.player) } }

    private func row(id: String, name: String, photo: GKPlayer?) -> some View {
        let on = picked.contains(id)
        return Button {
            if on { picked.remove(id) } else { picked.insert(id) }
        } label: {
            HStack(spacing: 12) {
                FriendPhoto(name: name, player: photo)
                Text(name).font(.fell(18, .body))
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? Theme.accent : Theme.line)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(on ? "Picked" : "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func load() async {
        defer { loading = false }
        let me = GKLocalPlayer.local
        if !me.isAuthenticated {
            problem = "Sign in to Game Center (in Settings, under Game Center) to invite your friends."
        } else {
            do {
                let status = try await me.loadFriendsAuthorizationStatus()
                if status == .denied || status == .restricted {
                    problem = "Bee Kingdom can't see your Game Center friends. You can allow it in Settings, under Game Center."
                } else {
                    friends = try await me.loadFriends().sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
                }
            } catch {
                problem = "Couldn't load your Game Center friends: \(error.localizedDescription)"
            }
        }
        let friendIDs = Set(friends.map(\.teamPlayerID))
        let ids = friends.map(\.teamPlayerID) + candidates.map(\.player).filter { !friendIDs.contains($0) }
        guard !ids.isEmpty else { return }
        do { reachable = try await BeeServer.reachable(ids) } catch {
            problem = "Couldn't reach the game server: \(error.localizedDescription)"
        }
    }

    /// The name shown for someone picked, for the "Invited" line.
    private func name(of id: String) -> String {
        friends.first { $0.teamPlayerID == id }?.displayName ?? hub.recentPlayers.first { $0.player == id }?.name ?? ""
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            let sent = Set(try await BeeServer.invite(game.seat, players: Array(picked)))
            for id in sent { invited[id] = name(of: id) }
            let missed = picked.subtracting(sent)
            picked = []
            problem = missed.isEmpty ? nil : "Some invites couldn't be sent. Send them the join code instead."
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// A small round outlined button face: an icon only, 44 points to tap.
private struct RoundIcon: View {
    let systemImage: String
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .overlay(Circle().strokeBorder(Theme.muted.opacity(0.6), lineWidth: 1.5))
            .contentShape(Circle())
    }
}

/// A Game Center friend's photo, or their initial while it loads (or if they have none).
private struct FriendPhoto: View {
    let name: String
    let player: GKPlayer?
    @State private var photo: UIImage?

    var body: some View {
        ZStack {
            Circle().fill(Theme.honey.opacity(0.35))
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().clipShape(Circle())
            } else {
                Text(String(name.prefix(1))).font(.fellCaps(18, .body))
            }
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
        .task { if let player { photo = try? await player.loadPhoto(for: .small) } }
    }
}
