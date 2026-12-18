import SwiftUI

/// The start screen: carry on with the saved game, play online, pass and play, or solo.
struct PlayScreen: View {
    @Environment(GameData.self) private var data
    @Environment(OnlineHub.self) private var online
    @State private var showingOnline = false
    @State private var session: GameSession?
    @State private var saved: GameSession?
    @State private var settingUp = false
    @State private var settingUpSolo = false
    @State private var launchArgsRead = false
    @State private var showingRules = false
    @State private var showingWalkthrough = false
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.tgHome) private var home
    /// The hive painted at the top: a different one, picked at random, each time Bee Kingdom opens.
    @AppStorage("startHive") private var lastHive = ""
    @State private var startHive: String?

    var body: some View {
        // On the iPad the painting and the buttons sit side by side, so nothing scrolls.
        let page = hSize == .regular ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 18))
        NavigationStack {
            ScrollView {
                page {
                    if let skep = Paintings.image("art/hives/\(startHive ?? (lastHive.isEmpty ? "heather" : lastHive)).jpg") {
                        Image(uiImage: skep)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: hSize == .regular ? 420 : 320)
                            .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 190))
                            .blendMode(.multiply)
                            .accessibilityHidden(true)
                    }
                  VStack(spacing: 18) {
                    Text("Grow your hive, send bees out to the meadows, and claim the best flowers before the other hives do.")
                        .font(.custom(Fell.roman, size: 19, relativeTo: .body))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)

                    VStack(spacing: 10) {
                        if let saved, saved.state.result == nil {
                            BigButton(title: saved.isSolo ? "Carry on: \(saved.names[0]) vs. the wasps"
                                      : "Carry on: " + ListFormatter.localizedString(byJoining: saved.names), kind: .honey) {
                                session = saved
                            }
                            .accessibilityHint("Turn \(saved.state.turn) of the saved game")
                        }
                        if let waiting = online.waitingOnMe {
                            BigButton(title: "Your move: " + waiting.summary.title.lowercased(), kind: .honey) {
                                online.open = waiting
                            }
                            .accessibilityHint("Opens the online game waiting on you")
                        }
                        BigButton(title: Device.isPad ? "Play online · each on their own device" : "Play online · each on their phone", kind: .primary) { showingOnline = true }
                            .accessibilityHint("Start a game and invite family, or join one")
                        HStack(spacing: 10) {
                            BigButton(title: "Pass and play", kind: .outline) { settingUp = true }
                            BigButton(title: "Solo vs. wasps", kind: .outline) { settingUpSolo = true }
                        }
                    }
                    .padding(16)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.08), radius: 10, y: 6)

                    Button { showingRules = true } label: {
                        Label("How to play", systemImage: "book")
                            .font(.custom(Fell.smallCaps, size: 19, relativeTo: .headline))
                            .foregroundStyle(Theme.accent)
                            .frame(minHeight: 44)
                    }
                    .accessibilityHint("The rules, and a short walkthrough in pictures")
                  }
                  .frame(maxWidth: hSize == .regular ? 460 : nil)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, hSize == .regular ? 40 : 0)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle("Bee Kingdom")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // An HStack, not a Label: on iOS 26 a toolbar Label shows only its icon.
                    Button(action: home) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").fontWeight(.semibold)
                            Text("TarGames").font(.fell(17, .body))
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 44)
                    }
                    .tint(Theme.ink)
                    .accessibilityLabel("Back to TarGames")
                }
            }
        }
        .onAppear(perform: load)
        .onAppear(perform: pickStartHive)
        .sheet(isPresented: $showingRules) {
            RulesScreen(cards: data.cards)
                .presentationBackground(Theme.background)
        }
        .fullScreenCover(isPresented: $showingWalkthrough) {
            Walkthrough(cards: data.cards, doneLabel: "Done") { showingWalkthrough = false }
        }
        .sheet(isPresented: $showingOnline) {
            OnlineLobbyView(cards: data.cards, onClose: { showingOnline = false })
                .onlineGameCover(online)
        }
        .onlineGameCover(online, enabled: !showingOnline)
        // A friend's invite was tapped: the lobby opens and joins that game.
        .sheet(isPresented: $settingUp) {
            NewGameView(cards: data.cards, onStart: { players, watches in
                settingUp = false
                let new = GameSession.new(cards: data.cards, players: players, watches: watches)
                saved = new
                session = new
            }, onCancel: { settingUp = false })
        }
        .sheet(isPresented: $settingUpSolo) {
            SoloSetupView(cards: data.cards, onStart: { name, hive, strength in
                settingUpSolo = false
                let new = GameSession.newSolo(cards: data.cards, name: name, hive: hive, strength: strength)
                saved = new
                session = new
            }, onCancel: { settingUpSolo = false })
        }
        .fullScreenCover(item: $session, onDismiss: load) { session in
            GameFlowView(session: session, onLeave: { self.session = nil }, onFinished: {
                GameSession.deleteSave()
                self.session = nil
            })
        }
    }

    private func pickStartHive() {
        guard startHive == nil else { return }
        let ids = data.cards.hives.map(\.id).filter { $0 != lastHive }
        guard let pick = ids.randomElement() else { return }
        startHive = pick
        lastHive = pick
    }

    private func load() {
        saved = GameSession.restore(cards: data.cards)
        guard session == nil, !launchArgsRead else { return }
        launchArgsRead = true
        // Launch arguments for testing: -demo end | game | mid | crowd | climb | callhome, or solo | solo-mid | solo-end
        // (with -strength 0…3 for the nest, -players 2…4, -firstHive 0…4).
        let args = ProcessInfo.processInfo.arguments
        #if DEBUG
        if let i = args.firstIndex(of: "-stress"), i + 1 < args.count, let n = Int(args[i + 1]) {
            GameSession.stress(cards: data.cards, games: n)
            exit(0)
        }
        if args.contains("-describe-powers") {
            GameSession.printPowerWording(cards: data.cards)
            exit(0)
        }
        // -show rules | walkthrough opens that screen straight away, to look at it.
        if let i = args.firstIndex(of: "-show"), i + 1 < args.count {
            if args[i + 1] == "rules" { showingRules = true } else if args[i + 1] == "walkthrough" { showingWalkthrough = true }
            return
        }
        // -carryOn opens the saved game straight away, to check a save taken from a phone.
        if args.contains("-carryOn"), let saved, saved.state.result == nil {
            session = saved
            return
        }
        #endif
        if let i = args.firstIndex(of: "-demo"), i + 1 < args.count {
            let demo = args[i + 1]
            // -name gives the first player another name, to try a long one.
            var names = ["Ann", "Mia", "Sam", "Lou"]
            if let n = args.firstIndex(of: "-name"), n + 1 < args.count { names[0] = args[n + 1] }
            let count = Int(args.firstIndex(of: "-players").map { args[$0 + 1] } ?? "") ?? 3
            if demo.hasPrefix("solo") {
                let strength = Int(args.firstIndex(of: "-strength").map { args[$0 + 1] } ?? "") ?? 0
                let s = GameSession.newSolo(cards: data.cards, name: names[0], hive: "amber", strength: strength, seed: 7)
                switch demo {
                case "solo-mid": s.autoplay(turns: 6)
                case "solo-end": s.autoplay(); s.recordDemoFinish()
                #if DEBUG
                case "solo-climb": s.stageClimb()
                case "solo-wasps": s.stageWaspDie()
                #endif
                default: break
                }
                saved = s
                session = s
                return
            }
            // -firstHive 0…4 gives the first player that hive (the others follow on), to look at each one.
            let firstHive = Int(args.firstIndex(of: "-firstHive").map { args[$0 + 1] } ?? "") ?? 0
            let hives = data.cards.hives
            // -watches: follow with watch tokens.
            let s = GameSession.new(cards: data.cards, players: (0..<count).map { (names[$0], hives[($0 + firstHive) % hives.count].id) },
                                    watches: args.contains("-watches"), seed: 7)
            switch demo {
            case "end": s.autoplay(); s.recordDemoFinish()
            case "game": s.autoplay(turns: 1)
            case "mid": s.autoplay(turns: 3 * count)
            #if DEBUG
            case "crowd": s.autoplay(turns: 1); s.stageCrowd()
            case "climb": s.autoplay(turns: 1); s.stageClimb()
            case "callhome": s.autoplay(turns: 1); s.stageCallHome()
            case "powers": s.autoplay(turns: 1); s.stagePowers()
            case "goldenrod": s.autoplay(turns: 1); s.stageGoldenrod()
            case "follow": s.autoplay(turns: 1); s.stageFollowFlower()
            #endif
            default: break
            }
            saved = s
            session = s
        }
    }
}

/// A full-width button in the game's `PaperButtonStyle`, so the Play screen's buttons match the table's.
private struct BigButton: View {
    let title: String
    let kind: PaperButtonStyle.Kind
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(PaperButtonStyle(kind: kind, fontSize: 19))
    }
}

extension View {
    /// Shows the online game the hub has open, full screen. Only one place presents it at a time
    /// (the Play screen, or the online lobby sheet while that's up).
    func onlineGameCover(_ hub: OnlineHub, enabled: Bool = true) -> some View {
        fullScreenCover(item: Binding(get: { enabled ? hub.open : nil }, set: { hub.open = $0 })) { game in
            GameFlowView(session: game.session, onLeave: { hub.open = nil }, onFinished: { hub.open = nil })
        }
    }
}
