import SwiftUI

// Brick Smash: break every brick with a ball and a paddle. 120 levels that unlock in order, and a
// Daily the whole family plays and races on the leaderboard. The whole game is in landscape:
// it turns the screen when it opens, and back to portrait when the player goes home.

struct SmashRoot: View {
    @State private var model = SmashModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if model.playing { SmashPlayView(model: model) } else { SmashMenu(model: model) }
        }
        .tgOverlays()
        .onAppear { TGOrientation.set(.landscape) }
        .onDisappear {
            model.leave()
            TGOrientation.set(.portrait)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.cameToFront() } else { model.wentToBack() }
        }
    }
}

// MARK: - Menu

private struct SmashMenu: View {
    @Bindable var model: SmashModel
    @Environment(\.tgHome) private var home

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: TGPad.isPad ? 250 : 200)
                .background(TGTheme.paper.ignoresSafeArea())
                .overlay(alignment: .trailing) { Rectangle().fill(TGTheme.line).frame(width: 1).ignoresSafeArea() }
            ScrollView {
                Group {
                    switch model.menuTab {
                    case .play: SmashPlayMenu(model: model)
                    case .leaders: SmashLeadersView(model: model)
                    case .awards: SmashAwardsView(model: model)
                    case .help: SmashHelpView()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: TGPad.isPad ? 940 : 720)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .tgPadText()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: home) {
                Label("TarGames", systemImage: "chevron.left")
                    .font(.caption).foregroundStyle(TGTheme.muted)
                    .frame(minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to TarGames")
            Text("Brick Smash").font(TGFont.display(size: 24, relativeTo: .title)).foregroundStyle(TGTheme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)
            tab(.play, "Play", "play.rectangle")
            tab(.leaders, "Leaders", "trophy")
            tab(.awards, "Awards", "medal", dot: model.awardsDot)
            tab(.help, "How to play", "questionmark.circle")
            Spacer(minLength: 0)
            Button { model.soundOn.toggle() } label: {
                Label(model.soundOn ? "Sound on" : "Sound off", systemImage: model.soundOn ? "speaker.wave.2" : "speaker.slash")
                    .font(.footnote).foregroundStyle(TGTheme.muted)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func tab(_ tab: SmashMenuTab, _ label: String, _ symbol: String, dot: Bool = false) -> some View {
        let on = model.menuTab == tab
        return Button { model.menuTab = tab } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 22)
                Text(label).font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
                if dot { Circle().fill(TGTheme.gold).frame(width: 8, height: 8) }
            }
            .foregroundStyle(on ? TGTheme.onAccent : TGTheme.ink)
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background(on ? TGTheme.accent : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (dot ? ", new awards" : ""))
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - Play: the Daily and the levels

private struct SmashPlayMenu: View {
    let model: SmashModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            dailyCard
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Levels").font(TGFont.display(.headline)).foregroundStyle(TGTheme.ink)
                    Spacer()
                    Text("\(model.progress.best.count) of \(SmashLevels.all.count) cleared").font(.caption).foregroundStyle(TGTheme.muted)
                }
                if let n = nextLevel { nextButton(n) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: TGPad.isPad ? 168 : 128), spacing: 10)], spacing: 10) {
                    ForEach(1...model.progress.unlocked, id: \.self) { n in levelTile(n) }
                }
                if model.progress.unlocked < SmashLevels.all.count {
                    Text("Clear level \(model.progress.unlocked) to open level \(model.progress.unlocked + 1).")
                        .font(.footnote).foregroundStyle(TGTheme.muted)
                }
            }
        }
    }

    private var dailyCard: some View {
        let d = model.daily
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Daily").font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
                    Text(TGDay.nice(d.daily)).font(.subheadline).foregroundStyle(TGTheme.muted)
                }
                Group {
                    if model.dailyDoneToday {
                        Text("Cleared in \(TGDay.clock(d.time))" + (d.lost > 0 ? ", \(d.lost) ball\(d.lost == 1 ? "" : "s") lost" : ", no balls lost"))
                            .foregroundStyle(TGTheme.good)
                    } else if model.dailyInProgress {
                        Text("Under way: \(TGDay.clock(d.time)) so far")
                    } else {
                        Text("Same board for everyone. Each ball lost past 3 adds 30 s.")
                    }
                }
                .font(.footnote).foregroundStyle(TGTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                if model.dailyStreak > 1 {
                    Text("\(model.dailyStreak) days in a row").font(.caption.weight(.semibold)).foregroundStyle(TGTheme.gold)
                }
            }
            Spacer(minLength: 0)
            Button {
                model.startDaily(practice: model.dailyDoneToday)
            } label: {
                Text(model.dailyDoneToday ? "Practice" : model.dailyInProgress ? "Continue" : "Play")
                    .font(.headline)
                    .foregroundStyle(TGTheme.onAccent)
                    .padding(.horizontal, 22)
                    .frame(minHeight: 46)
                    .background(model.dailyDoneToday ? TGTheme.good : TGTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(model.dailyDoneToday ? TGTheme.good : TGTheme.line, lineWidth: 1))
    }

    /// The level to go on with: the one under way, or else the newest open one if it isn't cleared yet.
    /// Only once there are enough levels that it could be off the screen.
    private var nextLevel: Int? {
        guard model.progress.unlocked > 4 else { return nil }
        if let s = model.levelSave, s.board != nil, s.level <= model.progress.unlocked { return s.level }
        let n = model.progress.unlocked
        return model.progress.best[String(n)] == nil ? n : nil
    }

    private func nextButton(_ n: Int) -> some View {
        let resume = model.levelSave?.level == n && model.levelSave?.board != nil
        return Button { model.startLevel(n) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.footnote)
                Text("\(resume ? "Continue" : "Play") level \(n), \(SmashLevels.all[n - 1].name)").font(.headline).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(TGTheme.onAccent)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(TGTheme.accent, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func levelTile(_ n: Int) -> some View {
        let level = SmashLevels.all[n - 1]
        let best = model.progress.best[String(n)]
        let resume = model.levelSave?.level == n && model.levelSave?.board != nil
        return Button { model.startLevel(n) } label: {
            VStack(alignment: .leading, spacing: 6) {
                SmashLevelPreview(level: level).frame(height: TGPad.isPad ? 62 : 44)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(n)").font(TGFont.display(.subheadline)).foregroundStyle(TGTheme.muted)
                    Text(level.name).font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink).lineLimit(1).minimumScaleFactor(0.75)
                }
                Text(resume ? "Continue" : best.map { "Best \($0)" } ?? "New")
                    .font(.caption).foregroundStyle(resume ? TGTheme.accent : best == nil ? TGTheme.gold : TGTheme.muted)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(best != nil ? TGTheme.good.opacity(0.6) : TGTheme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Level \(n), \(level.name), " + (resume ? "continue" : best.map { "best score \($0)" } ?? "not cleared yet"))
    }
}

/// A tiny picture of a level's bricks, for its tile.
private struct SmashLevelPreview: View {
    let level: SmashLevel

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6), with: .color(SmashDraw.bg))
            let bricks = SmashEngine.build(level)
            // a sinking wall's hidden rows show too
            let top = SmashField.top - Double(level.hidden) * SmashField.brickH - 6
            let bottom = top + 12 + Double(max(level.rows.count, 6)) * SmashField.brickH
            let sx = size.width / SmashField.width, sy = size.height / (bottom - top)
            for b in bricks {
                let r = CGRect(x: b.x * sx + 0.5, y: (b.y - top) * sy + 0.5, width: b.w * sx - 1, height: b.h * sy - 1)
                let shape = b.kind == .bumper || b.kind == .portal ? Path(ellipseIn: r) : Path(r)
                let a: Double = b.kind == .ghost ? 0.25 : b.kind == .glass ? 0.4 : 1
                ctx.fill(shape, with: .color(SmashDraw.color(SmashDraw.base(b), a)))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Awards

private struct SmashAwardsView: View {
    let model: SmashModel

    var body: some View {
        let got = SmashAward.all.filter { model.earned[$0.id] != nil }
        let rest = SmashAward.all.filter { model.earned[$0.id] == nil }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Awards").font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
                Spacer()
                Text("\(got.count) of \(SmashAward.all.count) earned").font(.subheadline).foregroundStyle(TGTheme.muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 8)], spacing: 8) {
                ForEach(got + rest) { a in
                    TGBadge(name: a.name, detail: a.desc, earned: model.earned[a.id] != nil).frame(maxHeight: .infinity)
                }
            }
        }
    }
}

