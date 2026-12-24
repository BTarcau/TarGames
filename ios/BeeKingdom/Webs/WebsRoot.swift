import SwiftUI
import Combine

// Webs: find the theme's words in a board of letters, and the bridge that names the theme and runs
// from side to side. Three levels, each climbing, each with its own Game Center leaderboard.
//
// The rules are in WebsEngine.swift, the webs in webs.json (made by design/webs/make.sh from
// design/webs/themes.txt), and the launch arguments for testing at the end of WebsModel.swift.

struct WebsRoot: View {
    @State private var model = WebsModel()
    @State private var help = false
    @AppStorage("webs-seen-help") private var seenHelp = false
    @Environment(\.scenePhase) private var scenePhase
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            switch model.screen {
            case .home: WebsHome(model: model, help: $help)
            case .level(let level): WebsLevelScreen(model: model, level: level)
            case .play:
                if let puzzle = model.puzzle, let game = model.game {
                    WebsPlay(model: model, puzzle: puzzle, game: game, help: $help)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .tgOverlays()
        .sheet(isPresented: $help) { WebsHelp() }
        .onChange(of: help) { _, up in
            model.covered = up
            if up { seenHelp = true }
        }
        .onChange(of: model.screen, initial: true) { _, screen in
            if screen == .play, !seenHelp { help = true }
        }
        .task { await model.report() }
        .onReceive(clock) { _ in if scenePhase == .active { model.tick() } }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.clearPath(); model.save() }
        }
        .onDisappear { model.save() }
    }
}

/// The way back, on every Webs screen.
private struct WebsBack: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "chevron.left")
                .font(.fell(17, .subheadline))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to \(title)")
    }
}

private struct WebsHelpButton: View {
    @Binding var help: Bool
    var body: some View {
        Button { help = true } label: {
            Image(systemName: "questionmark.circle").font(.title3).foregroundStyle(Theme.muted)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("How to play")
    }
}

// MARK: - Home: the three levels

private struct WebsHome: View {
    let model: WebsModel
    @Binding var help: Bool
    @Environment(\.tgHome) private var home

    private func about(_ level: WebsLevel) -> String {
        switch level {
        case .easy: "Plain clues, short words"
        case .medium: "Looser clues, longer threads"
        case .hard: "Sly clues, tangled threads"
        }
    }

