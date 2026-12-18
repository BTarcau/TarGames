import SwiftUI
import BeeKingdomCore

// How to play: the first-game walkthrough (a few pictures to swipe through) and the rules
// screen (the whole game on one page). Every number is read from the card data and the engine's
// rules, so the words can't drift from what the game does.

// MARK: - Pictures shared by the walkthrough and the rules

/// A claim track as on the table: the start box, a box per climb, then the track's dance.
/// `bee` is the box a bee stands on (nil: none).
struct TrackPicture: View {
    var isDance = true
    var climbs = 3
    var bee: Int? = 0
    var color = Color(hex: 0x7a4fb3)
    var boxWidth: CGFloat = 34

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0...climbs, id: \.self) { step in
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(step == 0 ? Theme.honey.opacity(0.45) : Theme.panel)
                    RoundedRectangle(cornerRadius: 5).strokeBorder(step == 0 ? Theme.Card.honeyLine : Theme.line)
                    if step == climbs {
                        Image(systemName: "seal.fill").font(.caption).foregroundStyle(Theme.Card.honeyLine.opacity(0.7))
                    }
                    if bee == step { BeeToken(color: color, size: 22).transition(.scale.combined(with: .opacity)) }
                }
                .frame(width: boxWidth, height: 30)
            }
            TrackIcon(isDance: isDance, size: 24)
        }
        .accessibilityHidden(true)
    }
}

/// An arrow between two pictures.
private struct Arrow: View {
    var down = false
    var body: some View {
        Image(systemName: down ? "arrow.down" : "arrow.right")
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.Card.honeyLine)
            .accessibilityHidden(true)
    }
}

/// A honey hexagon with points in it, as on the cards.
private struct PointsHex: View {
    let text: String
    var size: CGFloat = 44
    var body: some View {
        ZStack {
            Hexagon().fill(Theme.Card.honey)
            Hexagon().stroke(Theme.Card.honeyLine, lineWidth: 1.5)
            Text(text).font(.custom(Fell.roman, fixedSize: size * 0.46)).foregroundStyle(Theme.Card.ink)
        }
        .frame(width: size * 0.89, height: size)
        .accessibilityHidden(true)
    }
}

/// A few Nectar drops or Pollen grains in a row.
private struct ResourceRow: View {
    let resource: Resource
    let count: Int
    var size: CGFloat = 20
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { _ in ResourceIcon(resource: resource, size: size) }
        }
    }
}

// MARK: - The first-game walkthrough

/// Seven pictures to swipe through before a first game, each with a line or two under it.
/// The table's own prompts ("Tap a die to see what it can do") take over from there.
struct Walkthrough: View {
    let cards: CardSet
    var rules = Rules()
    /// "Start playing" before a first game; "Done" when opened from the rules.
    var doneLabel = "Start playing"
    let onDone: () -> Void

    static let seenKey = "beeKingdom.walkthroughSeen"
    /// Runs made for testing (a demo game, autoplaying online players) go straight to the table.
    static var skippedForTesting: Bool {
        let args = ProcessInfo.processInfo.arguments
        return ["-demo", "-onlineAutoplay", "-describe-powers"].contains { args.contains($0) }
    }

    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Page {
        let title: String
        let text: String
        let picture: AnyView
    }

    private func face(_ f: Face) -> String { cards.dice.first { $0.id == f.rawValue }?.name ?? f.rawValue.capitalized }

