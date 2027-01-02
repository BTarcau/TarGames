import SwiftUI

// Flutterby: lay tiles in lines that share a color or a shape; six in a row is a flutterby.
// Rules: FlutterbyEngine.swift. Look: Bee Kingdom's old-print paper and type.

struct FlutterbyRoot: View {
    @State private var model = FlutterbyModel()
    @State private var help = false
    /// The app was in the background, where the line to the TV dies.
    @State private var slept = false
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
                        if model.tv == nil { FlutterbyTable(model: model, game: game) } else { FlutterbyPad(model: model) }
                        VStack(alignment: .leading, spacing: 12) {
                            header
                            if model.tv == nil {   // the TV has the scores
                                // five or six go small, to leave room for what's left to play
                                if game.players > 4 { FlutterbyPlayers(model: model, game: game, bag: false) } else { FlutterbySidePlayers(model: model, game: game) }
                            }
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
                        if model.tv == nil { FlutterbyPlayers(model: model, game: game) }
                        if model.tv == nil { FlutterbyTable(model: model, game: game) } else { FlutterbyPad(model: model) }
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
                if let d = model.drag, !model.onPad, let game = model.game {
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
                FlutterbySetupView(model: model, cancel: { FlutterbySeat.shared.leave(); model.showingSetup = false })
                    .padding(18)
                    .readingWidth(560)
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationBackground(Theme.background)
            .tint(Theme.accent)
            .interactiveDismissDisabled(FlutterbySeat.shared.code != nil)
        }
        .onAppear { model.resume() }
        .background { FlutterbyTeller(model: model) }
        .onChange(of: model.tv != nil, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: FlutterbyOnline.shared.wanted) { _, r in if r != nil { model.openWanted() } }
        .onChange(of: model.game == nil, initial: true) { _, none in
            if !none, !seenHelp, !ProcessInfo.processInfo.arguments.contains("-flutterby-moves") { help = true }
            if !none { seenHelp = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.save() }
            if phase == .background { slept = true }
            if phase == .active, slept { slept = false; FlutterbySeat.shared.wake() }
        }
    }

    private var header: some View { FlutterbyHeader(model: model, help: $help) }
}

