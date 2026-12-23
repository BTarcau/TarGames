import SwiftUI

// Glass Points: lay your glass pieces corner to corner from your home corner. The fewest squares
// left in your hand at the end wins. Rules: GlassEngine.swift.

struct GlassRoot: View {
    @State private var model = GlassModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { box in
            // the board as big as fits, leaving room for the header, the chips, a few rows of
            // pieces and the buttons along the bottom
            let column = min(TGMac.isMac ? 620 : 520, box.size.width - 16)
            let board = max(220, min(column, box.size.height - 330))
            if model.game != nil, TGPad.isWide(box.size) {
                // an iPad on its side: the board as tall as the screen, with the players, your
                // pieces and the buttons in a column beside it
                let side = min(460, max(340, box.size.width * 0.34))
                let wideBoard = max(220, min(box.size.height - 24, box.size.width - side - 76))
                HStack(alignment: .top, spacing: 28) {
                    boardWithWinner(wideBoard)
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        GlassPlayersStrip(model: model)
                        ScrollView {
                            GlassLowerPanel(model: model, tile: 76)
                                .padding(.vertical, 2)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        if model.game?.isOver != true { GlassBottomBar(model: model, framed: true) }
                    }
                    .frame(width: side)
                    .tgPadText()
                }
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.game != nil {
                VStack(alignment: .leading, spacing: 10) {
                    header
                    GlassPlayersStrip(model: model)
                    boardWithWinner(board)
                        .frame(maxWidth: .infinity)
                    ScrollView {
                        GlassLowerPanel(model: model)
                            .padding(.vertical, 2)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                }
                .frame(width: column)
                .padding(.top, 8)
                .frame(maxWidth: .infinity)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    // at the end the winner's card has the buttons, so the list gets the room
                    if model.game?.isOver != true {
                        GlassBottomBar(model: model)
                            .frame(width: column)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        header
                        GlassSetupView(model: model, cancel: nil)
                    }
                    .frame(width: TGPad.isPad ? min(640, box.size.width - 32) : column)
                    .tgPadText()
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .background { GlassTable() }
        .overlay { GlassShatterLayer(model: model) }
        .sheet(isPresented: Binding(get: { model.showingSetup && model.game != nil }, set: { model.showingSetup = $0 })) {
            ScrollView {
                GlassSetupView(model: model, cancel: { model.showingSetup = false })
                    .padding(20)
            }
            .presentationDetents([.medium, .large])
            .presentationBackground { GlassSheetBackground() }
        }
        .tgOverlays()
        .onAppear { model.resume() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.save() } }
    }

    private func boardWithWinner(_ width: CGFloat) -> some View {
        GlassBoardView(model: model, width: width)
            .overlay {
                if model.winnerShowing, let game = model.game, game.isOver {
                    GlassWinnerCard(model: model, game: game)
                        .tgPadText()
                        .padding(24)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                }
            }
    }

    private var header: some View {
        TGHeader("Glass Points") {
            if model.game != nil {
                HStack(spacing: 8) {
                    if GlassOnline.shared.isSignedIn {
                        // your Game Center games; the number is how many wait on you
                        Button { model.setupOnline = true; model.showingSetup = true } label: {
                            Image(systemName: "globe")
                                .font(.subheadline.weight(.medium))
                                .overlay(alignment: .topTrailing) {
                                    let n = GlassOnline.shared.yourTurns
                                    if n > 0 {
                                        Text("\(n)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                                            .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                            .background(Capsule().fill(TGTheme.bad))
                                            .offset(x: 10, y: -10)
                                    }
                                }
                        }
                        .glassButton()
                        .accessibilityLabel("Online games")
                        .accessibilityValue(GlassOnline.shared.yourTurns > 0 ? "\(GlassOnline.shared.yourTurns) waiting on you" : "")
                    }
                    Button { model.setupOnline = model.online != nil; model.showingSetup = true } label: {
                        Label("New game", systemImage: "plus")
                            .font(.subheadline.weight(.medium))
                    }
                    .glassButton()
                }
            }
        }
    }
}

// MARK: - The players

/// One glass chip per player: their color, name and squares left. The chip of the player whose
/// turn it is glows; a player who is out is faded.
private struct GlassPlayersStrip: View {
    let model: GlassModel

    var body: some View {
        if let game = model.game {
            HStack(spacing: 8) {
                ForEach(0..<game.players, id: \.self) { p in chip(p, game) }
            }
        }
    }

    private func chip(_ p: Int, _ game: GlassGame) -> some View {
        let now = !game.isOver && game.turn == p
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(model.tint(p)).frame(width: 9, height: 9)
                Text(model.name(p)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(game.points(p))").font(.title3.weight(.bold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(game.points(p))))
                // the chip's glow shows whose turn it is; only a player who's done says so here
                Text(game.out[p] && !game.isOver ? "out" : "left").font(.caption2).foregroundStyle(TGTheme.muted)
            }
        }
        .foregroundStyle(TGTheme.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPane(now ? model.tint(p) : nil, strength: 0.3, in: shape)
        .overlay(shape.strokeBorder(now ? model.tint(p) : .clear, lineWidth: 2))
        .opacity(game.out[p] && !game.isOver ? 0.55 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.name(p))
        .accessibilityValue("\(game.points(p)) squares left, \(state(p, game))")
    }

    private func state(_ p: Int, _ game: GlassGame) -> String {
        if game.placedAll[p] { return "All placed" }
        if game.out[p] { return "Out" }
        if game.turn == p { return model.isPerson(p) ? "Your move" : "Thinking…" }
        return "\(game.piecesLeft(p)) piece\(game.piecesLeft(p) == 1 ? "" : "s")"
    }
}

// MARK: - Under the board: your pieces, or the results

/// Scrolls between the board and the bottom bar: the pieces you can play on your turn, the
/// results when the game is over.
private struct GlassLowerPanel: View {
    let model: GlassModel
    /// How big each piece's square of the tray is: bigger on an iPad.
    var tile: CGFloat = 62

    var body: some View {
        if let game = model.game {
            if game.isOver {
                GlassResults(model: model, game: game)
            } else if let me = model.personToMove {
                GlassTray(model: model, player: me, tile: tile)
            }
        }
    }
}

// MARK: - The bottom bar

/// Stays put along the bottom while the pieces scroll: what to do now, and the buttons for it.
private struct GlassBottomBar: View {
    let model: GlassModel
    /// In the column beside the board on an iPad: a pane of its own, not a bar across the bottom.
    var framed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let game = model.game {
                if let me = model.personToMove {
                    if model.held != nil { controls(me) } else { prompt(me, game) }
                } else if let waiting = model.waitingFor {
                    HStack(spacing: 8) {
                        if model.sending { ProgressView().controlSize(.small) }
                        else { Circle().fill(model.tint(game.turn)).frame(width: 10, height: 10) }
                        Text(waiting).font(.subheadline).foregroundStyle(TGTheme.ink.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("\(model.name(game.turn)) is placing a piece…").font(.subheadline).foregroundStyle(TGTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                if let problem = model.onlineProblem {
                    Button { model.onlineProblem = nil } label: {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(TGTheme.bad).multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Dismiss")
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: framed ? .center : .bottom)
        .padding(.top, framed ? 12 : 8)
        .padding(.bottom, framed ? 12 : 6)
        .padding(.horizontal, framed ? 14 : 0)
        // frosted, so pieces scrolled under it don't show through the words and buttons
        .background {
            if framed {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.regularMaterial)
            } else {
                Rectangle().fill(.regularMaterial)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.18)],
                                         startPoint: .top, endPoint: .bottom))
                    .padding(.horizontal, -400)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func prompt(_ me: Int, _ game: GlassGame) -> some View {
        let first = game.isFirstMove(me)
        let who = model.name(me) == "You" ? "Your turn" : "\(model.name(me))'s turn"
        return VStack(alignment: .leading, spacing: 2) {
            Text(who).font(.headline).foregroundStyle(model.tint(me))
            Text(first ? "Pick a piece to cover your home corner."
                       : "Pick a piece. It must touch your glass at a corner, never a side.")
                .font(.footnote).foregroundStyle(TGTheme.ink.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func controls(_ me: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.heldFits ? "It fits. Tap or drag to move it." : "Doesn't fit. Move, turn or flip it.")
                .font(.footnote)
                .foregroundStyle(model.heldFits ? TGTheme.good : TGTheme.bad)
            HStack(spacing: 10) {
                if model.heldFits {
                    Button { model.place() } label: {
                        Label("Place", systemImage: "checkmark").fontWeight(.semibold).frame(minHeight: 30)
                    }
                    .glassButton(prominent: true, tint: model.tint(me))
                }
                Spacer(minLength: 0)
                Button { model.rotate() } label: {
                    Label("Turn", systemImage: "rotate.right").frame(minWidth: 76, minHeight: 30)
                }
                .glassButton()
                Button { model.flip() } label: {
                    Label("Flip", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right").frame(minWidth: 76, minHeight: 30)
                }
                .glassButton()
            }
            .font(.body.weight(.medium))
            .controlSize(.large)
            .labelStyle(.titleAndIcon)
        }
    }
}

// MARK: - The pieces in your hand

/// Every piece still in hand, in its usual place. Pieces that fit somewhere now are glass you can
/// pick up; pieces that fit nowhere stay in the tray, grayed out, so you can see what you still hold.
private struct GlassTray: View {
    let model: GlassModel
    let player: Int
    var tile: CGFloat = 62

    var body: some View {
        let (playable, stuck) = model.tray(for: player)
        let tint = model.tint(player)
        let open = Set(playable)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tile), spacing: 8)], spacing: 8) {
            ForEach((playable + stuck).sorted(), id: \.self) { p in
                let on = model.held?.piece == p
                let fits = open.contains(p)
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                let name = "Piece of \(GlassPiece.all[p].size) square\(GlassPiece.all[p].size == 1 ? "" : "s")"
                Button { model.pick(p) } label: {
                    GlassPieceView(cells: GlassPiece.all[p].orientations[0], tint: tint, unit: (tile * 11 / 62).rounded())
                        .saturation(fits ? 1 : 0)
                        .opacity(fits ? 1 : 0.35)
                        .frame(width: tile, height: tile)
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .disabled(!fits)
                .glassPane(on ? tint : nil, strength: 0.3, in: shape, interactive: fits)
                .overlay(shape.strokeBorder(on ? tint : .clear, lineWidth: 2))
                .accessibilityLabel(fits ? name : "\(name), can't fit anywhere now")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - Results

private struct GlassResults: View {
    let model: GlassModel
    let game: GlassGame

    var body: some View {
        // the winners are on the card over the board; this lists everyone else
        let winners = Set(game.winners)
        let others = game.standings().filter { !winners.contains($0.player) }
        VStack(alignment: .leading, spacing: 8) {
            if !model.winnerShowing {
                Text(headline(game.winners)).font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 6) {
                ForEach(others, id: \.player) { s in
                    HStack(spacing: 10) {
                        Text(place(s.place)).font(.subheadline.weight(.bold)).lineLimit(1).fixedSize().frame(minWidth: 34, alignment: .leading)
                        Circle().fill(model.tint(s.player)).frame(width: 12, height: 12)
                        Text(model.name(s.player)).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(game.placedAll[s.player] ? "Every piece placed" : "\(game.piecesLeft(s.player)) piece\(game.piecesLeft(s.player) == 1 ? "" : "s") left")
                            .font(.caption).foregroundStyle(TGTheme.muted)
                        Text("\(game.points(s.player))").font(.headline).monospacedDigit().frame(minWidth: 28, alignment: .trailing)
                    }
                    .foregroundStyle(TGTheme.ink)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .glassPane(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            Text("Fewest squares left wins.")
                .font(.caption).foregroundStyle(TGTheme.muted)
            if model.winnerClosed {
                // the card was closed to look at the board: a way back to it
                Button { withAnimation(.spring(duration: 0.45, bounce: 0.25)) { model.winnerShowing = true } } label: {
                    Label("Show the winner", systemImage: "trophy").font(.subheadline.weight(.medium))
                }
                .glassButton()
            }
        }
    }

    private func headline(_ winners: [Int]) -> String { GlassWinnerCard.headline(winners, model: model) }

    private func place(_ n: Int) -> String { ["1st", "2nd", "3rd", "4th"][max(0, min(3, n - 1))] }
}

// MARK: - The winner

/// A glass card over the board when the game ends: who won, and where to go next.
private struct GlassWinnerCard: View {
    let model: GlassModel
    let game: GlassGame
    @Environment(\.tgHome) private var home

    var body: some View {
        let winners = game.winners
        let tint = winners.first.map(model.tint) ?? TGTheme.accent
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                // the winner's glass: the five-square cross, lit
                ForEach(winners, id: \.self) { w in
                    GlassPieceView(cells: (GlassPiece.all.first { $0.name == "X" } ?? GlassPiece.all[0]).orientations[0], tint: model.tint(w), unit: winners.count > 1 ? 14 : 18)
                        .shadow(color: model.tint(w).opacity(0.6), radius: 10)
                }
            }
            Text(Self.headline(winners, model: model))
                .font(TGFont.display(size: 28, relativeTo: .title))
                .foregroundStyle(TGTheme.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(detail(winners)).font(.subheadline).foregroundStyle(TGTheme.ink.opacity(0.75))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button { model.setupOnline = model.online != nil; model.showingSetup = true } label: {
                    Label("New game", systemImage: "plus").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 30)
                }
                .glassButton(prominent: true, tint: tint)
                Button(action: home) {
                    Label("TarGames", systemImage: "square.grid.2x2").frame(maxWidth: .infinity, minHeight: 30)
                }
                .glassButton()
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(maxWidth: TGPad.isPad ? 460 : 360)
        .glassPane(tint, strength: 0.18, in: shape)
        .overlay(shape.strokeBorder(tint.opacity(0.6), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .overlay(alignment: .topTrailing) {
            Button { model.closeWinner() } label: {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(TGTheme.muted)
                    .frame(width: 36, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close, to see the board")
            .padding(6)
        }
        .accessibilityElement(children: .contain)
    }

    static func headline(_ winners: [Int], model: GlassModel) -> String {
        if winners.count > 1 { return "Shared win: " + winners.map(model.name).joined(separator: " and ") }
        guard let w = winners.first else { return "Game over" }
        return model.name(w) == "You" ? "You win!" : "\(model.name(w)) wins"
    }

    private func detail(_ winners: [Int]) -> String {
        guard let w = winners.first else { return "" }
        if game.placedAll[w] { return "Every piece placed!" }
        let pts = game.points(w), pcs = game.piecesLeft(w)
        return "\(pts) square\(pts == 1 ? "" : "s") left in \(pcs) piece\(pcs == 1 ? "" : "s")"
    }
}

// MARK: - Setting up a game

struct GlassSetupView: View {
    let model: GlassModel
    var cancel: (() -> Void)?
    @State private var setup = GlassSetup()
    /// The seat whose glass is being chosen.
    @State private var choosing: Int?
    @State private var online = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if cancel != nil {
                Text("New game").font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
            }
            GlassSegments(options: [(value: false, label: "This \(Device.name)", icon: Device.isPad ? "ipad" : "iphone"), (value: true, label: "Online", icon: "globe")],
                          selection: $online)
            if online {
                GlassOnlineSetup(model: model, cancel: cancel)
            } else {
                phoneSetup
            }
            // CC BY 4.0 asks for credit where players can see it
            Text("Glass sounds by Gravity Sound, CC BY 4.0")
                .font(.caption2).foregroundStyle(TGTheme.muted)
                .frame(maxWidth: .infinity)
        }
        .onAppear { setup = model.setup; online = model.setupOnline }
    }

    @ViewBuilder private var phoneSetup: some View {
            if model.online != nil, TGStore.get("glass-game", as: GlassGameSaveProbe.self) != nil {
                Button { model.backToPhone() } label: {
                    Label("Back to the game on this \(Device.name)", systemImage: Device.isPad ? "ipad" : "iphone")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity)
                }
                .glassButton()
            }

            GlassSetupPanel("Players") {
                GlassSegments(options: [2, 3, 4].map { (value: $0, label: "\($0)") },
                              selection: Binding(get: { setup.seats.count }, set: resize))
                HStack(spacing: 12) {
                    GlassBoardPreview(seats: setup.seats.count, colors: (0..<setup.seats.count).map(setup.color))
                    let n = GlassGame.size(for: setup.seats.count)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(n) × \(n) board").font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink)
                        Text("Each player starts from a corner.").font(.footnote).foregroundStyle(TGTheme.muted)
                    }
                    Spacer(minLength: 0)
                }
                ForEach(setup.seats.indices, id: \.self) { i in
                    HStack(spacing: 10) {
                        colorChoice(i)
                        GlassSegments(options: GlassSeat.allCases.map { (value: $0, label: $0.name, icon: $0.icon) },
                                      selection: Binding(get: { setup.seats[i] }, set: { setup.seats[i] = $0 }),
                                      tint: GlassColors.tints[setup.color(i)])
                    }
                }
            }
            if setup.seats.contains(.computer) {
                GlassSetupPanel("Computer players") {
                    GlassSegments(options: GlassBot.Level.allCases.map { (value: $0, label: $0.name) }, selection: $setup.level)
                }
            }
            HStack {
                Button { model.newGame(setup) } label: {
                    Text("Start").fontWeight(.semibold).frame(maxWidth: .infinity)
                }
                .glassButton(prominent: true, tint: GlassColors.tints[setup.color(setup.seats.firstIndex(of: .person) ?? 0)])
                if let cancel {
                    Button("Cancel", action: cancel).glassButton()
                }
            }
            .controlSize(.large)
    }

    private func resize(_ n: Int) {
        while setup.seats.count < n { setup.seats.append(.computer) }
        setup.seats = Array(setup.seats.prefix(n))
        // a seat coming back takes a glass no one else in the game has
        var inPlay = Set<Int>()
        for i in 0..<n {
            if inPlay.contains(setup.color(i)) {
                setup.colors[i] = GlassColors.tints.indices.first { !inPlay.contains($0) }!
            }
            inPlay.insert(setup.color(i))
        }
    }

    /// The seat's glass and its name; tap to choose another glass no one else has.
    private func colorChoice(_ i: Int) -> some View {
        let mine = setup.color(i)
        let taken = Set((0..<setup.seats.count).filter { $0 != i }.map(setup.color))
        let free = GlassColors.tints.indices.filter { !taken.contains($0) }
        return Button { choosing = i } label: {
            HStack(spacing: 8) {
                GlassPieceView(cells: [GlassCell(0, 0)], tint: GlassColors.tints[mine], unit: 18)
                Text(GlassColors.names[mine]).font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(TGTheme.muted)
            }
            .frame(width: 118, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Player \(i + 1) glass: \(GlassColors.names[mine])")
        .accessibilityHint("Choose another color")
        .popover(isPresented: Binding(get: { choosing == i }, set: { if !$0 { choosing = nil } })) {
            HStack(spacing: 14) {
                ForEach(free, id: \.self) { c in
                    Button {
                        setup.colors[i] = c
                        choosing = nil
                    } label: {
                        VStack(spacing: 6) {
                            GlassPieceView(cells: [GlassCell(0, 0)], tint: GlassColors.tints[c], unit: 30)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(c == mine ? TGTheme.ink : .clear, lineWidth: 2).padding(-3))
                            Text(GlassColors.names[c]).font(.caption2).foregroundStyle(TGTheme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(GlassColors.names[c])
                    .accessibilityAddTraits(c == mine ? .isSelected : [])
                }
            }
            .padding(16)
            .presentationCompactAdaptation(.popover)
        }
    }
}

// MARK: - Glass pieces of the setup screen

/// A titled glass panel.
private struct GlassSetupPanel<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).foregroundStyle(TGTheme.ink)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPane(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A row of choices on a clear track; the chosen one is a glass drop in the given tint that slides
/// to the new choice.
private struct GlassSegments<Value: Hashable>: View {
    let options: [(value: Value, label: String, icon: String?)]
    @Binding var selection: Value
    var tint: Color = TGTheme.accent
    @Namespace private var drop

    init(options: [(value: Value, label: String)], selection: Binding<Value>, tint: Color = TGTheme.accent) {
        self.options = options.map { (value: $0.value, label: $0.label, icon: nil) }
        _selection = selection
        self.tint = tint
    }
    init(options: [(value: Value, label: String, icon: String?)], selection: Binding<Value>, tint: Color = TGTheme.accent) {
        self.options = options
        _selection = selection
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let o = options[i], on = o.value == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { selection = o.value }
                } label: {
                    HStack(spacing: 6) {
                        if let icon = o.icon { Image(systemName: icon).imageScale(.small) }
                        Text(o.label).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.subheadline.weight(on ? .semibold : .regular))
                    .foregroundStyle(on ? Color.white : TGTheme.muted)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if on {
                            Capsule().fill(.clear)
                                .glassPane(tint, strength: 0.85, in: Capsule())
                                .matchedGeometryEffect(id: "drop", in: drop)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(TGTheme.ink.opacity(0.06)))
        .overlay(Capsule().stroke(TGTheme.ink.opacity(0.08), lineWidth: 0.5))
    }
}

/// A small board of the chosen size with each player's home corner lit in their glass.
private struct GlassBoardPreview: View {
    let seats: Int
    let colors: [Int]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let n = GlassGame.size(for: seats)
        Canvas { ctx, size in
            let cell = size.width / CGFloat(n)
            var grid = Path()
            for i in 0...n {
                let t = CGFloat(i) * cell
                grid.move(to: CGPoint(x: t, y: 0)); grid.addLine(to: CGPoint(x: t, y: size.height))
                grid.move(to: CGPoint(x: 0, y: t)); grid.addLine(to: CGPoint(x: size.width, y: t))
            }
            ctx.stroke(grid, with: .color(GlassStyle.groove), lineWidth: 0.5)
            for p in 0..<seats {
                let c = GlassGame.corner(of: p, players: seats)
                let r = CGRect(x: CGFloat(c.x) * cell, y: CGFloat(c.y) * cell, width: cell, height: cell)
                    .insetBy(dx: -cell * 0.6, dy: -cell * 0.6)
                    .intersection(CGRect(origin: .zero, size: size))
                GlassDraw.square(&ctx, r, GlassColors.tints[colors[p]], dark: scheme == .dark, joins: [])
            }
        }
        .frame(width: 60, height: 60)
        .background(GlassStyle.wood.resizable().scaledToFill())
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.black.opacity(0.35), lineWidth: 1))
        .animation(.easeInOut(duration: 0.25), value: seats)
        .accessibilityHidden(true)
    }
}

/// The setup sheet's background: the four glass colours glowing softly through frosted glass.
private struct GlassSheetBackground: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.thinMaterial)
            GeometryReader { box in
                ForEach(0..<4, id: \.self) { i in
                    Circle().fill(GlassColors.tints[i].opacity(0.18))
                        .frame(width: box.size.width * 0.7)
                        .position(x: box.size.width * [0.1, 0.9, 0.85, 0.15][i], y: box.size.height * [0.05, 0.2, 0.75, 0.95][i])
                }
            }
            .blur(radius: 50)
        }
        .ignoresSafeArea()
    }
}

/// Just enough of the saved game on this phone to know there is one.
private struct GlassGameSaveProbe: Decodable { var game: GlassGame }

// MARK: - Online

/// The Online side of the New game sheet: start a game through Game Center (players find you,
/// or you invite friends), and your games there.
private struct GlassOnlineSetup: View {
    let model: GlassModel
    var cancel: (() -> Void)?
    @State private var players = 2
    @State private var busy = false
    @State private var problem: String?
    @State private var choosingColor = false
    private var hub: GlassOnline { GlassOnline.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !hub.isSignedIn {
                GlassSetupPanel("Game Center") {
                    Text("Sign in to Game Center in Settings to play online.")
                        .font(.footnote).foregroundStyle(TGTheme.ink.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                GlassSetupPanel("Start an online game") {
                    GlassSegments(options: [2, 3, 4].map { (value: $0, label: "\($0) players") }, selection: $players)
                    HStack(spacing: 10) {
                        colorChoice
                        Text("Your glass, if no one has it yet.").font(.footnote).foregroundStyle(TGTheme.muted)
                    }
                    Text("48 hours a turn, or you're out and your squares still count.")
                        .font(.footnote).foregroundStyle(TGTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button { find() } label: {
                            HStack(spacing: 6) {
                                if busy { ProgressView().controlSize(.small).tint(.white) }
                                Text("Find players").fontWeight(.semibold)
                            }
                            .frame(maxWidth: .infinity, minHeight: 28)
                        }
                        .glassButton(prominent: true, tint: GlassColors.tints[model.onlineColor])
                        .disabled(busy)
                        if hub.canInvite {
                            Button { invite() } label: {
                                Text("Invite friends").frame(maxWidth: .infinity, minHeight: 28)
                            }
                            .glassButton()
                            .disabled(busy)
                        }
                    }
                    .controlSize(.large)
                    if let problem = problem ?? hub.problem {
                        Text(problem).font(.footnote).foregroundStyle(TGTheme.bad)
                    }
                }
                if !hub.games.isEmpty {
                    GlassSetupPanel("Your online games") {
                        VStack(spacing: 8) {
                            ForEach(hub.games) { r in row(r) }
                        }
                    }
                }
            }
            if let cancel {
                Button("Cancel", action: cancel).glassButton().controlSize(.large)
            }
        }
        .task { await hub.refresh() }
    }

    private var colorChoice: some View {
        let mine = model.onlineColor
        return Button { choosingColor = true } label: {
            HStack(spacing: 8) {
                GlassPieceView(cells: [GlassCell(0, 0)], tint: GlassColors.tints[mine], unit: 18)
                Text(GlassColors.names[mine]).font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(TGTheme.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Your glass: \(GlassColors.names[mine])")
        .popover(isPresented: $choosingColor) {
            HStack(spacing: 14) {
                ForEach(GlassColors.tints.indices, id: \.self) { c in
                    Button { model.onlineColor = c; choosingColor = false } label: {
                        VStack(spacing: 6) {
                            GlassPieceView(cells: [GlassCell(0, 0)], tint: GlassColors.tints[c], unit: 30)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(c == mine ? TGTheme.ink : .clear, lineWidth: 2).padding(-3))
                            Text(GlassColors.names[c]).font(.caption2).foregroundStyle(TGTheme.ink)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(GlassColors.names[c])
                    .accessibilityAddTraits(c == mine ? .isSelected : [])
                }
            }
            .padding(16)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func row(_ r: MatchRecord) -> some View {
        let m = try? GlassOnlineMatch.decoded(r.data)
        let game = m?.replay()
        let isOpen = model.online?.id == r.id
        return Button { model.open(r) } label: {
            HStack(spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(0..<(m?.players ?? r.participants.count), id: \.self) { p in
                        Circle().fill(GlassColors.tints[m?.color(p) ?? p]).frame(width: 10, height: 10)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(names(r)).font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink).lineLimit(1)
                    Text(status(r, game)).font(.caption).foregroundStyle(r.isLocalTurn && !r.isOver ? TGTheme.good : TGTheme.muted)
                }
                Spacer(minLength: 0)
                if isOpen { Text("Open").font(.caption.weight(.semibold)).foregroundStyle(TGTheme.muted) }
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(TGTheme.muted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassPane(r.isLocalTurn && !r.isOver ? TGTheme.good : nil, strength: 0.15,
                   in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contextMenu {
            if r.isOver {
                Button(role: .destructive) { Task { try? await hub.remove(r); if isOpen { model.backToPhone() } } } label: {
                    Label("Remove from list", systemImage: "trash")
                }
            } else {
                Button(role: .destructive) { Task { try? await hub.leave(r); if isOpen { model.backToPhone() } } } label: {
                    Label("Leave game", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        }
        .accessibilityHint("Opens the game. Touch and hold for more.")
    }

    private func names(_ r: MatchRecord) -> String {
        let others = r.participants.filter { !$0.isLocal }.map { $0.name ?? "Open seat" }
        return others.isEmpty ? "You" : "You, " + others.joined(separator: ", ")
    }

    private func status(_ r: MatchRecord, _ game: GlassGame?) -> String {
        guard let game else { return "Needs a newer TarGames" }
        if r.isOver || game.isOver {
            guard let me = r.localSeat else { return "Finished" }
            return game.winners.contains(me) ? (game.winners.count > 1 ? "Finished: shared win" : "Finished: you won") : "Finished"
        }
        if r.isLocalTurn { return "Your turn" }
        if let s = r.currentSeat, r.participants.indices.contains(s) {
            if r.participants[s].playerID == nil { return "Finding a player…" }
            return r.participants[s].name.map { "\($0)'s turn" } ?? "Their turn"
        }
        return "Waiting"
    }

    private func find() {
        busy = true
        problem = nil
        Task {
            do {
                let r = try await hub.findPlayers(players)
                model.open(r)
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func invite() {
        guard let vc = hub.inviteScreen(players: players, onMatch: { r in
            dismissTop()
            Task {
                do { model.open(try await hub.invited(r, players: players)) } catch { problem = error.localizedDescription }
            }
        }, onCancel: { dismissTop() }) else { return }
        presentTop(vc)
    }

    private func presentTop(_ vc: UIViewController) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(vc, animated: true)
    }

    private func dismissTop() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.dismiss(animated: true)
    }
}
