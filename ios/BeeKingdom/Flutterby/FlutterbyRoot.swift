import SwiftUI

// Flutterby: lay tiles in lines that share a color or a shape; six in a row is a flutterby.
// Rules: FlutterbyEngine.swift. Look: Bee Kingdom's old-print paper and type.

struct FlutterbyRoot: View {
    @State private var model = FlutterbyModel()
    @State private var help = false
    @AppStorage("flutterby-seen-help") private var seenHelp = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { box in
            if let game = model.game {
                if TGPad.isWide(box.size) {
                    // an iPad on its side: the table as tall as the screen, and beside it the
                    // players, what's left to play, and your tiles, big
                    let side = min(470, max(380, box.size.width * 0.36))
                    HStack(alignment: .top, spacing: 20) {
                        FlutterbyTable(model: model, game: game)
                        VStack(alignment: .leading, spacing: 12) {
                            header
                            FlutterbySidePlayers(model: model, game: game)
                            if game.isOver { Spacer(minLength: 0) } else { FlutterbyLeft(game: game) }
                            FlutterbyLower(model: model, game: game, side: side)
                        }
                        .frame(width: side)
                        .tgPadText()
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 10) {
                        header
                        FlutterbyPlayers(model: model, game: game)
                        FlutterbyTable(model: model, game: game)
                        FlutterbyLower(model: model, game: game)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .frame(maxWidth: TGPad.isPad || TGMac.isMac ? 820 : .infinity)
                    .frame(maxWidth: .infinity)
                }
            } else {
                let wide = TGPad.isWide(box.size)
                ScrollView {
                    VStack(spacing: 14) {
                        header
                        FlutterbySetupView(model: model, wide: wide)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, wide ? 16 : 0)
                    .padding(.bottom, 24)
                    .readingWidth(wide ? 1060 : 560)
                    .tgPadText()
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        // the tile under the finger, over everything
        .overlay {
            GeometryReader { box in
                if let d = model.drag, let game = model.game {
                    let origin = box.frame(in: .global).origin
                    FlutterbyTileView(tile: game.hands[game.turn][d.slot], size: max(52, model.cell), mark: .selected)
                        .position(x: d.at.x - origin.x, y: d.at.y - origin.y)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .background(Theme.background.ignoresSafeArea())
        .tint(Theme.accent)
        .tgOverlays()
        .sheet(isPresented: $help) { FlutterbyHelp() }
        .sheet(isPresented: Binding(get: { model.showingSetup }, set: { model.showingSetup = $0 })) {
            ScrollView {
                FlutterbySetupView(model: model, cancel: { model.showingSetup = false })
                    .padding(18)
                    .readingWidth(560)
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationBackground(Theme.background)
            .tint(Theme.accent)
        }
        .onAppear { model.runComputers() }
        .onChange(of: model.game == nil, initial: true) { _, none in
            if !none, !seenHelp, !ProcessInfo.processInfo.arguments.contains("-flutterby-moves") { help = true }
            if !none { seenHelp = true }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.save() } }
    }

    private var header: some View { FlutterbyHeader(model: model, help: $help) }
}

private struct FlutterbyHeader: View {
    let model: FlutterbyModel
    @Binding var help: Bool
    @Environment(\.tgHome) private var home

    var body: some View {
        ZStack {
            Text("Flutterby").font(.fellCaps(28, .title2)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: home) {
                    Label("TarGames", systemImage: "chevron.left")
                        .font(.fell(17, .subheadline)).foregroundStyle(Theme.muted)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to TarGames")
                Spacer()
                Menu {
                    if model.game != nil {
                        Button { model.showingSetup = true } label: { Label("New game", systemImage: "plus") }
                    }
                    Button { help = true } label: { Label("How to play", systemImage: "book") }
                    SoundToggle()
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Menu")
            }
        }
    }
}

// MARK: - The players

private struct FlutterbyPlayers: View {
    let model: FlutterbyModel
    let game: FlutterbyGame

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<game.players, id: \.self) { p in chip(p) }
            // the bag
            VStack(spacing: 0) {
                Text("\(game.bag.count)").font(.fell(20)).foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: Double(game.bag.count)))
                Text("in bag").font(.fellItalic(13, .caption)).foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(game.bag.count) tiles in the bag")
        }
    }

    private func chip(_ p: Int) -> some View {
        let now = !game.isOver && game.turn == p
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 6) {
            if game.players < 4 { FlutterbyBadge(color: model.tint(p), size: 26) }
            VStack(alignment: .leading, spacing: -2) {
                Text(model.name(p)).font(.fell(15, .footnote)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(game.scores[p])").font(.fell(24, .title3)).foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: Double(game.scores[p])))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(now ? model.tint(p) : Theme.line, lineWidth: now ? 2.5 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name(p)), \(game.scores[p]) points\(now ? ", playing now" : "")")
    }
}

/// The players on an iPad: bigger, two across, each with what they last laid.
private struct FlutterbySidePlayers: View {
    let model: FlutterbyModel
    let game: FlutterbyGame

    var body: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Array(stride(from: 0, to: game.players, by: 2)), id: \.self) { p in
                GridRow {
                    if p + 1 < game.players { card(p); card(p + 1) } else { card(p).gridCellColumns(2) }
                }
            }
        }
    }

    private func card(_ p: Int) -> some View {
        let now = !game.isOver && game.turn == p
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let last = game.history.last { $0.player == p }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                FlutterbyBadge(color: model.tint(p), size: 32)
                Text(model.name(p)).font(.fell(18)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                Text("\(game.scores[p])").font(.fell(30, .title2)).foregroundStyle(Theme.ink).fixedSize()
                    .contentTransition(.numericText(value: Double(game.scores[p])))
            }
            HStack(spacing: 2) {
                switch last?.kind {
                case .played:
                    ForEach(last?.placed ?? [], id: \.cell) { FlutterbyTileView(tile: $0.tile, size: 20) }
                    Spacer(minLength: 4)
                    Text("+\(last?.points ?? 0)")
                case .swapped: Text("Swapped \(last?.swapped ?? 0)")
                case .skipped: Text("Nothing to play")
                case nil: Text(" ")
                }
            }
            .font(.fellItalic(15, .footnote)).foregroundStyle(Theme.muted).lineLimit(1)
            .frame(height: 24)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(now ? model.tint(p) : Theme.line, lineWidth: now ? 3 : 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name(p)), \(game.scores[p]) points\(last?.kind == .played ? ", last scored \(last?.points ?? 0)" : "")\(now ? ", playing now" : "")")
    }
}

/// Every kind of tile, with a dot for each one not on the table yet. Only on an iPad, where there's
/// room. It counts tiles in hands too, so it gives away nothing that can't be seen on the table.
private struct FlutterbyLeft: View {
    let game: FlutterbyGame

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Left to play").font(.fellCaps(19, .headline)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(game.bag.count) in the bag").font(.fellItalic(15, .footnote)).foregroundStyle(Theme.muted)
                    .contentTransition(.numericText(value: Double(game.bag.count)))
            }
            .lineLimit(1)
            GeometryReader { box in
                let high = min(40, box.size.height / 6)
                VStack(spacing: 0) {
                    ForEach(0..<6, id: \.self) { color in
                        HStack(spacing: 0) {
                            ForEach(0..<6, id: \.self) { shape in kind(FlutterbyTile(shape: shape, color: color), high) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func kind(_ tile: FlutterbyTile, _ high: CGFloat) -> some View {
        let left = game.left(tile), fill = FlutterbyColors.fills[tile.color]
        return HStack(spacing: 4) {
            FlutterbyShapeView(shape: tile.art, color: fill, size: high * 0.88)
            VStack(spacing: high * 0.08) {
                ForEach(0..<3, id: \.self) { k in
                    Circle().fill(k < left ? Theme.ink.opacity(0.75) : .clear)
                        .overlay(Circle().strokeBorder(Theme.muted.opacity(0.5), lineWidth: k < left ? 0 : 0.7))
                        .frame(width: high * 0.19, height: high * 0.19)
                }
            }
        }
        .opacity(left == 0 ? 0.18 : 1)
        .frame(maxWidth: .infinity)
        .frame(height: high)
        .animation(.easeOut(duration: 0.4), value: left)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tile.name), \(left) left")
    }
}

// MARK: - The table

private struct FlutterbyTable: View {
    let model: FlutterbyModel
    let game: FlutterbyGame
    @State private var panStart: CGPoint?
    @State private var zoomStart: CGFloat?

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            Theme.panel
            // the butterfly waits on the empty table, and goes when the first tile is laid
            if game.table.isEmpty, model.pending.isEmpty {
                FlutterbyFlutter(color: FlutterbyColors.fills[1], size: min(model.tableFrame.width, model.tableFrame.height) > 600 ? 320 : 190, beats: 0.35)
                    .opacity(model.litCells.isEmpty ? 1 : 0.15)
                    .transition(.scale(scale: 1.4).combined(with: .opacity))
            }
            tiles
            lit
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { v in
                    let start = panStart ?? model.middle
                    panStart = start
                    if zoomStart == nil { model.pan(from: start, by: v.translation) }
                }
                .onEnded { _ in panStart = nil }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { v in
                    let start = zoomStart ?? model.cell
                    zoomStart = start
                    model.zoom(from: start, by: v.magnification)
                }
                .onEnded { _ in zoomStart = nil; panStart = nil }
        )
        .simultaneousGesture(SpatialTapGesture().onEnded { model.tap(cell: model.cell(at: $0.location)) })
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.tableFrame = $0 }
        .clipShape(frame)
        .overlay(frame.strokeBorder(Theme.line, lineWidth: 1))
        .overlay(alignment: .bottomTrailing) { viewButton }
        .overlay(alignment: cheerAtBottom ? .bottom : .top) { cheer.padding(.vertical, 14) }
        .overlay {
            if let c = model.cheer {
                ZStack {
                    ForEach(c.rows, id: \.self) { row in
                        FlutterbyFlight(color: model.tint(c.event.player), start: c.start, path: FlutterbyFlight.path(over: row.map(model.spot), in: model.tableFrame.size), size: max(84, model.cell * 1.5))
                    }
                }
                .clipShape(frame)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("The table")
    }

    @ViewBuilder private var tiles: some View {
        let newest = Set((game.history.last { $0.kind == .played }?.placed ?? []).map(\.cell))
        let size = model.cell * 0.95
        ForEach(game.table, id: \.cell) { p in
            let lights = model.cheer?.lights[p.cell]
            FlutterbyTableTile(tile: p.tile, size: size, mark: newest.contains(p.cell) && model.pending.isEmpty ? .newest : .none, lights: lights)
                .position(model.spot(p.cell))
                .zIndex(lights == nil ? 0 : 1)   // its glow falls on the tiles beside it
                .transition(.scale(scale: 1.5).combined(with: .opacity))
        }
        ForEach(model.placements, id: \.cell) { p in
            FlutterbyTileView(tile: p.tile, size: size, mark: .pending)
                .accessibilityHint("Laid this turn. Takes it back.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.tap(cell: p.cell) }
                .position(model.spot(p.cell))
                .transition(.scale(scale: 1.3).combined(with: .opacity))
        }
    }

    /// Where the tile in hand can go.
    private var lit: some View {
        let target = model.dropCell
        let size = model.cell * 0.88
        let shape = RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
        return ForEach(Array(model.litCells), id: \.self) { c in
            shape.fill(Theme.honey.opacity(c == target ? 0.95 : 0.4))
                .overlay(shape.strokeBorder(Theme.Card.honeyLine, style: StrokeStyle(lineWidth: c == target ? 3 : 1.5, dash: c == target ? [] : [4, 3])))
                .frame(width: size, height: size)
                .accessibilityElement()
                .accessibilityLabel(beside(c))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.tap(cell: c) }
                .position(model.spot(c))
        }
    }

    /// An empty cell, told by the tiles around it.
    private func beside(_ c: FlutterbyCell) -> String {
        var board = game.board
        for p in model.placements { board[p.cell] = p.tile }
        let around = [("right of", c.moved(-1, 0)), ("left of", c.moved(1, 0)), ("under", c.moved(0, -1)), ("above", c.moved(0, 1))]
            .compactMap { side, at in board[at].map { "\(side) the \($0.name)" } }
        return around.isEmpty ? "Middle of the table" : "Space " + around.joined(separator: ", ")
    }

    @ViewBuilder private var viewButton: some View {
        if model.partHidden || model.moved {
            let all = model.partHidden
            Button { if all { model.showAll() } else { model.follow() } } label: {
                Image(systemName: all ? "arrow.up.left.and.arrow.down.right" : "scope")
                    .font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.background.opacity(0.92), in: Circle())
                    .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel(all ? "Show the whole table" : "Back to the newest tiles")
        }
    }

    /// The banner keeps off the finished row.
    private var cheerAtBottom: Bool {
        let ys = (model.cheer?.rows ?? []).flatMap { $0 }.map { model.spot($0).y }
        guard let top = ys.min(), let bottom = ys.max() else { return false }
        return top - model.cell / 2 < 115 && model.tableFrame.height - bottom > top
    }

    @ViewBuilder private var cheer: some View {
        if let e = model.cheer?.event {
            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    FlutterbyBadge(color: model.tint(e.player), size: 34)
                    Text(e.flutterbys > 1 ? "\(e.flutterbys) flutterbys!" : "Flutterby!").font(.fellCaps(38, .largeTitle))
                }
                Text("\(model.name(e.player)): \(e.points) points").font(.fellItalic(19))
            }
            .foregroundStyle(Theme.Card.ink)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(Theme.Card.honey, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.Card.honeyLine, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Under the table

/// Your tiles and what to do with them, the hand-over, or the results.
private struct FlutterbyLower: View {
    let model: FlutterbyModel
    let game: FlutterbyGame
    /// How wide the column beside the table is, on an iPad: your tiles are bigger, in two rows.
    var side: CGFloat?

    private let gap: CGFloat = 10
    private var bigTile: CGFloat { min(96, ((side ?? 0) - 20 - gap * 2) / 3) }
    private var tall: CGFloat { side == nil ? 128 : bigTile * 2 + gap * 2 + 48 }

    var body: some View {
        Group {
            if game.isOver {
                FlutterbyResults(model: model, game: game)
            } else if model.handOver {
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        FlutterbyBadge(color: model.tint(game.turn), size: 32)
                        Text("Hand the \(Device.name) to \(model.name(game.turn))").font(.fell(22)).foregroundStyle(Theme.ink)
                    }
                    if let news { Text(news).font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted) }
                    Button { model.tookPhone() } label: { Text("Show my tiles").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                }
                .frame(maxWidth: .infinity, minHeight: tall)
            } else {
                VStack(spacing: 10) {
                    hand
                    bar.frame(minHeight: 48)
                }
                .frame(maxWidth: .infinity, minHeight: tall)
            }
        }
        .paperPanel(padding: 10)
    }

    /// The one person playing computers sees their tiles all the time; people sharing the phone
    /// only see them on their own turn.
    private var holder: Int? {
        if let me = model.personToMove { return me }
        return model.setup.people == 1 ? (0..<game.players).first(where: model.isPerson) : nil
    }

    @ViewBuilder private var hand: some View {
        if side == nil { handRow } else {
            VStack(spacing: gap) {
                ForEach([0, 3], id: \.self) { first in
                    HStack(spacing: gap) {
                        if let me = holder {
                            ForEach(game.hands[me].indices.filter { $0 / 3 == first / 3 }, id: \.self) { slot in
                                FlutterbyHandTile(model: model, tile: game.hands[me][slot], slot: slot, size: bigTile, mine: model.personToMove != nil)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: bigTile)
                }
            }
        }
    }

    private var handRow: some View {
        GeometryReader { box in
            let gap: CGFloat = 7
            let size = min(64, (box.size.width - gap * 5) / 6)
            HStack(spacing: gap) {
                if let me = holder {
                    ForEach(game.hands[me].indices, id: \.self) { slot in
                        FlutterbyHandTile(model: model, tile: game.hands[me][slot], slot: slot, size: size, mine: model.personToMove != nil)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 66)
    }

    @ViewBuilder private var bar: some View {
        if model.personToMove == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("\(model.name(game.turn)) is choosing…").font(.fellItalic(18)).foregroundStyle(Theme.muted)
            }
        } else if let marked = model.swapping {
            HStack(spacing: 10) {
                Button { model.cancelSwap() } label: { Text("Cancel") }.buttonStyle(PaperButtonStyle(kind: .outline))
                if marked.isEmpty {
                    Text("Tap the tiles to swap. It takes your turn.").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Button { model.swap() } label: { Text("Swap \(marked.count) tile\(marked.count == 1 ? "" : "s")").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                }
            }
        } else if let score = model.pendingScore {
            HStack(spacing: 10) {
                Button { model.takeAllBack() } label: { Text("Take back") }.buttonStyle(PaperButtonStyle(kind: .outline))
                Button { model.play() } label: {
                    Text((score.flutterbys > 0 ? "Flutterby! " : "Done: ") + "\(score.points) point\(score.points == 1 ? "" : "s")").frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: score.flutterbys > 0 ? .honey : .primary))
            }
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(prompt).font(.fell(19)).foregroundStyle(Theme.ink)
                    if let news { Text(news).font(.fellItalic(15, .footnote)).foregroundStyle(Theme.muted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if model.canSwap {
                    Button { model.startSwap() } label: { Text("Swap") }
                        .buttonStyle(PaperButtonStyle(kind: model.nothingFits ? .primary : .outline))
                }
            }
        }
    }

    private var prompt: String {
        if model.nothingFits { return "Nothing fits. Swap some tiles." }
        return model.selected == nil ? "Your turn. Pick a tile." : "Tap a glowing space."
    }

    /// What the last player did.
    private var news: String? {
        guard let e = game.last else { return nil }
        let who = model.name(e.player)
        switch e.kind {
        case .played: return "\(who) scored \(e.points)."
        case .swapped: return "\(who) swapped \(e.swapped) tile\(e.swapped == 1 ? "" : "s")."
        case .skipped: return "\(who) had nothing to play."
        }
    }
}

/// A tile in your hand: tap it, or drag it onto the table. One that fits nowhere now is faded.
private struct FlutterbyHandTile: View {
    let model: FlutterbyModel
    let tile: FlutterbyTile
    let slot: Int
    let size: CGFloat
    let mine: Bool

    var body: some View {
        let marked = model.swapping?.contains(slot) == true
        let up = mine && (model.selected == slot || marked)
        let away = mine && (model.isPending(slot) || model.drag?.slot == slot)
        let usable = mine && (model.swapping != nil || model.spots[slot] != nil)
        FlutterbyTileView(tile: tile, size: size, mark: up ? .selected : .none)
            .overlay(alignment: .topTrailing) {
                if marked {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill").font(.title3)
                        .symbolRenderingMode(.palette).foregroundStyle(Theme.Card.paper, Theme.Card.dance)
                        .offset(x: 6, y: -6)
                }
            }
            .offset(y: up ? -5 : 0)
            .opacity(away ? 0 : mine && !usable ? 0.38 : 1)
            .animation(.snappy(duration: 0.15), value: up)
            .contentShape(Rectangle())
            .onTapGesture { if usable, !away { model.tap(slot: slot) } }
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { if usable { model.dragged(slot, to: $0.location) } }
                    .onEnded { _ in model.dropped() }
            )
            .accessibilityAddTraits(up ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(mine && !usable ? "fits nowhere now" : "")
            .accessibilityAction { if usable { model.tap(slot: slot) } }
            .accessibilityHidden(away)
    }
}

// MARK: - The end

private struct FlutterbyResults: View {
    let model: FlutterbyModel
    let game: FlutterbyGame

    var body: some View {
        VStack(spacing: 10) {
            Text(headline).font(.fellCaps(28, .title2)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 4) {
                ForEach(game.standings, id: \.player) { s in
                    let six = game.history.filter { $0.player == s.player }.reduce(0) { $0 + $1.flutterbys }
                    HStack(spacing: 10) {
                        FlutterbyBadge(color: model.tint(s.player), size: 24)
                        Text(model.name(s.player)).font(.fell(19)).foregroundStyle(Theme.ink)
                        Spacer()
                        if six > 0 { Text("\(six) flutterby\(six == 1 ? "" : "s")").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted) }
                        Text("\(game.scores[s.player])").font(.fell(22)).foregroundStyle(Theme.ink).frame(minWidth: 40, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            HStack(spacing: 10) {
                Button { model.showingSetup = true } label: { Text("Change players").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                Button { model.newGame(model.setup) } label: { Text("Play again").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
            }
        }
        .padding(4)
    }

    private var headline: String {
        let w = game.winners
        if w.count > 1 { return "A tie: " + ListFormatter.localizedString(byJoining: w.map(model.name)) }
        guard let one = w.first else { return "The end" }
        return model.name(one) == "You" ? "You win!" : "\(model.name(one)) wins"
    }
}

// MARK: - New game

private struct FlutterbySetupView: View {
    let model: FlutterbyModel
    var cancel: (() -> Void)?
    /// On an iPad on its side the welcome and the choices sit beside each other.
    var wide = false
    @State private var setup = FlutterbySetup()

    var body: some View {
        let across = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 48)) : AnyLayout(VStackLayout(spacing: 16))
        across {
            if cancel == nil { welcome }
            choices
        }
        .onAppear {
            setup = model.setup
            if setup.seats[0].name.isEmpty { setup.seats[0].name = OwnerName.suggestion }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let cancel {
                HStack {
                    Text("New game").font(.fellCaps(28, .title2)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    PaperCloseButton(action: cancel)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Players")
                Picker("Players", selection: $setup.count) {
                    ForEach(2...4, id: \.self) { Text("\($0) players").tag($0) }
                }
                .pickerStyle(.segmented)
                ForEach(0..<setup.count, id: \.self) { seat($0) }
                if setup.people > 1 {
                    Text("Everyone shares this \(Device.name) and passes it on.")
                        .font(.fellItalic(16, .footnote)).foregroundStyle(Theme.muted)
                }
            }
            .paperPanel()
            if setup.people < setup.count {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "How well the computers play")
                    Picker("How well the computers play", selection: $setup.level) {
                        ForEach(FlutterbyBot.Level.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .paperPanel()
            }
            Button {
                if setup.seats[0].person { OwnerName.remember(setup.seats[0].name) }
                model.newGame(setup)
            } label: { Text("Start the game").frame(maxWidth: .infinity) }
                .buttonStyle(PaperButtonStyle(kind: .primary))
        }
    }

    private var welcome: some View {
        VStack(spacing: wide ? 24 : 12) {
            FlutterbyFlutter(color: FlutterbyColors.fills[1], size: wide ? 320 : 150)
            FlutterbyRow(tiles: (0..<6).map { FlutterbyTile(shape: $0, color: $0) }, size: wide ? 66 : 46)
            Text("Line up tiles that share a color or a shape. Six in a row is a flutterby.")
                .font(.fell(wide ? 23 : 20)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func seat(_ i: Int) -> some View {
        HStack(spacing: 10) {
            FlutterbyBadge(color: model.tint(i), size: 30)
            if setup.seats[i].person, setup.people > 1 {
                TextField("Player \(i + 1)", text: $setup.seats[i].name)
                    .font(.fell(20)).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Name of player \(i + 1)")
            } else {
                Text(setup.name(i)).font(.fell(20)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            // the first seat is always a person, so there's someone to play
            if i > 0 {
                Picker("Who plays", selection: $setup.seats[i].person) {
                    Text("Person").tag(true)
                    Text("Computer").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 176)
            }
        }
    }
}

/// A short row of tiles, for the rules.
private struct FlutterbyRow: View {
    let tiles: [FlutterbyTile]
    var size: CGFloat = 40

    var body: some View {
        HStack(spacing: 2) { ForEach(tiles.indices, id: \.self) { FlutterbyTileView(tile: tiles[$0], size: size) } }
    }
}

// MARK: - How to play

private struct FlutterbyHelp: View {
    @Environment(\.dismiss) private var dismiss

    private func T(_ s: FlutterbyShape, _ c: Int) -> FlutterbyTile { FlutterbyTile(shape: s.rawValue, color: c) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("How to play").font(.fellCaps(30, .title)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    PaperCloseButton { dismiss() }
                }
                rule("One color, different shapes", nil) { FlutterbyRow(tiles: [T(.comb, 4), T(.sun, 4), T(.butterfly, 4)]) }
                rule("Or one shape, different colors", nil) { FlutterbyRow(tiles: [T(.bee, 0), T(.bee, 2), T(.bee, 5)]) }
                rule("Never the same tile twice", "A line can't repeat a tile, so six is the longest.") {
                    FlutterbyRow(tiles: [T(.spider, 3), T(.sun, 3), T(.spider, 3)])
                        .overlay(alignment: .trailing) {
                            Image(systemName: "xmark").font(.system(size: 34, weight: .heavy)).foregroundStyle(Theme.expired)
                                .shadow(color: Theme.background, radius: 2)
                                .frame(width: 40)
                        }
                }
                rule("Your turn", "Lay as many tiles as you like in one straight line, touching what's there. Tap a tile and then a glowing space, or drag it. Or swap tiles instead.")
                rule("Points", "Every line you make or add to scores one point a tile. A tile in two lines counts in both.")
                rule("Flutterby", "Six in a row scores 12.") {
                    FlutterbyRow(tiles: FlutterbyShape.allCases.map { T($0, 1) })
                }
                rule("The end", "When the bag is empty, the first to use every tile gets 6 more points and the game is over. The most points wins.")
                Button { dismiss() } label: { Text("Start playing").frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .primary))
            }
            .padding(22)
            .readingWidth(560)
        }
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private func rule(_ title: String, _ text: String?, @ViewBuilder picture: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.fellCaps(21)).foregroundStyle(Theme.ink)
            picture()
            if let text { Text(text).font(.fell(18)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }
}