    private var pages: [Page] {
        let hive = Color(hexString: cards.hives.first { $0.id == "heather" }?.color ?? "#7a4fb3")
        let first = cards.levels[0], second = cards.levels.count > 1 ? cards.levels[1] : cards.levels[0]
        return [
            Page(title: "Welcome to the meadow",
                 text: "You are a hive of bees. Claim meadows and grow your hive: the first hive to \(cards.target) points wins.",
                 picture: AnyView(AimPicture(target: cards.target))),
            Page(title: "Roll your dice",
                 text: "On your turn, tap the dice or shake the \(Device.name). You start with \(first.dice) dice. Each one is a thing you can do, in any order you like.",
                 picture: AnyView(RollPicture(count: first.dice, moving: !reduceMotion))),
            Page(title: "Send a bee out",
                 text: "A \(face(.fly)) die sends a bee to a meadow. Land it on the flower to use the meadow's power, or put it on the claim track under the card to start claiming it. Either way it gathers there.",
                 picture: AnyView(FlyPicture(meadow: cards.meadows.first { $0.num == 2 } ?? cards.meadows[0], color: hive, moving: !reduceMotion))),
            Page(title: "Climb and claim",
                 text: "A \(face(.dance)) or \(face(.buzz)) die moves your bee one box up a track with the same sign. On the last box the meadow is yours: you score its points and keep its power.",
                 picture: AnyView(ClaimPicture(color: hive, moving: !reduceMotion))),
            Page(title: "Gather and grow",
                 text: "\(face(.nectar)) and \(face(.pollen)) fill your stores, one for each bee at a meadow of that kind, on the flower or the track. A \(face(.garden)) die and \(second.cost ?? 2) Nectar or Pollen grow your hive: more dice, more bees, more points.",
                 picture: AnyView(GrowPicture(from: first, to: second))),
            Page(title: "Follow the others",
                 text: "When another hive uses a die, you may pay \(rules.followCost) Pollen to copy it for your own hive. They can copy yours too, so watch what you hand them.",
                 picture: AnyView(FollowPicture(mine: hive, theirs: Color(hexString: cards.hives.first { $0.id == "amber" }?.color ?? "#c57a0a")))),
            Page(title: "Not the dice you wanted?",
                 text: "Roll any of them again: once a turn for free, then \(rules.rerollCost) Nectar a time. Or put two dice in the Honey Press to turn a third to any face. The rules are always in the game's menu.",
                 picture: AnyView(RerollPicture())),
        ]
    }

    var body: some View {
        let pages = pages
        let last = page == pages.count - 1
        VStack(spacing: 0) {
            HStack {
                Spacer()
                // Gone on the last page, where the button below does the same; the space stays so
                // the pages don't shift.
                if last {
                    Color.clear.frame(width: 44, height: 44)
                } else {
                    Button("Skip", action: onDone)
                        .font(.fellCaps(18))
                        .foregroundStyle(Theme.muted)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityHint("Goes straight to the game")
                }
            }
            .padding(.horizontal, 16)

            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { i in
                    pageView(pages[i], number: i + 1, of: pages.count).tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 14) {
                HStack(spacing: 7) {
                    ForEach(pages.indices, id: \.self) { i in
                        Hexagon()
                            .fill(i == page ? Theme.Card.honeyLine : Theme.line)
                            .frame(width: 10, height: 11.5)
                    }
                }
                .accessibilityHidden(true)
                HStack(spacing: 10) {
                    if page > 0 {
                        Button("Back") { turn(to: page - 1) }
                            .buttonStyle(PaperButtonStyle(kind: .outline))
                    }
                    Button {
                        if last { onDone() } else { turn(to: page + 1) }
                    } label: {
                        Text(last ? doneLabel : "Next").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: last ? .primary : .honey))
                }
                .readingWidth(420)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func turn(to i: Int) {
        if reduceMotion { page = i } else { withAnimation(.easeInOut(duration: 0.3)) { page = i } }
    }

    private func pageView(_ p: Page, number: Int, of count: Int) -> some View {
        GeometryReader { geo in
        ScrollView {
            VStack(spacing: 18) {
                p.picture
                    .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 200 : 300)
                    .padding(.vertical, 10)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.Card.honeyLine.opacity(0.4), lineWidth: 1))
                    .accessibilityHidden(true)
                Text(p.title)
                    .font(Fell.title(30, relativeTo: .title))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel("\(p.title), \(number) of \(count)")
                Text(p.text)
                    .font(.fell(19))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            .readingWidth(520)
            // Centered when there's room to spare; scrolls when the words are set large.
            .frame(minHeight: geo.size.height)
        }
        .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: the walkthrough's pictures

private struct AimPicture: View {
    let target: Int
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let skep = Paintings.image("art/hives/heather.jpg") {
                Image(uiImage: skep).resizable().scaledToFit()
                    .frame(maxHeight: 260)
                    .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 150))
                    .blendMode(.multiply)
            }
            PointsHex(text: "\(target)", size: 76).offset(x: -8, y: -8)
        }
    }
}

