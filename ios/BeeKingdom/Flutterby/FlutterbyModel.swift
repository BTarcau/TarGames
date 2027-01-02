import SwiftUI

// Flutterby: the game on this phone. Saved as "flutterby-game" (the game in progress) and
// "flutterby-setup" (who played last time), so the app comes back to the same game.
//
// Launch arguments for testing:
//   -flutterby-reset         forget the saved game and setup first
//   -flutterby-moves <n>     start a new game and let the computers play the first n turns
//   -flutterby-players <n>   with -flutterby-moves, 2 to 6 players (2 if not given)
//   -flutterby-people <n>    with -flutterby-moves, how many of them are people (1 if not given)
//   -flutterby-stage         a line of five on the table and its sixth tile in your hand
//   -flutterby-stage-down    the same, with the line running down the table
//   -flutterby-fast          the computers play without waiting

struct FlutterbySetup: Codable, Equatable, Sendable {
    struct Seat: Codable, Equatable, Sendable {
        var person: Bool
        var name = ""
    }
    /// Every seat is kept, so names come back when a player is added again.
    var seats: [Seat] = (0..<FlutterbyGame.most).map { Seat(person: $0 == 0) }
    var count = 2
    var level: FlutterbyBot.Level = .hard

    static let computers = ["Bumble", "Mason", "Carder", "Digger", "Orchid", "Cutter"]

    var people: Int { seats.prefix(count).filter(\.person).count }

    func name(_ p: Int) -> String {
        guard seats.indices.contains(p) else { return "Player \(p + 1)" }
        if !seats[p].person { return Self.computers[p] }
        if people == 1 { return "You" }
        let typed = seats[p].name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? "Player \(p + 1)" : String(typed.prefix(16))
    }
}

extension FlutterbySetup {
    /// One saved when four was the most gets the seats it lacks.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seats = try c.decode([Seat].self, forKey: .seats)
        while seats.count < FlutterbyGame.most { seats.append(Seat(person: false)) }
        count = try c.decode(Int.self, forKey: .count)
        level = try c.decode(FlutterbyBot.Level.self, forKey: .level)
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

    // Online (see FlutterbyOnline): the Game Center game open on screen, if one is.
    private(set) var online: MatchRecord?
    private var onlineMatch: FlutterbyOnlineMatch?
    /// This phone's turn is on its way to Game Center.
    private(set) var sending = false
    var onlineProblem: String?
    /// The New game sheet opens on its Online side.
    var setupOnline = false

    // On the Apple TV (see FlutterbySeat): the table there, while its game is on this screen. The
    // TV runs the game; this is one player's tiles, and the table to lay them on.
    private(set) var tv: FlutterbyTVTable.View?
    /// The New game sheet opens on its TV side.
    var setupTV = false
    private var seat: FlutterbySeat { .shared }

    private var thinking = false
    private var fast = false

    /// How far the player has zoomed the TV in from the pad, and the turn they did it on: it goes
    /// back to the whole table when the turn is over.
    private(set) var padZoom: CGFloat = 1
    private var padTurn = 0
    /// Where a tap on the pad put a tile that doesn't fit, so the TV can show it there.
    private var missed: (slot: Int, at: CGPoint)?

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
            setup.count = min(FlutterbyGame.most, max(2, number("-flutterby-players") ?? 2))
            let people = min(setup.count, max(1, number("-flutterby-people") ?? 1))
            for p in setup.seats.indices { setup.seats[p].person = p < people }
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

    /// Online: "You", and the others by their Game Center names.
    func name(_ p: Int) -> String {
        if let tv { return p == tv.seat ? "You" : tv.names.indices.contains(p) ? tv.names[p] : "Player \(p + 1)" }
        guard let r = online else { return setup.name(p) }
        if p == r.localSeat { return "You" }
        if r.participants.indices.contains(p), let n = r.participants[p].name, !n.isEmpty { return n }
        return "Player \(p + 1)"
    }
    func tint(_ p: Int) -> Color { FlutterbyColors.players[p % FlutterbyColors.players.count] }
    func isPerson(_ p: Int) -> Bool {
        if let tv { return p == tv.seat }
        if let r = online { return p == r.localSeat }
        return setup.seats.indices.contains(p) && setup.seats[p].person
    }

