#if os(tvOS) || DEBUG
import SwiftUI
import Network

// Flutterby on the Apple TV: the code to join with, then the scores along the top and the table.
// The TV runs the game and everyone plays from their own phone or iPad. (Debug builds of the
// iPhone app can show this screen too, with -flutterby-tv, to test it without an Apple TV.)
//
//   -flutterby-tv-code <n>   the code to show, instead of a random one
//   -flutterby-tv-port <n>   see FlutterbyWire
//   -flutterby-tv-reset      forget a game that was going on

@MainActor @Observable
final class FlutterbyTVHost {
    private(set) var table: FlutterbyTVTable
    /// The game on the screen: a step behind the table while a butterfly finishes its flight.
    private(set) var shown: FlutterbyGame?
    struct Cheer: Equatable {
        var event: FlutterbyGame.Event
        var rows: [[FlutterbyCell]]
        var start = Date()
    }
    private(set) var cheer: Cheer?
    private(set) var problem: String?
    /// What the player whose turn it is is doing with their tiles.
    private(set) var live: FlutterbyTVTable.Moving?
    var onSound: ((_ flutterby: Bool, _ over: Bool) -> Void)?

    private var listener: NWListener?
    private var lines: [(wire: FlutterbyWire, id: String?)] = []
    private static let key = "flutterby-tv"

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-flutterby-tv-reset") { UserDefaults.standard.removeObject(forKey: Self.key) }
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(FlutterbyTVTable.self, from: $0) }
        if var saved, saved.playing {
            for s in saved.seats { saved.lost(s.id) }
            table = saved
        } else if let i = args.firstIndex(of: "-flutterby-tv-code"), i + 1 < args.count, let code = Int(args[i + 1]) {
            table = FlutterbyTVTable(code: code)
        } else {
            table = FlutterbyTVTable()
        }
        shown = table.game
    }

    // MARK: The network

    func open() {
        guard listener == nil else { return }
        do {
            let l = try FlutterbyNet.testPort.map { try NWListener(using: FlutterbyNet.parameters, on: $0) } ?? NWListener(using: FlutterbyNet.parameters)
            l.service = NWListener.Service(name: FlutterbyNet.name(code: table.code), type: FlutterbyNet.service)
            l.stateUpdateHandler = { [weak self, weak l] state in
                MainActor.assumeIsolated {
                    guard let self, let l, self.listener === l else { return }
                    switch state {
                    case .ready: self.problem = nil
                    case .waiting, .failed:
                        self.problem = "Phones can't reach this TV. Check its Wi-Fi."
                        if case .failed = state {
                            self.listener = nil
                            Task { try? await Task.sleep(for: .seconds(3)); self.open() }
                        }
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] c in MainActor.assumeIsolated { self?.answer(c) } }
            listener = l
            l.start(queue: .main)
        } catch {
            problem = error.localizedDescription
        }
    }

    /// The app is put away: tvOS stops the network, so let everyone go. They come back by themselves.
    func close() {
        listener?.cancel()
        listener = nil
        for l in lines { l.wire.close(); if let id = l.id { table.lost(id) } }
        lines = []
        live = nil
        save()
    }

    /// A fresh table with a new code.
    func startOver() {
        for l in lines { l.wire.send(FlutterbyTVTable.Answer.no("The TV started a new table. Join with its new code.")) }
        let old = lines
        lines = []
        Task { try? await Task.sleep(for: .seconds(1)); old.forEach { $0.wire.close() } }
        listener?.cancel()
        listener = nil
        table = FlutterbyTVTable()
        shown = nil
        cheer = nil
        live = nil
        save()
        open()
    }

    private func answer(_ c: NWConnection) {
        let w = FlutterbyWire(c)
        lines.append((wire: w, id: nil))
        w.onMessage = { [weak self, weak w] data in if let w { self?.got(data, from: w) } }
        w.onEnd = { [weak self, weak w] in
            guard let self, let w, let i = self.lines.firstIndex(where: { $0.wire === w }) else { return }
            let id = self.lines.remove(at: i).id
            if let id { self.table.lost(id); self.changed() }
        }
        w.open()
    }

    private func got(_ data: Data, from w: FlutterbyWire) {
        guard let i = lines.firstIndex(where: { $0.wire === w }),
              let ask = try? JSONDecoder().decode(FlutterbyTVTable.Ask.self, from: data) else { return }
        if case .join(let id, let name, let code, let version) = ask {
            if let why = table.join(id: id, name: name, code: code, version: version) {
                w.send(FlutterbyTVTable.Answer.no(why))
                return
            }
            lines[i].id = id
            // the phone came back on a new line before the old one was missed
            for old in lines where old.id == id && old.wire !== w { old.wire.close() }
            lines.removeAll { $0.id == id && $0.wire !== w }
        } else if case .moving(let m) = ask {
            // many a second, and only for the screen: nobody else is told and nothing is saved
            guard let id = lines[i].id, table.shows(m, from: id) else { return }
            withAnimation(m.laid != (live?.laid ?? []) ? .spring(duration: 0.35) : .linear(duration: 0.07)) { live = m }
            return
        } else if let id = lines[i].id {
            table.take(ask, from: id)
            if case .leave = ask { lines.remove(at: i).wire.close() }
        }
        changed()
    }

    /// Everyone gets the table as they may see it, and the TV shows it.
    private func changed() {
        // the turn is over, or its player's phone has gone
        if let l = live, let g = table.game, l.at != g.history.count || g.isOver || !table.seats[g.turn].here { withAnimation(.spring(duration: 0.5)) { live = nil } }
        if table.game == nil { live = nil }
        for l in lines { if let id = l.id, let v = table.view(for: id) { l.wire.send(FlutterbyTVTable.Answer.table(v)) } }
        save()
        show()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(table), forKey: Self.key) }

    // MARK: The screen

    private func show() {
        guard cheer == nil, table.game != shown else { return }
        let before = shown, now = table.game
        withAnimation(.spring(duration: 0.5)) { shown = now }
        guard let before, let now, now.history.count > before.history.count else { return }
        let new = now.history[before.history.count...]
        let six = new.last { $0.flutterbys > 0 }
        if new.contains(where: { $0.kind == .played }) { onSound?(six != nil, now.isOver) }
        guard let six else { return }
        let c = Cheer(event: six, rows: FlutterbyGame.sixes(made: six.placed, on: now.board))
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { cheer = c }
        Task {
            try? await Task.sleep(for: .seconds(FlutterbyFlight.whole))
            guard cheer == c else { return }
            withAnimation(.easeOut(duration: 0.3)) { cheer = nil }
            show()
        }
    }
}