private struct FlutterbyHeader: View {
    let model: FlutterbyModel
    @Binding var help: Bool
    @Environment(\.tgHome) private var home
    @State private var leaving = false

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
                if FlutterbyOnline.shared.isSignedIn, model.game != nil, model.tv == nil {
                    let waiting = FlutterbyOnline.shared.yourTurns
                    Button { model.openSetup(online: true) } label: {
                        Image(systemName: "globe").font(.title3).foregroundStyle(Theme.muted)
                            .frame(width: 40, height: 44).contentShape(Rectangle())
                            .overlay(alignment: .topTrailing) {
                                if waiting > 0 {
                                    Text("\(waiting)").font(.caption2.weight(.bold)).foregroundStyle(Theme.Card.paper)
                                        .frame(minWidth: 17, minHeight: 17)
                                        .background(Theme.Card.dance, in: Circle())
                                        .offset(x: 1, y: 3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Online games")
                    .accessibilityValue(waiting > 0 ? "\(waiting) waiting on you" : "")
                }
                Menu {
                    if model.tv != nil {
                        Button(role: .destructive) { if model.game?.isOver == true { model.leaveTV() } else { leaving = true } } label: { Label("Leave the TV game", systemImage: "rectangle.portrait.and.arrow.right") }
                    } else if model.game != nil {
                        Button { model.openSetup(online: model.online != nil) } label: { Label("New game", systemImage: "plus") }
                    }
                    if model.hasPhoneGame {
                        Button { model.backToPhone() } label: { Label("Back to the game on this \(Device.name)", systemImage: Device.isPad ? "ipad" : "iphone") }
                    }
                    Button { help = true } label: { Label("How to play", systemImage: "book") }
                    SoundToggle()
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Menu")
                .confirmationDialog("Leave the TV game?", isPresented: $leaving, titleVisibility: .visible) {
                    Button("Leave", role: .destructive) { model.leaveTV() }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("The others go on without you.") }
            }
        }
    }
}

// MARK: - The players

private struct FlutterbyPlayers: View {
    let model: FlutterbyModel
    let game: FlutterbyGame
    var bag = true

    var body: some View {
        HStack(spacing: 8) {
            if game.players > 4 {
                // five or six take two rows
                VStack(spacing: 6) {
                    HStack(spacing: 6) { ForEach(0..<3, id: \.self) { chip($0) } }
                    HStack(spacing: 6) { ForEach(3..<game.players, id: \.self) { chip($0) } }
                }
            } else { ForEach(0..<game.players, id: \.self) { chip($0) } }
            if bag { left }
        }
    }

    private var left: some View {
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

    private func chip(_ p: Int) -> some View {
        let now = !game.isOver && game.turn == p
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 6) {
            if game.players != 4 { FlutterbyBadge(color: model.tint(p), size: 26) }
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
        .opacity(game.isOut(p) ? 0.45 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name(p)), \(game.scores[p]) points\(now ? ", playing now" : "")\(game.isOut(p) ? ", left the game" : "")")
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
                case .left: Text("Left the game")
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
        .opacity(game.isOut(p) ? 0.45 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.name(p)), \(game.scores[p]) points\(last?.kind == .played ? ", last scored \(last?.points ?? 0)" : "")\(now ? ", playing now" : "")\(game.isOut(p) ? ", left the game" : "")")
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
    /// Where the middle was when the pan began, and how far the finger had gone by then (not zero
    /// when a pinch turns into a pan).
    @State private var panStart: (middle: CGPoint, gone: CGSize)?
    @State private var zoomStart: CGFloat?
    /// These go back by themselves even when a gesture is cut short, which never says it ended.
    @GestureState private var panning = false
    @GestureState private var zooming = false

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
                .updating($panning) { _, on, _ in on = true }
                .onChanged { v in
                    guard zoomStart == nil else { return }
                    let start = panStart ?? (model.middle, v.translation)
                    panStart = start
                    model.pan(from: start.middle, by: CGSize(width: v.translation.width - start.gone.width, height: v.translation.height - start.gone.height))
                }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .updating($zooming) { _, on, _ in on = true }
                .onChanged { v in
                    let start = zoomStart ?? model.cell
                    zoomStart = start
                    panStart = nil
                    model.zoom(from: start, by: v.magnification)
                }
        )
        .onChange(of: panning) { _, on in if !on { panStart = nil } }
        .onChange(of: zooming) { _, on in if !on { zoomStart = nil } }
        .simultaneousGesture(SpatialTapGesture().onEnded { model.tap(cell: model.cell(at: $0.location)) })
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.tableFrame = $0 }
        .clipShape(frame)
        .overlay(frame.strokeBorder(Theme.line, lineWidth: 1))
        .overlay(alignment: .bottomTrailing) { viewButton }
        .overlay(alignment: .bottom) { note }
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
        let newest = model.newest
        let size = model.cell * 0.95
        ForEach(game.table, id: \.cell) { p in
            let lights = model.cheer?.lights[p.cell]
            let by = model.pending.isEmpty ? newest[p.cell] : nil
            FlutterbyTableTile(tile: p.tile, size: size, mark: by == nil ? .none : .newest, lights: lights, ring: by.map(model.tint))
                .position(model.spot(p.cell))
                .zIndex(lights != nil ? 1 : by != nil ? 0.5 : 0)   // its glow falls on the tiles beside it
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

    /// That a tile doesn't fit, or after a six, that there's more to lay.
    @ViewBuilder private var note: some View {
        if model.refused || model.canGoOn {
            Text(model.refused ? "It doesn't fit there" : "You can go on, beside the row").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.Card.ink)
                .padding(.horizontal, 14).padding(.vertical, 6)
                .background(Theme.Card.honey, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.Card.honeyLine, lineWidth: 1))
                .padding(.bottom, 12)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    /// Where the tile in hand can go. Without hints, only the space under a dragged tile; VoiceOver
    /// still gets every empty space by a tile, so there's something to tap.
    @ViewBuilder private var lit: some View {
        if model.hints { spaces(model.litCells) } else {
            if let c = model.dropCell { spaces([c]) }
            ForEach(Array(model.openCells), id: \.self) { c in
                Color.clear.frame(width: model.cell * 0.88, height: model.cell * 0.88)
                    .accessibilityElement()
                    .accessibilityLabel(model.beside(c))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.tap(cell: c) }
                    .position(model.spot(c))
            }
            .allowsHitTesting(false)
        }
    }

    private func spaces(_ cells: Set<FlutterbyCell>) -> some View {
        let target = model.dropCell
        let size = model.cell * 0.88
        let shape = RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
        return ForEach(Array(cells), id: \.self) { c in
            shape.fill(Theme.honey.opacity(c == target ? 0.95 : 0.4))
                .overlay(shape.strokeBorder(Theme.Card.honeyLine, style: StrokeStyle(lineWidth: c == target ? 3 : 1.5, dash: c == target ? [] : [4, 3])))
                .frame(width: size, height: size)
                .accessibilityElement()
                .accessibilityLabel(model.beside(c))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.tap(cell: c) }
                .position(model.spot(c))
        }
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

/// In a game on the TV, the phone has no table: a blank pad to move a tile on while you watch the TV.
/// Drag a tile up from your hand, or tap one and then slide a finger here.
/// Tells the TV where the tile is. On its own, so a moving finger doesn't redraw the whole screen.
private struct FlutterbyTeller: View {
    let model: FlutterbyModel
    var body: some View { Color.clear.onChange(of: model.moving) { model.tellTV() } }
}

private struct FlutterbyPad: View {
    let model: FlutterbyModel
    @GestureState private var held = false
    @GestureState private var zooming = false
    @State private var zoomStart: (zoom: CGFloat, middle: CGPoint)?
    @State private var panStart: (middle: CGPoint, gone: CGSize)?
    /// Two fingers have been down: the one left behind doesn't move anything.
    @State private var pinched = false
    @State private var bright = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 16, style: .continuous)
        // on your turn it glows in your color, the one you have on the TV, slowly brighter and dimmer
        let mine = model.personToMove != nil
        let tint = model.tint(model.localSeat ?? 0)
        let glow = !mine ? 0 : reduceMotion || bright ? 1 : 0.55
        ZStack {
            Theme.panel
            RadialGradient(colors: [tint.opacity(0.1), tint.opacity(0.42)], center: .center, startRadius: 40, endRadius: 420).opacity(glow)
            // for VoiceOver, every empty space by a tile, as on the phone's own table
            ForEach(Array(model.openCells), id: \.self) { c in
                Color.clear.frame(width: 44, height: 44)
                    .accessibilityElement()
                    .accessibilityLabel(model.beside(c))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { model.tap(cell: c) }
                    .position(model.spot(c))
            }
            .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .updating($held) { _, held, _ in held = true }
                .onChanged { v in
                    guard !pinched else { return }
                    guard panStart != nil || model.padPans else { model.padDragged(to: v.location); return }
                    let start = panStart ?? (model.middle, v.translation)
                    panStart = start
                    model.padPanned(from: start.middle, by: CGSize(width: v.translation.width - start.gone.width, height: v.translation.height - start.gone.height))
                }
                .onEnded { _ in if !pinched { model.padDropped() } }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .updating($zooming) { _, on, _ in on = true }
                .onChanged { v in
                    if zoomStart == nil { model.padPinched() }
                    pinched = true
                    let start = zoomStart ?? (model.padZoom, model.middle)
                    zoomStart = start
                    model.padZoomed(from: start, by: v.magnification, at: v.startLocation)
                }
        )
        .simultaneousGesture(SpatialTapGesture().onEnded { model.padTapped(at: $0.location) })
        .onChange(of: held) { _, now in
            guard !now else { return }
            model.padCancelled()
            panStart = nil
            if !zooming { pinched = false }
        }
        .onChange(of: zooming) { _, now in
            guard !now else { return }
            zoomStart = nil
            if !held { pinched = false }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.tableFrame = $0 }
        .clipShape(frame)
        .overlay(frame.strokeBorder(mine ? tint : Theme.line, lineWidth: mine ? 3 : 1))
        .shadow(color: tint.opacity(0.75 * glow), radius: 9)
        .opacity(mine ? 1 : 0.5)
        .animation(.easeInOut(duration: 0.4), value: mine)
        .task(id: mine) {
            bright = false
            guard mine, !reduceMotion else { return }
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 1.4)) { bright.toggle() }
                try? await Task.sleep(for: .seconds(1.4))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pad for moving tiles on the TV")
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

    private var holder: Int? { model.holder }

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
        if let problem = model.onlineProblem {
            HStack(spacing: 10) {
                Text(problem).font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.expired)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.onlineProblem = nil } label: { Text("OK") }.buttonStyle(PaperButtonStyle(kind: .outline))
            }
        } else if let waiting = model.waitingFor {
            VStack(spacing: 4) {
                Text(waiting).font(.fell(19)).foregroundStyle(Theme.ink)
                if model.isHost, model.awayPlayer != nil {
                    Button { model.goOnWithout() } label: { Text("Go on without them") }.buttonStyle(PaperButtonStyle(kind: .outline))
                } else if let news, game.last?.player != model.localSeat { Text(news).font(.fellItalic(15, .footnote)).foregroundStyle(Theme.muted) }
            }
            .multilineTextAlignment(.center)
        } else if model.personToMove == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("\(model.name(game.turn)) is choosing…").font(.fellItalic(18)).foregroundStyle(Theme.muted)
            }
        } else if let marked = model.swapping {
            HStack(spacing: 10) {
                Button { model.cancelSwap() } label: { Text("Cancel") }.buttonStyle(PaperButtonStyle(kind: .outline))
                if marked.isEmpty {
                    Text("Tap the tiles to swap. It takes your turn.").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.canSwapAll {
                        Button { model.swapAll() } label: { Text("Swap all") }.buttonStyle(PaperButtonStyle(kind: .primary))
                    }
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
        if model.tv != nil {
            if model.refused { return "It doesn't fit there." }
            return model.selected == nil ? "Your turn. Drag a tile up and watch the TV." : "Slide a finger above to move it."
        }
        if model.selected == nil { return "Your turn. Pick a tile." }
        return model.hints ? "Tap a glowing space." : "Tap where it goes."
    }

    /// What the last player did.
    private var news: String? {
        guard let e = game.last else { return nil }
        let who = model.name(e.player)
        switch e.kind {
        case .played: return "\(who) scored \(e.points)."
        case .swapped: return "\(who) swapped \(e.swapped) tile\(e.swapped == 1 ? "" : "s")."
        case .skipped: return "\(who) had nothing to play."
        case .left: return "\(who) left the game."
        }
    }
}

/// A tile in your hand: tap it, or drag it onto the table. Against computers, one that fits
/// nowhere now is faded.
private struct FlutterbyHandTile: View {
    let model: FlutterbyModel
    let tile: FlutterbyTile
    let slot: Int
    let size: CGFloat
    let mine: Bool
    /// True while a finger drags it; goes back by itself even when the drag is cut short.
    @GestureState private var held = false

    var body: some View {
        let marked = model.swapping?.contains(slot) == true
        let up = mine && (model.selected == slot || marked)
        // in a TV game a tile that's been laid leaves its ghost here, to tap it back
        let ghost = mine && model.tv != nil && model.isPending(slot)
        let away = mine && !ghost && (model.isPending(slot) || model.drag?.slot == slot)
        let usable = mine && (model.swapping != nil || model.canPick(slot))
        FlutterbyTileView(tile: tile, size: size, mark: up ? .selected : .none)
            .overlay(alignment: .topTrailing) {
                if marked {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill").font(.title3)
                        .symbolRenderingMode(.palette).foregroundStyle(Theme.Card.paper, Theme.Card.dance)
                        .offset(x: 6, y: -6)
                }
            }
            .offset(y: up ? -5 : 0)
            .opacity(away ? 0 : ghost ? 0.2 : mine && !usable ? 0.38 : 1)
            .animation(.snappy(duration: 0.15), value: up)
            .contentShape(Rectangle())
            .onTapGesture { if usable || ghost, !away { model.tap(slot: slot) } }
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .updating($held) { _, held, _ in held = true }
                    .onChanged { if usable { model.dragged(slot, to: $0.location) } }
                    .onEnded { _ in model.dropped(slot) }
            )
            .onChange(of: held) { _, now in if !now { model.dragCancelled(slot) } }
            .accessibilityAddTraits(up ? [.isButton, .isSelected] : .isButton)
            .accessibilityValue(ghost ? "laid on the TV" : mine && !usable ? "fits nowhere now" : "")
            .accessibilityHint(ghost ? "Takes it back." : "")
            .accessibilityAction { if usable || ghost { model.tap(slot: slot) } }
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
                        if game.isOut(s.player) { Text("left").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted) }
                        Spacer()
                        if six > 0 { Text("\(six) flutterby\(six == 1 ? "" : "s")").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted) }
                        Text("\(game.scores[s.player])").font(.fell(22)).foregroundStyle(Theme.ink).frame(minWidth: 40, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let problem = model.onlineProblem {
                Text(problem).font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.expired).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if let tv = model.tv {
                    if tv.host == tv.seat, tv.here.filter({ $0 }).count >= 2 {
                        Button { model.startAgain() } label: { Text("Play again").frame(maxWidth: .infinity) }
                            .buttonStyle(PaperButtonStyle(kind: .primary))
                    } else {
                        Text(tv.host.map { $0 == tv.seat ? "Everyone else has left." : "\(tv.names[$0]) can start another game." } ?? "")
                            .font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button { model.leaveTV() } label: { Text("Leave") }.buttonStyle(PaperButtonStyle(kind: .outline))
                } else if model.online != nil {
                    Button { model.openSetup(online: true) } label: { Text("Online games").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                } else {
                    Button { model.openSetup(online: false) } label: { Text("Change players").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .outline))
                    Button { model.newGame(model.setup) } label: { Text("Play again").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                }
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
    private enum Place { case phone, online, tv }
    @State private var place = Place.phone

    var body: some View {
        let across = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 48)) : AnyLayout(VStackLayout(spacing: 16))
        across {
            if cancel == nil { welcome }
            choices
        }
        .onAppear {
            setup = model.setup
            place = model.setupTV || FlutterbySeat.shared.code != nil ? .tv : model.setupOnline ? .online : .phone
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
            // at a table on the TV, you leave it before doing anything else
            if FlutterbySeat.shared.code == nil {
                Picker("Where to play", selection: $place) {
                    Text("This \(Device.name)").tag(Place.phone)
                    Text("Online").tag(Place.online)
                    Text("TV").tag(Place.tv)
                }
                .pickerStyle(.segmented)
            }
            switch place {
            case .phone: phone
            case .online: FlutterbyOnlineSetup(model: model)
            case .tv: FlutterbyTVSetup(model: model)
            }
        }
    }

    private var phone: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Players")
                Picker("Players", selection: $setup.count) {
                    ForEach(2...FlutterbyGame.most, id: \.self) { Text("\($0)").tag($0).accessibilityLabel("\($0) players") }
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

// MARK: - On the TV

/// The TV side of New game: type the code on the Apple TV, then wait with the others for the host.
private struct FlutterbyTVSetup: View {
    let model: FlutterbyModel
    @State private var name = ""
    @State private var code = ""
    private var seat: FlutterbySeat { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let v = seat.view { table(v) } else { join }
        }
        .onAppear { if name.isEmpty { name = OwnerName.suggestion } }
        .onChange(of: seat.code) { _, now in if now == nil, seat.problem != nil { code = "" } }   // refused
    }

    private var join: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Play on the Apple TV")
            Text("Open Flutterby on the TV and type the code it shows.")
                .font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if seat.code == nil {
                HStack(spacing: 10) {
                    TextField("Code", text: $code)
                        .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        .keyboardType(.numberPad)
                        .frame(minHeight: 50)
                        .onChange(of: code) { _, typed in
                            let digits = String(typed.filter { "0123456789".contains($0) }.prefix(4))
                            if digits != typed { code = digits }
                        }
                    if let number = Int(code), code.count == 4 {
                        Button {
                            OwnerName.remember(name)
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            seat.join(code: number, name: name)
                        } label: { Text("Join").padding(.horizontal, 12) }
                            .buttonStyle(PaperButtonStyle(kind: .primary))
                    }
                }
                Divider().overlay(Theme.line)
                HStack(spacing: 10) {
                    Text("Your name").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
                    TextField("Player", text: $name)
                        .font(.fell(20)).textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Your name")
                }
            } else {
                HStack(spacing: 10) {
                    if seat.problem == nil { ProgressView().controlSize(.small); Text("Looking for the TV…").font(.fell(19)).foregroundStyle(Theme.ink) }
                    Spacer(minLength: 0)
                    Button { seat.leave() } label: { Text("Cancel") }.buttonStyle(PaperButtonStyle(kind: .outline))
                }
            }
            if let problem = seat.problem {
                Text(problem).font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.expired)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .paperPanel()
    }

    private func table(_ v: FlutterbyTVTable.View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "At the TV")
            ForEach(v.names.indices, id: \.self) { p in
                HStack(spacing: 10) {
                    FlutterbyBadge(color: model.tint(p), size: 30)
                    Text(v.names[p]).font(.fell(20)).foregroundStyle(Theme.ink).lineLimit(1)
                    if p == v.seat { Text("you").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted) }
                    Spacer()
                    if p == v.host { Text("host").font(.fellItalic(16, .subheadline)).foregroundStyle(Theme.muted) }
                }
                .frame(minHeight: 40)
                .opacity(v.here[p] ? 1 : 0.45)
                .accessibilityElement(children: .combine)
            }
            if !seat.connected {
                Text(seat.problem ?? "Looking for the TV…").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.expired)
            } else if !seat.enoughToStart {
                Text("Waiting for one more player.").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
            } else if !seat.isHost {
                Text("\(v.host.map { v.names[$0] } ?? "The host") starts the game.").font(.fellItalic(17, .subheadline)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                Button { seat.leave() } label: { Text("Leave") }.buttonStyle(PaperButtonStyle(kind: .outline))
                if seat.connected, seat.isHost, seat.enoughToStart {
                    Button { seat.send(.start) } label: { Text("Start the game").frame(maxWidth: .infinity) }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                }
            }
        }
        .paperPanel()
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