    /// The person whose turn it is, once they have the phone.
    var personToMove: Int? {
        guard let game, !game.isOver, isPerson(game.turn), !handOver else { return nil }
        if let r = online, !r.isLocalTurn || sending { return nil }
        if tv != nil, sending || !seat.connected { return nil }
        return game.turn
    }

    /// Whose tiles show: the one person here sees theirs all the time; people sharing the phone
    /// only see them on their own turn.
    var holder: Int? {
        if let tv { return tv.seat }
        if let r = online { return r.localSeat }
        if let me = personToMove { return me }
        return setup.people == 1 ? (0..<setup.count).first(where: isPerson) : nil
    }

    /// Against computers the table shows where a tile can go. Between people, online or sharing
    /// the phone, finding the spaces is part of the game, so nothing gives them away.
    var hints: Bool { online == nil && tv == nil && setup.people <= 1 }

    /// The seat this phone plays from, online or on the TV.
    var localSeat: Int? { tv?.seat ?? online?.localSeat }

    /// Online or on the TV, while someone else has the turn: what this phone is waiting for.
    var waitingFor: String? {
        if let tv, let game, !game.isOver, personToMove == nil {
            if !seat.connected { return seat.problem ?? "Looking for the TV…" }
            if sending { return "Sending your turn…" }
            return awayPlayer == nil ? "\(name(game.turn))'s turn" : "\(tv.names[game.turn]) isn't connected."
        }
        guard let r = online, let game, !game.isOver, personToMove == nil else { return nil }
        if sending { return "Sending your turn…" }
        let p = game.turn
        if p == r.localSeat { return "You ran out of time, so the turn went on." }
        if r.participants.indices.contains(p), r.participants[p].playerID == nil { return "Waiting for a player to join." }
        return "\(name(p))'s turn. You'll be notified."
    }

    /// The tiles to mark as new, and who played each: the last turn's, or online, everything since your own.
    var newest: [FlutterbyCell: Int] {
        guard let game else { return [:] }
        func cells(_ events: some Sequence<FlutterbyGame.Event>) -> [FlutterbyCell: Int] {
            Dictionary(events.flatMap { e in e.placed.map { ($0.cell, e.player) } }, uniquingKeysWith: { $1 })
        }
        if let me = localSeat {
            let since = game.history.lastIndex { $0.player == me && $0.kind != .skipped }.map { $0 + 1 } ?? 0
            let new = cells(game.history[since...])
            if !new.isEmpty { return new }
        }
        return cells(game.history.last { $0.kind == .played }.map { [$0] } ?? [])
    }

    // MARK: New game

    func newGame(_ new: FlutterbySetup) {
        seat.leave()
        leaveOnlineView()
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
        guard online == nil, tv == nil, let game else { return }
        TGStore.set("flutterby-game", Saved(game: game, setup: setup))
    }

    // MARK: Online

    /// The screen is up: play on, and follow this player's online games.
    func resume() {
        runComputers()
        seat.onChange = { [weak self] v in self?.atTV(v) }
        if let v = seat.view, v.game != nil { atTV(v) }
        let hub = FlutterbyOnline.shared
        hub.onUpdate = { [weak self] r in self?.received(r) }
        openWanted()
        Task { await hub.start(); await hub.refresh() }
    }

    /// The game whose notification was tapped.
    func openWanted() {
        // at the TV, it waits until this player gets up from that table, and while a turn is being
        // sent, until that's done
        guard tv == nil, !sending, let r = FlutterbyOnline.shared.wanted else { return }
        FlutterbyOnline.shared.wanted = nil
        open(r)
    }

