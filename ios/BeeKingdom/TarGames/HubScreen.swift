import SwiftUI

/// The TarGames home screen: one tile per game, as on the web menu (index.html). A green dot with
/// a check marks a game whose Daily is done for today.
struct HubScreen: View {
    var open: (TGGame) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var done: Set<TGGame> = []

    var body: some View {
        GeometryReader { box in
            // Three across when they fit at a good size (iPad, a phone on its side); otherwise two
            // across with the last tile centred under them. Bigger tiles on bigger screens.
            let gap = min(48, max(20, box.size.width * 0.06))
            let usable = box.size.width - 32
            let across = usable >= 3 * 150 + 2 * gap ? 3 : 2
            // On the Mac the tiles grow with the window, to about three quarters of what would fit.
            let rowCount = CGFloat((TGGame.allCases.count + across - 1) / across)
            let fitTall = (box.size.height - 48 - (rowCount - 1) * gap) / rowCount - 44
            let biggest: CGFloat = TGMac.isMac ? max(240, min(380, fitTall * 0.75)) : (box.size.width >= 700 ? 240 : 170)
            let tile = min(biggest, (usable - CGFloat(across - 1) * gap) / CGFloat(across))
            let rows = stride(from: 0, to: TGGame.allCases.count, by: across).map {
                Array(TGGame.allCases[$0..<min($0 + across, TGGame.allCases.count)])
            }
            ScrollView {
                VStack(spacing: gap) {
                    ForEach(rows, id: \.first) { row in
                        HStack(alignment: .top, spacing: gap) {
                            ForEach(row) { game in tileButton(game, size: tile) }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: box.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .onAppear(perform: refresh)
        // coming back to the app (or past midnight) refreshes the dots
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
    }

    private func tileButton(_ game: TGGame, size tile: CGFloat) -> some View {
        Button { open(game) } label: {
            VStack(spacing: 10) {
                Image(game.tile)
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
            }
        }
        .buttonStyle(TileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(game.name + (done.contains(game) ? ", today's daily done" : ""))
    }

    private func refresh() { done = Set(TGGame.allCases.filter(\.dailyDone)) }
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

    var body: some View {
        Group {
            switch TGGame(rawValue: openGame) {
            case .sudoku: SudokuRoot()
            case .trail: TrailRoot()
            case .webs: WebsRoot()
            case .smash: SmashRoot()
            case .glass: GlassRoot()
            case .bees: RootView()
            case nil: HubScreen { openGame = $0.rawValue }
            }
        }
        .environment(\.tgHome, { openGame = "" })
        .onAppear {
            // -game sudoku | trail | webs | smash | glass | bees | home opens that screen (for testing); Bee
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