private struct RollPicture: View {
    let count: Int
    let moving: Bool
    private let faces: [Face] = [.fly, .nectar, .dance, .garden, .pollen, .buzz, .fly]
    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 14) {
                Image(systemName: "hand.tap.fill")
                Image(systemName: "iphone.gen3.radiowaves.left.and.right")
            }
            .font(.largeTitle)
            .foregroundStyle(Theme.accent)
            .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.4)), isActive: moving)
            Arrow(down: true)
            HStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { i in
                    DieView(face: faces[i % faces.count], size: 54)
                        .rotationEffect(.degrees([-6, 4, -3, 7, -5, 3, 0][i % 7]))
                }
            }
        }
    }
}

private struct FlyPicture: View {
    let meadow: Meadow
    let color: Color
    let moving: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(spacing: 10) {
                DieView(face: .fly, size: 54)
                Arrow()
            }
            VStack(spacing: 5) {
                MeadowCardView(meadow: meadow, width: 150, compact: true)
                    .overlay {
                        BeeToken(color: color, size: 32)
                            .offset(y: -14)
                            .phaseAnimator(moving ? [0.0, 1.0] : [0.0]) { bee, lift in
                                bee.offset(y: -5 * lift)
                            } animation: { _ in .easeInOut(duration: 0.9) }
                    }
                TrackPicture(isDance: meadow.track == .waggleDance, climbs: meadow.trackLen ?? 2, bee: 0,
                             color: color, boxWidth: (150 - 27 - 3 * CGFloat(meadow.trackLen ?? 2)) / CGFloat((meadow.trackLen ?? 2) + 1))
                    .frame(width: 150)
            }
            VStack(alignment: .leading, spacing: 0) {
                Label("flower", systemImage: "arrow.left").font(.fellItalic(16, .subheadline))
                Spacer().frame(height: 168)
                Label("claim track", systemImage: "arrow.left").font(.fellItalic(16, .subheadline))
            }
            .foregroundStyle(Theme.muted)
            .fixedSize()
        }
    }
}

private struct ClaimPicture: View {
    let color: Color
    let moving: Bool
    /// The bee's box: it climbs 0 → 3, and the seal shows while it stands on the last one.
    @State private var step = 0

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                DieView(face: .dance, size: 50)
                Text("or").font(.fellItalic(17)).foregroundStyle(Theme.muted)
                DieView(face: .buzz, size: 50)
            }
            Arrow(down: true)
            TrackPicture(isDance: true, climbs: 3, bee: step, color: color, boxWidth: 44)
            HStack(spacing: 8) {
                Image(systemName: "seal.fill").font(.title).foregroundStyle(color)
                Text("Claimed").font(.fellCaps(22, .title3)).foregroundStyle(Theme.ink)
                PointsHex(text: "+3", size: 40)
            }
            .opacity(step == 3 ? 1 : 0.18)
        }
        .task {
            guard moving else { step = 3; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(step == 3 ? 1.8 : 0.8))
                withAnimation(.spring(duration: 0.4, bounce: 0.3)) { step = step == 3 ? 0 : step + 1 }
            }
        }
    }
}