    /// Opens an online game on the table (this phone's own game is saved and waits).
    func open(_ r: MatchRecord) {
        guard r.localSeat != nil, (try? FlutterbyOnlineMatch.decoded(r.data)) != nil else {
            onlineProblem = "This game needs a newer version of TarGames."
            showingSetup = false
            return
        }
        // the move on its way belongs to the game on screen
        guard !sending else { return }
        seat.leave()
        if online == nil { save() }
        leaveOnlineView()
        showingSetup = false
        show(r, opening: true)
    }

    /// Opens the New game sheet on its Online side, or on this phone's.
    func openSetup(online: Bool) {
        setupOnline = online
        setupTV = false
        showingSetup = true
    }

    /// Whether this phone has a game of its own to go back to.
    var hasPhoneGame: Bool { online != nil && (TGStore.get("flutterby-game") as Saved?) != nil }

    /// Back to the game on this phone, or to the start screen.
    func backToPhone() {
        leaveOnlineView()
        let saved: Saved? = TGStore.get("flutterby-game")
        game = saved?.game
        if let saved { setup = saved.setup }
        showingSetup = false
        refresh()
        runComputers()
    }

    private func leaveOnlineView() {
        tv = nil
        online = nil
        onlineMatch = nil
        onlineProblem = nil
        seen = nil
        cheer = nil
        moved = false
        widened = false
        padZoom = 1
        putDown()
    }

    // MARK: On the TV

    /// The TV sent the table, or with nil, this phone is no longer at it.
    private func atTV(_ v: FlutterbyTVTable.View?) {
        if tv != nil || v?.game != nil { sending = false }
        // the TV may have lost track of the tile while the line was down
        told = nil
        defer { tellTV() }
        guard let v, let g = v.game else {
            // back to the players, waiting for the host to start the next game
            guard tv != nil else { return }
            backToPhone()
            setupTV = true
            if game != nil { showingSetup = true }
            return
        }
        if tv == nil {
            if online == nil { save() }
            leaveOnlineView()
            showingSetup = false
            tv = v
            game = g
            refresh()
        } else if let now = game, g.history.count < now.history.count || g.players != now.players || (now.isOver && !g.isOver) {
            // the next game
            leaveOnlineView()
            tv = v
            game = g
            refresh()
        } else {
            tv = v
            if g != game {
                took(g)
                if personToMove != nil { GlassHaptics.placed() }
            } else { refresh() }
        }
    }

    var isHost: Bool { tv.map { $0.host == $0.seat } ?? false }

    /// On the TV, the player everyone is waiting for, if their phone has gone.
    var awayPlayer: Int? {
        guard let tv, let game, !game.isOver, game.turn != tv.seat, tv.here.indices.contains(game.turn), !tv.here[game.turn] else { return nil }
        return game.turn
    }

    // Between the TV and this phone: the table is only on the TV, and the phone is a blank pad. The
    // pad works as if the whole table lay on it unseen, so a finger's width is about a tile's.

    /// Where the tile under the finger is, counted in cells, while it's on the pad. It stops one
    /// space outside the tiles, where the TV's picture ends too.
    private var hover: CGPoint? {
        guard tv != nil, let d = drag, tableFrame.contains(d.at) else { return nil }
        return onTable(CGPoint(x: d.at.x - tableFrame.minX, y: d.at.y - tableFrame.minY))
    }

    /// The place on the table, counted in cells, that a point on the pad stands for.
    private func onTable(_ p: CGPoint) -> CGPoint {
        inBounds(CGPoint(x: (p.x - tableFrame.width / 2) / cell + middle.x, y: (p.y - tableFrame.height / 2) / cell + middle.y))
    }
    private func inBounds(_ p: CGPoint) -> CGPoint {
        let b = bounds
        return CGPoint(x: min(b.maxX, max(b.minX, p.x)), y: min(b.maxY, max(b.minY, p.y)))
    }

