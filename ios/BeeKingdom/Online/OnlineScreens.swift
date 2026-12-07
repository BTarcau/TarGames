import SwiftUI
import UIKit
import BeeKingdomCore

/// Online play from the Play screen: start a game and invite family, join with a code, or carry
/// on with a game already going.
struct OnlineLobbyView: View {
    @Environment(OnlineHub.self) private var hub
    let cards: CardSet
    let onClose: () -> Void

    @AppStorage("onlineHive") private var hive = "amber"
    @AppStorage("onlinePlayers") private var players = 3
    @AppStorage("onlineFollowEachDie") private var followEachDie = true
    @AppStorage("onlineWatches") private var watches = false
    @State private var codeText = ""
    @State private var working = false
    @State private var problem: String?
    @State private var inviting = false
    @State private var startedCode: Int?
    @State private var removing: MatchRecord?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !hub.isSignedIn {
                        signInNote
                    }
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .font(.fell(16, .subheadline))
                            .foregroundStyle(Theme.ink)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.honey.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !hub.matches.isEmpty { yourGames }
                    newGame
                    joinGame
                    Text("Each player plays on their own iPhone, whenever it's their go. You get a notification when it's your turn, and you can nudge someone who's slow. Follows wait 5 hours and turns 24 hours before the game passes for that player. To stop a game, anyone can ask from the game menu: once everyone agrees, it closes and comes off everyone's list.")
                        .font(.fellItalic(15, .footnote))
                        .foregroundStyle(Theme.muted)
                }
                .padding(16)
                .disabled(working)
            }
            .background(Theme.background)
            .navigationTitle("Play online")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: onClose) }
                ToolbarItem(placement: .primaryAction) {
                    if working || hub.loading { ProgressView() }
                }
            }
            .refreshable { await hub.refresh() }
            .task { await hub.refresh() }
            .sheet(isPresented: $inviting) {
                InviteScreen(players: players) { record in
                    inviting = false
                    hub.started(record, hive: hive, followEachDie: followEachDie, watches: watches)
                } onCancel: { inviting = false }
                .ignoresSafeArea()
            }
            .paperConfirm("Remove this game?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                          message: removing?.isOver == false
                              ? "You leave the game for good and it goes from your list. Anyone else in it carries on, and the game passes for you."
                              : "It goes from your list of online games. This can't be undone.",
                          confirm: "Remove", cancel: "Keep it") {
                if let r = removing { Task { await hub.remove(r) } }
            }
        }
    }

    private var signInNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Sign in to Game Center", systemImage: "person.crop.circle.badge.exclamationmark")
                .font(.fellCaps(20, .headline))
            Text("Online games go through Game Center. Open the Settings app, tap Game Center, and sign in with your Apple Account, then come back here.")
                .font(.fell(16, .subheadline))
                .foregroundStyle(Theme.muted)
            Button("Try again") { Task { await hub.start(); await hub.refresh() } }
                .buttonStyle(PaperButtonStyle(kind: .outline))
        }
        .foregroundStyle(Theme.ink)
        .paperPanel()
    }

    private var yourGames: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Your online games")
            ForEach(hub.matches) { r in
                let line = hub.summary(r)
                HStack(spacing: 10) {
                    Button { hub.open(r) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: r.isOver ? "flag.checkered" : r.isLocalTurn ? "bell.badge.fill" : "hourglass")
                                .foregroundStyle(r.isLocalTurn && !r.isOver ? Theme.accent : Theme.muted)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(line.title).font(.fellCaps(18, .headline)).foregroundStyle(Theme.ink)
                                Text(line.detail).font(.fellItalic(15, .subheadline)).foregroundStyle(r.isLocalTurn && !r.isOver ? Theme.accent : Theme.muted)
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
                    Button("Remove", systemImage: "trash") { removing = r }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44)
                }
                .padding(.horizontal, 10)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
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
            if let startedCode {
                codeCard(startedCode)
            }
            if hub.transport.canInvite {
                Button {
                    inviting = true
                } label: {
                    Label("Invite family", systemImage: "person.2.badge.plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary))
                .accessibilityHint("Opens Game Center to invite friends, or to send an invite in Messages")
            }
            Button {
                Task { await run { startedCode = try await hub.startWithCode(players: players, hive: hive, followEachDie: followEachDie, watches: watches) } }
            } label: {
                Label("Start with a join code", systemImage: "number").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: hub.transport.canInvite ? .outline : .primary))
            .accessibilityHint("Makes a code the others type in to join")
        }
        .paperPanel()
        .disabled(!hub.isSignedIn)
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
                 ? "Nobody waits: each hive sets a watch, and it goes off by itself whenever someone uses that face. Set or change yours on your turn."
                 : followEachDie
                 ? "As at the table: the others decide after every die you use. The game goes back and forth between phones more often."
                 : "Quicker online: you play your whole turn, then the others decide on all your dice at once.")
                .font(.fellItalic(15, .footnote))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func codeCard(_ code: Int) -> some View {
        let shown = JoinCode.text(players: players, code: code)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Join code").font(.fellItalic(15, .subheadline)).foregroundStyle(Theme.muted)
            Text(shown).font(.custom(Fell.smallCaps, size: 40, relativeTo: .largeTitle)).foregroundStyle(Theme.ink)
                .accessibilityLabel("Join code \(shown.map(String.init).joined(separator: " "))")
            ShareLink(item: "Join my Bee Kingdom game: open Play online, tap Join with a code, and type \(shown).") {
                Label("Send the code", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .honey))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.honey.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
    }

    private var joinGame: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Join with a code")
            TextField("5-digit code", text: $codeText)
                .keyboardType(.numberPad)
                .font(.custom(Fell.smallCaps, size: 28, relativeTo: .title))
                .frame(minHeight: 48)
                .padding(.horizontal, 12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
                .accessibilityLabel("Join code")
            Button {
                guard let parsed = JoinCode.parse(codeText) else { problem = "A join code has 5 digits."; return }
                Task { await run { try await hub.join(code: parsed.code, players: parsed.players) } }
            } label: {
                Text("Join").frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .primary))
            .disabled(JoinCode.parse(codeText) == nil)
        }
        .paperPanel()
        .disabled(!hub.isSignedIn)
    }

    private func run(_ work: () async throws -> Void) async {
        working = true
        defer { working = false }
        do { try await work(); problem = nil } catch { problem = error.localizedDescription }
    }
}

