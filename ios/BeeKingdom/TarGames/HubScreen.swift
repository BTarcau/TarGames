import SwiftUI

/// The TarGames home screen: one tile per game, as on the web menu (index.html). A green dot with
/// a check marks a game whose Daily is done for today.
struct HubScreen: View {
    var open: (TGGame) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var done: Set<TGGame> = []

    var body: some View {
        GeometryReader { box in
            let gap = min(40, max(20, box.size.width * 0.07))
            let tile = min(170, (box.size.width - 32 - gap) / 2)
            ScrollView {
                LazyVGrid(columns: [GridItem(.fixed(tile), spacing: gap), GridItem(.fixed(tile))], spacing: gap) {
                    ForEach(TGGame.allCases) { game in
                        Button { open(game) } label: {
                            Image(game.tile)
                                .resizable()
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: tile * 0.24, style: .continuous))
                                .shadow(color: Color(hex: 0x0a1428).opacity(0.18), radius: 9, y: 6)
                                .overlay(alignment: .topTrailing) {
                                    if done.contains(game) { DoneDot().offset(x: 7, y: -7) }
                                }
                        }
                        .buttonStyle(TileButtonStyle())
                        .accessibilityLabel(game.name + (done.contains(game) ? ", today's daily done" : ""))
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
            case .bees: RootView()
            case nil: HubScreen { openGame = $0.rawValue }
            }
        }
        .environment(\.tgHome, { openGame = "" })
        .onAppear {
            // -game sudoku | trail | bees | home opens that screen (for testing); Bee Kingdom's
            // own -demo games open inside Bee Kingdom.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-game"), i + 1 < args.count {
                openGame = TGGame(rawValue: args[i + 1])?.rawValue ?? ""
            } else if args.contains("-demo") || args.contains("-describe-powers") {
                openGame = TGGame.bees.rawValue
            }
        }
    }
}
