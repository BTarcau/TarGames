import SwiftUI

// Flutterby: the game on this phone. Saved as "flutterby-game" (the game in progress) and
// "flutterby-setup" (who played last time), so the app comes back to the same game.
//
// Launch arguments for testing:
//   -flutterby-reset         forget the saved game and setup first
//   -flutterby-moves <n>     start a new game and let the computers play the first n turns
//   -flutterby-players <n>   with -flutterby-moves, 2, 3 or 4 players (2 if not given)
//   -flutterby-people <n>    with -flutterby-moves, how many of them are people (1 if not given)
//   -flutterby-stage         a line of five on the table and its sixth tile in your hand
//   -flutterby-stage-down    the same, with the line running down the table
//   -flutterby-fast          the computers play without waiting

struct FlutterbySetup: Codable, Equatable, Sendable {
    struct Seat: Codable, Equatable, Sendable {
        var person: Bool
        var name = ""
    }
    /// All four seats are kept, so names come back when a player is added again.
    var seats: [Seat] = [Seat(person: true), Seat(person: false), Seat(person: false), Seat(person: false)]
    var count = 2
    var level: FlutterbyBot.Level = .hard

    static let computers = ["Bumble", "Mason", "Carder", "Digger"]

    var people: Int { seats.prefix(count).filter(\.person).count }

    func name(_ p: Int) -> String {
        guard seats.indices.contains(p) else { return "Player \(p + 1)" }
        if !seats[p].person { return Self.computers[p] }
        if people == 1 { return "You" }
        let typed = seats[p].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? "Player \(p + 1)" : String(typed.prefix(16))
    }
}

@MainActor @Observable
final class FlutterbyModel {
    private(set) var setup: FlutterbySetup
    private(set) var game: FlutterbyGame?
    var showingSetup = false

    /// Tiles laid this turn but not yet scored: which one in the hand, and where.
    private(set) var pending: [(slot: Int, cell: FlutterbyCell)] = []
    /// The tile in hand that's picked up.
    private(set) var selected: Int?
    /// Where each tile in hand can go now; a tile that fits nowhere isn't here.
    private(set) var spots: [Int: Set<FlutterbyCell>] = [:]
    /// The tiles marked to swap, while swapping.
    private(set) var swapping: Set<Int>?
    /// The tile under a finger, dragged out of the hand.
    private(set) var drag: (slot: Int, at: CGPoint)?
    /// Two or more people share the phone: the hand stays hidden until this player says it's them.
    private(set) var handOver = false
    /// "Flutterby!" over the table, for a moment, while a butterfly flies over each finished row.
    struct Cheer: Equatable {
        var event: FlutterbyGame.Event
        var rows: [[FlutterbyCell]]
        var start = Date()
        /// When the dust reaches each tile. Set once, so moving the table doesn't light them again.
        var lights: [FlutterbyCell: Date] = [:]
    }
    private(set) var cheer: Cheer?
    private var seen: Int?
    private var thinking = false
    private var fast = false

    // The view of the table: the cell in the middle, and how big a cell is.
    private(set) var middle = CGPoint.zero
    private(set) var cell: CGFloat = 52
    /// The player has moved or zoomed the table, so it stays put until they ask for all of it.
    private(set) var moved = false
    /// Zoomed out by itself to show every space a tile can go; undone when the turn ends.
    private var widened = false
    var tableFrame: CGRect = .zero {
        didSet { if oldValue.size != tableFrame.size { moved = false; frameTable() } }
    }

