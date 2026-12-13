import SwiftUI
import BeeKingdomCore

/// One card of the deck: a meadow (or, for moves that aren't about a meadow, the die itself)
/// with the moves the die in hand can make there.
struct DeckPage: Identifiable {
    let id: String
    let meadow: Int?
    var choices: [Choice]
}

/// The meadows as a deck to swipe through sideways, each card as big as the screen allows, with
/// who's on it and its claim track underneath. With a die in hand, the cards are the places that
/// die can go and each has its moves as buttons; without one it's for looking around, and your
/// dice that could go to a card are shown under it.
struct MeadowDeck: View {
    let session: GameSession
    let seat: Int
    /// The die in hand, if any.
    let face: Face?
    let pages: [DeckPage]
    @Binding var page: String?
    /// False when whatever holds the deck says what it's for (following).
    var showsHeader = true
    /// iPad: each meadow's power in everyday words under its card, not only behind its (i).
    var showsPlain = false
    /// Looking around: the unused dice that could do something at this meadow.
    var diceFor: (Int) -> [Int] = { _ in [] }
    let onPick: (Action) -> Void
    /// More ways than fit as buttons: the step-by-step list for this card.
    let onList: (DeckPage) -> Void
    /// Looking around: use this die here.
    var onDie: (Int, Int) -> Void = { _, _ in }
    let onClose: () -> Void
    /// A picked bee has already flown onto its card here, so the table needn't fly it again.
    var onFlew: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Each big card with its track, on screen: where a picked bee flies to.
    /// Where each big card is on screen, for a bee to land on. Not view state: it changes every
    /// frame while the deck opens, and redrawing the deck for it made the deck slow to appear.
    @State private var slotFrames = FrameStore()

    private var d: Describer { session.describer }

    /// The cards worth showing: a move that would change nothing (a gather that brings in
    /// nothing) isn't offered, and a card left with no moves isn't dealt.
    private var shownPages: [DeckPage] {
        guard face != nil else { return pages }
        let kept = pages.compactMap { p -> DeckPage? in
            guard !p.choices.isEmpty else { return p }
            var q = p
            q.choices = p.choices.filter(\.doesSomething)
            return q.choices.isEmpty ? nil : q
        }
        return kept.isEmpty ? [DeckPage(id: "die", meadow: nil, choices: [])] : kept
    }

    /// Who is choosing, for what they have.
    private var holder: PlayerState? {
        let players = session.shown.players
        guard players.indices.contains(seat), !players[seat].isNest else { return nil }
        return players[seat]
    }

