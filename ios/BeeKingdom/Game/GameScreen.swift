import SwiftUI
import BeeKingdomCore

/// Which screen the game shows: hand-over, mission pick, the table, or the end.
struct GameFlowView: View {
    @Bindable var session: GameSession
    let onLeave: () -> Void
    let onFinished: () -> Void
    /// The pictures shown before a first game on this phone, whichever way the game was started
    /// (a new game here, an invitation, a join code).
    @AppStorage(Walkthrough.seenKey) private var walkthroughSeen = false

    var body: some View {
        Group {
            if !walkthroughSeen, session.state.result == nil, session.online?.isEndedEarly != true, !Walkthrough.skippedForTesting {
                Walkthrough(cards: session.cards, rules: session.engine.rules) {
                    withAnimation(.easeInOut(duration: 0.3)) { walkthroughSeen = true }
                }
                .transition(.opacity)
            } else if session.online?.isEndedEarly == true {
                // Everyone agreed to end it: the hub closes it and takes it off the list.
                Color.clear.onAppear(perform: onFinished)
            } else if session.state.result != nil {
                EndScreen(session: session, onDone: onFinished)
            } else if let online = session.online, !online.isSetUp || (session.state.isChoosingMission && session.decider != session.viewer) {
                OnlineWaitingView(game: online, onLeave: onLeave)
            } else if session.needsHandoff, !session.holdHandoff, let seat = session.decider {
                HandoffView(name: session.names[seat], color: session.color(seat), reason: handoffReason(seat),
                            passLabel: session.state.isFollowing ? "\(session.names[seat]) passes" : nil,
                            onPass: { session.apply(.pass, by: seat) }) {
                    session.takePhone()
                }
                .overlay(alignment: .topLeading) { leaveButton }
            } else if session.state.isChoosingMission, let seat = session.decider {
                MissionPickView(session: session, seat: seat)
            } else {
                // Quitting a game on this phone deletes its save, the same as finishing it.
                GameScreen(session: session, onLeave: onLeave, onQuit: onFinished)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: session.rollTick)
        .sensoryFeedback(.success, trigger: session.claimTick)
        .sensoryFeedback(.success, trigger: session.winTick)
        .sensoryFeedback(.warning, trigger: session.online?.yourTurnTick ?? 0)
        .onChange(of: session.online?.yourTurnTick ?? 0) { session.online?.announceYourTurn() }
        .onChange(of: session.rollTick) {
            // The wasps' dice aren't thrown on screen; give them a rattle.
            if session.showingNest { Sound.dice([(0, 0.6), (0.07, 0.4), (0.16, 0.25)]) }
        }
        // A bee hops up a claim track: a short, high buzz, and the tap of it landing on the step.
        .onChange(of: session.stepTick) {
            Sound.hop.play()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.2))
                Sound.step.play()
            }
        }
        .onChange(of: session.nectarTick) { Sound.nectar.play() }
        .onChange(of: session.pollenTick) { Sound.pollen.play() }
        .onChange(of: session.claimTick) { Sound.claim.play() }
        .onChange(of: session.winTick) { Sound.win.play() }
    }

    /// A small labelled door, like Leave in the game menu: not a close button, since it leaves
    /// the whole game.
    private var leaveButton: some View {
        Button(action: onLeave) {
            Label("Leave", systemImage: "door.left.hand.open")
                .font(.fell(16, .subheadline))
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 6)
        .accessibilityLabel("Leave the game")
        .accessibilityHint("The game is saved, so you can carry on later")
    }

    private func handoffReason(_ seat: Int) -> String {
        let s = session.state
        if s.isChoosingMission { return "Time to pick a secret mission. Keep the screen to yourself." }
        if let face = s.followingFace {
            let cost = s.followCost ?? 0
            let price = cost == 0 ? "for free" : "for \(cost) Pollen"
            let what = session.describer.lowerFirst(session.describer.faceText(face))
            // Say whose turn it still is: this screen looks like the turn has moved on.
            let active = session.names[s.active]
            return "It's still \(active)'s turn. They used \(session.describer.faceName(face)): \(what) You can copy it \(price), or pass. \(active) carries on after that."
        }
        if s.dice.contains(where: \.used) { return "Back to your turn: carry on with your dice." }
        return s.turn <= 1 ? "You go first. Roll up!" : "It's your turn."
    }
}

/// The table: scores, meadows, dice and the comb, and the hive of whoever holds the phone.
struct GameScreen: View {
    @Bindable var session: GameSession
    let onLeave: () -> Void
    /// Solo and pass-and-play: give up the game and delete its save.
    var onQuit: () -> Void = {}

    private struct DiePick: Identifiable {
        let index: Int
        /// Only the moves on this card of the deck.
        var page: String? = nil
        var id: Int { index }
    }
    @State private var pickingDie: DiePick?
    private struct WatchPick: Identifiable {
        let seat: Int
        /// Solo, from End turn: the sheet's button ends the turn.
        var endsTurn = false
        var id: Int { seat }
    }
    /// The hive whose watch is being set.
    @State private var watching: WatchPick?
    @State private var showReroll = false
    /// The raid box opens at half height, and goes tall when its words need the room.
    @State private var waspSheetDetent: PresentationDetent = .medium
    @State private var showPress = false
    @State private var showLog = false
    @State private var showRules = false
    @State private var missionShown = false
    @State private var confirmEnd = false
    @State private var confirmQuit = false
    @State private var confirmQuitHere = false
    @State private var confirmEndEarly = false
    /// A die move that would bring nothing, waiting for "use it anyway".
    @State private var wasted: WastedDie?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var hSize
    /// The room the table has. A wide one (an iPad on its side) shows everything at once.
    @State private var room = UIScreen.main.bounds.size
    @Namespace private var waspSpace
    @Namespace private var diceSpace
    /// The dice thrown in 3D right now.
    @State private var toss: DiceThrow?
    @State private var inTheAir: Set<Int> = []
    /// Where each die sits in the tray, and each meadow on the table (window points).
    @State private var slots: [Int: CGRect] = [:]
    @State private var meadowFrames: [Int: CGRect] = [:]
    @State private var trayTop: CGFloat = 0
    /// The die in hand: the deck shows where it can go.
    @State private var aiming: Int?
    /// The meadow being looked at in the deck, with no die in hand.
    @State private var browsing: Int?
    /// The deck's card in front.
    @State private var deckPage: String?
    /// Where the table should scroll to next ("top", "hive" where a move's result shows, or "meadows").
    @State private var scrollTarget: String?
    /// Following: the deck's card in front, and whether the plain list was asked for instead.
    @State private var followPage: String?
    @State private var followAsList = false
    @State private var flight: BeeFlight?
    /// The bee was already flown onto its card when it was picked: make the move without flying it again.
    @State private var beeFlew = false
    /// The seal stamped on the table after a claim, for a moment.
    @State private var stamp: (id: Int, claim: GameSession.Claim)?
    /// The height of your hive on the phone's table, to scroll it into view whole.
    @State private var hiveHeight: CGFloat = 0
    /// How much of the hive the iPad shows above the dice.
    @State private var hiveShown: CGFloat = 0
    /// iPad: the die in hand's cards are shown big in the middle (a card was tapped), not the table.
    @State private var bigDeck = false

    /// What's drawn: partway through the wasps' turn while it plays out.
    private var state: GameState { session.shown }
    private var viewer: Int { session.viewer ?? state.active }
    private var isMyTurn: Bool { state.phase == .playing && viewer == state.active && !session.showingNest }
    private var legal: [Action] { session.legal(for: viewer) }
    private var d: Describer { session.describer }