    /// The tile is on the pad, so it's the TV that shows it.
    var onPad: Bool { hover != nil }

    /// What the TV should show of this player's turn.
    var moving: FlutterbyTVTable.Moving? {
        guard tv != nil, let me = personToMove, let game else { return nil }
        let miss = refused && drag == nil && missed?.slot == selected ? missed : nil
        let at = hover ?? miss?.at, slot = drag?.slot ?? miss?.slot
        let near = padZoom > 1
        return FlutterbyTVTable.Moving(at: game.history.count, tile: at == nil ? nil : slot.map { game.hands[me][$0] },
                                       x: Double(at?.x ?? 0), y: Double(at?.y ?? 0), laid: placements, refused: refused,
                                       zoom: near ? Double(padZoom) : nil, midX: near ? Double(middle.x) : nil, midY: near ? Double(middle.y) : nil)
    }
    private var told: FlutterbyTVTable.Moving?
    private var telling = false

    /// Tells the TV, at most about 30 times a second; the last one always gets there.
    func tellTV() {
        guard !telling, let m = moving, m != told else { return }
        told = m
        telling = true
        seat.send(.moving(m))
        Task {
            try? await Task.sleep(for: .milliseconds(33))
            telling = false
            tellTV()
        }
    }

    /// A finger on the pad moves the tile that's picked up.
    func padDragged(to point: CGPoint) {
        guard let slot = drag?.slot ?? selected else { return }
        dragged(slot, to: point)
    }
    func padDropped() { if let d = drag { dropped(d.slot) } }
    func padCancelled() { if let d = drag { dragCancelled(d.slot) } }

    /// A tap on the pad: lays the tile that's picked up there, or takes back one laid this turn.
    func padTapped(at point: CGPoint) {
        guard personToMove != nil, swapping == nil else { return }
        let at = onTable(point), c = FlutterbyCell(Int(at.x.rounded()), Int(at.y.rounded()))
        if let slot = selected, !bare, spots[slot]?.contains(c) != true {
            missed = (slot, at)
            doesNotFit()
        } else { tap(cell: c) }
    }

    /// A second finger came down: the tile the first one was moving stays picked up.
    func padPinched() {
        if let d = drag { drag = nil; selected = d.slot }
    }

    /// Zooms the TV, keeping the place between the fingers (`point`, on the pad) where it is.
    func padZoomed(from start: (zoom: CGFloat, middle: CGPoint), by scale: CGFloat, at point: CGPoint) {
        guard personToMove != nil, let game else { return }
        let whole = cell / padZoom
        let zoom = min(FlutterbyTVTable.closest, max(1, start.zoom * scale))
        padZoom = zoom < 1.03 ? 1 : zoom
        padTurn = game.history.count
        guard padZoom > 1 else { frameTable(); return }
        cell = whole * padZoom
        let off = CGPoint(x: point.x - tableFrame.width / 2, y: point.y - tableFrame.height / 2)
        let before = whole * start.zoom
        middle = inBounds(CGPoint(x: start.middle.x + off.x / before - off.x / cell, y: start.middle.y + off.y / before - off.y / cell))
    }

    /// Zoomed in with no tile picked up, one finger moves the TV's view.
    var padPans: Bool { padZoom > 1 && drag == nil && selected == nil && personToMove != nil }
    func padPanned(from start: CGPoint, by d: CGSize) {
        middle = inBounds(CGPoint(x: start.x - d.width / cell, y: start.y - d.height / cell))
    }

    func goOnWithout() { seat.send(.goOn) }
    func startAgain() { seat.send(.start) }

    func leaveTV() {
        seat.leave()
        backToPhone()
        openWanted()
    }

    /// A game changed in Game Center: if it's the one on screen, show the new turn.
    private func received(_ r: MatchRecord) {
        guard let open = online, open.id == r.id, !sending else { return }
        show(r, opening: false)
    }

