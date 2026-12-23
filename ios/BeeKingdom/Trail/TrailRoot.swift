import SwiftUI
import Combine

// Trail, with the rules of trail/index.html: lead an earthworm through every square, passing the
// numbers in order, without crossing a twig. The look is in TrailLook.swift. Four sections on a bottom tab bar: Play, Leaders, Awards, Stats.
//
// Launch arguments for testing (any of them also stops scores being sent to the leaderboard):
//   -trail-reset                 forget every saved Trail game, stat and award first
//   -trail-mode daily|easy|hard  open that level
//   -trail-seed <number>         make that level's puzzle from this seed
//   -trail-stage half|almost|win|draw  a worm half grown, one square short, finished a moment after
//                                opening, or drawn as one stroke that goes out and backs up
//   -trail-tab play|lb|ach|stats open on that section

/// Trail's root screen.
struct TrailRoot: View {
    @State private var model = TrailModel()
    @Environment(\.scenePhase) private var scenePhase
    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        // the Mac measures its window for a wider column; the iPhone column is always the web's 480
        if TGMac.isMac {
            GeometryReader { box in content(column: model.tab == .play ? TGMac.column(in: box.size, chrome: 360) : 480) }
        } else {
            content(column: 480)
        }
    }

    /// One centered column, the web's 480 wide; on the Mac the game's column is wider in a big
    /// window (TGMac.column).
    private func content(column: CGFloat) -> some View {
        VStack(spacing: 0) {
            GeometryReader { box in
                // an iPad on its side: the board as tall as the screen, the rest beside it
                let wide = model.tab == .play && TGPad.isWide(box.size)
                ScrollView {
                    Group {
                        switch model.tab {
                        case .play:
                            TrailPlayView(model: model, wide: wide ? CGSize(width: box.size.width - 48, height: box.size.height - 28) : nil)
                        case .lb: TrailLeadersView(model: model).tgPadText()
                        case .ach: TrailAwardsView(model: model).tgPadText()
                        case .stats: TrailStatsView(model: model).tgPadText()
                        }
                    }
                    .frame(maxWidth: wide ? nil : model.tab == .play ? column : TGPad.reading)
                    .padding(.horizontal, 16)
                    .padding(.top, wide ? 14 : 8)
                    .padding(.bottom, wide ? 14 : 16)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
            }
            TrailTabBar(model: model)
        }
        .background(TrailGround())
        .tint(TrailTheme.accent)
        .overlay {
            if model.busy {
                Text("Making a puzzle…")
                    .font(.trailCaps(19, .body))
                    .foregroundStyle(TrailTheme.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TrailTheme.bg.opacity(0.7).ignoresSafeArea())
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .tgOverlays()
        .task {
            TrailWormArt.warm()
            await model.start()
        }
        .onReceive(clock) { _ in if scenePhase == .active { model.tick() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.cameToFront() } else { model.save() }
        }
        .onDisappear { model.save() }
    }
}

// MARK: - Play

private struct TrailPlayView: View {
    let model: TrailModel
    /// On a wide screen (the iPad on its side): the room there is. Nil on a phone.
    var wide: CGSize? = nil

    var body: some View {
        if let wide {
            let column = min(460, max(340, wide.width * 0.36))
            let side = max(300, min(wide.height, wide.width - column - 28))
            HStack(alignment: .top, spacing: 28) {
                TrailBoardView(model: model).frame(width: side, height: side)
                VStack(alignment: .leading, spacing: 14) {
                    top
                    under
                }
                .frame(width: column)
                .tgPadText()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                top
                TrailBoardView(model: model)
                under
            }
        }
    }

    /// The title, the levels and the rules, and the banner once it's solved.
    @ViewBuilder private var top: some View {
        let g = model.game
            TrailPanel {
                VStack(alignment: .leading, spacing: 1) {
                    TrailHeader("Trail") {
                        HStack(spacing: 14) {
                            stat("Time", TGDay.clock(g?.time ?? 0))
                            stat("Best", (g.flatMap { model.stats[$0.mode]?.best }).map(TGDay.clock) ?? "–")
                        }
                    }
                    if let g, g.mode == .daily, let day = g.daily { dailyLine(g, day) }
                }
                TrailLevelPicker(model: model)
                if g?.done != true {
                    Text(rules)
                        .font(.trail(16, .footnote))
                        .foregroundStyle(TrailTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let g, g.done { TrailBanner(model: model, game: g) }
    }

    /// The tools, Sound and New puzzle.
    @ViewBuilder private var under: some View {
        let g = model.game
            if g?.done != true { HStack(spacing: 6) {
                tool("Undo", .undo, enabled: model.canUndo) { model.undo() }
                tool("Start over", .restart, enabled: model.canClear) { model.clear() }
                tool("Hint", .hint, enabled: model.canHint) { model.hint() }
            } }

            HStack(spacing: 12) {
                Button { model.soundOn.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.soundOn ? "checkmark.square.fill" : "square")
                            .foregroundStyle(model.soundOn ? TrailTheme.accent : TrailTheme.muted)
                        Text("Sound")
                    }
                    .font(.trail(16, .footnote))
                    .foregroundStyle(TrailTheme.muted)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .trailPaper(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sound")
                .accessibilityValue(model.soundOn ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
                Spacer()
                if g?.mode != .daily {
                    Button { model.newGame() } label: {
                        Text("New puzzle")
                            .font(.trailCaps(18, .subheadline))
                            .foregroundStyle(TrailTheme.ink)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .trailPaper(12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
    }

    private var rules: AttributedString {
        let walls = !(model.game?.walls.isEmpty ?? true)
        let plain = TrailTheme.plain
        return trailText([(plain ? "Lead the trail from " : "Lead the worm from ", false), ("1", true), (" through ", false), ("every square", true), (", numbers in order.", false)]
                         + (walls ? [(" No crossing ", false), (plain ? "walls" : "twigs", true), (".", false)] : []))
    }

    private func stat(_ label: String, _ value: String) -> some View {
        (Text(label + " ").foregroundStyle(TrailTheme.muted) + Text(value).font(TrailTheme.digits(.subheadline)).foregroundStyle(TrailTheme.ink))
            .font(.trail(18, .subheadline))
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
    }

    private func dailyLine(_ g: TrailGame, _ day: String) -> some View {
        let date = TGDay.date(day)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? day
        var text = trailText([(date, true), (" · \(g.N)×\(g.N)", false)])
        if g.done {
            text += AttributedString(" · ")
            var solved = AttributedString("Solved")
            solved.foregroundColor = TrailTheme.good
            solved.font = .trailCaps(16, .footnote)
            text += solved
        }
        return Text(text).font(.trail(16, .footnote)).foregroundStyle(TrailTheme.muted)
    }

    private func tool(_ label: String, _ icon: TrailIcon.Kind, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                TrailIcon(kind: icon).stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 18, height: 18)
                Text(label).font(.trail(16, .footnote)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(TrailTheme.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .trailPaper(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // gone when it can't be used, but the others keep their places
        .opacity(enabled ? 1 : 0)
        .disabled(!enabled)
        .accessibilityHidden(!enabled)
    }
}

/// Muted text with some words in ink and a little heavier, like the web's <b>.
func trailText(_ parts: [(String, Bool)]) -> AttributedString {
    var out = AttributedString()
    for (text, strong) in parts {
        var piece = AttributedString(text)
        if strong {
            piece.foregroundColor = TrailTheme.ink
            // IM Fell's 1 looks like an I
            piece.font = text == "1" ? TrailTheme.digits(.footnote) : .trailCaps(16, .footnote)
        }
        out += piece
    }
    return out
}

/// Daily, Easy, Hard. A gold dot marks the Daily until today's is solved.
private struct TrailLevelPicker: View {
    let model: TrailModel

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TrailMode.allCases, id: \.self) { mode in
                let on = model.game?.mode == mode
                let dot = mode == .daily && !model.dailyDoneToday
                Button { model.pickLevel(mode) } label: {
                    HStack(spacing: 5) {
                        Text(mode.name).font(.trailCaps(18, .subheadline)).lineLimit(1).minimumScaleFactor(0.7)
                        if dot { Circle().fill(on ? TrailTheme.onAccent : TrailTheme.gold).frame(width: 6, height: 6) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(on ? TrailTheme.onAccent : TrailTheme.muted)
                    .background(on ? TrailTheme.accent : .clear, in: Capsule())
                    .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.name + (dot ? ", not solved yet today" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(TrailTheme.bg, in: Capsule())
        .overlay(Capsule().strokeBorder(TrailTheme.line, lineWidth: 1))
    }
}

/// The green banner after a win.
private struct TrailBanner: View {
    let model: TrailModel
    let game: TrailGame

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(game.mode == .daily ? "Daily solved" : "Solved")
                    .font(.trailCaps(23, .headline)).foregroundStyle(TrailTheme.good)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(.trail(18, .subheadline)).foregroundStyle(TrailTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { model.playAgain() } label: {
                Text(game.mode == .daily ? "Play Easy or Hard" : "New puzzle")
                    .font(.trailCaps(18, .subheadline))
                    .foregroundStyle(TrailTheme.onAccent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(TrailTheme.good, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .trailPaper(16, line: TrailTheme.good)
    }

    private var detail: AttributedString {
        var out = AttributedString("\(game.mode.name) in \(TGDay.clock(game.time))")
        if game.hints > 0 { out += AttributedString(" with \(game.hints) hint\(game.hints > 1 ? "s" : "")") }
        out += AttributedString(". ")
        if game.isBest == true {
            var best = AttributedString("New best time!")
            best.foregroundColor = TrailTheme.good
            best.font = .trailCaps(18, .subheadline)
            out += best
        } else if game.bestOk == false {
            out += AttributedString("No best time: more than \(TrailModel.maxHints) hints.")
        } else if let prev = game.prevBest {
            out += AttributedString("Best: \(TGDay.clock(prev)).")
        }
        if game.mode == .daily { out += AttributedString(" A new one arrives tomorrow.") }
        return out
    }
}

// MARK: - Awards

private struct TrailAwardsView: View {
    let model: TrailModel

    var body: some View {
        let got = TrailAward.all.filter { model.earned[$0.id] != nil }
        let rest = TrailAward.all.filter { model.earned[$0.id] == nil }
        VStack(alignment: .leading, spacing: 10) {
            TrailPanel { TrailHeader("Awards") {
                Text("\(got.count) of \(TrailAward.all.count) earned").font(.trail(18, .subheadline)).foregroundStyle(TrailTheme.muted)
            } }
            TrailPanel { LazyVGrid(columns: [GridItem(.adaptive(minimum: TGPad.isPad ? 200 : 140), spacing: 8)], spacing: 8) {
                ForEach(got + rest) { a in
                    TrailBadge(name: a.name, detail: a.desc, earned: model.earned[a.id] != nil)
                }
            } }
        }
    }
}

// MARK: - Stats

private struct TrailStatsView: View {
    @Bindable var model: TrailModel

    var body: some View {
        let m = model.statMode, st = model.stats[m] ?? TrailStats(), isDaily = m == .daily
        VStack(alignment: .leading, spacing: 10) {
            TrailPanel {
                TrailHeader("Stats")
                TrailSeg(options: TrailMode.allCases.map { (value: $0, label: $0.name) }, selection: $model.statMode)
            }
            TrailPanel(m.name + " stats") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading), count: 3), alignment: .leading, spacing: 12) {
                    cell("Played", "\(st.played)")
                    cell("Solved", "\(st.solved)", st.played > 0 ? "\(Int((100 * Double(st.solved) / Double(st.played)).rounded()))% solved" : nil)
                    cell("Best time", st.best.map(TGDay.clock) ?? "–")
                    cell("Average time", st.solved > 0 ? TGDay.clock(Int((Double(st.time) / Double(st.solved)).rounded())) : "–")
                    cell("Perfect", "\(st.perfect)", "no hints")
                    cell(isDaily ? "Day streak" : "Win streak", "\(isDaily ? st.dailyStreakNow : st.streak)", "longest \(st.bestStreak)")
                }
            }
        }
    }

    private func cell(_ label: String, _ value: String, _ note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.trail(14, .caption2)).kerning(0.6).foregroundStyle(TrailTheme.muted)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(value).font(TrailTheme.digits(.title3)).monospacedDigit().foregroundStyle(TrailTheme.ink)
            if let note { Text(note).font(.trail(14, .caption2)).foregroundStyle(TrailTheme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(note.map { value + ", " + $0 } ?? value)
    }
}

// MARK: - Bottom tab bar

private struct TrailTabBar: View {
    @Bindable var model: TrailModel

    var body: some View {
        HStack(spacing: 0) {
            tab(.play, "Play", .play)
            tab(.lb, "Leaders", .trophy)
            tab(.ach, "Awards", .medal, dot: model.awardsDot)
            tab(.stats, "Stats", .bars)
        }
        .frame(maxWidth: TGPad.reading)
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .background(TrailTheme.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(TrailTheme.line).frame(height: 1) }
    }

    private func tab(_ tab: TrailTab, _ label: String, _ icon: TrailIcon.Kind, dot: Bool = false) -> some View {
        let on = model.tab == tab
        return Button { model.tab = tab } label: {
            VStack(spacing: 2) {
                TrailIcon(kind: icon)
                    .stroke(style: StrokeStyle(lineWidth: on ? 2.2 : 1.8, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 22)
                    .overlay(alignment: .topTrailing) {
                        if dot {
                            Circle().fill(TrailTheme.gold).frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(TrailTheme.paper, lineWidth: 2).padding(-2))
                                .offset(x: 5, y: -1)
                        }
                    }
                Text(label).font(.trailCaps(14, .caption2)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? TrailTheme.accent : TrailTheme.muted)
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (dot ? ", new awards" : ""))
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

/// The web page's line icons, drawn in its 24-unit box.
struct TrailIcon: Shape {
    enum Kind { case play, trophy, medal, bars, undo, restart, hint }
    var kind: Kind

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func line(_ points: (Double, Double)...) {
            p.move(to: pt(points[0].0, points[0].1))
            for q in points.dropFirst() { p.addLine(to: pt(q.0, q.1)) }
        }
        switch kind {
        case .play:
            p.addRoundedRect(in: CGRect(x: 3.5, y: 3.5, width: 17, height: 17), cornerSize: CGSize(width: 3, height: 3))
            line((8, 8), (8, 16), (16, 16), (16, 8))
        case .trophy:
            line((8, 21), (16, 21))
            line((12, 17), (12, 21))
            line((7, 4), (17, 4), (17, 9))
            p.addArc(center: pt(12, 9), radius: 5, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            p.closeSubpath()
            line((7, 6), (4, 6), (4, 7))
            p.addArc(center: pt(7, 7), radius: 3, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
            line((17, 6), (20, 6), (20, 7))
            p.addArc(center: pt(17, 7), radius: 3, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        case .medal:
            p.addEllipse(in: CGRect(x: 6, y: 8, width: 12, height: 12))
            line((9, 8.6), (6.5, 3), (10.5, 3), (12, 6.2), (13.5, 3), (17.5, 3), (15, 8.6))
        case .bars:
            line((4, 20), (20, 20))
            line((7, 16), (7, 11))
            line((12, 16), (12, 6))
            line((17, 16), (17, 8))
        case .undo:
            line((9, 14), (4, 9), (9, 4))
            line((4, 9), (15, 9))
            p.addArc(center: pt(15, 14), radius: 5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            p.addLine(to: pt(11, 19))
        case .restart:
            p.move(to: pt(3, 12))
            p.addArc(center: pt(12, 12), radius: 9, startAngle: .degrees(180), endAngle: .degrees(-131.8), clockwise: true)
            p.addLine(to: pt(3, 8))
            line((3, 3), (3, 8), (8, 8))
        case .hint:
            line((9, 18), (15, 18))
            line((10, 21), (14, 21))
            p.move(to: pt(12, 3))
            p.addArc(center: pt(12, 9), radius: 6, startAngle: .degrees(-90), endAngle: .degrees(-234.5), clockwise: true)
            p.addCurve(to: pt(9.5, 16), control1: pt(9.1, 14.4), control2: pt(9.5, 15.1))
            p.addLine(to: pt(14.5, 16))
            p.addCurve(to: pt(15.5, 13.9), control1: pt(14.5, 15.1), control2: pt(14.9, 14.4))
            p.addArc(center: pt(12, 9), radius: 6, startAngle: .degrees(54.5), endAngle: .degrees(-90), clockwise: true)
            p.closeSubpath()
        }
        let s = min(rect.width, rect.height) / 24
        return p.applying(CGAffineTransform(scaleX: s, y: s)).offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