    var body: some View {
        Group {
            // Three columns can't hold the accessibility text sizes: the iPad's table stops at the
            // largest ordinary one.
            if wide { padTable.dynamicTypeSize(...DynamicTypeSize.xxxLarge) } else { phoneTable }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { room = $0 }
        .background(Theme.background.ignoresSafeArea())
        // The table scrolls under the clock otherwise.
        .overlay(alignment: .top) {
            GeometryReader { geo in
                Theme.background.frame(height: geo.safeAreaInsets.top).ignoresSafeArea()
            }
            .allowsHitTesting(false)
        }
        .overlay { if session.showingNest { skipCatcher } }
        .overlay {
            if overlayDeckOpen {
                deck.transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: overlayDeckOpen)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if wide { EmptyView() } else if session.showingNest { waspBanner } else if isMyTurn { tray }
        }

        .overlay {
            ZStack {
                if let toss {
                    DiceThrowView(toss: toss) { landed() }
                }
                if let flight { BeeFlightView(flight: flight) }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .overlay {
            if let stamp {
                ClaimStamp(name: session.names[stamp.claim.seat], meadow: session.engine.meadow(stamp.claim.meadow).name,
                           points: session.engine.value(stamp.claim.meadow), color: session.color(stamp.claim.seat),
                           reduceMotion: reduceMotion)
                    .id(stamp.id)
                    .transition(.opacity)
            }
        }
        // The player's hive color around the edge of the screen, over the tray too.
        .overlay { PlayerFrame(color: session.color(viewer)) }
        .onChange(of: session.claimTick) { stampClaim() }
        .onReceive(NotificationCenter.default.publisher(for: .deviceShaken)) { _ in throwDice() }
        .onChange(of: session.rerollTick) { throwRerolled() }
        .onChange(of: state.turn) { aiming = nil; browsing = nil; bigDeck = false }
        .onChange(of: state.followingFace) { followAsList = false; followPage = nil }
        .onChange(of: session.showingNest) { _, showing in if showing { aiming = nil; browsing = nil } }
        .onAppear { session.reduceMotion = reduceMotion }
        #if DEBUG
        // -aim N: picks die N up as the table appears and prints how long its moves took to work
        // out, to measure a game taken from a phone.
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            guard let k = args.firstIndex(of: "-aim"), k + 1 < args.count, let i = Int(args[k + 1]) else { return }
            let clock = ContinuousClock()
            var n = 0
            let t1 = clock.measure { n = legal.count }
            var pageCount = 0, choiceCount = 0
            let t2 = clock.measure { let p = pages(forDie: i); pageCount = p.count; choiceCount = p.reduce(0) { $0 + $1.choices.count } }
            print("TIMING legal \(n) moves \(t1); pages(forDie: \(i)) \(pageCount) pages \(choiceCount) choices \(t2)")
            session.thrownTurn = state.turn
            pick(die: i, at: nil)
        }
        #endif
        .onChange(of: reduceMotion) { session.reduceMotion = reduceMotion }
        .sheet(isPresented: waspDieBinding) {
            // Half height, unless big type makes it taller: then it opens as tall as it needs,
            // and scrolls if even that isn't enough.
            waspDieSheet
                .presentationDetents([.medium, .large], selection: $waspSheetDetent)
                .presentationBackground(Theme.panel)
                .interactiveDismissDisabled()
        }
        .sheet(item: $pickingDie) { pick in
            dieSheet(pick.index, page: pick.page)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.panel)
        }
        .sheet(isPresented: followBinding) {
            followSheet
                .presentationDetents(followUsesDeck ? [.large] : [.medium, .large])
                // iPad: the cards to copy onto get a page's room, not a small form's.
                .modifier(PageSized(on: wide && followUsesDeck))
                .presentationBackground(Theme.panel)
                .interactiveDismissDisabled()
        }
        // Online: a watch of yours went off (while you were away, or watching the others play).
        // The first thing you see, before anything else on the table.
        .overlay {
            if let online = session.online, !online.news.isEmpty, !session.showingNest {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                        .accessibilityHidden(true)
                    WatchNewsCard(game: online) { watching = WatchPick(seat: viewer) }
                        .padding(20)
                        .frame(maxWidth: 520)
                        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: session.online?.news.count ?? 0)
        .sensoryFeedback(.success, trigger: session.online?.newsTick ?? 0)
        .sheet(item: $watching) { pick in
            WatchSheet(session: session, seat: pick.seat, endsTurn: pick.endsTurn) { watching = nil }
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.panel)
        }
        .sheet(isPresented: $showReroll) {
            let sheet = RerollSheet(session: session, seat: viewer, big: wide) { showReroll = false }
                .presentationBackground(Theme.panel)
            // iPad: bigger, and only as tall as the sheet's words and dice.
            if wide {
                sheet.presentationSizing(.form.fitted(horizontal: false, vertical: true))
            } else {
                sheet.presentationDetents([.medium])
            }
        }
        .sheet(isPresented: $showPress) {
            PressSheet(session: session, seat: viewer) { showPress = false }
                .presentationDetents([.large])
                .presentationBackground(Theme.panel)
        }
        .sheet(isPresented: $showLog) {
            LogSheet(session: session)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.background)
        }
        .sheet(isPresented: $showRules) {
            RulesScreen(cards: session.cards, rules: session.engine.rules)
                .presentationBackground(Theme.background)
        }
        .paperConfirm("End your turn?", isPresented: $confirmEnd,
                      message: {
                          let left = state.dice.filter { !$0.used }.count
                          return "You still have \(left) \(left == 1 ? "die" : "dice") to use."
                      }(),
                      confirm: "End turn") { finishTurn() }
        .paperConfirm("This die won't do anything", isPresented: Binding(get: { wasted != nil }, set: { if !$0 { wasted = nil } }),
                      message: (wasted?.why ?? "") + " Use it anyway?",
                      confirm: "Use it anyway", cancel: "Choose again") {
            if let w = wasted { wasted = nil; perform(w.action, die: w.die) }
        }
        .paperConfirm("Ask to end the game?", isPresented: $confirmEndEarly,
                      message: "If everyone agrees, the game closes on every \(Device.name) and comes off your lists, ready to start a new one. One \"keep playing\" and it carries on.",
                      confirm: "Ask everyone", cancel: "Keep playing") {
            session.online?.proposeEnd()
        }
        .paperConfirm("Quit this game?", isPresented: $confirmQuit,
                      message: "You leave the online game. The others carry on, and the game passes for you from now on. If you change your mind, someone still playing can give you a code to get back in.",
                      confirm: "Quit the game", cancel: "Stay in") {
            Task { await session.online?.quit(); onLeave() }
        }
        .paperConfirm("Quit this game?", isPresented: $confirmQuitHere,
                      message: session.isSolo ? "The game against the wasps ends here and isn't saved. It doesn't count as a win or a loss."
                                              : "The game ends here for everyone at this \(Device.name) and isn't saved. It doesn't count as a win or a loss.",
                      confirm: "Quit the game", cancel: "Keep playing") {
            onQuit()
        }
    }

    // MARK: the phone's table: one column to scroll, the tray pinned below