/// Join codes: the number of players, then four digits (Game Center's player group).
enum JoinCode {
    static func text(players: Int, code: Int) -> String { "\(players)\(code)" }

    static func parse(_ s: String) -> (players: Int, code: Int)? {
        let digits = s.filter(\.isNumber)
        guard digits.count == 5, let players = Int(String(digits.first!)), (2...4).contains(players),
              let code = Int(digits.dropFirst()) else { return nil }
        return (players, code)
    }
}

/// Choose a hive color.
struct HivePicker: View {
    let cards: CardSet
    @Binding var hive: String

    var body: some View {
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
                    .accessibilityLabel("\(h.name) hive")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

/// Game Center's invite screen.
struct InviteScreen: UIViewControllerRepresentable {
    @Environment(OnlineHub.self) private var hub
    let players: Int
    let onMatch: (MatchRecord) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        if let gc = hub.transport as? GameCenterTransport {
            return gc.inviteScreen(players: players, onMatch: onMatch, onCancel: onCancel)
        }
        return UIViewController()
    }

    func updateUIViewController(_ vc: UIViewController, context: Context) {}
}

// MARK: - On the table

/// Online: who the game is waiting on, how long they have, and ways to nudge them.
struct OnlineBar: View {
    let game: OnlineGame
    @State private var reminded: Set<Int> = []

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
            else if game.pendingEnd == true {
                Label("You asked to end the game. It's sent when the game comes to you.", systemImage: "flag.slash")
                    .font(.fell(16, .subheadline))
                    .foregroundStyle(Theme.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.honey.opacity(0.3), in: RoundedRectangle(cornerRadius: 12))
            }
            if !game.isSetUp {
                Label("Setting up the game…", systemImage: "hourglass").font(.fell(16, .subheadline))
            } else if let seat = s.decider, seat != game.localSeat {
                let name = game.session.names[seat]
                HStack(alignment: .center, spacing: 8) {
                    BeeToken(color: game.session.color(seat), size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(waitingText(seat, name, s)).font(.fell(17, .body))
                        if let deadline = game.deadline, !game.openSeats.contains(seat) {
                            Countdown(deadline: deadline, prefix: "Passes for them in")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                if !game.openSeats.contains(seat) { HStack(spacing: 8) {
                    Button(reminded.contains(seat) ? "Reminded" : "Remind", systemImage: reminded.contains(seat) ? "checkmark" : "bell") {
                        Task { if await game.remind(seat) { reminded.insert(seat) } }
                    }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                    .disabled(reminded.contains(seat) || game.openSeats.contains(seat))
                    .accessibilityHint("Sends \(name) a notification that the game is waiting")
                    ShareLink(item: "\(name), it's your go in Bee Kingdom!") {
                        Label("Text", systemImage: "message")
                    }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                    .accessibilityHint("Write \(name) a message that it's their go")
                } }
            } else if s.decider == game.localSeat, let deadline = game.deadline, s.phase.isFollowing || s.phase == .playing {
                Countdown(deadline: deadline, prefix: s.phase.isFollowing ? "Your follows pass in" : "Your turn ends by itself in")
            }
            if !game.openSeats.isEmpty, let code = game.joinCode {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Join code").font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
                        Text(code).font(.custom(Fell.smallCaps, size: 30, relativeTo: .title))
                            .accessibilityLabel("Join code \(code.map(String.init).joined(separator: " "))")
                    }
                    Spacer(minLength: 0)
                    ShareLink(item: "Join my Bee Kingdom game: open Play online, tap Join with a code, and type \(code).") {
                        Label("Send", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                }
            }
            if !game.openSeats.isEmpty {
                Text(game.openSeats.count == 1 ? "1 seat still to fill: the game goes on as they join." : "\(game.openSeats.count) seats still to fill: the game goes on as they join.")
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
                Label("\(asker) asked to end this game. If everyone agrees, it closes on every phone.", systemImage: "flag.slash")
                    .font(.fell(17, .body))
                HStack(spacing: 8) {
                    Button("Agree to end", systemImage: "checkmark") { game.answerEnd(agree: true) }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                        .accessibilityHint("If everyone agrees, the game ends with no winner")
                    Button("Keep playing", systemImage: "arrow.uturn.backward") { game.answerEnd(agree: false) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .accessibilityHint("The game carries on and the request is dropped")
                }
            } else if let answer = game.pendingEnd {
                Label(answer ? "You agreed to end the game. Your answer goes in when the game comes to you."
                             : "You chose to keep playing. That goes in when the game comes to you.", systemImage: "flag.slash")
                    .font(.fell(16, .subheadline))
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

/// Online, while the others pick their missions (each picks on their own phone).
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


