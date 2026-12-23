import SwiftUI

/// Sudoku's root screen: the game (Play and Kids), the family leaderboard, awards and stats,
/// with the web game's bottom tab bar. The Swift twin of sudoku/index.html.
struct SudokuRoot: View {
    @State private var model = SudokuModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // the Mac measures its window for a wider column; the iPhone column is always the web's 480
        if TGMac.isMac {
            GeometryReader { box in content(column: TGMac.column(in: box.size, chrome: 460)) }
        } else {
            content(column: 480)
        }
    }

    /// The game on an iPad on its side: the grid as tall as the screen, the rest beside it.
    private func widePlay(_ room: CGSize) -> some View {
        ScrollView {
            SudokuPlayView(model: model, wide: CGSize(width: room.width - 48, height: room.height - 28))
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func content(column: CGFloat) -> some View {
        Group {
            switch model.view {
            // the grid keeps its size, so the text around it stops growing at the first accessibility size
            case .play, .kids:
                GeometryReader { box in
                    if TGPad.isWide(box.size) {
                        widePlay(box.size)
                    } else {
                        page(column) { SudokuPlayView(model: model) }
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            case .lb: page(TGPad.reading) { SudokuLeadersView(model: model) }.tgPadText()
            case .ach: page(TGPad.reading) { SudokuAwardsView(model: model) }.tgPadText()
            case .stats: page(TGPad.reading) { SudokuStatsView(model: model) }.tgPadText()
            }
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) { SudokuTabBar(model: model) }
        .overlay {
            if model.busy {
                Text("Making a puzzle…")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(TGTheme.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TGTheme.bg.opacity(0.7).ignoresSafeArea())
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .tgOverlays()
        .task {
            model.active = scenePhase == .active
            model.start()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                model.tick()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.cameToFront() } else { model.active = false; model.save() }
        }
        .onDisappear { model.save() }
    }

    /// One centered column, as wide as the web's (480), that scrolls when it doesn't fit. On the
    /// Mac the game's column is wider in a big window (TGMac.column).
    private func page(_ width: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) { content() }
                .frame(maxWidth: width)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: - Bottom tab bar

private struct SudokuTabBar: View {
    let model: SudokuModel

    private static let tabs: [(tab: SudokuModel.Tab, name: String, icon: [SudokuIcon.Part])] = [
        (.play, "Play", SudokuIcon.play), (.kids, "Kids", SudokuIcon.kids), (.lb, "Leaders", SudokuIcon.leaders),
        (.ach, "Awards", SudokuIcon.awards), (.stats, "Stats", SudokuIcon.stats),
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.tabs, id: \.tab) { item in
                let on = model.view == item.tab
                Button { model.tapTab(item.tab) } label: {
                    VStack(spacing: 2) {
                        SudokuIcon(parts: item.icon, weight: on ? 2.2 : 1.8)
                            .frame(width: 22, height: 22)
                            .overlay(alignment: .topTrailing) {
                                if item.tab == .ach && model.awardsNew {
                                    Circle().fill(TGTheme.gold).frame(width: 8, height: 8)
                                        .padding(2).background(TGTheme.paper, in: Circle())
                                        .offset(x: 9, y: -3)
                                }
                            }
                        Text(item.name).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(on ? TGTheme.accent : TGTheme.muted)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SudokuFlatButton())
                .accessibilityLabel(item.name + (item.tab == .ach && model.awardsNew ? ", new award" : ""))
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .frame(maxWidth: TGPad.reading)
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
        .background(TGTheme.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { TGTheme.line.frame(height: 1) }
    }
}