    /// The meadows come first, under the header: with the tray up at the start of a turn (on a
    /// 393 × 852 phone, six meadows in two rows), they fit above it without scrolling. Your hive
    /// is next, then the other hives' scores and the log.
    private var phoneTable: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header.id("top")
                if let online = session.online { OnlineBar(game: online) }
                meadows.id("meadows")
                if session.isSolo { NestPanel(session: session, waspSpace: waspSpace).id("nest") }
                // On your turn your dice are in the tray at the bottom.
                if !isMyTurn { diceTable }
                // Your own hive is what you watch: what you have, and what your moves bring in.
                HiveMat(session: session, seat: viewer, missionShown: $missionShown, onMeadow: tapMeadow,
                        onWatch: session.canChangeWatch(viewer) ? { watching = WatchPick(seat: viewer) } : nil,
                        gathering: gatheringInHand)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hiveHeight = $0 }
                    .id("hive")
                scoreChips
                recentLog
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 28)
        }
        .onChange(of: session.showingNest) { _, showing in
            // The wasps' turn happens on the meadows, with the nest just below them.
            if showing { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { proxy.scrollTo("meadows", anchor: .top) } }
        }
        // A turn of your own starts with the table in view.
        .onChange(of: state.turn) { if isMyTurn { scrollTarget = "top" } }
        .onChange(of: scrollTarget) { _, target in
            guard let target else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: anchor(for: target)) }
            scrollTarget = nil
        }
        }
    }

    /// Where a scroll target lands. Your hive sits at the bottom of the room above the tray, with
    /// the meadows above it, so a move's result (the hive's top lines) is in view; a hive too tall
    /// for that is shown from its top.
    private func anchor(for target: String) -> UnitPoint {
        guard target == "hive" else { return .top }
        let space = trayTop > 200 ? trayTop - 70 : room.height * 0.6
        return hiveHeight > 0 && hiveHeight < space ? .bottom : .top
    }

    // MARK: the iPad's table: everything on one screen, on its side

    private var wide: Bool { hSize == .regular && room.width >= 900 && room.width > room.height }

    private var padColumns: Int { let n = state.table.count; return n <= 3 ? max(1, n) : (n + 1) / 2 }
    private var padRows: Int { state.table.count <= 3 ? 1 : 2 }

    /// The card width the room's height allows, with `under` points below each card.
    private func cardByHeight(under: CGFloat) -> CGFloat {
        let row = (room.height - 60 - CGFloat(padRows - 1) * 12) / CGFloat(padRows)
        return floor((row - MeadowSlot.trackHeight - 10 - under) * 5 / 7)
    }

    /// Too little room under each card for a die's moves (every iPad but the biggest): a die in
    /// hand opens its cards big in the middle instead, so no button ends up under the next card.
    private var padCrowded: Bool { cardByHeight(under: 100) < 200 }

    /// What's under each meadow on the iPad: its power in words, and on the biggest iPad the
    /// moves of the die in hand.
    private var underCard: CGFloat { padCrowded ? 74 : 100 }

    /// The meadows get what their cards can use; the columns either side share the rest, the
    /// right one (your hive and dice) the larger share.
    private var padSides: (left: CGFloat, right: CGFloat) {
        let card = min(250, cardByHeight(under: underCard))
        let need = CGFloat(padColumns) * card + CGFloat(padColumns - 1) * 14
        // Where a die's cards open big in the middle, the middle keeps room for a good-sized card.
        let spare = room.width - 64 - max(need, padCrowded ? 400 : 0)
        let left = min(380, max(280, floor(spare * 0.45)))
        let right = min(520, max(300, floor(spare - left)))
        return (left, right)
    }

    /// Scores and the log on the left; the meadows in the middle; your hive and dice on the right.
    private var padTable: some View {
        let sides = padSides
        return HStack(alignment: .top, spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if let online = session.online { OnlineBar(game: online) }
                    scoreChips
                    if session.isSolo { NestPanel(session: session, waspSpace: waspSpace) }
                    recentLog
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .frame(width: sides.left)
            padCentre
                .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: padDeckShown)
            VStack(spacing: 12) {
                // The hive as tall as it is, the dice right under it; a hive too tall for the
                // room scrolls.
                ScrollViewReader { hiveScroll in
                ScrollView {
                    HiveMat(session: session, seat: viewer, missionShown: $missionShown, onMeadow: tapMeadow,
                            onWatch: session.canChangeWatch(viewer) ? { watching = WatchPick(seat: viewer) } : nil,
                            large: true, showsLastMove: false, gathering: gatheringInHand)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hiveHeight = $0 }
                        .id("hive-top")
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                }
                .scrollIndicators(hiveCut ? .visible : .hidden)
                .scrollBounceBehavior(.basedOnSize)
                // Cut short by the dice: it fades out at the bottom instead of ending mid-line,
                // and scrolls for the rest.
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        if hiveCut {
                            LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                                .frame(height: 44)
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { hiveShown = $0 }
                // A die that gathers in hand: the Nectar and Pollen rows come into view, where
                // they glow; put back, the hive goes back to its top.
                .onChange(of: gatheringInHand) { _, now in
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                        if now != nil { hiveScroll.scrollTo(HiveMat.storesID, anchor: .center) }
                        else { hiveScroll.scrollTo("hive-top", anchor: .top) }
                    }
                }
                }
                .padding(.horizontal, -4)
                .frame(maxHeight: hiveHeight > 0 ? hiveHeight + 12 : .infinity)
                padDice
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(width: sides.right)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    /// The store the die in hand gathers into, for the hive card to light up.
    private var gatheringInHand: Resource? {
        guard let i = aiming, state.dice.indices.contains(i), !session.showingNest else { return nil }
        switch state.dice[i].face {
        case .nectar: return .nectar
        case .pollen: return .pollen
        default: return nil
        }
    }

    /// The hive on the iPad is taller than the room above the dice.
    private var hiveCut: Bool { hiveHeight > 0 && hiveShown > 0 && hiveShown < hiveHeight + 11 }

    /// The middle of the iPad: the meadows, or one card at a time, big, to swipe through.
    @ViewBuilder private var padCentre: some View {
        if padDeckShown {
            deck.transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            padMeadows.transition(.opacity)
        }
    }

    /// The die in hand has a card that isn't on the table (a meadow you've claimed, for Tend the
    /// Garden), or there's no room for its moves under the cards: its cards open big.
    private var padNeedsDeck: Bool {
        guard let i = aiming, state.dice.indices.contains(i) else { return false }
        if padCrowded { return true }
        return pages(forDie: i).contains { p in !p.choices.isEmpty && p.meadow.map { !state.table.contains($0) } == true }
    }

    private var padDeckShown: Bool {
        wide && !session.showingNest && (browsing != nil || (aiming != nil && (bigDeck || padNeedsDeck)))
    }

    /// The bottom of the left column: your dice on your turn, a die to copy, or someone else's dice.
    @ViewBuilder private var padDice: some View {
        if session.showingNest {
            diceTable
            waspBanner
        } else if padFollowing {
            padFollowPanel
        } else if isMyTurn {
            tray
        } else {
            diceTable
        }
    }

    /// The moves in front of the viewer, by where they happen: the die in hand, or the die to copy.
    private var padPages: [DeckPage] {
        if let i = aiming, state.dice.indices.contains(i) { return pages(forDie: i) }
        if padFollowing, let seat = session.decider, let face = state.followingFace {
            return pages(of: followChoices(seat: seat, face: face))
        }
        return []
    }

    private var padMeadows: some View {
        let pages = padPages
        let choosing = (aiming != nil || padFollowing) && !session.showingNest
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Meadows", note: "\(state.deck.count) left in the deck · tap one to see it big")
            GeometryReader { geo in
                let n = state.table.count
                let columns = n <= 3 ? max(1, n) : (n + 1) / 2
                let rows = n <= 3 ? 1 : 2
                let byWidth = floor((geo.size.width - CGFloat(columns - 1) * 14) / CGFloat(columns))
                let row = (geo.size.height - CGFloat(rows - 1) * 12) / CGFloat(rows)
                let byHeight = floor((row - MeadowSlot.trackHeight - 10 - underCard) * 5 / 7)
                let w = max(100, min(byWidth, byHeight, 250))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 14), count: columns), spacing: 12) {
                    ForEach(state.table, id: \.self) { m in
                        let page = pages.first { $0.meadow == m }
                        VStack(spacing: 6) {
                            Button {
                                if choosing {
                                    // With a die in hand: this card big, with its moves; swipe for the others.
                                    guard aiming != nil, page.map({ !$0.choices.isEmpty }) == true else { return }
                                    deckPage = "m\(m)"
                                    bigDeck = true
                                } else {
                                    tapMeadow(m)
                                }
                            } label: {
                                MeadowSlot(session: session, meadow: m, width: w, waspSpace: waspSpace, table: session.shown)
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { meadowFrames[m] = $0 }
                            }
                            .buttonStyle(.plain)
                            .allowsHitTesting(!choosing || (aiming != nil && page.map { !$0.choices.isEmpty } == true))
                            Color.clear
                                .frame(height: underCard)
                                .overlay(alignment: .top) { underCard(m, page: page, choosing: choosing) }
                        }
                        // With a die in hand, the meadows it can't go to step back.
                        .opacity(choosing && (page?.choices.isEmpty ?? true) ? 0.4 : 1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: choosing)
            }
        }
    }

    @ViewBuilder
    private func underCard(_ m: Int, page: DeckPage?, choosing: Bool) -> some View {
        if choosing {
            if let page, !page.choices.isEmpty {
                // More buttons than fit under the card climb up over it, not down onto the next.
                padMoves(page, stacked: true)
                    .padding(.top, 4)
                    .background(Theme.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .alignmentGuide(.top) { [underCard] in max(0, $0.height - underCard) }
            }
        } else if let power = session.engine.meadow(m).power {
            Text(power)
                .font(.fell(16, .subheadline))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: underCard, alignment: .top)
                .accessibilityHidden(true)
        }
    }

    /// The buttons for one page of moves: a die of your own, or the die you're copying.
    @ViewBuilder
    private func padMoves(_ page: DeckPage, stacked: Bool) -> some View {
        if let i = aiming, state.dice.indices.contains(i) {
            PageMoves(choices: page.choices, face: state.dice[i].face, describer: d, stacked: stacked, session: session,
                      slot: page.meadow.map { m in (m, { meadowFrames[m] }) }, slotCompact: true, onFlew: { beeFlew = true },
                      onPick: { use($0, die: i) },
                      onList: { pickingDie = DiePick(index: i, page: page.id) })
                .id(page.choices.map(\.id))
        } else if let seat = session.decider, let face = state.followingFace {
            PageMoves(choices: page.choices, face: face, describer: d, stacked: stacked, session: session,
                      slot: page.meadow.map { m in (m, { meadowFrames[m] }) }, slotCompact: true,
                      onPick: { markFlown($0, by: seat); session.apply($0, by: seat) },
                      onList: { followAsList = true })
                .id(page.choices.map(\.id))
        }
    }

    /// Moves that aren't on a meadow on the table (Sip Nectar, flying home, a meadow you've
    /// claimed): these go by the dice.
    @ViewBuilder
    private func padMovesElsewhere(_ pages: [DeckPage]) -> some View {
        ForEach(pages.filter { p in !p.choices.isEmpty && !(p.meadow.map { state.table.contains($0) } ?? false) }) { page in
            VStack(alignment: .leading, spacing: 4) {
                Text(page.meadow.map { "At \(session.engine.meadow($0).name)" } ?? "Away from the meadows")
                    .font(.fellCaps(15, .subheadline))
                    .foregroundStyle(Theme.muted)
                padMoves(page, stacked: false)
            }
        }
    }

    /// Under the dice in the tray: what the die in hand is, and what it can do away from the meadows.
    @ViewBuilder private var padInHand: some View {
        if let i = aiming, state.dice.indices.contains(i) {
            let face = state.dice[i].face
            let pages = pages(forDie: i)
            // With the cards big in the middle, the card in front is described here: the card
            // itself is for looking at.
            let front = pages.first { $0.id == deckPage } ?? pages.first
            VStack(alignment: .leading, spacing: 8) {
                if padDeckShown, let m = front?.meadow {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            DieView(face: face, size: 22)
                            Text("\(d.faceName(face)) · \(d.meadowName(m))")
                                .font(.fellCaps(20, .title3))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        if let plain = session.engine.meadow(m).plain {
                            Text(plain)
                                .font(.fell(17, .body))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(MeadowDeck.whoIsHere(m, session: session))
                            .font(.fellItalic(15, .subheadline))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .id(m)
                    .transition(.opacity)
                } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.faceName(face)).font(.fellCaps(20, .title3)).foregroundStyle(Theme.ink)
                    // A die with no move is never in hand (the tray says why instead).
                    Text(pages.contains { !$0.choices.isEmpty } ? d.faceText(face) : session.idleReason(face, seat: viewer))
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                }
                // With the cards big in the middle, these are on the deck's last card.
                if !padDeckShown { padMovesElsewhere(pages) }
            }
            .id(i)
        }
    }

    /// Someone else's die is yours to copy, and the iPad has the room to ask on the table itself.
    private var padFollowing: Bool {
        wide && !padCrowded && !followAsList && session.state.isFollowing && session.viewer == session.decider
            && session.decider != nil && !session.showingNest && !UIAccessibility.isVoiceOverRunning
    }

    /// The ways to copy the die that bring something besides paying for it.
    private func followChoices(seat: Int, face: Face) -> [Choice] {
        session.choices(session.usefulFollows(for: seat), seat: seat) { a in
            if case .follow(let e) = a { return d.steps(e, face: face, seat: seat) }
            return []
        }
        .filter(\.doesSomething)
    }

    @ViewBuilder private var padFollowPanel: some View {
        if let seat = session.decider, let face = state.followingFace {
            let choices = followChoices(seat: seat, face: face)
            let pages = pages(of: choices)
            let onTable = pages.contains { p in !p.choices.isEmpty && (p.meadow.map { state.table.contains($0) } ?? false) }
            VStack(alignment: .leading, spacing: 10) {
                followHeader(seat: seat, face: face, cost: state.followCost ?? 0, short: true)
                if choices.isEmpty {
                    Text("You can't copy it right now")
                        .font(.fellItalic(16))
                        .foregroundStyle(Theme.muted)
                } else if onTable {
                    Text("Choose where under a meadow, or pass.")
                        .font(.fellItalic(15, .subheadline))
                        .foregroundStyle(Theme.muted)
                }
                padMovesElsewhere(pages)
                Button { session.apply(.pass, by: seat) } label: { Text("Pass").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.panel)
                    .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.18), radius: 10, y: 2)
            }
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(session.color(seat).opacity(0.6), lineWidth: 1.5))
        }
    }

    private func stampClaim() {
        if let claim = session.lastClaim { stampClaim(claim) }
    }

    private func stampClaim(_ claim: GameSession.Claim) {
        let id = (stamp?.id ?? 0) + 1
        withAnimation(.easeOut(duration: 0.15)) { stamp = (id, claim) }
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement("\(session.names[claim.seat]) claimed \(session.engine.meadow(claim.meadow).name)").post()
        }
        Task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 1.4 : 1.8 * Pace.slow))
            if stamp?.id == id { withAnimation(.easeIn(duration: 0.35)) { stamp = nil } }
        }
    }

    // MARK: header and scores

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Menu {
                Button(session.isOnline ? "Back to the Play screen" : "Leave (the game is saved)", systemImage: "door.left.hand.open", action: onLeave)
                Button("What happened", systemImage: "list.bullet") { showLog = true }
                Button("How to play", systemImage: "book") { showRules = true }
                SoundToggle()
                if let online = session.online {
                    if online.canProposeEnd {
                        Button("Ask everyone to end the game", systemImage: "flag.slash") { confirmEndEarly = true }
                    }
                    Button("Quit this game", systemImage: "xmark.circle", role: .destructive) { confirmQuit = true }
                } else {
                    Button("Quit this game", systemImage: "xmark.circle", role: .destructive) { confirmQuitHere = true }
                }
                #if DEBUG
                if !session.isOnline { Section("Testing") {
                    Button("Play 5 turns at random") { session.autoplay(turns: 5) }
                    Button("Play to the end at random") { session.autoplay() }
                    if let m = state.table.first {
                        Button("Show the claim seal") { stampClaim(.init(seat: viewer, meadow: m)) }
                    }
                } }
                #endif
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
                    .foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Game menu")

            VStack(alignment: .leading, spacing: 0) {
                Text(headerTitle)
                    .font(Fell.title(26, relativeTo: .title2))
                    .foregroundStyle(session.isNest(state.active) ? Theme.waspInk : session.color(state.active))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(state.finalRound ? "Round \((state.turn - 1) / state.players.count + 1), the last · first to \(session.cards.target)"
                     : "Round \((state.turn - 1) / state.players.count + 1) · first to \(session.cards.target)")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
        }
        .padding(.top, 4)
        .overlay(alignment: .bottom) {
            EmptyView()
        }
        .accessibilityElement(children: .contain)
    }

    private var headerTitle: String {
        if session.isNest(state.active) { return "The wasps' turn" }
        // Online: say whose follows they are.
        if session.isOnline, state.isFollowing, let seat = state.decider {
            if seat == viewer { return "Your follows" }
            return viewer == state.active ? "Follows on your turn" : "\(session.names[seat])'s follows"
        }
        return viewer == state.active ? "Your turn, \(session.names[state.active])" : "\(session.names[state.active])'s turn"
    }

    /// The hives whose score chips show. The nest has its own panel; on the phone your own hive
    /// is on the table in full, so its chip would say the same again (solo: no chips at all).
    private var chipSeats: [Int] {
        state.players.indices.filter { !session.isNest($0) && (wide || $0 != viewer) }
    }

    private var scoreChips: some View {
        let seats = chipSeats
        return VStack(spacing: 8) {
            if state.finalRound {
                Label("Final round: the game ends when it comes back round to \(session.names[0]).", systemImage: "flag.checkered")
                    .font(.fell(16, .subheadline))
                    .foregroundStyle(Theme.ink)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.honey.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
            }
            if !seats.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize || seats.count == 1 || wide ? 1 : 2), spacing: 8) {
                ForEach(seats, id: \.self) { seat in
                    ScoreChip(session: session, seat: seat,
                              onWatch: session.canChangeWatch(seat) ? { watching = WatchPick(seat: seat) } : nil)
                }
            }
            }
            if state.usesWatches && !state.isOver {
                Text(session.isOnline ? "Watches go off by themselves. Change yours from your hive, any time."
                     : "Watches go off by themselves. Tap your hive to change your watches, any time.")
                    .font(.fellItalic(14, .footnote))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: meadows

    private var meadows: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Meadows", note: "\(state.deck.count) left in the deck · tap one")
            GeometryReader { geo in
                let w = floor((geo.size.width - 16) / 3)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 8), count: 3), spacing: 12) {
                    ForEach(state.table, id: \.self) { m in
                        Button { tapMeadow(m) } label: {
                            MeadowSlot(session: session, meadow: m, width: w, waspSpace: waspSpace, table: session.shown)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { meadowFrames[m] = $0 }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: meadowGridHeight)
        }
    }

    /// The grid sits in a GeometryReader, so its height is worked out here from the screen width.
    private var meadowGridHeight: CGFloat {
        let screen = UIScreen.main.bounds.width - 28
        let w = floor((screen - 16) / 3)
        let rows = CGFloat((state.table.count + 2) / 3)
        return rows * (w * 7 / 5 + MeadowSlot.trackHeight + 6) + max(0, rows - 1) * 12
    }

    // MARK: dice

    /// Someone else's dice (or the wasps'), to look at: on your turn your dice are in the tray.
    private var diceTable: some View {
        let unused = state.dice.indices.filter { !state.dice[$0].used }
        let activeName = session.names[state.active]
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: session.isNest(state.active) ? "The wasps' dice" : "\(activeName)'s dice",
                         note: "\(unused.count) left")
            if unused.isEmpty {
                Text(session.isNest(state.active) ? "The wasps roll one die at a time." : "No dice left.")
                    .font(.fellItalic(16))
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 56)
            } else {
                // Each die carries its face, so a row redrawn mid-animation never looks up a die
                // that has gone (the wasps' turn swaps your dice for theirs).
                let row = unused.map { (i: $0, face: state.dice[$0].face) }
                HStack(spacing: 8) {
                    ForEach(row, id: \.i) { die in
                        let i = die.i, face = die.face
                        DieView(face: face, size: 52)
                            .accessibilityElement()
                            .accessibilityLabel("Die: \(d.faceName(face))")
                            .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : session.rollTick) { content, angle in
                                content.rotationEffect(.degrees(angle))
                            } keyframes: { _ in
                                KeyframeTrack {
                                    CubicKeyframe(Double(-14 + (i * 7) % 20), duration: 0.09)
                                    CubicKeyframe(Double(10 - (i * 5) % 14), duration: 0.1)
                                    CubicKeyframe(0, duration: 0.12)
                                }
                            }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Comb(session: session)
        }
        .paperPanel()
    }

    private func dieSheet(_ i: Int, page: String? = nil) -> some View {
        let face = state.dice.indices.contains(i) ? state.dice[i].face : .fly
        // The whole die's choices are the ones the deck behind already worked out; a card's are
        // picked from them (worked out by themselves they'd push the deck's out of the session's
        // memory, and both would be worked out again each time the table is drawn).
        let choices = session.choices(dieActions(i), seat: viewer) { a in
            if case .useDie(_, let e) = a { return d.steps(e, face: face, seat: viewer) }
            return []
        }
        .filter { page == nil || pageKey($0.action) == page }
        return ChoicePicker(choices: choices, onPick: { action in
            pickingDie = nil
            use(action, die: i)
        }, onCancel: { pickingDie = nil }, player: state.players[viewer], session: session, nothingNote: d.whyNothing(face, seat: viewer)) {
            HStack(alignment: .top, spacing: 12) {
                DieView(face: face, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.faceName(face)).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                    Text(d.faceText(face)).font(.fell(16, .subheadline)).foregroundStyle(Theme.muted)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: the tray, throwing the dice, and using them

    /// Ends the turn, or against the Paper Nest, first sets watches for the wasps' dice while
    /// there's Pollen for one (the watch screen's button then ends it).
    private func finishTurn() {
        if session.endsTurnWithWatches(viewer) {
            watching = WatchPick(seat: viewer, endsTurn: true)
        } else {
            session.apply(.endTurn, by: viewer)
        }
    }

    private var tray: some View {
        TurnTray(session: session, seat: viewer, needsThrow: needsThrow, inTheAir: inTheAir, aiming: aiming,
                 deckOpen: overlayDeckOpen || padDeckShown, diceSpace: diceSpace, slots: $slots,
                 onThrow: throwDice,
                 onPick: pickDie,
                 onReroll: { closeDeck(); showReroll = true },
                 onPress: { closeDeck(); showPress = true },
                 onEnd: {
                     closeDeck()
                     let canUse = legal.contains { if case .useDie = $0 { true } else { false } }
                     if canUse { confirmEnd = true } else { finishTurn() }
                 },
                 endTitle: session.endsTurnWithWatches(viewer) ? "Set watches" : "End turn",
                 sideWidth: wide ? padSides.right : nil,
                 inHand: wide ? AnyView(padInHand) : nil,
                 onIdle: closeDeck)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { trayTop = $0 }
            // Plain paper under the floating tray's lower half, so the table doesn't show
            // through the gap between it and the edge of the screen.
            .background(alignment: .bottom) {
                if !wide { Theme.background.frame(height: 80).ignoresSafeArea(edges: .bottom) }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// The engine rolled this turn's dice when it began; they're shown once the player throws them.
    private var needsThrow: Bool {
        isMyTurn && session.thrownTurn != state.turn && !state.dice.isEmpty && !state.dice.contains(where: \.used)
    }

    /// Tap or shake: the dice fly up out of the tray, bounce and land on what was rolled.
    private func throwDice() {
        guard needsThrow, toss == nil else { return }
        closeDeck()
        let dice = state.dice.indices.filter { !state.dice[$0].used }
        guard !reduceMotion, let toss = plannedThrow(of: dice) else {
            withAnimation(.easeInOut(duration: 0.2)) { session.thrownTurn = state.turn }
            return
        }
        inTheAir = Set(dice)
        self.toss = toss
    }

    /// After a reroll, the dice rolled again are thrown the same way.
    private func throwRerolled() {
        // Whether or not they're thrown, the tray stops hiding them (by then `inTheAir` does).
        defer { session.awaitingThrow = [] }
        guard isMyTurn, !reduceMotion, toss == nil else { return }
        let dice = session.lastReroll.filter { state.dice.indices.contains($0) && !state.dice[$0].used }
        guard let toss = plannedThrow(of: dice) else { return }
        inTheAir = Set(dice)
        self.toss = toss
    }

    private func plannedThrow(of dice: [Int]) -> DiceThrow? {
        let spots = dice.compactMap { slots[$0] }
        guard !dice.isEmpty, spots.count == dice.count, trayTop > 200 else { return nil }
        let screen = UIScreen.main.bounds
        // The dice bounce off the phone's own edges (a little in, for its rounded corners) and
        // come to rest on the table above the tray.
        let table = screen.insetBy(dx: 3, dy: 3)
        // On the iPad the tray is in the left column, and the dice land out on the meadows.
        let sides = padSides
        let rest = wide ? CGRect(x: sides.left + 40, y: 90, width: screen.width - sides.left - sides.right - 80, height: screen.height - 220)
                        : CGRect(x: 12, y: 110, width: screen.width - 24, height: max(200, trayTop - 130))
        return DiceThrow(dice: dice.enumerated().map { k, i in
            let c = CGPoint(x: spots[k].midX, y: spots[k].midY)
            return DiceThrow.Die(face: state.dice[i].face, from: c, to: c)
        }, size: TurnTray.dieSize(count: state.dice.count, across: wide ? padSides.right : nil), table: table, rest: rest)
    }

    /// The thrown dice are down in the tray: the flat ones take over.
    private func landed() {
        if needsThrow { session.thrownTurn = state.turn }
        toss = nil
        inTheAir = []
        if UIAccessibility.isVoiceOverRunning {
            let faces = state.dice.filter { !$0.used }.map { d.faceName($0.face) }
            AccessibilityNotification.Announcement("You rolled " + faces.joined(separator: ", ")).post()
        }
    }

    /// The moves die `i` can make (any die with the same face can make them).
    private func dieActions(_ i: Int) -> [Action] {
        guard state.dice.indices.contains(i) else { return [] }
        let face = state.dice[i].face
        return legal.compactMap { a -> Action? in
            if case .useDie(let j, let e) = a, state.dice.indices.contains(j), state.dice[j].face == face { return .useDie(i, e) }
            return nil
        }
    }

    /// The meadow on the table a die move lands on or climbs, if it's one place.
    private func target(of a: Action) -> Int? {
        guard let e = MoveWords.effect(a) else { return nil }
        switch e {
        case .fly(_, let to, _):
            switch to {
            case .flower(let m), .track(let m): return m
            case .home: return nil
            }
        case .advance(let bee):
            let bees = state.players[viewer].bees
            return bees.indices.contains(bee) ? bees[bee].meadow : nil
        case .usePower(let m, _):
            return m
        default:
            return nil
        }
    }

    /// The deck card a move is shown under: its meadow's, or the die's own.
    private func pageKey(_ a: Action) -> String { target(of: a).map { "m\($0)" } ?? "die" }

    private func steps(_ a: Action, face: Face) -> [String] {
        if case .useDie(_, let e) = a { return d.steps(e, face: face, seat: viewer) }
        return []
    }

    // MARK: the deck: the meadows as big cards to swipe through

    private var deckOpen: Bool { (aiming != nil || browsing != nil) && !session.showingNest }
    /// The deck over the table, on the phone. The iPad shows it in the middle column instead.
    private var overlayDeckOpen: Bool { deckOpen && !wide }

    private func closeDeck() { aiming = nil; browsing = nil; bigDeck = false }

    /// The cards a die's moves are shown on: the meadows it can go to in table order, then any
    /// other meadow (one you've claimed, for Tend the Garden), then the die itself for moves that
    /// aren't about a meadow.
    private func pages(forDie i: Int) -> [DeckPage] {
        guard state.dice.indices.contains(i) else { return [] }
        let face = state.dice[i].face
        return pages(of: session.choices(dieActions(i), seat: viewer) { steps($0, face: face) })
    }

    private func pages(of choices: [Choice]) -> [DeckPage] {
        var pages: [String: DeckPage] = [:]
        // No page or button for a move that would change nothing.
        for c in choices where c.doesSomething {
            let key = pageKey(c.action)
            pages[key, default: DeckPage(id: key, meadow: target(of: c.action), choices: [])].choices.append(c)
        }
        func rank(_ p: DeckPage) -> Int { p.meadow.map { state.table.firstIndex(of: $0) ?? 1000 + $0 } ?? 1_000_000 }
        let sorted = pages.values.sorted { rank($0) < rank($1) }
        return sorted.isEmpty ? [DeckPage(id: "die", meadow: nil, choices: [])] : sorted
    }

    /// Looking around: your unused dice (one of each face) that can do something at this meadow.
    private func dice(for m: Int) -> [Int] {
        guard isMyTurn, !needsThrow else { return [] }
        var faces = Set<Face>()
        return state.dice.indices.filter { i in
            !state.dice[i].used && !faces.contains(state.dice[i].face)
                && dieActions(i).contains { target(of: $0) == m } && faces.insert(state.dice[i].face).inserted
        }
    }

    @ViewBuilder private var deck: some View {
        if let i = aiming, state.dice.indices.contains(i) {
            MeadowDeck(session: session, seat: viewer, face: state.dice[i].face, pages: pages(forDie: i), page: $deckPage,
                       showsPlain: wide,
                       onPick: { use($0, die: i) },
                       onList: { pickingDie = DiePick(index: i, page: $0.id) },
                       onClose: {
                           // iPad: a card tapped open goes back to the table, the die still in hand.
                           if wide && bigDeck && !padNeedsDeck { bigDeck = false } else { closeDeck() }
                       },
                       onFlew: { beeFlew = true })
                // A new deck for each die, opened on its own first card.
                .id(i)
        } else {
            MeadowDeck(session: session, seat: viewer, face: nil,
                       pages: state.table.map { DeckPage(id: "m\($0)", meadow: $0, choices: []) }, page: $deckPage,
                       showsPlain: wide,
                       diceFor: dice(for:),
                       onPick: { _ in }, onList: { _ in },
                       onDie: { i, m in pick(die: i, at: "m\(m)") },
                       onClose: closeDeck)
        }
    }

    /// A die tapped in the tray: the deck opens on the cards it can go to, each with its moves.
    /// Nothing happens until a move is picked there; tapping the die again puts it back.
    private func pickDie(_ i: Int) {
        if aiming == i { closeDeck(); return }
        // A die with no move never opens the deck or the list (the tray says why instead).
        guard pages(forDie: i).contains(where: { !$0.choices.isEmpty }) else { closeDeck(); return }
        // VoiceOver reads a list better than a deck of cards.
        if UIAccessibility.isVoiceOverRunning {
            closeDeck()
            pickingDie = DiePick(index: i)
            return
        }
        // The same meadow as the die before, if this one can go there too.
        pick(die: i, at: deckPage == "die" ? nil : deckPage)
    }

    private func pick(die i: Int, at page: String?) {
        let pages = pages(forDie: i)
        deckPage = pages.contains { $0.id == page } ? page : pages.first?.id
        browsing = nil
        aiming = i
        bigDeck = false
        beeFlew = false
    }

    private func tapMeadow(_ m: Int) {
        deckPage = "m\(m)"
        aiming = nil
        browsing = m
    }

    /// Uses a die, first asking if the move would bring nothing (no bees to gather, say).
    private func use(_ action: Action, die i: Int) {
        if let why = session.wastedWarning(action, by: viewer) {
            wasted = WastedDie(action: action, die: i, why: why)
            return
        }
        perform(action, die: i)
    }

    /// Makes a die's move: a bee flies there first if it's a Fly; everything else moves into place.
    /// The table shows where it happened: the meadows for a bee flying, your hive for the rest.
    private func perform(_ action: Action, die i: Int) {
        pickingDie = nil
        closeDeck()
        let settle: Animation? = reduceMotion ? nil : .spring(duration: 0.45 * Pace.slow, bounce: 0.2)
        let flew = beeFlew
        beeFlew = false
        guard !reduceMotion, !flew, case .useDie(_, .fly(let bee, let to, _)) = action, let m = target(of: action), state.table.contains(m) else {
            scrollTarget = "hive"
            commit(action, settle)
            return
        }
        scrollTarget = "meadows"
        Task { @MainActor in
            // Once the deck has gone and the meadows are in view.
            try? await Task.sleep(for: .seconds(0.45))
            guard let die = slots[i], let card = meadowFrames[m] else {
                commit(action, settle)
                return
            }
            // Where a bee sits on a meadow card: on the flower, or on the track below it.
            func spot(onFlower: Bool, of card: CGRect) -> CGPoint {
                onFlower ? CGPoint(x: card.midX, y: card.minY + card.width * 0.6)
                         : CGPoint(x: card.midX, y: card.maxY - MeadowSlot.trackHeight / 2)
            }
            let landingSpot: Spot = if case .flower = to { .flower(m) } else { .track(m, step: 0) }
            let end = MeadowSlot.landing(on: landingSpot, meadow: m, in: card, length: session.engine.length(m),
                                         compact: true, state: state).point
            // A bee already out on a meadow takes off from there; one at home comes from the die.
            var start = CGPoint(x: die.midX, y: die.midY)
            let bees = state.players[viewer].bees
            if bees.indices.contains(bee), let here = bees[bee].meadow, let from = meadowFrames[here] {
                if case .flower = bees[bee] { start = spot(onFlower: true, of: from) } else { start = spot(onFlower: false, of: from) }
            }
            flight = BeeFlight(from: start, to: end, color: session.color(viewer))
            Sound.buzz.play()
            try? await Task.sleep(for: .seconds(BeeFlight.duration))
            commit(action, settle, hold: 2.8 * Pace.slow)
            flight = nil
            // Then back to your hive, where what the move brought in shows.
            try? await Task.sleep(for: .seconds(0.8 * Pace.slow))
            scrollTarget = "hive"
        }
    }

    /// A Fly's bee has flown already (from the die, or out of the bee panel): it isn't slid
    /// across the table too, which looked like a second bee making the same move.
    private func markFlown(_ action: Action, by seat: Int) {
        let bee: Int
        switch action {
        case .useDie(_, .fly(let b, _, _)), .follow(.fly(let b, _, _)): bee = b
        default: return
        }
        let piece = seat * 100 + bee
        session.flownPiece = piece
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2 * Pace.slow))
            if session.flownPiece == piece { session.flownPiece = nil }
        }
    }

    /// Makes the move. When it hands the phone on (the others may follow), the table stays up a
    /// moment first, so whoever moved sees what it brought in.
    private func commit(_ action: Action, _ animation: Animation?, hold: Double = 1.8 * Pace.slow) {
        let me = viewer
        markFlown(action, by: me)
        withAnimation(animation) { session.apply(action, by: me) }
        guard session.needsHandoff, session.state.result == nil else { return }
        session.holdHandoff = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(hold))
            session.holdHandoff = false
        }
    }

    // MARK: following

    private var followBinding: Binding<Bool> {
        Binding(get: { session.state.isFollowing && session.viewer == session.decider && session.decider != nil && !session.showingNest && !padFollowing },
                set: { _ in })
    }

    /// The other player's die, explained: what it does, what copying it costs, and what each way
    /// of copying it would bring in for you.
    @ViewBuilder private var followSheet: some View {
        if let seat = session.decider, let face = state.followingFace {
            let cost = state.followCost ?? 0
            // Only ways to copy it that bring something besides paying for it.
            let choices = followChoices(seat: seat, face: face)
            if followAsList {
                ChoicePicker(choices: choices, passLabel: "Pass", onPick: { session.apply($0, by: seat) },
                             onPass: { session.apply(.pass, by: seat) }, player: state.players[seat], session: session) {
                    followHeader(seat: seat, face: face, cost: cost)
                }
            } else if followUsesDeck {
                // Copying a move onto a meadow: the same deck of cards as for your own dice.
                VStack(spacing: 8) {
                    followHeader(seat: seat, face: face, cost: cost, short: true)
                        .padding(.horizontal, 18)
                        .padding(.top, 18)
                    MeadowDeck(session: session, seat: seat, face: face, pages: pages(of: choices), page: $followPage,
                               showsHeader: false, showsPlain: wide,
                               onPick: { session.apply($0, by: seat) },
                               onList: { _ in followAsList = true },
                               onClose: {})
                    Button { session.apply(.pass, by: seat) } label: { Text("Pass").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                }
                .background(Theme.background.ignoresSafeArea())
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        followHeader(seat: seat, face: face, cost: cost)
                        let labels = MoveWords.labels(for: choices, face: face, describer: d)
                        ForEach(Array(choices.enumerated()), id: \.element.id) { k, choice in
                            // Every choice here brings something; one that only moves a bee (flying
                            // it home) has no count to show, so it says what it costs.
                            let counted = !(choice.outcome.isEmpty || choice.outcome == "−\(cost) Pollen")
                            Button { session.apply(choice.action, by: seat) } label: {
                                VStack(spacing: 0) {
                                    Text(choices.count == 1 ? "Copy it" : labels[k])
                                    Text(counted ? "All told for you: \(choice.outcome)" : cost > 0 ? "For \(cost) Pollen" : "Free")
                                        .font(.fellItalic(14, .footnote))
                                        .opacity(0.85)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(PaperButtonStyle(kind: .primary))
                        }
                        // Nothing left worth copying: the one line, and Pass. (Passing isn't made
                        // automatically: a pass sent by itself would change when it's sent online.)
                        if choices.isEmpty {
                            Text("You can't copy it right now")
                                .font(.fellItalic(16))
                                .foregroundStyle(Theme.muted)
                        }
                        Button { session.apply(.pass, by: seat) } label: { Text("Pass").frame(maxWidth: .infinity) }
                            .buttonStyle(PaperButtonStyle(kind: .outline))
                    }
                    .padding(18)
                }
            }
        }
    }

    /// A follow whose choices are about meadows is picked from the deck of cards.
    private var followUsesDeck: Bool {
        guard let seat = session.decider, !UIAccessibility.isVoiceOverRunning else { return false }
        return session.usefulFollows(for: seat).contains { target(of: $0) != nil }
    }

    private func followHeader(seat: Int, face: Face, cost: Int, short: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HiveToken(session: session, seat: session.state.active, size: 26)
                Text("\(session.names[session.state.active]) used a die")
                    .font(.fellItalic(17))
                    .foregroundStyle(Theme.muted)
            }
            HStack(alignment: .top, spacing: 12) {
                DieView(face: face, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.faceName(face)).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                    Text(d.faceText(face))
                        .font(.fell(17))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            Text("Copy it, \(session.names[seat])?")
                .font(.fellCaps(24, .title2))
                .foregroundStyle(session.color(seat))
                .padding(.top, 4)
            Text(short ? (cost == 0 ? "You may do the same, free." : "You may do the same for \(cost) Pollen (you have \(state.players[seat].pollen)).")
                 : cost == 0 ? "When someone uses a die, the others may do the same thing. This time it's free."
                 : "When someone uses a die, the others may pay Pollen to do the same thing. This one costs \(cost) Pollen; you have \(state.players[seat].pollen).")
                .font(.fell(16, .subheadline))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            // Which die this is and how long is left, on one line.
            let which: String? = state.online.flatMap { $0.offers.count > 1 ? "Die \($0.offer + 1) of \($0.offers.count)" : nil }
            let deadline = session.online?.deadline
            if which != nil || deadline != nil {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let which {
                        Text(which)
                            .font(.fellItalic(15, .subheadline))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 4)
                    if let deadline {
                        Countdown(deadline: deadline, prefix: "Passes by itself in")
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    // MARK: the wasps' turn (solo)

    /// While the wasps' turn plays out, a tap anywhere jumps to its end.
    private var skipCatcher: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { session.skipNest() }
            .accessibilityElement()
            .accessibilityLabel("The wasps are taking their turn")
            .accessibilityHint("Double-tap to skip to the end of it")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { session.skipNest() }
    }

    private var waspBanner: some View {
        HStack(spacing: 10) {
            WaspToken(size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text("The wasps' turn").font(.fellCaps(19, .headline)).foregroundStyle(Theme.ink)
                Text("Tap anywhere to skip").font(.fellItalic(14, .footnote)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Image(systemName: "forward.end.fill").foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.panel, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.wasp, lineWidth: 2))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .onTapGesture { session.skipNest() }
        .accessibilityHidden(true)
    }

    private var waspDieBinding: Binding<Bool> {
        Binding(get: { session.state.waitingWaspDie != nil && !session.showingNest && session.state.result == nil },
                set: { _ in })
    }

    @ViewBuilder private var waspDieSheet: some View {
        let real = session.state
        if let die = real.waitingWaspDie, real.dice.indices.contains(die) {
            let face = real.dice[die].face
            let you = real.players[session.soloPlayer]
            let canReroll = session.legal(for: session.soloPlayer).contains(.rerollWasp)
            GeometryReader { outer in
            ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    DieView(face: face, size: 52)
                        .overlay(alignment: .bottomTrailing) { WaspToken(size: 22).offset(x: 6, y: 6) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The wasps rolled \(d.faceName(face))").font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                        Text(d.waspFaceText(face)).font(.fell(17)).foregroundStyle(Theme.ink)
                        let now = d.waspOutcome(face)
                        if !now.isEmpty {
                            Text("Now: \(now)").font(.fellItalic(17)).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                // Rerolling it is only offered when you can pay for it.
                if canReroll {
                    Text("You may pay \(d.waspRerollPrice) to make it roll again before it acts.")
                        .font(.fell(16, .subheadline))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HoldingsStrip(player: you, session: session)
                }
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Button { session.apply(.letWaspGo, by: session.soloPlayer) } label: {
                        Text("Let it be").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
                    // Only when more wasp dice are still to come this turn, and not in older games
                    // without watches, where the wasps' turn stops for you to follow.
                    if real.usesWatches && session.engine.waspDiceLeft(real) > 0 {
                        Button { session.letAllWaspsGo() } label: {
                            Text("Let them all be").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                        .accessibilityHint("Every wasp die left this turn acts without asking")
                    }
                }
                if canReroll {
                    Button { session.apply(.rerollWasp, by: session.soloPlayer) } label: {
                        Text("Reroll it · \(d.waspRerollPrice)").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                }
            }
            .padding(20)
            .frame(minHeight: outer.size.height, alignment: .top)
            .onGeometryChange(for: Bool.self) { $0.size.height > outer.size.height + 1 } action: { tooTall in
                if tooTall { waspSheetDetent = .large }
            }
            }
            .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    // MARK: log

    private var recentLog: some View {
        let lines = session.visibleLog.suffix(4)
        return Group {
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel(title: "What happened", note: "")
                    ForEach(lines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(session.color(line.seat)).frame(width: 9, height: 9)
                                .accessibilityHidden(true)
                            Text(line.text)
                                .font(.fell(15, .subheadline))
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Button("See everything") { showLog = true }
                        .font(.fellItalic(15, .subheadline))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                }
            }
        }
    }
}

// MARK: - Pieces of the table

/// A hive's score: name, points, level, Nectar and Pollen.
struct ScoreChip: View {
    let session: GameSession
    let seat: Int
    /// Opens the hive's watch, in a watch game where it can be changed from here.
    var onWatch: (() -> Void)? = nil
    /// The Nectar and Pollen signs grow with the numbers beside them.
    @ScaledMetric(relativeTo: .caption) private var sign: CGFloat = 11

    var body: some View {
        let s = session.shown
        let p = s.players[seat]
        let color = session.color(seat)
        let points = session.engine.score(p)
        let isActive = s.active == seat
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                HiveToken(session: session, seat: seat, size: 20)
                Text(session.names[seat])
                    .font(.fellCaps(18))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 2)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    CountingNumber(value: points, anchor: .trailing, grow: 2.2)
                        .font(.fellCaps(22, .title3))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                    Text("of \(session.cards.target)")
                        .font(.fellItalic(13, .caption))
                        .foregroundStyle(Theme.muted)
                }
            }
            // The hive's level in words ("Cell, level 2 of 6") and the seal count's word
            // ("2 claimed") when there's room for them.
            ViewThatFits(in: .horizontal) {
                numbers(p, claimedWord: true, fullStage: true)
                numbers(p, claimedWord: false, fullStage: true)
                numbers(p, claimedWord: false, fullStage: false)
            }
            .labelStyle(TightLabel())
            .imageScale(.small)
            .font(.fell(13, .caption))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if s.usesWatches { watchLine(s) }
            if let presence = session.online?.presence(seat) {
                Label(presence.text, systemImage: presence.symbol)
                    .labelStyle(TightLabel())
                    .imageScale(.small)
                    .font(.fellItalic(13, .caption))
                    .foregroundStyle(presence.isHere ? Theme.muted : Theme.accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isActive ? color : .clear, lineWidth: 2))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { onWatch?() }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(onWatch != nil ? .isButton : [])
        .accessibilityHint(onWatch != nil ? "Sets this hive's watch" : "")
        .accessibilityLabel("\(session.names[seat])\(isActive ? ", playing now" : "")\(watchSpoken(s))\(session.online.map { ", " + $0.presence(seat).text } ?? ""): \(points) of \(session.cards.target) points, hive \(session.describer.stage(seat: seat, full: true)), \(p.nectar) Nectar, \(p.pollen) Pollen, \(p.claimed.count) meadows claimed")
    }
}

extension ScoreChip {
    /// The stage, Nectar, Pollen and meadows claimed, on one line.
    func numbers(_ p: PlayerState, claimedWord: Bool, fullStage: Bool) -> some View {
        let levels = session.cards.levels.count
        return HStack(spacing: 8) {
            Label(fullStage ? session.describer.stage(seat: seat, full: true) : "\(session.describer.stage(seat: seat)) \(p.level + 1)/\(levels)",
                  systemImage: "crown")
                .foregroundStyle(Theme.ink)
            HStack(spacing: 2) { ResourceIcon(resource: .nectar, size: sign); CountingNumber(value: p.nectar, grow: 2.4) }
            HStack(spacing: 2) { ResourceIcon(resource: .pollen, size: sign); CountingNumber(value: p.pollen, grow: 2.4) }
            HStack(spacing: 2) {
                Image(systemName: "seal")
                CountingNumber(value: p.claimed.count, grow: 2.4)
                if claimedWord { Text("claimed") }
            }
        }
    }

    /// The hive's watch, under its numbers: "Waggle Dance: climb the Clover Patch track".
    @ViewBuilder func watchLine(_ s: GameState) -> some View {
        // Another player's watches are secret.
        if session.showsWatches(of: seat) || onWatch != nil { watchLineShown(s) }
    }

    @ViewBuilder private func watchLineShown(_ s: GameState) -> some View {
        let secret = !session.showsWatches(of: seat)
        let list = secret ? [] : s.watches(of: seat)
        let w: String? = list.isEmpty ? nil : list.map { session.describer.watchText($0, seat: seat) }.joined(separator: " · ")
        HStack(spacing: 4) {
            Image(systemName: w == nil ? "eye.slash" : "eye")
            Text(secret ? "Watches secret · tap to set" : w ?? (onWatch != nil ? "No watch · tap to set" : "No watch"))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if onWatch != nil, w != nil { Spacer(minLength: 0); Image(systemName: "chevron.right").imageScale(.small) }
        }
        .font(.fellItalic(13, .caption))
        .foregroundStyle(w == nil ? Theme.muted : Theme.ink)
    }

    func watchSpoken(_ s: GameState) -> String {
        guard s.usesWatches, session.showsWatches(of: seat) else { return "" }
        let list = s.watches(of: seat)
        return list.isEmpty ? ", no watch set" : ", watching " + list.map { session.describer.watchText($0, seat: seat) }.joined(separator: "; ")
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) { configuration.icon; configuration.title }
    }
}

/// A meadow on the table: the compact card with bees on its flower, and its claim track below.
struct MeadowSlot: View {
    let session: GameSession
    let meadow: Int
    let width: CGFloat
    var waspSpace: Namespace.ID? = nil
    /// The table being drawn, handed in by the screen around it. Read from the session alone, a
    /// card on the iPad's table missed a bee climbing its track and kept showing it where it was.
    var table: GameState? = nil
    /// The small card on the table; false is the full card in the deck, with everything bigger.
    var compact = true
    static let trackHeight: CGFloat = 24

    /// Where a bee flying to `spot` (on the flower, or the start of the track) comes down, and
    /// its size there: beside the bees already in that place, not on top of them.
    static func landing(on spot: Spot, meadow m: Int, in frame: CGRect, length: Int, compact: Bool, state: GameState) -> (point: CGPoint, size: CGFloat) {
        let there = state.players.reduce(0) { $0 + $1.bees.filter { $0 == spot }.count }
        var p = beePoint(spot, in: frame, length: length, compact: compact)
        if case .flower = spot {
            // In a row, centred, overlapping a little: next to the last one.
            let size: CGFloat = compact ? 26 : 44
            if there > 0 { p.x += CGFloat(there - 1) * (size - 6) / 2 + size + 2 }
            return (p, size)
        }
        let size: CGFloat = there == 0 ? (compact ? 16 : 24) : (compact ? 14 : 21)
        if there > 0 { p.x += CGFloat(there - 1) * size * 0.375 + size * 0.9 }
        return (p, size)
    }

    /// Where a bee in `spot` sits on a slot drawn in `frame`: on the flower, or in its box on
    /// the claim track (the slot's own layout, worked out from its size).
    static func beePoint(_ spot: Spot, in frame: CGRect, length: Int, compact: Bool) -> CGPoint {
        let trackH = compact ? trackHeight : 32
        let cardH = frame.width * 7 / 5
        switch spot {
        case .home:
            return CGPoint(x: frame.midX, y: frame.midY)
        case .flower:
            return CGPoint(x: frame.midX, y: frame.minY + cardH / 2 - frame.width * 0.1)
        case .track(_, let step):
            let icon: CGFloat = compact ? 18 : 24, gap: CGFloat = compact ? 2 : 4
            let n = CGFloat(length + 1)
            let box = (frame.width - icon - gap * n) / n
            return CGPoint(x: frame.minX + box / 2 + CGFloat(step) * (box + gap), y: frame.minY + cardH + 4 + trackH / 2)
        }
    }

    var body: some View {
        let m = session.engine.meadow(meadow)
        let s = table ?? session.shown
        // Each piece is seat × 100 + bee, so a bee keeps its identity as it climbs and steps.
        let onFlower = s.players.indices.flatMap { seat in
            s.players[seat].bees.indices.filter { s.players[seat].bees[$0] == .flower(meadow) }.map { seat * 100 + $0 }
        }
        let length = session.engine.length(meadow)
        VStack(spacing: 4) {
            MeadowCardView(meadow: m, width: width, compact: compact)
                .overlay(alignment: .center) {
                    HStack(spacing: -6) {
                        ForEach(onFlower, id: \.self) { piece in
                            BeeToken(color: session.color(piece / 100), size: compact ? 26 : 44)
                                .stepping(piece, in: compact ? waspSpace : nil, flown: session.flownPiece == piece)
                        }
                    }
                    .offset(y: -width * 0.1)
                }
            HStack(spacing: compact ? 2 : 4) {
                // The start box, then one box per climb, like the hexagons on the card: the
                // climb onto the last box claims the meadow, so no bee ever stands there.
                ForEach(0...length, id: \.self) { step in
                    let here = s.players.indices.flatMap { seat in
                        s.players[seat].bees.indices.filter { s.players[seat].bees[$0] == .track(meadow, step: step) }.map { seat * 100 + $0 }
                    }
                    ZStack {
                        // The first box is the start, where a bee joining the track stands.
                        RoundedRectangle(cornerRadius: 4).fill(step == 0 ? Theme.honey.opacity(0.45) : step == length ? Theme.Card.honey.opacity(0.3) : Theme.panel)
                        RoundedRectangle(cornerRadius: 4).strokeBorder(step == 0 || step == length ? Theme.Card.honeyLine : Theme.line)
                        // Empty boxes say what they are: each climb's number, and a seal on the
                        // last, where climbing on claims the meadow.
                        if here.isEmpty, step > 0 {
                            Group {
                                if step == length {
                                    Image(systemName: "seal.fill").font(.system(size: compact ? 9 : 13))
                                } else {
                                    Text("\(step)").font(.custom(Fell.roman, fixedSize: compact ? 10 : 14))
                                }
                            }
                            .foregroundStyle(Theme.Card.honeyLine.opacity(0.75))
                            .accessibilityHidden(true)
                        }
                    }
                    // Every box the same width, however many bees are in it.
                    .frame(minWidth: 0, maxWidth: .infinity)
                }
                TrackIcon(isDance: m.track == .waggleDance, size: compact ? 18 : 24)
            }
            .frame(height: compact ? Self.trackHeight : 32)
            // The bees on the track, in one layer over the boxes: each is one view that moves
            // from box to box as it climbs. Drawn inside each box, a climbing bee was taken out
            // of one box and put in the next, and the table kept showing it where it was.
            .overlay { trackBees(s, length: length) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(m, onFlower: onFlower, length: length))
        .accessibilityHint("Shows the card")
    }

    private func trackBees(_ s: GameState, length: Int) -> some View {
        GeometryReader { geo in
            let gap: CGFloat = compact ? 2 : 4, icon: CGFloat = compact ? 18 : 24
            let n = CGFloat(length + 1)
            let box = (geo.size.width - icon - gap * n) / n
            let placed = (0...length).flatMap { step -> [(piece: Int, point: CGPoint, size: CGFloat)] in
                let here = s.players.indices.flatMap { seat in
                    s.players[seat].bees.indices.filter { s.players[seat].bees[$0] == .track(meadow, step: step) }.map { seat * 100 + $0 }
                }
                // Up to two bees sit side by side; more stack in two rows of smaller tokens, so
                // a crowded box keeps its width and every bee shows.
                let size: CGFloat = here.count > 2 ? (compact ? 11 : 15) : here.count == 2 ? (compact ? 14 : 21) : (compact ? 16 : 24)
                let rows = here.count > 2 ? [Array(here.prefix((here.count + 1) / 2)), Array(here.dropFirst((here.count + 1) / 2))] : [here]
                let midX = box / 2 + CGFloat(step) * (box + gap)
                return rows.indices.flatMap { r in
                    rows[r].indices.map { i in
                        let x = midX + (CGFloat(i) - CGFloat(rows[r].count - 1) / 2) * size * 0.75
                        let y = geo.size.height / 2 + (rows.count == 1 ? 0 : (CGFloat(r) - 0.5) * (size - 1))
                        return (rows[r][i], CGPoint(x: x, y: y), size)
                    }
                }
            }
            ZStack {
                // Each piece is seat × 100 + bee, so a bee keeps its identity as it climbs.
                ForEach(placed, id: \.piece) { p in
                    Group {
                        if session.isNest(p.piece / 100), let waspSpace {
                            WaspToken(size: p.size + 2).matchedGeometryEffect(id: p.piece % 100, in: waspSpace)
                        } else {
                            HiveToken(session: session, seat: p.piece / 100, size: p.size)
                                .stepping(p.piece, in: compact ? waspSpace : nil, flown: session.flownPiece == p.piece)
                        }
                    }
                    .position(p.point)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func label(_ m: Meadow, onFlower: [Int], length: Int) -> String {
        let s = table ?? session.shown
        var parts = ["\(m.name), \(m.res == .nectar ? "Nectar" : "Pollen") meadow, \(m.track.name) track: \(length) \(length == 1 ? "climb" : "climbs") from the start to claim"]
        if !onFlower.isEmpty { parts.append("on the flower: " + onFlower.map { session.names[$0 / 100] }.joined(separator: ", ")) }
        for seat in s.players.indices {
            for case .track(let mm, let step) in s.players[seat].bees where mm == meadow {
                parts.append("\(session.names[seat]) \(session.describer.climbs(step, of: meadow))")
            }
        }
        return parts.joined(separator: "; ")
    }
}

private extension View {
    /// A bee on the table keeps its identity from the flower up the claim track, so it moves
    /// from step to step instead of vanishing and appearing.
    /// A bee that has just flown there (`flown`) is put down where it landed, not slid across,
    /// and without a fade, which left a moment with no bee at all after the flight.
    @ViewBuilder
    func stepping(_ piece: Int, in space: Namespace.ID?, flown: Bool = false) -> some View {
        if let space {
            matchedGeometryEffect(id: flown ? "flown-\(piece)" : "bee-\(piece)", in: space)
                .transition(flown ? .identity : .opacity)
        } else { self }
    }
}

/// The comb: the dice used this turn, in honeycomb cells.
struct Comb: View {
    let session: GameSession

    var body: some View {
        let dice = session.shown.dice
        let used = dice.filter(\.used)
        HStack(spacing: 3) {
            ForEach(Array(dice.indices), id: \.self) { k in
                ZStack {
                    Hexagon().fill(k < used.count ? Theme.Card.honeyInner : Theme.panel)
                    Hexagon().stroke(Theme.Card.honeyLine.opacity(0.7), lineWidth: 1.2)
                    if k < used.count {
                        FaceIcon(face: used[k].face, size: 18)
                            .opacity(used[k].spent ? 0.35 : 1)
                    }
                }
                .frame(width: 30, height: 34)
            }
            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(used.isEmpty ? "The comb is empty" : "Used this turn: " + used.map { session.describer.faceName($0.face) + ($0.spent ? " (pressed)" : "") }.joined(separator: ", "))
    }
}


/// A die move that would bring nothing, held while the player is asked about it.
struct WastedDie {
    let action: Action
    let die: Int
    let why: String
}

/// A sheet given a page's room on the iPad instead of a small form's.
private struct PageSized: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.presentationSizing(.page) } else { content }
    }
}