    private struct Saved: Codable {
        var game: FlutterbyGame
        var setup: FlutterbySetup
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        func number(_ key: String) -> Int? {
            args.firstIndex(of: key).flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil }
        }
        if args.contains("-flutterby-reset") {
            TGStore.remove("flutterby-game")
            TGStore.remove("flutterby-setup")
        }
        fast = args.contains("-flutterby-fast")
        setup = TGStore.get("flutterby-setup") ?? FlutterbySetup()
        if let saved: Saved = TGStore.get("flutterby-game") {
            setup = saved.setup
            game = saved.game
        }
        if let n = number("-flutterby-moves") {
            setup = FlutterbySetup()
            setup.count = min(4, max(2, number("-flutterby-players") ?? 2))
            let people = min(setup.count, max(1, number("-flutterby-people") ?? 1))
            for p in 0..<4 { setup.seats[p].person = p < people }
            var g = FlutterbyGame(players: setup.count)
            for _ in 0..<n { Self.playComputer(&g, level: .hard) }
            game = g
        }
        let down = args.contains("-flutterby-stage-down")
        if down || args.contains("-flutterby-stage") {
            setup = FlutterbySetup()
            let five = (0..<5).map { FlutterbyPlacement(tile: FlutterbyTile(shape: $0, color: 4), cell: down ? FlutterbyCell(0, $0) : FlutterbyCell($0, 0)) }
            let yours = [(5, 4), (1, 0), (2, 3), (2, 5), (0, 1), (3, 2)].map { FlutterbyTile(shape: $0.0, color: $0.1) }
            let theirs = (0..<6).map { FlutterbyTile(shape: $0, color: 0) }
            game = FlutterbyGame(table: five, hands: [yours, theirs], bag: FlutterbyTile.full.suffix(30).shuffled())
        }
        refresh()
    }

    // MARK: Who's who

    func name(_ p: Int) -> String { setup.name(p) }
    func tint(_ p: Int) -> Color { FlutterbyColors.players[p % FlutterbyColors.players.count] }
    func isPerson(_ p: Int) -> Bool { setup.seats.indices.contains(p) && setup.seats[p].person }

    /// The person whose turn it is, once they have the phone.
    var personToMove: Int? {
        guard let game, !game.isOver, isPerson(game.turn), !handOver else { return nil }
        return game.turn
    }

    // MARK: New game

    func newGame(_ new: FlutterbySetup) {
        setup = new
        TGStore.set("flutterby-setup", new)
        game = FlutterbyGame(players: new.count)
        seen = nil
        cheer = nil
        moved = false
        widened = false
        showingSetup = false
        putDown()
        refresh()
        save()
        runComputers()
    }

    func save() {
        guard let game else { return }
        TGStore.set("flutterby-game", Saved(game: game, setup: setup))
    }

    // MARK: Your turn

    var placements: [FlutterbyPlacement] {
        guard let hand = personToMove.flatMap({ game?.hands[$0] }) else { return [] }
        return pending.map { FlutterbyPlacement(tile: hand[$0.slot], cell: $0.cell) }
    }

    /// What the tiles laid so far would score.
    var pendingScore: FlutterbyScore? {
        guard let game, !pending.isEmpty else { return nil }
        return FlutterbyGame.score(placements, on: game.board)
    }

    func isPending(_ slot: Int) -> Bool { pending.contains { $0.slot == slot } }

    /// The cells to light up: where the tile in hand, or under the finger, can go.
    var litCells: Set<FlutterbyCell> { (drag?.slot ?? selected).flatMap { spots[$0] } ?? [] }

    var nothingFits: Bool { personToMove != nil && pending.isEmpty && spots.isEmpty }

    var canSwap: Bool { personToMove != nil && pending.isEmpty && !(game?.bag.isEmpty ?? true) }

    /// A tap on a tile in hand: pick it up or put it down, or mark it to swap.
    func tap(slot: Int) {
        if var marked = swapping {
            if marked.remove(slot) == nil {
                guard marked.count < (game?.bag.count ?? 0) else { GlassHaptics.no(); return }
                marked.insert(slot)
            }
            swapping = marked
            GlassHaptics.tap()
            return
        }
        guard spots[slot] != nil else { return }
        selected = selected == slot ? nil : slot
        showLit()
        GlassHaptics.tap()
    }

    /// A tap on the table: lay the tile in hand, or take back one laid this turn.
    func tap(cell c: FlutterbyCell) {
        if let slot = selected, spots[slot]?.contains(c) == true { lay(slot, at: c) }
        else if let p = pending.first(where: { $0.cell == c }) { takeBack(p.slot) }
    }

    private func lay(_ slot: Int, at c: FlutterbyCell) {
        withAnimation(.snappy(duration: 0.2)) {
            pending.append((slot: slot, cell: c))
            selected = nil
            refresh()
        }
        GlassHaptics.placed()
        Sound.step.play(volume: 0.7)
    }

    /// Takes one tile back; if the rest can't stand without it, they all come back.
    private func takeBack(_ slot: Int) {
        withAnimation(.snappy(duration: 0.2)) {
            pending.removeAll { $0.slot == slot }
            if let game, !pending.isEmpty, !FlutterbyGame.isLegal(placements, on: game.board) { pending = [] }
            refresh()
        }
        GlassHaptics.tap()
    }

    func takeAllBack() {
        withAnimation(.snappy(duration: 0.2)) { putDown(); refresh() }
        GlassHaptics.tap()
    }

    private func putDown() {
        pending = []
        selected = nil
        swapping = nil
        drag = nil
    }

    // MARK: Dragging a tile from the hand

    /// The tile rides above the finger, so it can be seen.
    static let lift: CGFloat = 44

    func dragged(_ slot: Int, to point: CGPoint) {
        guard swapping == nil, spots[slot] != nil, !isPending(slot) else { return }
        if drag == nil { selected = nil; GlassHaptics.tap() }
        let before = dropCell
        let began = drag == nil
        drag = (slot: slot, at: CGPoint(x: point.x, y: point.y - Self.lift))
        if began { showLit() }
        if let now = dropCell, now != before { GlassHaptics.tick() }
    }

    func dropped() {
        guard let d = drag else { return }
        let target = dropCell
        drag = nil
        if let target { lay(d.slot, at: target) }
    }

    /// The lit cell the dragged tile would land on: the nearest within about a cell.
    var dropCell: FlutterbyCell? {
        guard let d = drag, tableFrame.contains(d.at) else { return nil }
        let p = CGPoint(x: d.at.x - tableFrame.minX, y: d.at.y - tableFrame.minY)
        func off(_ c: FlutterbyCell) -> CGFloat { let q = spot(c); return hypot(q.x - p.x, q.y - p.y) }
        guard let best = (spots[d.slot] ?? []).min(by: { off($0) < off($1) }), off(best) < max(36, cell * 1.1) else { return nil }
        return best
    }

    // MARK: Ending the turn

    func play() {
        guard var g = game, personToMove != nil, !pending.isEmpty else { return }
        let placed = placements
        guard g.play(placed) else { GlassHaptics.no(); return }
        took(g)
    }

    func startSwap() { swapping = []; selected = nil; GlassHaptics.tap() }
    func cancelSwap() { swapping = nil }

    func swap() {
        guard var g = game, let me = personToMove, let marked = swapping, !marked.isEmpty else { return }
        guard g.swap(marked.map { g.hands[me][$0] }) else { return }
        took(g)
    }

    /// A turn is done: show it, and go on.
    private func took(_ g: FlutterbyGame) {
        let from = game?.history.count ?? 0
        withAnimation(.spring(duration: 0.4)) {
            game = g
            if widened { widened = false; moved = false }
            putDown()
            refresh()
        }
        save()
        if let e = g.history.dropFirst(from).first {
            if e.flutterbys > 0 {
                Sound.buzz.play()
                let rows = FlutterbyGame.sixes(made: e.placed, on: g.board)
                bringIntoView(rows.flatMap { $0 })
                let new = lit(Cheer(event: e, rows: rows))
                withAnimation(.spring(duration: 0.4, bounce: 0.3)) { cheer = new }
                Task {
                    try? await Task.sleep(for: .seconds(FlutterbyFlight.whole))
                    if cheer == new { withAnimation(.easeOut(duration: 0.3)) { cheer = nil } }
                }
            } else if !isPerson(e.player), e.kind == .played { Sound.step.play(volume: 0.7) }
        }
        if g.isOver, g.winners.contains(where: isPerson) {
            TGToasts.shared.confetti()
            Sound.win.play()
        }
        runComputers()
    }

    /// Works out again where each tile can go, and whose phone it should be.
    private func refresh() {
        spots = [:]
        guard let game, !game.isOver, isPerson(game.turn) else { handOver = false; frameTable(); return }
        handOver = setup.people > 1 && seen != game.turn
        if !handOver {
            let hand = game.hands[game.turn], board = game.board, placed = placements
            for slot in hand.indices where !isPending(slot) {
                let s = FlutterbyGame.spots(for: hand[slot], with: placed, on: board)
                if !s.isEmpty { spots[slot] = s }
            }
        }
        frameTable()
    }

    func tookPhone() {
        withAnimation(.snappy(duration: 0.25)) {
            seen = game?.turn
            refresh()
        }
    }

    // MARK: Computers

    nonisolated private static func playComputer(_ g: inout FlutterbyGame, level: FlutterbyBot.Level) {
        switch FlutterbyBot.choose(in: g, level: level) {
        case .play(let p): g.play(p)
        case .swap(let t): g.swap(t)
        case nil: break
        }
    }

    func runComputers() {
        guard !thinking, let game, !game.isOver, !isPerson(game.turn) else { return }
        thinking = true
        // let a butterfly finish its flight, and the row its glow
        let level = setup.level, wait = fast ? 50 : cheer != nil ? Int(FlutterbyFlight.whole * 1000) + 200 : 1100
        Task {
            async let pause: Void? = try? Task.sleep(for: .milliseconds(wait))
            let after = await Task.detached(priority: .userInitiated) {
                var g = game
                Self.playComputer(&g, level: level)
                return g
            }.value
            _ = await pause
            thinking = false
            // a new game was started meanwhile
            guard self.game == game else { runComputers(); return }
            guard after != game else { return }
            took(after)
        }
    }

    // MARK: The view of the table

    static let smallest: CGFloat = 16
    /// A big table, on an iPad, has bigger tiles.
    private var roomy: Bool { min(tableFrame.width, tableFrame.height) > 600 }
    private var readable: CGFloat { roomy ? 34 : 30 }
    private var biggest: CGFloat { roomy ? 100 : 64 }

    /// Where a cell's middle is, in the table's own frame.
    func spot(_ c: FlutterbyCell) -> CGPoint {
        CGPoint(x: tableFrame.width / 2 + (CGFloat(c.x) - middle.x) * cell, y: tableFrame.height / 2 + (CGFloat(c.y) - middle.y) * cell)
    }

    func cell(at p: CGPoint) -> FlutterbyCell {
        FlutterbyCell(Int(((p.x - tableFrame.width / 2) / cell + middle.x).rounded()), Int(((p.y - tableFrame.height / 2) / cell + middle.y).rounded()))
    }

    private var bounds: CGRect {
        let cells = (game?.table.map(\.cell) ?? []) + pending.map(\.cell)
        guard let f = cells.first else { return CGRect(x: -2, y: -2, width: 4, height: 4) }
        var (x0, x1, y0, y1) = (f.x, f.x, f.y, f.y)
        for c in cells { x0 = min(x0, c.x); x1 = max(x1, c.x); y0 = min(y0, c.y); y1 = max(y1, c.y) }
        // one empty cell all round, to play into
        return CGRect(x: x0 - 1, y: y0 - 1, width: x1 - x0 + 2, height: y1 - y0 + 2)
    }

    private func fitting(_ b: CGRect) -> CGFloat { min(tableFrame.width / (b.width + 1.1), tableFrame.height / (b.height + 1.1)) }

    /// Fits the table to the screen, but never so small the shapes are hard to tell apart: past
    /// that it keeps the newest tiles in view. Leaves the view alone once the player has moved it.
    private func frameTable() {
        guard tableFrame.width > 0, !moved else { return }
        // mid-turn the table holds still, as long as the spaces round the new tiles are in view
        let inView = CGRect(origin: .zero, size: tableFrame.size).insetBy(dx: cell * 0.45, dy: cell * 0.45)
        if !pending.isEmpty, pending.allSatisfy({ $0.cell.neighbors.allSatisfy { inView.contains(spot($0)) } }) { return }
        let b = bounds
        cell = min(biggest * 0.85, max(readable, fitting(b)))
        let newest = pending.isEmpty ? (game?.history.last { $0.kind == .played }?.placed.map(\.cell) ?? []) : pending.map(\.cell)
        let n = CGFloat(max(1, newest.count))
        let at = newest.isEmpty ? CGPoint(x: b.midX, y: b.midY)
            : CGPoint(x: newest.reduce(0) { $0 + CGFloat($1.x) } / n, y: newest.reduce(0) { $0 + CGFloat($1.y) } / n)
        middle = CGPoint(x: within(at.x, b.minX, b.maxX, tableFrame.width), y: within(at.y, b.minY, b.maxY, tableFrame.height))
    }

    /// Moves the table, if it must, so all of a finished row can be seen.
    private func bringIntoView(_ cells: [FlutterbyCell]) {
        let view = CGRect(origin: .zero, size: tableFrame.size).insetBy(dx: cell * 0.5, dy: cell * 0.5)
        guard tableFrame.width > 0, cells.contains(where: { !view.contains(spot($0)) }) else { return }
        let xs = cells.map { CGFloat($0.x) }, ys = cells.map { CGFloat($0.y) }
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        withAnimation(.spring(duration: 0.4)) {
            cell = min(cell, fitting(box))
            middle = CGPoint(x: box.midX, y: box.midY)
        }
    }

    /// The cheer with the time each tile of its rows lights up.
    private func lit(_ c: Cheer) -> Cheer {
        var c = c
        for row in c.rows {
            let path = FlutterbyFlight.path(over: row.map(spot), in: tableFrame.size)
            for cell in row {
                let at = c.start.addingTimeInterval(path.reaches(spot(cell)))
                c.lights[cell] = min(at, c.lights[cell] ?? at)
            }
        }
        return c
    }

    /// As near `v` as shows no more empty space than it must, or the middle if it all fits.
    private func within(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat, _ room: CGFloat) -> CGFloat {
        let half = room / cell / 2 - 0.55
        return low + half >= high - half ? (low + high) / 2 : min(high - half, max(low + half, v))
    }

    /// Some of the table is off the screen.
    var partHidden: Bool {
        let b = bounds.insetBy(dx: -0.4, dy: -0.4)
        let w = tableFrame.width / cell / 2, h = tableFrame.height / cell / 2
        return b.minX < middle.x - w || b.maxX > middle.x + w || b.minY < middle.y - h || b.maxY > middle.y + h
    }

    /// Zooms out if any space the tile can go is off the screen.
    private func showLit() {
        let view = CGRect(origin: .zero, size: tableFrame.size).insetBy(dx: cell * 0.4, dy: cell * 0.4)
        guard litCells.contains(where: { !view.contains(spot($0)) }) else { return }
        widened = true
        showAll()
    }

    func pan(from start: CGPoint, by d: CGSize) {
        moved = true
        let b = bounds
        middle = CGPoint(x: min(b.maxX, max(b.minX, start.x - d.width / cell)), y: min(b.maxY, max(b.minY, start.y - d.height / cell)))
    }

    func zoom(from start: CGFloat, by scale: CGFloat) {
        moved = true
        cell = min(biggest, max(Self.smallest, start * scale))
    }

    func showAll() {
        moved = true
        let b = bounds
        withAnimation(.snappy(duration: 0.3)) {
            cell = min(biggest * 0.85, max(Self.smallest, fitting(b)))
            middle = CGPoint(x: b.midX, y: b.midY)
        }
    }

    /// Back to following the game.
    func follow() {
        moved = false
        withAnimation(.snappy(duration: 0.3)) { frameTable() }
    }
}