private struct GrowPicture: View {
    let from: Level
    let to: Level
    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                DieView(face: .nectar, size: 46)
                Arrow()
                ResourceRow(resource: .nectar, count: 3)
                Spacer().frame(width: 6)
                DieView(face: .pollen, size: 46)
                Arrow()
                ResourceRow(resource: .pollen, count: 2)
            }
            Rectangle().fill(Theme.line).frame(width: 200, height: 1)
            HStack(spacing: 10) {
                DieView(face: .garden, size: 46)
                Image(systemName: "plus").foregroundStyle(Theme.muted)
                ResourceRow(resource: .nectar, count: to.cost ?? 2)
            }
            Arrow(down: true)
            HStack(spacing: 14) {
                level(from, dim: true)
                Arrow()
                level(to, dim: false)
            }
        }
    }

    private func level(_ l: Level, dim: Bool) -> some View {
        VStack(spacing: 4) {
            Text(l.name).font(.fellCaps(18)).foregroundStyle(Theme.ink)
            HStack(spacing: 3) {
                ForEach(0..<l.dice, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 3).fill(Theme.Card.paperEdge)
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.Card.rule))
                        .frame(width: 13, height: 13)
                }
            }
            PointsHex(text: "\(l.points)", size: 30)
        }
        .padding(8)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12))
        .opacity(dim ? 0.6 : 1)
    }
}

private struct FollowPicture: View {
    let mine: Color
    let theirs: Color
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                BeeToken(color: theirs, size: 40)
                DieView(face: .nectar, size: 52)
                Arrow()
                ResourceRow(resource: .nectar, count: 2, size: 24)
            }
            Rectangle().fill(Theme.line).frame(width: 200, height: 1)
            HStack(spacing: 12) {
                BeeToken(color: mine, size: 40)
                HStack(spacing: 3) {
                    Text("−").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink)
                    ResourceIcon(resource: .pollen, size: 26)
                }
                Arrow()
                DieView(face: .nectar, size: 52, dim: true)
                Arrow()
                ResourceRow(resource: .nectar, count: 3, size: 24)
            }
        }
    }
}