struct FlutterbyTVScreen: View {
    @State private var host = FlutterbyTVHost()
    @State private var asking = false
    var onSound: ((Bool, Bool) -> Void)?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { box in
            // laid out for a 1920 by 1080 TV, less its edges
            let s = box.size.width / 1760
            Group {
                if let game = host.shown { playing(game, s) } else { lobby(s) }
            }
            .frame(width: box.size.width, height: box.size.height)
        }
        #if !os(tvOS)
        .padding(40)   // a TV keeps its own edges clear
        #endif
        .background(Theme.background.ignoresSafeArea())
        .preferredColorScheme(.light)   // always, whatever the TV is set to
        .onAppear { host.onSound = onSound; host.open(); UIApplication.shared.isIdleTimerDisabled = true }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { host.open() } else if phase == .background { host.close() }
        }
        #if os(tvOS)
        // the one thing the remote does: Play/Pause clears the table
        .focusable()
        .focusEffectDisabled()
        .onPlayPauseCommand { asking = true }
        #endif
        .confirmationDialog("Start a new table?", isPresented: $asking, titleVisibility: .visible) {
            Button("New table", role: .destructive) { host.startOver() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This ends the game here. Everyone joins again with a new code.") }
    }

    // MARK: Before the game

    private func lobby(_ s: CGFloat) -> some View {
        HStack(spacing: 90 * s) {
            VStack(spacing: 20 * s) {
                FlutterbyFlutter(color: FlutterbyColors.fills[1], size: 430 * s)
                Text("Flutterby").font(.custom(Fell.smallCaps, fixedSize: 110 * s)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 30 * s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Join with this code").font(.custom(Fell.italic, fixedSize: 44 * s)).foregroundStyle(Theme.muted)
                    Text(String(host.table.code)).font(.system(size: 210 * s, weight: .bold, design: .rounded)).monospacedDigit()
                        .tracking(14 * s).foregroundStyle(Theme.accent)
                        .accessibilityLabel(String(host.table.code).map(String.init).joined(separator: " "))
                    Text("On each phone: TarGames, Flutterby, then TV.").font(.custom(Fell.roman, fixedSize: 38 * s)).foregroundStyle(Theme.ink)
                }
                Grid(horizontalSpacing: 16 * s, verticalSpacing: 14 * s) {
                    ForEach(Array(stride(from: 0, to: FlutterbyTVTable.most, by: 2)), id: \.self) { p in
                        GridRow { seat(p, s); seat(p + 1, s) }
                    }
                }
                Text(host.problem ?? call).font(.custom(Fell.italic, fixedSize: 38 * s))
                    .foregroundStyle(host.problem == nil ? Theme.muted : Theme.expired)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 860 * s, alignment: .leading)
        }
    }

    private func seat(_ p: Int, _ s: CGFloat) -> some View {
        let who = host.table.seats.indices.contains(p) ? host.table.seats[p] : nil
        let shape = RoundedRectangle(cornerRadius: 22 * s, style: .continuous)
        return HStack(spacing: 20 * s) {
            if let who {
                FlutterbyBadge(color: FlutterbyColors.players[p], size: 62 * s)
                Text(who.name).font(.custom(Fell.roman, fixedSize: 46 * s)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if p == host.table.host { Text("host").font(.custom(Fell.italic, fixedSize: 36 * s)).foregroundStyle(Theme.muted) }
            } else { Spacer() }
        }
        .padding(.horizontal, 22 * s)
        .frame(maxWidth: .infinity).frame(height: 86 * s)
        .background(Theme.panel.opacity(who == nil ? 0.4 : 1), in: shape)
        .overlay(shape.strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 2 * s, dash: who == nil ? [10 * s, 8 * s] : [])))
        .opacity(who?.here == false ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }

    private var call: String {
        guard let h = host.table.host else { return "The first to join is the host." }
        let name = host.table.seats[h].name
        return host.table.canStart ? "\(name) starts the game when everyone is in." : "Waiting for one more player."
    }

    // MARK: The game

    private func playing(_ game: FlutterbyGame, _ s: CGFloat) -> some View {
        VStack(spacing: 22 * s) {
            HStack(spacing: 20 * s) {
                ForEach(0..<game.players, id: \.self) { score($0, game, s) }
                FlutterbyBag(count: game.bag.count, size: 128 * s)
            }
            .frame(height: 124 * s)
            // at the end, once the last butterfly has flown, the scores come in beside the table
            let over = game.isOver && host.cheer == nil
            HStack(spacing: 22 * s) {
                GeometryReader { box in board(game, box.size, s) }
                if over { results(game, s).frame(width: 720 * s).transition(.move(edge: .trailing).combined(with: .opacity)) }
            }
            .animation(.spring(duration: 0.6), value: over)
        }
    }

    /// Who won, and everyone's points and flutterbys, best first.
    private func results(_ game: FlutterbyGame, _ s: CGFloat) -> some View {
        let w = game.winners.map(name)
        let again = host.table.host.map { host.table.canStart ? "\(name($0)) can start another game." : "Join with \(String(host.table.code)) to play again." }
            ?? "Join with \(String(host.table.code)) to play again."
        let shape = RoundedRectangle(cornerRadius: 30 * s, style: .continuous)
        return VStack(spacing: 24 * s) {
            Text(w.count > 1 ? "A tie: " + ListFormatter.localizedString(byJoining: w) : "\(w.first ?? "Nobody") wins!")
                .font(.custom(Fell.smallCaps, fixedSize: 76 * s)).foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 10 * s) {
                ForEach(game.standings, id: \.player) { place in
                    let p = place.player, won = game.winners.contains(p)
                    let six = game.history.filter { $0.player == p }.reduce(0) { $0 + $1.flutterbys }
                    HStack(spacing: 18 * s) {
                        FlutterbyBadge(color: FlutterbyColors.players[p % FlutterbyColors.players.count], size: 64 * s)
                        VStack(alignment: .leading, spacing: -4 * s) {
                            Text(name(p)).font(.custom(Fell.roman, fixedSize: 46 * s)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                            if six > 0 || game.isOut(p) {
                                Text([game.isOut(p) ? "left" : nil, six > 0 ? "\(six) flutterby\(six == 1 ? "" : "s")" : nil].compactMap { $0 }.joined(separator: ", "))
                                    .font(.custom(Fell.italic, fixedSize: 32 * s)).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Text("\(game.scores[p])").font(.system(size: 62 * s, weight: .semibold, design: .serif)).monospacedDigit().foregroundStyle(Theme.ink).fixedSize()
                    }
                    .padding(.horizontal, 20 * s)
                    .frame(height: 94 * s)
                    .background(won ? Theme.honey.opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 22 * s, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            Text(again).font(.custom(Fell.italic, fixedSize: 38 * s)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(28 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel, in: shape)
        .overlay(shape.strokeBorder(Theme.line, lineWidth: 2 * s))
    }

    private func name(_ p: Int) -> String { host.table.seats.indices.contains(p) ? host.table.seats[p].name : "Player \(p + 1)" }

    private func score(_ p: Int, _ game: FlutterbyGame, _ s: CGFloat) -> some View {
        let now = !game.isOver && game.turn == p, won = game.winners.contains(p)
        let tint = FlutterbyColors.players[p % FlutterbyColors.players.count]
        let shape = RoundedRectangle(cornerRadius: 26 * s, style: .continuous)
        let away = !game.isOver && !game.isOut(p) && host.table.seats.indices.contains(p) && !host.table.seats[p].here
        // four or more are narrow, with the score under the name
        let narrow = game.players > 3
        let called = Text(name(p)).font(.custom(Fell.roman, fixedSize: 40 * s)).foregroundStyle(Theme.ink)
        // plain numerals: the old type's 0 reads as an o across a room
        let points = Text("\(game.scores[p])").font(.system(size: (narrow ? 62 : 74) * s, weight: .semibold, design: .serif)).monospacedDigit().foregroundStyle(Theme.ink)
        let gone = Text(away ? narrow ? "Away" : "Not connected" : "Left").font(.custom(Fell.italic, fixedSize: 28 * s)).foregroundStyle(away ? Theme.expired : Theme.muted)
        return HStack(spacing: (narrow ? 12 : 16) * s) {
            FlutterbyBadge(color: tint, size: (narrow ? 66 : 74) * s)
            VStack(alignment: .leading, spacing: (narrow ? -10 : -4) * s) {
                called.lineLimit(1).minimumScaleFactor(0.6)
                if narrow {
                    HStack(spacing: 10 * s) {
                        points.fixedSize().contentTransition(.numericText(value: Double(game.scores[p])))
                        if away || game.isOut(p) { gone.lineLimit(1).fixedSize() }
                    }
                } else if away || game.isOut(p) { gone.lineLimit(1) }
            }
            Spacer(minLength: 0)
            if !narrow { points.fixedSize().contentTransition(.numericText(value: Double(game.scores[p]))) }
        }
        .padding(.horizontal, (narrow ? 14 : 20) * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(won ? Theme.honey.opacity(0.55) : Theme.panel, in: shape)
        .overlay(shape.strokeBorder(now || won ? tint : Theme.line, lineWidth: (now || won ? 7 : 2) * s))
        .opacity(game.isOut(p) ? 0.45 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name(p)), \(game.scores[p]) points\(now ? ", playing now" : "")\(away ? ", not connected" : "")")
    }

    /// The whole table, as big as fits, or closer if the player whose turn it is has zoomed in.
    private func board(_ game: FlutterbyGame, _ size: CGSize, _ s: CGFloat) -> some View {
        // (the table can be a step behind while a butterfly flies)
        let live = host.live.flatMap { $0.at == game.history.count ? $0 : nil }
        let cells = game.table.map(\.cell) + (live?.laid.map(\.cell) ?? [])
        let xs = cells.map(\.x), ys = cells.map(\.y)
        let (x0, x1, y0, y1) = (xs.min() ?? 0, xs.max() ?? 0, ys.min() ?? 0, ys.max() ?? 0)
        let high = size.height
        // one empty cell all round, to move a tile into
        let whole = min(116 * s, size.width / (CGFloat(x1 - x0) + 3.2), high / (CGFloat(y1 - y0) + 3.2))
        let cell = min(whole * (live?.zoom ?? 1), max(whole, 260 * s))
        /// The middle of the picture: where the player looks, without needless empty space, and
        /// always with the tile they're moving in it (a phone's pad isn't the shape of a TV).
        func middle(_ want: Double?, _ low: Int, _ high: Int, _ tile: Double?, _ room: CGFloat) -> CGFloat {
            let half = room / cell / 2, lo = CGFloat(low) - 1.6 + half, hi = CGFloat(high) + 1.6 - half
            guard let want, lo < hi else { return CGFloat(low + high) / 2 }
            let m = min(hi, max(lo, want))
            guard let tile, half > 0.6 else { return m }
            return min(tile + half - 0.6, max(tile - half + 0.6, m))
        }
        let moving = live?.tile == nil ? nil : live
        let midX = middle(live?.midX, x0, x1, moving?.x, size.width), midY = middle(live?.midY, y0, y1, moving?.y, high)
        func place(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: size.width / 2 + (x - midX) * cell, y: high / 2 + (y - midY) * cell)
        }
        func spot(_ c: FlutterbyCell) -> CGPoint { place(Double(c.x), Double(c.y)) }
        // the space the moving tile would land on; the first tile of all always goes in the middle
        let under = live.flatMap { l in l.tile == nil ? nil : cells.isEmpty ? FlutterbyCell(0, 0) : FlutterbyCell(Int(l.x.rounded()), Int(l.y.rounded())) }
        // what was played last glows in its player's color until the next tiles are played
        let last = game.history.last { $0.kind == .played }
        let newest = Set((last?.placed ?? []).map(\.cell))
        let lastColor = FlutterbyColors.players[(last?.player ?? 0) % FlutterbyColors.players.count]
        let paths = (host.cheer?.rows ?? []).map { (row: $0, path: FlutterbyFlight.path(over: $0.map(spot), in: size)) }
        func lights(_ c: FlutterbyCell) -> Date? {
            guard let start = host.cheer?.start else { return nil }
            return paths.filter { $0.row.contains(c) }.map { start.addingTimeInterval($0.path.reaches(spot(c))) }.min()
        }
        let frame = RoundedRectangle(cornerRadius: 30 * s, style: .continuous)
        return ZStack {
            Theme.panel
            if game.table.isEmpty, live?.tile == nil, live?.laid.isEmpty != false {
                FlutterbyFlutter(color: FlutterbyColors.fills[1], size: 420 * s, beats: 0.35)
            }
            ForEach(game.table, id: \.cell) { p in
                let at = lights(p.cell)
                FlutterbyTableTile(tile: p.tile, size: cell * 0.95, mark: newest.contains(p.cell) ? .newest : .none, lights: at, ring: lastColor)
                    .position(spot(p.cell))
                    .zIndex(at != nil ? 1 : newest.contains(p.cell) ? 0.5 : 0)   // the glow lies over the tiles around it
                    .transition(.scale(scale: 1.5).combined(with: .opacity))
            }
            let ring = FlutterbyColors.players[game.turn % FlutterbyColors.players.count]
            if let under, !cells.contains(under) {
                let space = RoundedRectangle(cornerRadius: cell * 0.16, style: .continuous)
                space.fill(Theme.honey.opacity(0.6)).overlay(space.strokeBorder(Theme.Card.honeyLine, lineWidth: 4 * s))
                    .frame(width: cell * 0.9, height: cell * 0.9)
                    .position(spot(under))
                    .transaction { $0.animation = nil }   // it jumps from space to space
            }
            ForEach(live?.laid ?? [], id: \.cell) { p in
                FlutterbyTileView(tile: p.tile, size: cell * 0.95, mark: .pending, ring: ring).position(spot(p.cell))
            }
            if let live, let tile = live.tile {
                FlutterbyTileView(tile: tile, size: cell, mark: .selected, ring: ring)
                    .shadow(color: .black.opacity(0.35), radius: 14 * s, y: 10 * s)
                    .position(place(live.x, live.y))
                    .zIndex(2)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))   // the laid tile takes its place
            }
            if let c = host.cheer {
                ForEach(paths.indices, id: \.self) { k in
                    FlutterbyFlight(color: FlutterbyColors.players[c.event.player % FlutterbyColors.players.count], start: c.start, path: paths[k].path, size: max(150 * s, cell * 1.5))
                }
            }
        }
        .clipShape(frame)
        .overlay(frame.strokeBorder(Theme.line, lineWidth: 2 * s))
        .overlay(alignment: bannerAtBottom(spot, size) ? .bottom : .top) { banner(game, s).padding(26 * s) }
    }

    /// The banner keeps off the finished row.
    private func bannerAtBottom(_ spot: (FlutterbyCell) -> CGPoint, _ size: CGSize) -> Bool {
        let ys = (host.cheer?.rows ?? []).flatMap { $0 }.map { spot($0).y }
        guard let top = ys.min(), let bottom = ys.max() else { return true }
        return top < size.height - bottom
    }

    @ViewBuilder private func banner(_ game: FlutterbyGame, _ s: CGFloat) -> some View {
        if let e = host.cheer?.event {
            words(e.flutterbys > 1 ? "\(e.flutterbys) flutterbys!" : "Flutterby!", "\(name(e.player)): \(e.points) points", s)
        } else if host.live?.refused == true {
            Text("It doesn't fit there").font(.custom(Fell.italic, fixedSize: 44 * s)).foregroundStyle(Theme.Card.ink)
                .padding(.horizontal, 34 * s).padding(.vertical, 12 * s)
                .background(Theme.Card.honey, in: Capsule())
        }
    }

    private func words(_ title: String, _ text: String, _ s: CGFloat) -> some View {
        VStack(spacing: 2 * s) {
            Text(title).font(.custom(Fell.smallCaps, fixedSize: 76 * s))
            Text(text).font(.custom(Fell.italic, fixedSize: 40 * s))
        }
        .foregroundStyle(Theme.Card.ink)
        .padding(.horizontal, 50 * s).padding(.vertical, 20 * s)
        .background(Theme.Card.honey, in: RoundedRectangle(cornerRadius: 36 * s, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 36 * s, style: .continuous).strokeBorder(Theme.Card.honeyLine, lineWidth: 4 * s))
        .shadow(color: .black.opacity(0.25), radius: 20 * s, y: 8 * s)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}
#endif