    /// Shows the match. When this phone holds the turn it first takes out anyone who missed theirs
    /// or left; if that ends the game or the turn isn't this player's, it's sent on (`sendOn` false:
    /// not now, because sending just failed; the next refresh tries again).
    private func show(_ r: MatchRecord, opening: Bool, sendOn: Bool = true) {
        guard let seat = r.localSeat, var m = try? FlutterbyOnlineMatch.decoded(r.data) else { return }
        let g: FlutterbyGame?
        var mustSend = false
        if r.isLocalTurn, !r.isOver {
            g = m.catchUp(localSeat: seat, left: FlutterbyOnline.left(r))
            if let g { mustSend = g.isOver || g.turn != seat }
        } else {
            g = m.replay()
        }
        guard let g else {
            onlineProblem = "This game's moves don't add up, so it can't go on."
            return
        }
        online = r
        onlineMatch = m
        if opening {
            game = g
            refresh()
        } else if g != game {
            took(g)
            if personToMove != nil { GlassHaptics.placed() }
        } else {
            refresh()
        }
        if mustSend, sendOn { send() }
    }

    private func send() {
        guard let r = online, let m = onlineMatch, let g = game else { return }
        sending = true
        let me = r.localSeat.flatMap { r.participants.indices.contains($0) ? r.participants[$0].name : nil } ?? "Your friend"
        Task {
            do {
                let sent = try await FlutterbyOnline.shared.send(m, game: g, in: r, mover: me)
                sending = false
                if online?.id == sent.id { online = sent }
                openWanted()
            } catch {
                let fresh = try? await FlutterbyOnline.shared.reload(r.id)
                sending = false
                guard online?.id == r.id else { openWanted(); return }
                onlineProblem = "Couldn't send your turn: \(error.localizedDescription)"
                // back to how the game stands in Game Center; with no answer, to before the turn
                putDown()
                show(fresh ?? r, opening: true, sendOn: false)
                openWanted()
            }
        }
    }

    // MARK: Your turn

    var placements: [FlutterbyPlacement] {
        guard let hand = (tv != nil ? holder : personToMove).flatMap({ game?.hands[$0] }) else { return [] }
        return pending.map { FlutterbyPlacement(tile: hand[$0.slot], cell: $0.cell) }
    }

    /// What the tiles laid so far would score.
    var pendingScore: FlutterbyScore? {
        guard let game, !pending.isEmpty else { return nil }
        return FlutterbyGame.score(placements, on: game.board)
    }

    func isPending(_ slot: Int) -> Bool { pending.contains { $0.slot == slot } }

    /// The cells to light up: where the tile in hand, or under the finger, can go.
    var litCells: Set<FlutterbyCell> { !hints ? [] : (drag?.slot ?? selected).flatMap { spots[$0] } ?? [] }

    /// Without hints, every empty space by a tile, for VoiceOver to choose from.
    var openCells: Set<FlutterbyCell> {
        guard !hints, selected != nil, let game else { return [] }
        var board = game.board
        for p in placements { board[p.cell] = p.tile }
        return FlutterbyGame.openCells(on: board)
    }

    /// An empty cell, told by the tiles around it, for VoiceOver.
    func beside(_ c: FlutterbyCell) -> String {
        var board = game?.board ?? [:]
        for p in placements { board[p.cell] = p.tile }
        let around = [("right of", c.moved(-1, 0)), ("left of", c.moved(1, 0)), ("under", c.moved(0, -1)), ("above", c.moved(0, 1))]
            .compactMap { side, at in board[at].map { "\(side) the \($0.name)" } }
        return around.isEmpty ? "Middle of the table" : "Space " + around.joined(separator: ", ")
    }

    /// Whether a tile in hand can be picked up. Without hints any can, even one that fits nowhere.
    func canPick(_ slot: Int) -> Bool { personToMove != nil && !isPending(slot) && (!hints || spots[slot] != nil) }