    var body: some View {
        let shown = shownPages
        ScrollViewReader { proxy in
        VStack(spacing: 6) {
            if showsHeader { header }
            // With a die in hand (or one being copied) the deck covers the table: what you have
            // stays in sight here.
            if face != nil, let me = holder {
                HoldingsStrip(player: me, session: session, size: 15)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }
            GeometryReader { geo in
                // The card takes what's left once its track, who's there and the buttons have room.
                // Looking around there are no move buttons, so the card can be bigger still.
                let below: CGFloat = (face == nil ? 128 : 236) + (showsPlain ? 100 : 0)
                let width = max(170, min(geo.size.width - (face == nil ? 52 : 84), (geo.size.height - below) * 5 / 7))
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: face == nil ? 10 : 16) {
                        ForEach(shown) { p in
                            // A card with more moves than fit scrolls, resting on its last button.
                            ScrollView(.vertical) {
                                pageView(p, width: width)
                                    .frame(width: width)
                                    .frame(minHeight: geo.size.height - 8, alignment: .top)
                            }
                            .defaultScrollAnchor(.bottom)
                            .scrollBounceBehavior(.basedOnSize)
                            .scrollClipDisabled()
                            .frame(width: width, height: geo.size.height - 8)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                        .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -22), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                                        .opacity(phase.isIdentity ? 1 : 0.6)
                                }
                                .id(p.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.top, 8)
                    .frame(minHeight: geo.size.height, alignment: .top)
                }
                .contentMargins(.horizontal, max(0, (geo.size.width - width) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $page)
                .scrollIndicators(.hidden)
                // Opened on a card that isn't the first: bring it to the front.
                .onAppear { if let page, page != shown.first?.id { proxy.scrollTo(page, anchor: .center) } }
            }
            if shown.count > 1 { chips(shown, proxy: proxy) }
        }
        .padding(.bottom, 6)
        .background(Theme.background.ignoresSafeArea())
        }
    }

    // MARK: header and chips

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            if let face {
                DieView(face: face, size: 46)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.faceName(face)).font(.fellCaps(22, .title3)).foregroundStyle(Theme.ink)
                    Text(d.faceText(face))
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text("The meadows").font(.fellCaps(22, .title3)).foregroundStyle(Theme.ink)
                    Text("Swipe to look around. Tap the (i) on a card for what its power means.")
                        .font(.fell(15, .subheadline))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            CloseButton(hint: face == nil ? "Back to the table" : "Puts the die back", action: onClose)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    /// One small chip per card, to see them all at once and bring one to the front: a meadow's
    /// points, what it gathers and its track; the die for moves that aren't on a meadow.
    private func chips(_ shown: [DeckPage], proxy: ScrollViewProxy) -> some View {
        // Before any swipe the first card is in front.
        let front = shown.contains { $0.id == page } ? page : shown.first?.id
        let row = HStack(spacing: 4) {
            ForEach(shown) { p in
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                        page = p.id
                        proxy.scrollTo(p.id, anchor: .center)
                    }
                } label: {
                    chip(p, front: p.id == front)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chipLabel(p))
                .accessibilityHint("Brings this card to the front")
                .accessibilityAddTraits(p.id == front ? .isSelected : [])
            }
        }
        // Six fit across a phone; more scroll.
        return ViewThatFits(in: .horizontal) {
            row.padding(.horizontal, 16)
            ScrollView(.horizontal) { row.padding(.horizontal, 16) }
                .scrollIndicators(.hidden)
        }
        .animation(.easeOut(duration: 0.15), value: page)
    }

    private func chip(_ p: DeckPage, front: Bool) -> some View {
        chipFace(p)
            .frame(width: 50, height: 46)
            .background(front ? Theme.panel : Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(front ? Theme.accent : Theme.line, lineWidth: front ? 2 : 1))
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func chipFace(_ p: DeckPage) -> some View {
        if let m = p.meadow {
            let meadow = session.engine.meadow(m)
            VStack(spacing: 2) {
                ZStack {
                    Hexagon().fill(Theme.Card.honey)
                    Hexagon().stroke(Theme.Card.honeyLine, lineWidth: 1)
                    Text("\(session.engine.value(m))")
                        .font(.custom(Fell.roman, fixedSize: 12))
                        .foregroundStyle(Theme.Card.ink)
                }
                .frame(width: 18, height: 20)
                HStack(spacing: 3) {
                    ResourceIcon(resource: meadow.res, size: 12)
                    TrackIcon(isDance: meadow.track == .waggleDance, size: 14)
                }
            }
            .accessibilityHidden(true)
        } else if let face {
            DieView(face: face, size: 26)
                .accessibilityHidden(true)
        }
    }

    private func chipLabel(_ p: DeckPage) -> String {
        if let m = p.meadow { return d.meadowName(m) }
        return face.map(d.faceName) ?? "Card"
    }

    // MARK: a card and what can be done there

    @ViewBuilder
    private func pageView(_ p: DeckPage, width: CGFloat) -> some View {
        VStack(spacing: 10) {
            if let m = p.meadow {
                MeadowSlot(session: session, meadow: m, width: width, compact: false)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { slotFrames.rects[m] = $0 }
                whoIsHere(m)
                if showsPlain, let plain = session.engine.meadow(m).plain {
                    Text(plain)
                        .font(.fell(18, .body))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 6)
                }
            } else if let face {
                dieCard(face, width: width, nothing: p.choices.isEmpty)
            }
            if face != nil {
                moves(p)
            } else if let m = p.meadow {
                let dice = diceFor(m)
                if !dice.isEmpty {
                    HStack(spacing: 8) {
                        Text("Your dice can come here:")
                            .font(.fellItalic(15, .subheadline))
                            .foregroundStyle(Theme.muted)
                        ForEach(dice, id: \.self) { i in
                            if session.state.dice.indices.contains(i) {
                                Button { onDie(i, m) } label: { DieView(face: session.state.dice[i].face, size: 40) }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Use \(d.faceName(session.state.dice[i].face)) here")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Who has a bee on this meadow, in words (the tokens are on the card and its track).
    @ViewBuilder
    private func whoIsHere(_ m: Int) -> some View {
        let s = session.shown
        let lines = s.players.indices.flatMap { who in
            s.players[who].bees.compactMap { spot -> String? in
                switch spot {
                case .flower(m): "\(session.names[who]) on the flower"
                case .track(m, let step): "\(session.names[who]) \(session.describer.climbs(step, of: m))"
                default: nil
                }
            }
        }
        Text(lines.isEmpty ? "Nobody here yet" : lines.joined(separator: " · "))
            .font(.fellItalic(14, .footnote))
            .foregroundStyle(Theme.muted)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.center)
    }

    /// For moves that aren't about one meadow (Sip Nectar, flying home): the die, large.
    private func dieCard(_ face: Face, width: CGFloat, nothing: Bool) -> some View {
        VStack(spacing: 14) {
            DieView(face: face, size: width * 0.36)
            Text(d.faceName(face)).font(.fellCaps(26, .title2)).foregroundStyle(Theme.Card.ink)
            Text(nothing ? d.whyNothing(face, seat: seat) : d.faceText(face))
                .font(.fell(17))
                .foregroundStyle(Theme.Card.soft)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
        }
        .frame(width: width, height: width * 1.05)
        .background(LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: width * 0.045, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: width * 0.045, style: .continuous).strokeBorder(Theme.Card.rule, lineWidth: 1))
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.3), radius: 10, y: 6)
    }

    private func moves(_ p: DeckPage) -> some View {
        PageMoves(choices: p.choices, face: face, describer: d, session: session,
                  slot: p.meadow.map { m in (m, { [slotFrames] in slotFrames.rects[m] }) }, onFlew: onFlew, onPick: onPick, onList: { onList(p) })
            .id(p.choices.map(\.id))
    }
}

/// The moves on one card as buttons: first what to do there (land on the flower, join the track),
/// then, only if there's more to decide, which bee and whether to use the power.
struct PageMoves: View {
    let choices: [Choice]
    /// The moves worth offering: a gather that brings in nothing isn't one. Worked out once, with
    /// `paths`: a card can have well over a thousand moves (a Fly with Yarrow Bank on the table),
    /// and working them out again for every move, every time one was looked up, froze the app.
    private let live: [Choice]
    /// Each live move's steps, in the order they're asked.
    private let paths: [[String]]
    let face: Face?
    let describer: Describer
    /// iPad, under a small card on the table: small buttons one above the other, four at most.
    var stacked = false
    /// For showing which bee as cards: the meadows the bees are on, and the hive.
    var session: GameSession? = nil
    /// The card these moves are for and where it is on screen, for a picked bee to fly to.
    var slot: (meadow: Int, frame: () -> CGRect?)? = nil
    var slotCompact = false
    var onFlew: () -> Void = {}
    let onPick: (Action) -> Void
    let onList: () -> Void
    /// The steps picked so far, and which of them were the only option (Back skips those).
    @State private var prefix: [String] = []
    @State private var automatic: [Bool] = []
    @State private var pickingBee = false
    /// The bee that flew onto the card at step `depth` (picked with `key`): it waits there while
    /// the rest of the move is chosen.
    @State private var landed: Landed?
    private struct Landed {
        let depth: Int
        let key: String
        let seat: Int
        let point: CGPoint
        let size: CGFloat
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Option: Identifiable {
        let key: String
        let leaf: Choice?
        var id: String { key }
    }

    init(choices: [Choice], face: Face?, describer: Describer, stacked: Bool = false, session: GameSession? = nil,
         slot: (meadow: Int, frame: () -> CGRect?)? = nil, slotCompact: Bool = false, onFlew: @escaping () -> Void = {},
         onPick: @escaping (Action) -> Void, onList: @escaping () -> Void) {
        self.choices = choices
        let live = choices.filter(\.doesSomething)
        self.live = live
        self.paths = live.map { MoveWords.steps(for: $0, alone: live.count == 1) }
        self.face = face
        self.describer = describer
        self.stacked = stacked
        self.session = session
        self.slot = slot
        self.slotCompact = slotCompact
        self.onFlew = onFlew
        self.onPick = onPick
        self.onList = onList
    }

    /// The live moves still open after `path`'s steps.
    private func stillOpen(after path: [String]) -> [Choice] {
        live.indices.filter { paths[$0].starts(with: path) }.map { live[$0] }
    }

    private var options: [Option] {
        let k = prefix.count
        var order: [String] = []
        var groups: [String: [Int]] = [:]
        for (i, path) in paths.enumerated() where path.count > k && Array(path.prefix(k)) == prefix {
            if groups[path[k]] == nil { order.append(path[k]) }
            groups[path[k], default: []].append(i)
        }
        // Using a power comes before leaving it.
        if let leave = order.firstIndex(of: "Don't use its power") { order.append(order.remove(at: leave)) }
        return order.map { key in
            let g = groups[key]!
            // One move left this way: it's made on this tap, with no more to ask.
            return Option(key: key, leaf: g.count == 1 ? live[g[0]] : nil)
        }
    }

    /// The words long options all start with ("Use its power: bee on the Clover Patch track, for"),
    /// said once above the buttons so each button only has what tells it apart.
    private var sharedStart: [Substring] {
        let keys = options.map(\.key).filter { $0 != "Don't use its power" }
        // Dice to tap have no words to share.
        guard keys.allSatisfy({ if case .text = Step($0) { true } else { false } }) else { return [] }
        guard keys.count > 1, keys.contains(where: { $0.count > 30 }) else { return [] }
        let words = keys.map { $0.split(separator: " ") }
        let most = (words.map(\.count).min() ?? 1) - 1
        var n = 0
        while n < most, words.allSatisfy({ $0[n] == words[0][n] }) { n += 1 }
        // Only when the shared start is a phrase of its own ("Use its power: …, for"), so two bees
        // on the same meadow aren't cut in the middle of their names.
        let start = Array(words[0].prefix(n))
        return n >= 3 && start.contains(where: { $0.hasSuffix(":") || $0.hasSuffix(",") }) ? start : []
    }

    var body: some View {
        let options = options
        let shared = sharedStart
        VStack(spacing: 6) {
            if automatic.contains(false) {
                Button {
                    prefix.removeLast(); automatic.removeLast()
                    while automatic.last == true { prefix.removeLast(); automatic.removeLast() }
                } label: {
                    Label(prefix.enumerated().filter { !automatic[$0.offset] }.map { Step.words($0.element) }.joined(separator: " · "), systemImage: "chevron.left")
                        .font(.fellItalic(15, .subheadline))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Changes the last choice")
            }
            if !shared.isEmpty, options.count <= (stacked ? 4 : 3) {
                Text(shared.joined(separator: " ") + "…")
                    .font(.fellItalic(stacked ? 13 : 15, .subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
            let kind = Step.kind(of: options.map(\.key))
            if let prompt = Step.prompt(for: options.map(\.key)) {
                Text(prompt)
                    .font(.fellItalic(stacked ? 13 : 15, .subheadline))
                    .foregroundStyle(Theme.muted)
            }
            if kind == .beeRow, session != nil {
                // Which bee: the cards they're on, in a sheet (opened by itself on this step).
                Button { openBees() } label: { Text("Choose the bee").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .primary, corner: stacked ? 12 : nil, fontSize: stacked ? 15 : 18))
            } else if kind == .dieRow || kind == .faceRow {
                // Which die, then which face: the dice themselves to tap.
                DieStepRow(keys: options.map(\.key), size: stacked ? 34 : 44, describer: describer) { key in options.first { $0.key == key }.map(choose) }
            } else if kind == .diceSet {
                DiceSetPicker(keys: options.map(\.key), size: stacked ? 34 : 44, describer: describer) { key in options.first { $0.key == key }.map(choose) }
            } else if kind == .amount {
                AmountPicker(keys: options.map(\.key), compact: stacked) { key in options.first { $0.key == key }.map(choose) }
            } else if options.count > (stacked ? 4 : 3) {
                Button(action: onList) { Text("Choose how · \(options.count) ways").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .primary, corner: stacked ? 12 : nil, fontSize: stacked ? 15 : 18))
            } else if stacked {
                ForEach(Array(options.enumerated()), id: \.element.id) { k, option in
                    optionButton(option, primary: k == 0, compact: true)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if options.count == 2 {
                // Two ways: side by side, the same height.
                HStack(spacing: 8) {
                    ForEach(Array(options.enumerated()), id: \.element.id) { k, option in
                        optionButton(option, primary: k == 0, compact: true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(options.enumerated()), id: \.element.id) { k, option in
                    optionButton(option, primary: k == 0, compact: false)
                }
            }
        }
        .onAppear(perform: skipSingleSteps)
        .onChange(of: prefix) { skipSingleSteps() }
        // Opened by itself only after a tap here ("Land on the flower"), not as a card comes
        // into view, so the cards beside it in the deck don't open it too.
        .overlay {
            if let l = landed, waiting(l) {
                GeometryReader { g in
                    let o = g.frame(in: .global).origin
                    HiveToken(session: session!, seat: l.seat, size: l.size)
                        .position(x: l.point.x - o.x, y: l.point.y - o.y)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .onChange(of: options.map(\.key)) { _, keys in
            if session != nil, automatic.last == false, Step.kind(of: keys) == .beeRow { openBees() }
        }
        .animation(.easeOut(duration: 0.18), value: prefix)
        // Our own layer over the table (not a sheet), so a picked bee can fly out of it onto the card.
        .fullScreenCover(isPresented: $pickingBee) { beeSheet }
    }

    /// Where the bee is going, when every move here goes to the same place: "Land on the Lavender Rows flower".
    private var destination: String? {
        // The moves still open after the steps picked so far.
        let open = stillOpen(after: prefix)
        let places = Set(open.compactMap { c -> String? in
            if case .fly(_, let to, _) = MoveWords.effect(c.action) { return describer.destination(to) }
            return nil
        })
        return places.count == 1 && open.allSatisfy({ if case .fly = MoveWords.effect($0.action) { true } else { false } }) ? places.first : nil
    }

    private func openBees() {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { pickingBee = true }
    }

    @ViewBuilder private var beeSheet: some View {
        if let session {
            let options = options
            BeeFlightLayer(title: destination, keys: options.map(\.key), session: session,
                           landing: landing(after:), meadow: slot?.meadow, flying: flying) { key, flew in
                // Gone at once (it faded out itself), then the move is made.
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) { pickingBee = false }
                if let key {
                    if flew, let end = landing(after: key), case .bee(let seat, _, _) = Step(key) {
                        landed = Landed(depth: prefix.count, key: key, seat: seat, point: end.point, size: end.size)
                    }
                    options.first { $0.key == key }.map(choose)
                }
            }
        }
    }

    /// Where the bee picked with `key` lands on this card, and how big it is there; nil when it
    /// goes somewhere else (home, another card), so it doesn't fly.
    private func landing(after key: String) -> (point: CGPoint, size: CGFloat)? {
        guard let slot, let frame = slot.frame() else { return nil }
        let path = prefix + [key]
        let open = stillOpen(after: path)
        let places = Set(open.compactMap { c -> Destination? in
            if case .fly(_, let to, _) = MoveWords.effect(c.action) { return to }
            return nil
        })
        guard places.count == 1, let to = places.first, let session else { return nil }
        let length = session.engine.length(slot.meadow)
        switch to {
        case .flower(let m) where m == slot.meadow:
            return MeadowSlot.landing(on: .flower(m), meadow: m, in: frame, length: length, compact: slotCompact, state: session.shown)
        case .track(let m) where m == slot.meadow:
            return MeadowSlot.landing(on: .track(m, step: 0), meadow: m, in: frame, length: length, compact: slotCompact, state: session.shown)
        default:
            return nil
        }
    }

    private func optionButton(_ option: Option, primary: Bool, compact: Bool) -> some View {
        Button {
            choose(option)
        } label: {
            VStack(spacing: 1) {
                Text(label(option)).lineLimit(3).minimumScaleFactor(0.75)
                if let leaf = option.leaf {
                    Text(leaf.outcome.isEmpty ? MoveWords.nothing(leaf.action) : leaf.outcome)
                        .font(.fellItalic(compact ? 12 : 14, .footnote))
                        .opacity(0.85)
                } else {
                    Text(brings(option)).font(.fellItalic(compact ? 12 : 14, .footnote)).opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.vertical, stacked ? 3 : compact ? 6 : 3)
        }
        .buttonStyle(PaperButtonStyle(kind: primary ? .primary : .outline, corner: 12, fontSize: compact ? 15 : 18))
        .accessibilityLabel(Step.words(option.key))
        .accessibilityHint(option.leaf == nil ? "More to choose" : "Does it now")
    }

    /// Every move still open sends a bee somewhere, so picking a bee means it leaves.
    private var flying: Bool {
        let open = stillOpen(after: prefix)
        return !open.isEmpty && open.allSatisfy(\.flies)
    }

    /// Under an option with more to choose: what it brings. Landing gathers that meadow's kind;
    /// joining the track gathers too and climbs towards claiming it; otherwise the outcome every
    /// way on shares, if they share one.
    private func brings(_ option: Option) -> String {
        let path = prefix + [option.key]
        let open = stillOpen(after: path)
        if option.key == "Land on the flower" || option.key == "Join the claim track" {
            let places = Set(open.compactMap { c -> Destination? in
                if case .fly(_, let to, _) = MoveWords.effect(c.action) { return to }
                return nil
            })
            if places.count == 1, let to = places.first {
                let e = describer.engine
                switch to {
                case .flower(let m):
                    return "gathers \(describer.resourceName(e.meadow(m).res)) here"
                case .track(let m):
                    return "gathers \(describer.resourceName(e.meadow(m).res)) · \(describer.count(e.length(m), "climb")) to claim · worth \(e.value(m))"
                case .home:
                    break
                }
            }
        }
        let outcomes = Set(open.map(\.outcome))
        if outcomes.count == 1, let only = outcomes.first, !only.isEmpty { return only }
        return "then choose which"
    }

    /// The landed bee still belongs to the steps picked so far.
    private func waiting(_ l: Landed) -> Bool {
        prefix.count > l.depth && prefix[l.depth] == l.key
    }

    private func choose(_ option: Option) {
        if let leaf = option.leaf {
            // Its bee already flew here: the table makes the move without flying it again.
            if let l = landed, waiting(l) || (l.depth == prefix.count && l.key == option.key) { onFlew() }
            onPick(leaf.action)
        } else { prefix.append(option.key); automatic.append(false) }
    }

    /// The only move on the card says all of what it does; otherwise the step is the label.
    private func label(_ option: Option) -> String {
        if live.count == 1, let only = live.first, option.leaf != nil {
            return MoveWords.labels(for: [only], face: face, describer: describer)[0]
        }
        let shared = sharedStart
        if !shared.isEmpty, option.key != "Don't use its power" {
            let own = option.key.split(separator: " ").dropFirst(shared.count).joined(separator: " ")
            return own.prefix(1).uppercased() + own.dropFirst()
        }
        return Step.words(option.key)
    }

    /// A step with only one way on (one bee that can go, say) is taken without asking.
    private func skipSingleSteps() {
        while options.count == 1, options[0].leaf == nil {
            prefix.append(options[0].key)
            automatic.append(true)
        }
    }
}

/// Short words for a move's button, given the card it's shown under.
enum MoveWords {
    static func effect(_ a: Action) -> Effect? {
        switch a {
        case .useDie(_, let e), .follow(let e): e
        default: nil
        }
    }

    /// What to say under a move that changes no numbers.
    static func nothing(_ a: Action) -> String {
        switch effect(a) {
        case .gather: "Brings in nothing right now"
        case .fly(_, .home, _): "The bee comes home"
        case .fly(_, .flower, _): "The bee lands here"
        case .fly(_, .track, _): "The bee starts up the track"
        case .advance: "One step closer to claiming it"
        default: ""
        }
    }

    /// A choice's steps in the order they're asked on a card: what to do there first, then which
    /// bee, then the power. The card is the meadow, so the meadow isn't named again.
    static func steps(for c: Choice, alone: Bool) -> [String] {
        var steps = c.path
        switch effect(c.action) {
        case .fly(_, let to, _) where steps.count > 1:
            let what = switch to {
            case .home: "Fly home"
            case .flower: "Land on the flower"
            case .track: "Join the claim track"
            }
            steps = [what, steps[0]] + steps.dropFirst(2)
        case .advance where alone:
            steps = ["Move up a step"]
        case .usePower where steps.count > 1:
            steps.removeFirst()
        default:
            break
        }
        return steps
    }

    /// One label per choice: the steps that tell these choices apart, in everyday words.
    static func labels(for choices: [Choice], face: Face?, describer d: Describer) -> [String] {
        let paths = choices.map { c -> [String] in
            var steps = c.path
            switch effect(c.action) {
            case .fly(_, let to, _) where steps.count > 1:
                steps[1] = switch to {
                case .home: "Fly home"
                case .flower: "Land on the flower"
                case .track: "Join the claim track"
                }
            case .advance where choices.count == 1:
                steps = ["Move up a step"]
            default:
                break
            }
            return steps
        }
        guard choices.count > 1 else {
            // The bee is the only one that can go, so it needn't be named.
            var steps = paths.first ?? []
            if case .fly = choices.first.flatMap({ effect($0.action) }), steps.count > 1 { steps.removeFirst() }
            if case .usePower = choices.first.flatMap({ effect($0.action) }), steps.count > 1 { steps.removeFirst() }
            return [steps.isEmpty ? (face.map(d.faceName) ?? "Do it") : steps.map(Step.words).joined(separator: " · ")]
        }
        // Leave out the steps every choice shares.
        let longest = paths.map(\.count).max() ?? 0
        let shared = (0..<longest).filter { k in
            paths.allSatisfy { $0.count > k && $0[k] == paths[0][k] }
        }
        return paths.map { steps in
            let own = steps.indices.filter { !shared.contains($0) }.map { steps[$0] }
            return own.isEmpty ? (steps.last.map(Step.words) ?? "Do it") : own.map(Step.words).joined(separator: " · ")
        }
    }
}

/// Which bee, over the table: the cards the bees are on in a panel from the bottom. The bee picked
/// flies up from where it was tapped as the panel fades, and lands on the card the move is for.
struct BeeFlightLayer: View {
    let title: String?
    let keys: [String]
    let session: GameSession
    /// Where the bee picked lands (on screen) and its size there; nil: no flight.
    let landing: (String) -> (point: CGPoint, size: CGFloat)?
    /// The meadow the bee goes to: the panel covers the lower half of its card, so it's said here.
    var meadow: Int? = nil
    /// The bee picked flies off, so each bee's card says what leaving costs.
    var flying = false
    /// The key picked (nil for Cancel), and whether its bee flew; called once it has landed.
    let onDone: (String?, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var fading = false
    @State private var flight: Flight?
    @State private var progress: CGFloat = 0

    private struct Flight {
        let seat: Int
        let from: CGPoint
        let to: CGPoint
        let size: CGFloat
    }

    var body: some View {
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            ZStack(alignment: .bottom) {
                Color.black.opacity(shown && !fading ? 0.28 : 0)
                    .ignoresSafeArea()
                    .onTapGesture(perform: cancel)
                    .accessibilityHidden(true)
                panel
                    .frame(maxHeight: geo.size.height * 0.82)
                    .offset(y: shown ? 0 : geo.size.height)
                    .opacity(fading ? 0 : 1)
                if let f = flight {
                    HiveToken(session: session, seat: f.seat, size: f.size)
                        .modifier(FlightPath(progress: progress,
                                             from: CGPoint(x: f.from.x - origin.x, y: f.from.y - origin.y),
                                             to: CGPoint(x: f.to.x - origin.x, y: f.to.y - origin.y),
                                             startScale: 26 / f.size))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea(edges: .bottom)
        .presentationBackground(.clear)
        .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.12)) { shown = true } }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Text("Which bee?").font(.fellCaps(20, .headline)).foregroundStyle(Theme.ink)
                HStack {
                    Spacer()
                    CloseButton(hint: "Back to the card", action: cancel)
                }
            }
            if let title {
                Text(title).font(.fell(19, .body)).foregroundStyle(Theme.ink)
            }
            if flying, let about {
                VStack(alignment: .leading, spacing: 2) {
                    Text(about.line)
                        .font(.fellItalic(15, .subheadline))
                        .foregroundStyle(Theme.ink)
                    if let power = about.power {
                        Text(power)
                            .font(.fell(14, .footnote))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(3)
                            .minimumScaleFactor(0.85)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            if let me = holder {
                HoldingsStrip(player: me, session: session, size: 15)
            }
            Text("Tap a bee to send")
                .font(.fellItalic(15, .subheadline))
                .foregroundStyle(Theme.muted)
            ScrollView {
                BeePicker(keys: keys, session: session, flying: flying, onPick: pick)
                    .padding(.bottom, 30)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 2)
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    /// What the meadow the bee goes to is: "Nectar meadow · Buzz track, 2 climbs · worth 3 points",
    /// and its power, if it has one.
    private var about: (line: String, power: String?)? {
        guard let meadow else { return nil }
        let card = session.engine.meadow(meadow)
        let d = session.describer
        let line = "\(d.resourceName(card.res)) meadow · \(card.track.name) track, \(d.count(session.engine.length(meadow), "climb"))"
            + " · worth \(d.count(session.engine.value(meadow), "point"))"
        return (line, card.power)
    }

    /// Who is choosing, for what they have.
    private var holder: PlayerState? {
        let s = session.shown
        guard let seat = s.decider, s.players.indices.contains(seat), !s.players[seat].isNest else { return nil }
        return s.players[seat]
    }

    private func pick(_ key: String, from start: CGPoint?) {
        guard flight == nil else { return }
        guard !reduceMotion, let start, let end = landing(key), case .bee(let seat, _, _) = Step(key) else {
            withAnimation(.easeOut(duration: 0.2)) { fading = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onDone(key, false) }
            return
        }
        flight = Flight(seat: seat, from: start, to: end.point, size: end.size)
        withAnimation(.easeOut(duration: 0.3)) { fading = true }
        withAnimation(.easeInOut(duration: BeeFlight.duration)) {
            progress = 1
        } completion: {
            onDone(key, true)
        }
    }

    private func cancel() {
        guard flight == nil else { return }
        withAnimation(.easeIn(duration: 0.25)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onDone(nil, false) }
    }
}

/// A bee's flight: up from where it was in an arc, a little bigger at the top, down where it lands.
private struct FlightPath: ViewModifier, @MainActor Animatable {
    var progress: CGFloat
    let from: CGPoint
    let to: CGPoint
    let startScale: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = progress
        // The top of the arc: above the higher end, more for a longer flight.
        let lift = 80 + hypot(to.x - from.x, to.y - from.y) * 0.25
        let control = CGPoint(x: (from.x + to.x) / 2, y: min(from.y, to.y) - lift)
        let x = (1 - t) * (1 - t) * from.x + 2 * (1 - t) * t * control.x + t * t * to.x
        let y = (1 - t) * (1 - t) * from.y + 2 * (1 - t) * t * control.y + t * t * to.y
        let scale = (startScale + (1 - startScale) * t) * (1 + 0.35 * sin(CGFloat.pi * t))
        content
            .scaleEffect(scale)
            .rotationEffect(.degrees(Double(sin(CGFloat.pi * 2 * t)) * 12))
            .shadow(color: .black.opacity(0.25 * sin(CGFloat.pi * t)), radius: 8 * sin(CGFloat.pi * t), y: 10 * sin(CGFloat.pi * t))
            .position(x: x, y: y)
    }
}

/// Screen frames kept outside view state, so recording them doesn't redraw anything.
final class FrameStore {
    var rects: [Int: CGRect] = [:]
}