private struct RerollPicture: View {
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                DieView(face: .buzz, size: 48)
                Image(systemName: "arrow.triangle.2.circlepath").font(.title2).foregroundStyle(Theme.accent)
                DieView(face: .fly, size: 48)
            }
            Rectangle().fill(Theme.line).frame(width: 200, height: 1)
            HStack(spacing: 8) {
                DieView(face: .pollen, size: 44, dim: true)
                DieView(face: .buzz, size: 44, dim: true)
                Image(systemName: "plus").foregroundStyle(Theme.muted)
                DieView(face: .nectar, size: 48)
                Arrow()
                DieView(face: .garden, size: 48, highlighted: true)
            }
            Text("Honey Press").font(.fellCaps(17)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - The rules screen

/// The whole game on one page to scroll, with the game's own pieces as pictures.
struct RulesScreen: View {
    let cards: CardSet
    var rules = Rules()
    @Environment(\.dismiss) private var dismiss
    @State private var showingWalkthrough = false

    private func die(_ f: Face) -> DieFace? { cards.dice.first { $0.id == f.rawValue } }
    private func name(_ f: Face) -> String { die(f)?.name ?? f.rawValue.capitalized }
    private var hive: Color { Color(hexString: cards.hives.first?.color ?? "#c57a0a") }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Button { showingWalkthrough = true } label: {
                        Label("See it in pictures", systemImage: "photo.on.rectangle.angled").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                    .accessibilityHint("The short walkthrough shown before a first game")

                    section("The aim") {
                        rule("Be the first hive to **\(cards.target) points**. Points come from the meadows you claim, your hive's level, and your secret mission.")
                        rule("A mission you're meeting counts toward \(cards.target): 18 points and a met 3-point mission is 21. When a hive reaches \(cards.target), the round is played out so everyone has had the same number of turns. Then the missions are shown and the most points wins.")
                        rule("A tie goes to the hive with the most meadows, then the most Nectar and Pollen left. If that's level too, the win is shared.")
                    }

                    section("Setting up") {
                        rule("The table gets two more meadows than there are players. A new one is dealt whenever one is claimed.")
                        rule("Every hive starts at the \(cards.levels[0].name) level with \(cards.levels[0].bees) bees at home, \(cards.start.nectar) Nectar and \(cards.start.pollen) Pollen. A hive holds at most \(cards.maxResource) of each.")
                        rule("You're dealt \(rules.missionsDealt) secret missions and keep one. While you're meeting it, its bonus counts toward \(cards.target); at the end it counts only if you still meet it.")
                    }

                    section("Your turn") {
                        rule("Roll as many dice as your hive's level gives you (\(cards.levels[0].dice) at the start). Use them one at a time, in any order. You don't have to use them all.")
                        ForEach(Face.allCases, id: \.self) { f in
                            HStack(alignment: .top, spacing: 12) {
                                DieView(face: f, size: 40)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(name(f)).font(.fellCaps(18)).foregroundStyle(Theme.ink)
                                    Text(die(f)?.text ?? "").font(.fell(17)).foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }

                    section("Bees and meadows") {
                        TrackPicture(isDance: true, climbs: 3, bee: 1, color: hive)
                        rule("Each meadow has a **flower** (the card) and a **claim track** (the boxes under it). A \(name(.fly)) die moves one bee to either, on any meadow, or back home.")
                        rule("**On the flower** you may use the meadow's power as you land. While the bee stays, it gathers there: Nectar on a Nectar meadow, Pollen on a Pollen meadow.")
                        rule("**On the claim track** the bee starts in the first box. Each \(name(.dance)) or \(name(.buzz)) die, whichever the track shows, moves it up one. While it climbs, it gathers there too, just as on the flower.")
                        rule("When it steps onto the last box, **the meadow is yours**: you score its points and keep its power. Every bee at that meadow flies home, and a new meadow is dealt.")
                        rule("You can have one bee on a meadow's flower and one on its track. Other hives' bees can share them. A flying bee must change meadows: it can't hop between a meadow's flower and its own track.")
                        rule("A claimed meadow's power is used with a \(name(.garden)) die, unless the card says it's always on.")
                    }

                    section("Nectar and Pollen") {
                        HStack(spacing: 16) {
                            HStack(spacing: 6) { ResourceIcon(resource: .nectar, size: 24); Text("Nectar, a drop").font(.fellItalic(17)) }
                            HStack(spacing: 6) { ResourceIcon(resource: .pollen, size: 24); Text("Pollen, a grain").font(.fellItalic(17)) }
                        }
                        .foregroundStyle(Theme.ink)
                        .accessibilityElement(children: .combine)
                        rule("**\(name(.nectar))** gives 1 Nectar for each of your bees at a Nectar meadow, on its flower or its claim track, and 1 for each bee at home.")
                        rule("**\(name(.pollen))** gives 1 Pollen for each of your bees at a Pollen meadow, on its flower or its claim track.")
                        rule("Nectar pays for rerolls, Pollen pays for following, and either one grows your hive.")
                    }

                    section("Rerolls and the Honey Press") {
                        rule("**Reroll:** roll any of your unused dice again. The first reroll each turn is free; after that each one costs \(rules.rerollCost) Nectar.")
                        rule("**Honey Press:** once a turn, put two unused dice in the press to turn a third to any face you like.")
                    }

                    section("Following") {
                        rule("After each die a hive uses, every other hive in turn may pay **\(rules.followCost) Pollen** to do the same thing once for itself, or pass.")
                        rule("Online, the game can ask after each die or once the whole turn is done; whoever starts the game picks.")
                    }

                    section("Watches (a way to follow without stopping)") {
                        rule("Whoever starts the game can pick **Watches** instead. Nobody is asked to follow; each hive sets a watch instead: one face and exactly what it does, like \"\(name(.dance)): climb the Clover Patch track\" or \"\(name(.garden)): grow the hive\".")
                        rule("Every time another hive uses a die with that face, your watch goes off by itself, right after their die, for **\(rules.followCost) Pollen** each time. If you can't pay, or it can't be done just then, it waits.")
                        rule("A watch stays set until you change it. Changing it is free and counts at once, in the middle of someone else's turn too, so keep an eye on the dice they roll. Online too: your change goes straight to their \(Device.name).")
                        rule("Everyone's watch is shown under their score. Before you use a die, check who it would help.")
                    }

                    section("Growing your hive") {
                        rule("Use a \(name(.garden)) die and pay the next level's price, all in Nectar or all in Pollen. New bees join at once; the extra die comes with your next roll.")
                        levelTable
                    }

                    section("Solo: the Paper Nest") {
                        HStack(spacing: 10) {
                            WaspToken(size: 34)
                            Text("Alone, you race a nest of wasps.").font(.fellItalic(17)).foregroundStyle(Theme.ink)
                        }
                        .accessibilityElement(children: .combine)
                        rule("After each of your turns the wasps roll their dice one at a time. Their wasps only ever join claim tracks, and a \(name(.garden)) die is a raid on your hive.")
                        rule("You may pay \(cards.paperNest.rerollCost[.nectar] ?? 1) Nectar and \(cards.paperNest.rerollCost[.pollen] ?? 1) Pollen to make a wasp die roll again, and follow their dice with **watches**: when you end your turn, set one watch for every \(cards.paperNest.followCost) Pollen you have. Each wasp die sets off one watch on its face, for \(cards.paperNest.followCost) Pollen, and it's used up. The wasps never follow you.")
                        rule("The first to \(cards.target) points wins at once. The wasps also win if their nest grows past its last level. The ⓘ on the nest during a game has their rules in full.")
                    }

                    section("Playing online") {
                        rule("Each player uses their own \(Device.name) and plays when it's their move; Game Center sends a notification. A turn waits \(hours(OnlineMatch.turnLimit)); after that the game plays for them and carries on.")
                        rule("Online games follow with **watches**. Set yours at any time, even during someone else's turn. When it goes off it's **used up**: you pay its Pollen, it happens, and you hear about it (the first thing you see when you open the game), so you can set another while you have the Pollen. You may keep one watch for every follow's worth of Pollen, several on the same die too: each die sets off one of them. Your watches are secret: the others only see one when it goes off.")
                    }
                }
                .padding(16)
                .readingWidth()
            }
            .background(Theme.background)
            .navigationTitle("How to play")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .fullScreenCover(isPresented: $showingWalkthrough) {
            Walkthrough(cards: cards, rules: rules, doneLabel: "Done") { showingWalkthrough = false }
        }
    }

    private func hours(_ t: TimeInterval) -> String {
        let h = Int(t / 3600)
        return "\(h) \(h == 1 ? "hour" : "hours")"
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: title)
            content()
        }
    }

    /// A paragraph; `**bold**` marks the words to find when skimming.
    private func rule(_ text: String) -> some View {
        // IM Fell has no bold, so the marked words are set in its small caps.
        var words = (try? AttributedString(markdown: text)) ?? AttributedString(text)
        for run in words.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            words[run.range].font = .fellCaps(17, .body)
            words[run.range].inlinePresentationIntent = nil
        }
        return Text(words)
            .font(.fell(17))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Each level: its price, dice, bees and points.
    private var levelTable: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Level"); Text("Price"); Text("Dice"); Text("Bees"); Text("Points")
            }
            .font(.fellCaps(15, .subheadline))
            .foregroundStyle(Theme.muted)
            ForEach(cards.levels.indices, id: \.self) { i in
                let l = cards.levels[i]
                GridRow {
                    Text(l.name).font(.fellCaps(17))
                    Text(l.cost.map(String.init) ?? "start")
                    Text("\(l.dice)")
                    Text("\(l.bees)")
                    Text("\(l.points)")
                }
                .font(.fell(17))
                .foregroundStyle(Theme.ink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(l.name): \(l.cost.map { "costs \($0)" } ?? "the start"), \(l.dice) dice, \(l.bees) bees, \(l.points) points")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