// MARK: - How to play

private struct SmashHelpView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How to play").font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
            Text((TGMac.isMac ? "Move the pointer or hold the arrow keys to move the paddle. Click the field or press Space to launch. Click outside it or press P to pause." : "Drag to move the paddle. Tap the field to launch. Tap outside it to pause.") + " Break every brick. Catch capsules for power-ups: one for the paddle and one for the ball at a time. The bars along the top show how long each has left.")
                .font(.subheadline).foregroundStyle(TGTheme.muted).fixedSize(horizontal: false, vertical: true)

            section("Balls") {
                ForEach([SmashBalls.normal] + SmashBalls.all, id: \.id) { kind in
                    row(name: kind.name, about: kind.about) {
                        Canvas { ctx, size in
                            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .color(SmashDraw.bg))
                            let r = kind.radius * 1.6
                            var b = SmashEngine.Ball(x: size.width * 0.66, y: size.height / 2, stuck: false)
                            b.trail = (1...8).map { k in SmashEngine.Point(x: b.x - Double(9 - k) * 3.2, y: b.y + Double(9 - k) * 0.6) }
                            SmashDraw.trail(&ctx, b, look: kind.look, r: r)
                            SmashDraw.ball(&ctx, x: b.x, y: b.y, r: r, look: kind.look, tumble: 0.5)
                        }
                    }
                }
            }
            section("Power-ups") {
                ForEach(SmashPower.allCases.filter { $0.weight > 0 }, id: \.self) { p in
                    row(name: p.name, about: p.about) {
                        SmashPickupIcon(item: .power(p)).foregroundStyle(.white).frame(width: 14, height: 14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(p.good ? Color(hex: 0x3B82F6) : Color(hex: 0xE5484D), in: Capsule())
                    }
                }
                row(name: SmashPickup.mystery.name, about: SmashPickup.mystery.about) { capsuleIcon(.mystery) }
                row(name: "Bonus points",
                    about: "Coin capsules worth " + SmashEngine.bonusValues.map { "\($0.points)" }.joined(separator: ", ")
                        .replacingOccurrences(of: ", 500", with: " or 500") + " points. They drop often.") {
                    capsuleIcon(.bonus(250))
                }
            }
            section("Bricks") {
                ForEach(SmashBrickKind.allCases, id: \.self) { kind in
                    row(name: kind.name, about: kind.about) {
                        Canvas { ctx, size in
                            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .color(SmashDraw.bg))
                            var b = SmashBrick(kind: kind, row: 0, col: 0, x: 0, y: 0, hits: kind.hits, color: 3)
                            b.revealed = kind == .ghost
                            b.locked = kind == .lock || kind.startsShut
                            let s = min(size.width / (b.w + 10), size.height / (b.h + 10))
                            ctx.translateBy(x: (size.width - b.w * s) / 2, y: (size.height - b.h * s) / 2)
                            ctx.scaleBy(x: s, y: s)
                            SmashDraw.brick(&ctx, b, clock: 0)
                        }
                    }
                }
            }
            section("Boards") {
                row(name: "Hanging", about: "The bricks hang from the rail at the top. Cut some loose and they fall, for double points.") {
                    boardIcon { ctx, size in
                        ctx.fill(Path(CGRect(x: 6, y: 4, width: size.width - 12, height: 2)), with: .color(SmashDraw.color(0x8B95A1)))
                        for (x, y) in [(10.0, 8.0), (10, 14), (30, 20)] {
                            ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: 12, height: 5), cornerRadius: 1.5), with: .color(SmashDraw.color(SmashDraw.palette[2])))
                        }
                    }
                }
                row(name: "Sinking", about: "The wall drops a row at a time, sometimes with more rows waiting above. It never reaches the paddle.") {
                    boardIcon { ctx, size in
                        for k in 0..<2 {
                            ctx.fill(Path(roundedRect: CGRect(x: 8, y: 4 + Double(k) * 6, width: size.width - 16, height: 5), cornerRadius: 1.5),
                                     with: .color(SmashDraw.color(SmashDraw.palette[k * 4])))
                        }
                        var arrow = Path()
                        arrow.move(to: CGPoint(x: size.width / 2 - 5, y: 19)); arrow.addLine(to: CGPoint(x: size.width / 2, y: 24))
                        arrow.addLine(to: CGPoint(x: size.width / 2 + 5, y: 19))
                        ctx.stroke(arrow, with: .color(.white), lineWidth: 1.6)
                    }
                }
                row(name: "Pinwheels", about: "They drift down and turn the ball. Pop one for 100 points. They can't hurt the paddle.") {
                    boardIcon { ctx, size in SmashDraw.pinwheel(&ctx, x: size.width / 2, y: size.height / 2, r: 11, turn: 0.4) }
                }
            }
        }
    }

    /// A few bricks on a small dark field, for the kinds of board.
    private func boardIcon(_ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        Canvas { ctx, size in
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8), with: .color(SmashDraw.bg))
            draw(&ctx, size)
        }
    }

    /// A falling capsule, drawn as on the field.
    private func capsuleIcon(_ item: SmashPickup) -> some View {
        Canvas { ctx, size in
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: 1.6, y: 1.6)
            SmashDraw.capsule(&ctx, SmashEngine.Drop(x: 0, y: 0, item: item, spin: 0.9))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        TGPanel(title) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 10) {
                content()
            }
        }
    }

    private func row<Icon: View>(name: String, about: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(alignment: .top, spacing: 10) {
            icon().frame(width: 52, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(TGTheme.ink)
                Text(about).font(.caption).foregroundStyle(TGTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
