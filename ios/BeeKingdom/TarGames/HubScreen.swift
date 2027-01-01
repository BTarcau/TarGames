import SwiftUI

/// The TarGames home screen: one tile per game, as on the web menu (index.html). A green dot with
/// a check marks a game whose Daily is done for today. Hold a tile and drag it to put the games
/// in the order you like; the order is kept on this device.
struct HubScreen: View {
    var open: (TGGame) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var done: Set<TGGame> = []
    /// The player's own order of the tiles: the games' names, comma-separated. Empty: the usual order.
    @AppStorage("tg-order") private var savedOrder = ""
    /// The tile being dragged to a new place, where the finger is, and where on the tile it took hold.
    @State private var dragging: TGGame?
    @State private var finger: CGPoint?
    @State private var grip = CGSize.zero
    /// When a tile was last put down.
    @State private var dropped = Date.distantPast
    /// True while a finger holds a tile; it falls back by itself if the system takes the touch away.
    @GestureState private var holding = false
    /// Where each tile sits on the screen, to know which one the finger is over.
    @State private var frames: [TGGame: CGRect] = [:]
    /// Read here so the Trail tile is redrawn when its theme changes in Settings.
    @AppStorage(TrailSkin.key) private var trailSkin = TrailSkin.earthworm.rawValue
    @State private var settings = ProcessInfo.processInfo.arguments.contains("-tg-settings")

    var body: some View {
        GeometryReader { box in
            // Three across when they fit at a good size (iPad, a phone on its side); otherwise two
            // across with the last tile centred under them. Bigger tiles on bigger screens.
            let gap = min(48, max(20, box.size.width * 0.06))
            let usable = box.size.width - 32
            let across = usable >= 3 * 150 + 2 * gap ? 3 : 2
            // On the Mac and the iPad the tiles grow with the screen, to most of what would fit.
            let games = order
            let rowCount = CGFloat((games.count + across - 1) / across)
            let fitTall = (box.size.height - 48 - (rowCount - 1) * gap) / rowCount - 44
            let biggest: CGFloat = TGMac.isMac ? max(240, min(380, fitTall * 0.75)) : TGPad.isPad ? max(200, min(300, fitTall * 0.82)) : (box.size.width >= 700 ? 240 : 170)
            let tile = min(biggest, (usable - CGFloat(across - 1) * gap) / CGFloat(across))
            ScrollView {
                TileGrid(across: across, gap: gap) {
                    ForEach(games) { game in tileButton(game, size: tile).zIndex(dragging == game ? 1 : 0) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: box.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            // the page stays still while a tile is in hand
            .scrollDisabled(dragging != nil)
            .onChange(of: holding) { _, held in
                if !held, dragging != nil { dropped = Date(); withAnimation(.snappy(duration: 0.25)) { dragging = nil } }
            }
            .coordinateSpace(name: "hub")
            .onPreferenceChange(TileFrames.self) { frames = $0 }
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            Button { settings = true } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: TGPad.isPad ? 24 : 20, weight: .medium))
                    .foregroundStyle(TGTheme.muted)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 12)
            .padding(.top, 4)
            .accessibilityLabel("Settings")
        }
        .sheet(isPresented: $settings) { TGSettingsScreen() }
        .onAppear(perform: refresh)
        // coming back to the app (or past midnight) refreshes the dots
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } else { dragging = nil } }
    }

    private func tileButton(_ game: TGGame, size tile: CGFloat) -> some View {
        Button {
            // letting go of a tile that was picked up is not a tap
            if dragging == nil, Date().timeIntervalSince(dropped) > 0.4 { open(game) }
        } label: {
            VStack(spacing: 10) {
                // Trail's tile follows its theme, and changes as soon as the theme does
                Image(game == .trail ? (TrailSkin(rawValue: trailSkin) ?? .earthworm).tile : game.tile)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .frame(width: tile, height: tile)
                    .clipShape(RoundedRectangle(cornerRadius: tile * 0.24, style: .continuous))
                    .shadow(color: Color(hex: 0x0a1428).opacity(0.18), radius: 9, y: 6)
                    .overlay(alignment: .topTrailing) {
                        if done.contains(game) { DoneDot().offset(x: 7, y: -7) }
                    }
                Text(game.name)
                    .font(TGFont.body(tile > 200 ? .title3 : .headline, weight: .semibold))
                    .foregroundStyle(TGTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: tile)
                    // the name fades away while the tile is in hand, and back when it lands
                    .opacity(dragging == game ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: dragging == game)
            }
        }
        .buttonStyle(TileButtonStyle())
        // the tile in hand rides under the finger, a little bigger, over the others
        .scaleEffect(dragging == game ? 1.07 : 1)
        .offset(lift(game))
        // the tile's place in the grid, measured outside the lift so moving it doesn't change it
        .background {
            GeometryReader { box in Color.clear.preference(key: TileFrames.self, value: [game: box.frame(in: .named("hub"))]) }
        }
        // the tile in hand jumps to its new place in the grid (its offset keeps it under the
        // finger); only the others slide over
        .transaction { if dragging == game { $0.animation = nil } }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.3)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("hub")))
                .updating($holding) { value, held, _ in
                    if case .second(true, _) = value { held = true }
                }
                .onChanged { value in
                    guard case .second(true, let drag) = value else { return }
                    // held long enough: the tile lifts, before the finger has moved
                    if dragging != game {
                        finger = nil
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.snappy(duration: 0.2)) { dragging = game }
                    }
                    guard let drag else { return }
                    if finger == nil, let frame = frames[game] {
                        grip = CGSize(width: drag.startLocation.x - frame.midX, height: drag.startLocation.y - frame.midY)
                    }
                    finger = drag.location
                    // over another tile: take its place, and the ones between shift over
                    if let over = frames.first(where: { $0.key != game && $0.value.contains(drag.location) })?.key { move(game, to: over) }
                }
                .onEnded { _ in
                    if dragging != nil { dropped = Date() }
                    withAnimation(.snappy(duration: 0.25)) { dragging = nil }
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(game.name + (done.contains(game) ? ", today's daily done" : ""))
        .accessibilityAction(named: "Move earlier") { step(game, by: -1) }
        .accessibilityAction(named: "Move later") { step(game, by: 1) }
    }

    /// The games in the player's order. A game that isn't in the saved order yet (a new one) goes last.
    private var order: [TGGame] {
        var seen = Set<TGGame>()
        let saved = savedOrder.split(separator: ",").compactMap { TGGame(rawValue: String($0)) }.filter { seen.insert($0).inserted }
        return saved + TGGame.allCases.filter { !seen.contains($0) }
    }

    /// How far the tile in hand is from its place in the grid, so it stays under the finger.
    private func lift(_ game: TGGame) -> CGSize {
        guard dragging == game, let finger, let frame = frames[game] else { return .zero }
        return CGSize(width: finger.x - grip.width - frame.midX, height: finger.y - grip.height - frame.midY)
    }

    /// Puts one game in another's place; the ones between shift over.
    private func move(_ game: TGGame, to target: TGGame) {
        var games = order
        guard game != target, let from = games.firstIndex(of: game), let to = games.firstIndex(of: target) else { return }
        games.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { savedOrder = games.map(\.rawValue).joined(separator: ",") }
    }

    private func step(_ game: TGGame, by n: Int) {
        let games = order
        guard let at = games.firstIndex(of: game), games.indices.contains(at + n) else { return }
        move(game, to: games[at + n])
    }

    private func refresh() { done = Set(TGGame.allCases.filter(\.dailyDone)) }
}

