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
    // What the player whose turn it is is doing with their tiles. In parts, because the tile under
    // their finger moves many times a second, and only what shows it should be drawn again.
    struct Finger: Equatable { var tile: FlutterbyTile; var x: Double, y: Double }
    struct Camera: Equatable { var zoom: Double, midX: Double, midY: Double }
    private(set) var finger: Finger?
    private(set) var laid: [FlutterbyPlacement] = []
    private(set) var camera: Camera?
    private(set) var refused = false
    /// The turn it's all part of.
    private(set) var liveAt = -1
    /// The newest word from the phone, not on the screen yet. Older ones are skipped, so a slow TV
    /// never falls behind the finger.
    @ObservationIgnored private var waiting: (moving: FlutterbyTVTable.Moving, id: String)?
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
        clearLive()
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
        clearLive()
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
            guard let id = lines[i].id else { return }
            let quiet = waiting == nil
            waiting = (m, id)
            if quiet {
                Task {
                    try? await Task.sleep(for: .milliseconds(12))
                    showMoving()
                }
            }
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
        if let g = table.game {
            if liveAt != g.history.count || g.isOver || !table.seats[g.turn].here { withAnimation(.spring(duration: 0.5)) { clearLive() } }
        } else { clearLive() }
        for l in lines { if let id = l.id, let v = table.view(for: id) { l.wire.send(FlutterbyTVTable.Answer.table(v)) } }
        save()
        show()
    }

    private func showMoving() {
        guard let (m, id) = waiting else { return }
        waiting = nil
        guard table.shows(m, from: id) else { return }
        // (only what changed is set, so nothing else is drawn again)
        withAnimation(m.laid != laid ? .spring(duration: 0.35) : .linear(duration: 0.07)) {
            let f = m.tile.map { Finger(tile: $0, x: m.x, y: m.y) }
            let c = m.zoom.map { Camera(zoom: $0, midX: m.midX ?? 0, midY: m.midY ?? 0) }
            if finger != f { finger = f }
            if laid != m.laid { laid = m.laid }
            if camera != c { camera = c }
            if refused != m.refused { refused = m.refused }
            if liveAt != m.at { liveAt = m.at }
        }
    }

    private func clearLive() {
        if finger != nil { finger = nil }
        if !laid.isEmpty { laid = [] }
        if camera != nil { camera = nil }
        if refused { refused = false }
        if liveAt != -1 { liveAt = -1 }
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
                GeometryReader { box in FlutterbyTVBoard(host: host, game: game, size: box.size, s: s) }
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
}

// MARK: - The table

/// The whole table, as big as fits, or closer if the player whose turn it is has zoomed in.
///
/// An old Apple TV can't draw a full table again for every move of a finger. So the tiles are
/// pictures made once (FlutterbyPrints), laid out once at one size, and the whole sheet of them is
/// scaled and slid; only the tile under the finger is drawn again as it moves.
private struct FlutterbyTVBoard: View {
    let host: FlutterbyTVHost
    let game: FlutterbyGame
    let size: CGSize
    let s: CGFloat