// MARK: - Online

/// The Online side of New game: start a game through Game Center (it finds players, or you invite
/// friends), and your games there.
private struct FlutterbyOnlineSetup: View {
    let model: FlutterbyModel
    @State private var players = 2
    @State private var busy = false
    @State private var problem: String?
    private var hub: FlutterbyOnline { FlutterbyOnline.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !hub.isSignedIn {
                Text("Sign in to Game Center in Settings to play online.")
                    .font(.fell(19)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .paperPanel()
            } else {
                if !hub.games.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        SectionLabel(title: "Your online games")
                        ForEach(hub.games) { r in
                            if r.id != hub.games.first?.id { Divider().overlay(Theme.line) }
                            row(r)
                        }
                    }
                    .paperPanel()
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Start an online game")
                    Picker("Players", selection: $players) {
                        ForEach(2...FlutterbyGame.most, id: \.self) { Text("\($0)").tag($0).accessibilityLabel("\($0) players") }
                    }
                    .pickerStyle(.segmented)
                    Text("Whoever starts the game plays first. You have 48 hours for a turn, or you're out.")
                        .font(.fellItalic(16, .footnote)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        if hub.canInvite {
                            Button { invite() } label: { Text("Invite friends").frame(maxWidth: .infinity) }
                                .buttonStyle(PaperButtonStyle(kind: .outline))
                        }
                        Button { find() } label: {
                            HStack(spacing: 6) {
                                if busy { ProgressView().controlSize(.small) }
                                Text("Find players")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(PaperButtonStyle(kind: .primary))
                    }
                    .disabled(busy)
                    if let problem = problem ?? hub.problem {
                        Text(problem).font(.fellItalic(16, .footnote)).foregroundStyle(Theme.expired)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .paperPanel()
            }
        }
        .task { await hub.refresh() }
    }

    private func row(_ r: MatchRecord) -> some View {
        let game = (try? FlutterbyOnlineMatch.decoded(r.data))?.replay()
        let mine = r.isLocalTurn && !r.isOver
        return HStack(spacing: 4) {
            Button { model.open(r) } label: {
                HStack(spacing: 10) {
                    FlutterbyBadge(color: model.tint(r.localSeat ?? 0), size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(names(r)).font(.fell(19)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(status(r, game)).font(.fellItalic(16, .footnote)).foregroundStyle(mine ? Theme.accent : Theme.muted)
                    }
                    Spacer(minLength: 0)
                    // with five or six, only your own score fits
                    if let game { Text((game.players > 4 ? [game.scores[r.localSeat ?? 0]] : game.scores).map(String.init).joined(separator: " – ")).font(.fell(18)).foregroundStyle(Theme.muted).fixedSize() }
                }
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the game")
            Menu {
                if r.isOver {
                    Button(role: .destructive) { drop(r) { try await hub.remove(r) } } label: { Label("Remove from list", systemImage: "trash") }
                } else {
                    Button(role: .destructive) { drop(r) { try await hub.leave(r) } } label: { Label("Leave game", systemImage: "rectangle.portrait.and.arrow.right") }
                }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.muted).frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(names(r))")
        }
    }

    private func drop(_ r: MatchRecord, _ work: @escaping () async throws -> Void) {
        problem = nil
        Task {
            do {
                try await work()
                if model.online?.id == r.id { model.backToPhone() }
            } catch { problem = error.localizedDescription }
        }
    }

    private func names(_ r: MatchRecord) -> String {
        ListFormatter.localizedString(byJoining: ["You"] + r.participants.filter { !$0.isLocal }.map { $0.name ?? "an open seat" })
    }

    private func status(_ r: MatchRecord, _ game: FlutterbyGame?) -> String {
        guard let game else { return "Needs a newer TarGames" }
        if r.isOver || game.isOver {
            guard let me = r.localSeat, game.winners.contains(me) else { return "Finished" }
            return game.winners.count > 1 ? "Finished: a tie" : "Finished: you won"
        }
        if r.isLocalTurn { return "Your turn" }
        guard let s = r.currentSeat, r.participants.indices.contains(s) else { return "Waiting" }
        if r.participants[s].playerID == nil { return "Waiting for a player to join" }
        return r.participants[s].name.map { "\($0)'s turn" } ?? "Their turn"
    }

    private func find() {
        busy = true
        problem = nil
        Task {
            do { model.open(try await hub.findPlayers(players)) } catch { problem = error.localizedDescription }
            busy = false
        }
    }

    private func invite() {
        problem = nil
        guard let vc = hub.inviteScreen(players: players, onMatch: { r in
            Self.top?.dismiss(animated: true)
            Task {
                do { model.open(try await hub.invited(r, players: players)) } catch { problem = error.localizedDescription }
            }
        }, onCancel: { Self.top?.dismiss(animated: true) }) else { return }
        Self.top?.present(vc, animated: true)
    }

    private static var top: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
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
                rule("Who goes first", "Whoever was dealt the most tiles of one color. If that's more than one of you, it's picked at random. Online, whoever started the game goes first.")
                rule("Your turn", "Lay as many tiles as you like in one straight line, touching what's there. Tap a tile and then a space, or drag it. Or swap some or all of your tiles instead, which takes your turn.")
                rule("Where a tile fits", "Against the computers, the spaces it can go glow. With other people, you find them yourself.")
                rule("On the TV", "The table is on the TV and your tiles are here. Drag a tile up onto the blank space, watch it move on the TV, and let go where it fits. Or pick a tile and tap the space. Pinch to zoom the TV in, and with no tile picked, drag to look around. It goes back when your turn is done. Tap a faded tile to take it back.")
                rule("Points", "Every line you make or add to scores one point a tile. A tile in two lines counts in both.")
                rule("Flutterby", "Six in a row scores 12. Then you can go on: lay more tiles right beside that row, and the lines they make score too.") {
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