/// Where each tile is, passed up to the screen.
private struct TileFrames: PreferenceKey {
    static let defaultValue: [TGGame: CGRect] = [:]
    static func reduce(value: inout [TGGame: CGRect], nextValue: () -> [TGGame: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// The tiles in rows of `across`, each row centred, so a short last row sits in the middle.
private struct TileGrid: Layout {
    var across: Int
    var gap: CGFloat

    private func rows(_ subviews: Subviews) -> [[(view: LayoutSubview, size: CGSize)]] {
        let all = subviews.map { (view: $0, size: $0.sizeThatFits(.unspecified)) }
        return stride(from: 0, to: all.count, by: max(1, across)).map { Array(all[$0..<min($0 + across, all.count)]) }
    }

    private func width(_ row: [(view: LayoutSubview, size: CGSize)]) -> CGFloat {
        row.reduce(0) { $0 + $1.size.width } + gap * CGFloat(max(0, row.count - 1))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews)
        let tall = rows.reduce(0) { $0 + ($1.map(\.size.height).max() ?? 0) } + gap * CGFloat(max(0, rows.count - 1))
        return CGSize(width: rows.map(width).max() ?? 0, height: tall)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews) {
            var x = bounds.midX - width(row) / 2
            for item in row {
                item.view.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
                x += item.size.width + gap
            }
            y += (row.map(\.size.height).max() ?? 0) + gap
        }
    }
}

private struct DoneDot: View {
    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 12, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(TGTheme.good, in: Circle())
            .padding(3)
            .background(TGTheme.bg, in: Circle())
            .accessibilityHidden(true)
    }
}

private struct TileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The whole app: the home screen, or the game that's open. The open game is remembered, so the
/// app comes back into it, as the web menu does.
struct TarGamesRoot: View {
    @AppStorage("tg-game") private var openGame = ""

    @ViewBuilder private var games: some View {
        switch TGGame(rawValue: openGame) {
        case .sudoku: SudokuRoot()
        case .trail: TrailRoot()
        case .webs: WebsRoot()
        case .smash: SmashRoot()
        case .glass: GlassRoot()
        case .flutterby: FlutterbyRoot()
        case .bees: RootView()
        case nil: HubScreen { openGame = $0.rawValue }
        }
    }

    var body: some View {
        Group {
            #if DEBUG
            // the Apple TV's screen, to test it without one
            if ProcessInfo.processInfo.arguments.contains("-flutterby-tv") { FlutterbyTVScreen() } else { games }
            #else
            games
            #endif
        }
        .environment(\.tgHome, { openGame = "" })
        .onAppear {
            // -game sudoku | trail | webs | smash | glass | flutterby | bees | home opens that screen (for testing); Bee
            // Kingdom's own -demo games open inside Bee Kingdom. Any -smash- argument opens Brick Smash.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-game"), i + 1 < args.count {
                openGame = TGGame(rawValue: args[i + 1])?.rawValue ?? ""
            } else if args.contains(where: { $0.hasPrefix("-smash-") }) {
                openGame = TGGame.smash.rawValue
            } else if args.contains("-demo") || args.contains("-describe-powers") {
                openGame = TGGame.bees.rawValue
            }
        }
    }
}