    var body: some View {
        // (the table can be a step behind while a butterfly flies)
        let on = host.liveAt == game.history.count
        let laid = on ? host.laid : []
        let cells = game.table.map(\.cell) + laid.map(\.cell)
        let fit = FlutterbyFit(cells: cells, size: size, s: s)
        // what was played last glows in its player's color until the next tiles are played
        let last = game.history.last { $0.kind == .played }
        let newest = Set((last?.placed ?? []).map(\.cell))
        let paths = (host.cheer?.rows ?? []).map { (row: $0, path: FlutterbyFlight.path(over: $0.map(fit.spot), in: size)) }
        func lights(_ c: FlutterbyCell) -> Date? {
            guard let start = host.cheer?.start else { return nil }
            return paths.filter { $0.row.contains(c) }.map { start.addingTimeInterval($0.path.reaches(fit.spot(c))) }.min()
        }
        let tiles = game.table.map { FlutterbySheet.Item(tile: $0.tile, cell: $0.cell, look: newest.contains($0.cell) ? .newest(last!.player) : .plain, lights: lights($0.cell)) }
            + laid.map { FlutterbySheet.Item(tile: $0.tile, cell: $0.cell, look: .pending(game.turn)) }
        let frame = RoundedRectangle(cornerRadius: 30 * s, style: .continuous)
        return ZStack {
            Theme.panel
            if cells.isEmpty { FlutterbyWaiting(host: host, size: 420 * s) }
            FlutterbyCamera(host: host, on: on, fit: fit, tiles: tiles, taken: Set(cells), turn: game.turn)
            if let c = host.cheer {
                ForEach(paths.indices, id: \.self) { k in
                    FlutterbyFlight(color: FlutterbyColors.players[c.event.player % FlutterbyColors.players.count], start: c.start, path: paths[k].path, size: max(150 * s, fit.whole * 1.5))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(frame)
        .overlay(frame.strokeBorder(Theme.line, lineWidth: 2 * s))
        .overlay(alignment: bannerAtBottom(fit.spot, size) ? .bottom : .top) { banner(game, s).padding(26 * s) }
        .overlay(alignment: .bottomLeading) { code.padding(.horizontal, 30 * s).padding(.vertical, 18 * s) }
    }

    /// Small, in the corner, while someone's phone is away, in case they need it to get back in.
    @ViewBuilder private var code: some View {
        if !game.isOver, host.table.seats.indices.contains(where: { !host.table.seats[$0].here && $0 < game.players && !game.isOut($0) }) {
            (Text("Code  ").font(.custom(Fell.italic, fixedSize: 34 * s))
                + Text(String(host.table.code)).font(.system(size: 38 * s, weight: .bold, design: .rounded)).monospacedDigit())
                .foregroundStyle(Theme.muted)
                .padding(.horizontal, 14 * s).padding(.vertical, 4 * s)
                .background(Theme.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 14 * s, style: .continuous))
                .accessibilityElement(children: .combine)
        }
    }

    private func name(_ p: Int) -> String { host.table.seats.indices.contains(p) ? host.table.seats[p].name : "Player \(p + 1)" }

    /// The banner keeps off the finished row.
    private func bannerAtBottom(_ spot: (FlutterbyCell) -> CGPoint, _ size: CGSize) -> Bool {
        let ys = (host.cheer?.rows ?? []).flatMap { $0 }.map { spot($0).y }
        guard let top = ys.min(), let bottom = ys.max() else { return true }
        return top < size.height - bottom
    }

    @ViewBuilder private func banner(_ game: FlutterbyGame, _ s: CGFloat) -> some View {
        if let e = host.cheer?.event {
            words(e.flutterbys > 1 ? "\(e.flutterbys) flutterbys!" : "Flutterby!", "\(name(e.player)): \(e.points) points", s)
        } else if host.refused {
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

/// How the table fits the screen with all of it showing.
private struct FlutterbyFit: Equatable {
    let size: CGSize, s: CGFloat
    private(set) var x0 = 0, x1 = 0, y0 = 0, y1 = 0
    /// How big a cell is.
    let whole: CGFloat

    init(cells: [FlutterbyCell], size: CGSize, s: CGFloat) {
        self.size = size
        self.s = s
        if let f = cells.first {
            (x0, x1, y0, y1) = (f.x, f.x, f.y, f.y)
            for c in cells { x0 = min(x0, c.x); x1 = max(x1, c.x); y0 = min(y0, c.y); y1 = max(y1, c.y) }
        }
        // one empty cell all round, to move a tile into
        whole = min(116 * s, size.width / (CGFloat(x1 - x0) + 3.2), size.height / (CGFloat(y1 - y0) + 3.2))
    }

    func spot(_ c: FlutterbyCell) -> CGPoint {
        CGPoint(x: size.width / 2 + (CGFloat(c.x) - CGFloat(x0 + x1) / 2) * whole, y: size.height / 2 + (CGFloat(c.y) - CGFloat(y0 + y1) / 2) * whole)
    }

    /// How big a cell is, and the place in the middle of the picture: where the player looks,
    /// without needless empty space, and always with the tile they're moving in it (a phone's pad
    /// isn't the shape of a TV).
    func view(_ camera: FlutterbyTVHost.Camera?, _ finger: FlutterbyTVHost.Finger?) -> (cell: CGFloat, x: CGFloat, y: CGFloat) {
        let cell = min(whole * (camera?.zoom ?? 1), max(whole, 260 * s))
        func middle(_ want: Double?, _ low: Int, _ high: Int, _ tile: Double?, _ room: CGFloat) -> CGFloat {
            let half = room / cell / 2, lo = CGFloat(low) - 1.6 + half, hi = CGFloat(high) + 1.6 - half
            guard let want, lo < hi else { return CGFloat(low + high) / 2 }
            let m = min(hi, max(lo, want))
            guard let tile, half > 0.6 else { return m }
            return min(tile + half - 0.6, max(tile - half + 0.6, m))
        }
        return (cell, middle(camera?.midX, x0, x1, finger?.x, size.width), middle(camera?.midY, y0, y1, finger?.y, size.height))
    }
}

/// Scales and slides the sheet of tiles.
private struct FlutterbyCamera: View {
    let host: FlutterbyTVHost
    let on: Bool
    let fit: FlutterbyFit
    let tiles: [FlutterbySheet.Item]
    let taken: Set<FlutterbyCell>
    let turn: Int

    var body: some View {
        let camera = on ? host.camera : nil
        // (the finger only matters, and is only watched, while zoomed in)
        let v = fit.view(camera, camera == nil ? nil : host.finger)
        let unit = 100 * fit.s
        let sharp = v.cell > 130 * fit.s
        ZStack {
            FlutterbySheet(tiles: tiles, unit: unit, sharp: sharp).equatable()
            if on { FlutterbyFinger(host: host, taken: taken, turn: turn, unit: unit, sharp: sharp) }
        }
        .frame(width: unit, height: unit)
        .scaleEffect(v.cell / unit)
        .offset(x: -v.x * v.cell, y: -v.y * v.cell)
    }
}

/// Every tile on the table, `unit` points to a cell, with the cell (0, 0) in the middle.
private struct FlutterbySheet: View, Equatable {
    struct Item: Equatable {
        var tile: FlutterbyTile
        var cell: FlutterbyCell
        var look: FlutterbyPrints.Look
        /// When the pixie dust lands on it, or nil.
        var lights: Date?
    }
    let tiles: [Item]
    let unit: CGFloat
    let sharp: Bool

    var body: some View {
        ZStack {
            ForEach(tiles, id: \.cell) { t in
                Group {
                    if let at = t.lights {
                        FlutterbyTableTile(tile: t.tile, size: unit * 0.95, mark: t.look == .plain ? .none : .newest, lights: at, ring: t.look.color)
                    } else {
                        FlutterbyPrint(tile: t.tile, look: t.look, size: unit * 0.95, sharp: sharp)
                    }
                }
                .transition(.identity)
                .offset(x: CGFloat(t.cell.x) * unit, y: CGFloat(t.cell.y) * unit)
                .zIndex(t.lights != nil ? 1 : t.look == .plain ? 0 : 0.5)   // the glow lies over the tiles around it
            }
        }
    }
}

/// The tile under the player's finger, and the space it would land on.
private struct FlutterbyFinger: View {
    let host: FlutterbyTVHost
    let taken: Set<FlutterbyCell>
    let turn: Int
    let unit: CGFloat
    let sharp: Bool

    var body: some View {
        if let f = host.finger {
            // the first tile of all always goes in the middle
            let under = taken.isEmpty ? FlutterbyCell(0, 0) : FlutterbyCell(Int(f.x.rounded()), Int(f.y.rounded()))
            ZStack {
                if !taken.contains(under) {
                    let space = RoundedRectangle(cornerRadius: unit * 0.16, style: .continuous)
                    space.fill(Theme.honey.opacity(0.6)).overlay(space.strokeBorder(Theme.Card.honeyLine, lineWidth: unit * 0.04))
                        .frame(width: unit * 0.9, height: unit * 0.9)
                        .offset(x: CGFloat(under.x) * unit, y: CGFloat(under.y) * unit)
                        .transaction { $0.animation = nil }   // it jumps from space to space
                }
                FlutterbyPrint(tile: f.tile, look: .lifted(turn), size: unit, sharp: sharp)
                    .offset(x: f.x * unit, y: f.y * unit)
            }
            .zIndex(2)
            .transition(.asymmetric(insertion: .opacity, removal: .identity))   // the laid tile takes its place
        }
    }
}

/// The butterfly waits on the empty table, and goes when the first tile is picked up.
private struct FlutterbyWaiting: View {
    let host: FlutterbyTVHost
    let size: CGFloat
    var body: some View {
        if host.finger == nil { FlutterbyFlutter(color: FlutterbyColors.fills[1], size: size, beats: 0.35) }
    }
}

// MARK: - Tiles as pictures

/// A tile put together from two pictures: its paper, with the shadows and glow, and its shape.
private struct FlutterbyPrint: View {
    let tile: FlutterbyTile
    let look: FlutterbyPrints.Look
    let size: CGFloat
    let sharp: Bool
    @Environment(\.displayScale) private var scale

    var body: some View {
        let pixels = (size * scale * (sharp ? 2.4 : 1.2)).rounded()
        let wide = size * (1 + 2 * look.margin)
        ZStack {
            FlutterbyPrints.paper(look, pixels).resizable().frame(width: wide, height: wide)
            FlutterbyPrints.shape(tile, pixels * 0.8).resizable().frame(width: size * 0.8, height: size * 0.8)
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(tile.name)
    }
}

/// The pictures, each made the first time it's needed and kept.
@MainActor
private enum FlutterbyPrints {
    enum Look: Hashable {
        case plain
        /// Played last, laid but not scored, or under the finger, by this player.
        case newest(Int), pending(Int), lifted(Int)

        var color: Color? {
            switch self {
            case .plain: nil
            case .newest(let p), .pending(let p), .lifted(let p): FlutterbyColors.players[p % FlutterbyColors.players.count]
            }
        }
        /// Room around the tile for its shadow or glow, as a part of its size.
        var margin: CGFloat {
            switch self {
            case .plain, .pending: 0.15
            case .newest, .lifted: 0.6
            }
        }
    }

    private struct Key: Hashable { var look: Look?; var tile: FlutterbyTile?; var pixels: CGFloat }
    private static var kept: [Key: Image] = [:]

    static func paper(_ look: Look, _ pixels: CGFloat) -> Image {
        picture(Key(look: look, tile: nil, pixels: pixels)) {
            let mark: FlutterbyTileView.Mark = switch look { case .plain: .none; case .newest: .newest; case .pending: .pending; case .lifted: .selected }
            let lifted = if case .lifted = look { true } else { false }
            FlutterbyTileView(tile: FlutterbyTile(shape: 0, color: 0), size: pixels, mark: mark, ring: look.color, bare: true)
                .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: pixels * 0.12, y: pixels * 0.09)
                .padding(pixels * look.margin)
        }
    }

    static func shape(_ tile: FlutterbyTile, _ pixels: CGFloat) -> Image {
        picture(Key(look: nil, tile: tile, pixels: pixels)) {
            FlutterbyShapeView(shape: tile.art, color: FlutterbyColors.fills[tile.color], size: pixels)
        }
    }

    private static func picture(_ key: Key, @ViewBuilder of view: () -> some View) -> Image {
        if let have = kept[key] { return have }
        let r = ImageRenderer(content: view())
        r.scale = 1
        guard let made = r.uiImage else { return Image(uiImage: UIImage()) }
        let image = Image(uiImage: made.preparingForDisplay() ?? made)
        kept[key] = image
        return image
    }
}
#endif