    /// A six is finished and there are tiles that can still go beside it.
    var canGoOn: Bool { hints && !spots.isEmpty && (pendingScore?.flutterbys ?? 0) > 0 }

    var nothingFits: Bool { hints && personToMove != nil && pending.isEmpty && spots.isEmpty }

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
        if tv != nil, personToMove != nil, isPending(slot) { takeBack(slot); return }
        guard canPick(slot) else { return }
        selected = selected == slot ? nil : slot
        showLit()
        GlassHaptics.tap()
    }

    /// A tap on the table: lay the tile in hand, or take back one laid this turn.
    func tap(cell c: FlutterbyCell) {
        if let slot = selected, bare { lay(slot, at: FlutterbyCell(0, 0)) }
        else if let slot = selected, spots[slot]?.contains(c) == true { lay(slot, at: c) }
        else if let p = pending.first(where: { $0.cell == c }) { takeBack(p.slot) }
        else if selected != nil, !hints, isEmpty(c) { doesNotFit() }
    }

    private func isEmpty(_ c: FlutterbyCell) -> Bool {
        !pending.contains { $0.cell == c } && game?.table.contains { $0.cell == c } == false
    }

    /// "It doesn't fit there", for a moment.
    private(set) var refused = false
    private var refusals = 0

    /// The first tile of all can go down anywhere: that spot becomes the middle of the table.
    private var bare: Bool { pending.isEmpty && game?.table.isEmpty == true }

    private func doesNotFit() {
        GlassHaptics.no()
        refusals += 1
        let this = refusals
        withAnimation(.snappy(duration: 0.15)) { refused = true }
        AccessibilityNotification.Announcement("It doesn't fit there").post()
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if refusals == this { withAnimation(.easeOut(duration: 0.25)) { refused = false } }
        }
    }

    private func lay(_ slot: Int, at c: FlutterbyCell) {
        withAnimation(.snappy(duration: 0.2)) {
            pending.append((slot: slot, cell: c))
            refused = false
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
        guard swapping == nil, canPick(slot), drag == nil || drag?.slot == slot else { return }
        if drag == nil { selected = nil; GlassHaptics.tap() }
        let before = dropCell
        let began = drag == nil
        // (on the TV nothing hides the tile, so it's right at the finger)
        drag = (slot: slot, at: CGPoint(x: point.x, y: point.y - (tv == nil ? Self.lift : 0)))
        if began { showLit() }
        if hints || tv != nil, let now = dropCell, now != before { GlassHaptics.tick() }
    }

    /// The drag was cut short (a call came in, say): the tile goes back in the hand.
    func dragCancelled(_ slot: Int) { if drag?.slot == slot { drag = nil } }

    func dropped(_ slot: Int) {
        guard let d = drag, d.slot == slot else { return }
        let target = dropCell, pad = onPad
        drag = nil
        if let target, spots[d.slot]?.contains(target) == true { lay(d.slot, at: target) }
        else if target != nil || pad {
            doesNotFit()
            // still picked up, so a finger on the pad can try again
            if pad { selected = d.slot }
        }
    }

    /// The cell the dragged tile would land on: the nearest lit one within about a cell, or
    /// without hints, just the empty one it's over.
    var dropCell: FlutterbyCell? {
        guard let d = drag, tableFrame.contains(d.at) else { return nil }
        if let h = hover {
            let c = bare ? FlutterbyCell(0, 0) : FlutterbyCell(Int(h.x.rounded()), Int(h.y.rounded()))
            return isEmpty(c) ? c : nil
        }
        let p = CGPoint(x: d.at.x - tableFrame.minX, y: d.at.y - tableFrame.minY)
        if !hints { let c = bare ? FlutterbyCell(0, 0) : self.cell(at: p); return isEmpty(c) ? c : nil }
        func off(_ c: FlutterbyCell) -> CGFloat { let q = spot(c); return hypot(q.x - p.x, q.y - p.y) }
        guard let best = (spots[d.slot] ?? []).min(by: { off($0) < off($1) }), off(best) < max(36, cell * 1.1) else { return nil }
        return best
    }

    // MARK: Ending the turn

    func play() {
        guard personToMove != nil, !pending.isEmpty else { return }
        if !take(.play(placements)) { GlassHaptics.no() }
    }

    /// Takes this player's turn, here or in the online game, which is then sent on.
    private func take(_ step: FlutterbyOnlineMatch.Step) -> Bool {
        guard var g = game else { return false }
        if tv != nil {
            // the TV deals the new tiles, so this phone waits to hear how the game stands
            sending = true
            swapping = nil
            seat.send(.turn(step, at: g.history.count))
            return true
        }
        if online != nil {
            guard var m = onlineMatch, m.take(step, in: &g) else { return false }
            onlineMatch = m
            took(g)
            send()
            return true
        }
        switch step {
        case .play(let placed): guard g.play(placed) else { return false }
        case .swap(let tiles): guard g.swap(tiles) else { return false }
        case .out: return false
        }
        took(g)
        return true
    }

    func startSwap() { swapping = []; selected = nil; GlassHaptics.tap() }
    func cancelSwap() { swapping = nil }

    /// The bag has enough left to swap the whole hand.
    var canSwapAll: Bool {
        guard let game, let me = personToMove else { return false }
        return game.hands[me].count <= game.bag.count
    }

    /// Swaps every tile in the hand, which is the whole turn.
    func swapAll() {
        guard let game, let me = personToMove, canSwapAll else { return }
        _ = take(.swap(game.hands[me]))
    }

    func swap() {
        guard let game, let me = personToMove, let marked = swapping, !marked.isEmpty else { return }
        _ = take(.swap(marked.map { game.hands[me][$0] }))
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
        // online, several turns can arrive at once: a flutterby is the one to show
        let new = g.history.dropFirst(from)
        // (the TV shows its own, and makes the sounds)
        if tv == nil, let e = new.last(where: { $0.flutterbys > 0 }) ?? new.first {
            if e.flutterbys > 0 {
                Sound.flutter.play()
                let rows = FlutterbyGame.sixes(made: e.placed, on: g.board)
                bringIntoView(rows.flatMap { $0 })
                let flight = lit(Cheer(event: e, rows: rows))
                withAnimation(.spring(duration: 0.4, bounce: 0.3)) { cheer = flight }
                Task {
                    try? await Task.sleep(for: .seconds(FlutterbyFlight.whole))
                    if cheer == flight { withAnimation(.easeOut(duration: 0.3)) { cheer = nil } }
                }
            } else if !isPerson(e.player), e.kind == .played { Sound.step.play(volume: 0.7) }
        }
        if g.isOver, g.winners.contains(where: isPerson) {
            TGToasts.shared.confetti()
            if tv == nil { Sound.win.play() }
        }
        runComputers()
    }

    /// Works out again where each tile can go, and whose phone it should be.
    private func refresh() {
        spots = [:]
        guard let game, !game.isOver, isPerson(game.turn) else { handOver = false; frameTable(); return }
        handOver = online == nil && tv == nil && setup.people > 1 && seen != game.turn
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
        guard online == nil, tv == nil, !thinking, let game, !game.isOver, !isPerson(game.turn) else { return }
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
        if tv != nil {
            // the pad holds the whole table, and keeps still under a moving finger
            guard tableFrame.width > 0, drag == nil else { return }
            let b = bounds
            if personToMove == nil || padTurn != game?.history.count { padZoom = 1 }
            cell = min(biggest * 0.85, fitting(b)) * padZoom
            middle = padZoom > 1 ? inBounds(middle) : CGPoint(x: b.midX, y: b.midY)
            return
        }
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