    var body: some View {
        GeometryReader { box in
            if TGPad.isWide(box.size) {
                // an iPad on its side: the painting as tall as the screen, the levels beside it
                let art = min(box.size.height - 48, box.size.width * 0.5)
                HStack(spacing: 40) {
                    WebsPainting().frame(width: art, height: art)
                    VStack(spacing: 18) {
                        title
                        ForEach(WebsLevel.allCases) { level in row(level) }
                    }
                    .frame(maxWidth: 460)
                    .tgPadText()
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .top) { bar.padding(.horizontal, 18) }
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        bar
                        WebsPainting().frame(width: 240, height: 240)
                        title
                        ForEach(WebsLevel.allCases) { level in row(level) }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                    .readingWidth(520)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var bar: some View {
        HStack {
            WebsBack(title: "TarGames", action: home)
            Spacer()
            WebsHelpButton(help: $help)
        }
    }

    private var title: some View {
        VStack(spacing: 2) {
            Text("Webs").font(.fellCaps(46, .largeTitle)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Find the words that hang together").font(.fellItalic(18)).foregroundStyle(Theme.muted)
        }
    }

    private func row(_ level: WebsLevel) -> some View {
        let done = model.solved(level), all = model.webs(level).count
        return Button { model.screen = .level(level) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(level.name).font(.fellCaps(25, .title2)).foregroundStyle(Theme.ink)
                    Text(about(level)).font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(done) of \(all)").font(.fell(19)).foregroundStyle(Theme.ink)
                    if done > 0 {
                        Text("\(model.points(level)) points").font(.fellItalic(15, .subheadline)).foregroundStyle(Theme.muted)
                    }
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .paperPanel(padding: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - One level: its webs and its leaderboard

/// The level's name and Play button stay at the top and the leaderboard at the bottom; the webs scroll
/// between them, starting at the newest ones open.
private struct WebsLevelScreen: View {
    let model: WebsModel
    let level: WebsLevel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { room in
            if typeSize.isAccessibilitySize || room.size.height < 560 {
                // no room to hold anything still: it all scrolls together
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        top
                        grid
                        bottom(tallest: nil)
                    }
                    .padding(.bottom, 24)
                    .modifier(Column())
                }
            } else {
                VStack(spacing: 0) {
                    top.padding(.bottom, 2).modifier(Column())
                    ScrollView {
                        grid.padding(.vertical, 10).modifier(Column())
                    }
                    .defaultScrollAnchor(.bottom, for: .initialOffset)
                    // the leaderboard arriving makes this shorter: keep the newest webs in sight
                    .defaultScrollAnchor(.bottom, for: .sizeChanges)
                    .scrollBounceBehavior(.basedOnSize)
                    bottom(tallest: room.size.height * 0.27)
                        .padding(.top, 8).padding(.bottom, 12).modifier(Column())
                }
            }
        }
    }

    private struct Column: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, 18)
                .readingWidth(TGPad.isPad ? 720 : 520)
                .tgPadText()
        }
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 16) {
            WebsBack(title: "Webs") { model.screen = .home }
            Text(level.name).font(.fellCaps(38, .largeTitle)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let next = model.next(level) {
                Button { model.play(next) } label: {
                    Text(model.started(next) ? "Carry on with web \(model.number(next))" : "Play web \(model.number(next))")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary, fontSize: 20))
            }
            SectionLabel(title: "Webs", note: "\(model.solved(level)) of \(model.webs(level).count) solved")
        }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: TGPad.isPad ? 76 : 58, maximum: TGPad.isPad ? 96 : 76), spacing: 10)], spacing: 10) {
            ForEach(model.open(level)) { web($0) }
        }
    }

    private func bottom(tallest: CGFloat?) -> some View {
        let left = model.webs(level).count - model.open(level).count
        return VStack(alignment: .leading, spacing: 16) {
            if left > 0 {
                Text("\(left) more open as you solve these.").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
            }
            WebsLeaders(level: level, points: model.points(level), solved: model.solved(level), tallest: tallest)
        }
    }

    private func web(_ p: WebsPuzzle) -> some View {
        let score = model.scores[p.id], n = model.number(p), begun = model.started(p)
        return Button { model.play(p) } label: {
            VStack(spacing: 0) {
                Text("\(n)").font(.fellCaps(23, .title3))
                    .foregroundStyle(score != nil ? Theme.Card.ink : Theme.ink)
                Text(score.map { "\($0.points)" } ?? (begun ? "begun" : " "))
                    .font(.fellItalic(14, .caption))
                    .foregroundStyle(score != nil ? Theme.Card.ink : Theme.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(score != nil ? Theme.honey : Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(score != nil ? WebsTheme.bridgeLine : Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Web \(n)" + (score.map { ", solved, \($0.points) points" } ?? (begun ? ", begun" : "")))
    }
}

// MARK: - Playing

private struct WebsPlay: View {
    let model: WebsModel
    let puzzle: WebsPuzzle
    let game: WebsGame
    @Binding var help: Bool

    var body: some View {
        GeometryReader { room in
            if TGPad.isWide(room.size) {
                // an iPad on its side: the letters as tall as the screen, the clue and the rest beside them
                let column = min(440, max(340, room.size.width * 0.34))
                HStack(spacing: 28) {
                    board(biggest: 130)
                        .padding(.vertical, 14)
                    VStack(spacing: 16) {
                        bar
                        clue
                        readout.frame(height: 48)
                        Spacer(minLength: 0)
                        if game.done { WebsResult(model: model, puzzle: puzzle, game: game) } else { footer }
                    }
                    .frame(width: column)
                    .padding(.bottom, 16)
                    .tgPadText()
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 10) {
                    bar
                    clue
                    readout.frame(height: 40)
                    board(biggest: 84)
                    if game.done { WebsResult(model: model, puzzle: puzzle, game: game) } else { footer }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
                .readingWidth(620)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            WebsBack(title: puzzle.level.name) { model.leave() }
            Spacer()
            Text(TGDay.clock(game.time)).font(.fell(18)).monospacedDigit().foregroundStyle(Theme.muted)
                .padding(.trailing, 6)
                .accessibilityLabel("Time \(TGDay.clock(game.time))")
            Button { model.soundOn.toggle() } label: {
                Image(systemName: model.soundOn ? "speaker.wave.2" : "speaker.slash").foregroundStyle(Theme.muted)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sound")
            .accessibilityValue(model.soundOn ? "on" : "off")
            WebsHelpButton(help: $help)
        }
    }

    private var clue: some View {
        VStack(spacing: 0) {
            Text("Web \(model.number(puzzle))").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
            Text(puzzle.clue).font(.fell(27, .title)).foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The letters, as big as fit the room, up to `biggest` points a letter.
    private func board(biggest: CGFloat) -> some View {
        GeometryReader { box in
            let cell = min(box.size.width / CGFloat(puzzle.cols), box.size.height / CGFloat(puzzle.rows), biggest)
            WebsBoardView(model: model, puzzle: puzzle, game: game, cell: cell)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The word being picked, or what the last one was, or how far along the web is.
    @ViewBuilder private var readout: some View {
        if !model.path.isEmpty {
            HStack(spacing: 4) {
                Text(model.traced).font(.fell(28, .title)).tracking(2).foregroundStyle(Theme.accent)
                WebsSpider(size: 36).rotationEffect(.degrees(90))
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityElement(children: .combine)
        } else if let note = model.note {
            Text(note.text)
                .font(note.kind == .plain ? .fellItalic(19) : .fell(21))
                .foregroundStyle(note.kind == .plain ? Theme.muted : note.kind == .bridge ? Theme.Card.ink : Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(note.kind == .bridge ? WebsTheme.bridge : note.kind == .theme ? WebsTheme.silk : .clear, in: Capsule())
        } else {
            Text("\(game.found.count) of \(puzzle.all.count) words found" + (game.isFound(puzzle.bridge) ? "" : ", bridge still to find"))
                .font(.fellItalic(18)).foregroundStyle(Theme.muted)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                ForEach(0..<WebsGame.dropsPerHint, id: \.self) { i in
                    ZStack {
                        NectarDrop().fill(i < game.drops ? WebsTheme.dew : .clear)
                        NectarDrop().stroke(WebsTheme.dew, lineWidth: 1.4)
                    }
                    .frame(width: 24, height: 24)
                }
                if game.drops > WebsGame.dropsPerHint {
                    Text("+\(game.drops - WebsGame.dropsPerHint)").font(.fell(17)).foregroundStyle(Theme.muted)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(game.drops) \(game.drops == 1 ? "dewdrop" : "dewdrops"). Three buy a hint.")
            if !game.canHint {
                Text(game.hint?.ordered == true ? "Follow the dotted thread" : "Three dewdrops buy a hint")
                    .font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
                    .lineLimit(2).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if game.canHint {
                Button { model.hint() } label: { Text(game.hint == nil ? "Hint" : "Show the order") }
                    .buttonStyle(PaperButtonStyle(kind: .honey))
            }
        }
        .frame(minHeight: 50)
    }
}

/// A finished web: the spider comes down on its thread with the points.
private struct WebsResult: View {
    let model: WebsModel
    let puzzle: WebsPuzzle
    let game: WebsGame
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var down = false

    var body: some View {
        let kept = model.scores[puzzle.id]
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottom) {
                    Rectangle().fill(WebsTheme.silkLine).frame(width: 1.2, height: 70).offset(y: -34)
                    WebsSpider(size: 60).rotationEffect(.degrees(180))
                }
                .frame(width: 60, height: 62, alignment: .bottom)
                .offset(y: down || reduceMotion ? 0 : -70)
                .opacity(down || reduceMotion ? 1 : 0)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(game.points) points").font(.fellCaps(26, .title2)).foregroundStyle(Theme.ink)
                    Text(detail(kept)).font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 10) {
                Button { model.again() } label: { Text("Play again").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                if let next = model.following {
                    Button { model.play(next) } label: { Text("Web \(model.number(next))").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                } else {
                    Button { model.leave() } label: { Text("Leaderboard").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                }
            }
        }
        .paperPanel()
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 1, bounce: 0.35).delay(0.5)) { down = true } }
    }

    private func detail(_ kept: WebsScore?) -> String {
        let hints = game.hintsUsed == 0 ? "no hints" : game.hintsUsed == 1 ? "1 hint" : "\(game.hintsUsed) hints"
        let line = "\(TGDay.clock(game.time)), \(hints)"
        guard let kept, kept != WebsScore(points: game.points, time: game.time, hints: game.hintsUsed) else { return line }
        return line + ". Your first solve counts: \(kept.points)."
    }
}

// MARK: - How to play

private struct WebsHelp: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("How to play").font(.fellCaps(30, .title)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    PaperCloseButton { dismiss() }
                }
                rule("The threads", "Find the words that fit the clue. Drag through touching letters, any direction, or tap them and tap the last one again.") {
                    swatch(WebsTheme.silk, WebsTheme.silkLine, "W")
                }
                rule("The bridge", "One word names the theme and crosses the board side to side. It turns gold.") {
                    swatch(WebsTheme.bridge, WebsTheme.bridgeLine, "B")
                }
                rule("Every letter counts", "Every letter is used once.") {
                    WebsOrb(spokes: 10, rounds: 4, color: Theme.muted).frame(width: 40, height: 40)
                }
                rule("Dewdrops", "Other words of four letters or more earn a dewdrop, even through found letters. Three buy a hint; three more show its order.") {
                    NectarDrop().fill(WebsTheme.dew).frame(width: 36, height: 36)
                }
                rule("Points", "100 a web, up to 50 more for speed, 10 off a hint. Only your first solve counts.") {
                    WebsSpider(size: 48)
                }
                Button { dismiss() } label: { Text("Start spinning").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
            }
            .padding(22)
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private func rule(_ title: String, _ text: String, @ViewBuilder picture: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 14) {
            picture().frame(width: 46, height: 46).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.fellCaps(20)).foregroundStyle(Theme.ink)
                Text(text).font(.fell(18)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func swatch(_ fill: Color, _ line: Color, _ letter: String) -> some View {
        ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(line, lineWidth: 1.2)
            Text(letter).font(.custom(Fell.roman, fixedSize: 24)).foregroundStyle(letter == "B" ? Theme.Card.ink : Theme.ink)
        }
    }
}
