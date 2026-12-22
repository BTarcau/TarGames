import SwiftUI

// Glass Points: the game on this phone. Saved as "glass-game" (the game in progress) and
// "glass-setup" (who played last time), so the app comes back to the same game.
//
// Launch arguments for testing:
//   -glass-reset        forget the saved game and setup first
//   -glass-players <n>  with -glass-moves, play with 2 or 3 players instead of 4
//   -glass-moves <n>    start a new 4-player game (you against three computers) and let the
//                       computers play the first n moves, yours included
//   -glass-fast         the computers move without waiting

enum GlassSeat: String, Codable, CaseIterable, Sendable {
    case person, computer
    var name: String { self == .person ? "Person" : "Computer" }
    var icon: String { self == .person ? "person.fill" : "cpu" }
}

struct GlassSetup: Codable, Equatable, Sendable {
    var seats: [GlassSeat] = [.person, .computer, .computer, .computer]
    var level: GlassBot.Level = .hard
    /// Each seat's glass, as an index into GlassColors; no two seats in play share one.
    var colors: [Int] = [0, 1, 2, 3]

    init() {}

    // setups saved before players could choose their glass have no colors: they keep the old ones
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seats = try c.decode([GlassSeat].self, forKey: .seats)
        level = try c.decode(GlassBot.Level.self, forKey: .level)
        colors = try c.decodeIfPresent([Int].self, forKey: .colors) ?? [0, 1, 2, 3]
        fixColors()
    }

    /// Seat i's glass.
    func color(_ i: Int) -> Int {
        colors.indices.contains(i) && GlassColors.tints.indices.contains(colors[i]) ? colors[i] : i % GlassColors.tints.count
    }

    /// Gives every seat a glass of its own: any seat sharing one with an earlier seat (or with a
    /// bad index) takes the first one free.
    mutating func fixColors() {
        while colors.count < 4 { colors.append(0) }
        var used = Set<Int>()
        for i in colors.indices {
            if !GlassColors.tints.indices.contains(colors[i]) || used.contains(colors[i]) {
                colors[i] = GlassColors.tints.indices.first { !used.contains($0) && !colors[(i + 1)...].contains($0) }
                    ?? GlassColors.tints.indices.first { !used.contains($0) }!
            }
            used.insert(colors[i])
        }
    }
}

/// The glass colors players choose from.
enum GlassColors {
    static let tints: [Color] = [
        Color(light: 0x14a06e, dark: 0x2fc98f),  // emerald
        Color(light: 0xd2334a, dark: 0xff5a6e),  // ruby
        Color(light: 0xe09a12, dark: 0xffbe3d),  // amber
        Color(light: 0x2f63d6, dark: 0x5f8dff),  // sapphire
        Color(light: 0x8a4fd6, dark: 0xb388ff),  // amethyst
        Color(light: 0x7f95ad, dark: 0xc3d2e3)   // moonstone
    ]
    static let names = ["Emerald", "Ruby", "Amber", "Sapphire", "Amethyst", "Moonstone"]
}

@MainActor @Observable
final class GlassModel {
    private(set) var setup: GlassSetup
    private(set) var game: GlassGame?
    /// The piece the person whose turn it is is holding, and where it sits on the board.
    private(set) var held: Held?
    private(set) var thinking = false
    /// The last piece placed, to show it for a moment.
    private(set) var lastMove: GlassGame.Played?
    var showingSetup = false
    private var fast = false
    /// The losers' glass breaking at the end of a game, while it plays.
    private(set) var shatter: GlassShatter?
    /// Where the board is on screen, so the breaking glass can fall from it.
    var boardFrame: CGRect = .zero
    private var shatterOnResume = false
    /// The winner's card over the board at the end of a game.
    var winnerShowing = false {
        didSet { if winnerShowing { winnerClosed = false } }
    }
    /// The winner's card was closed to look at the board (so offer it back).
    private(set) var winnerClosed = false

    // Online (see GlassOnline): the Game Center game open on screen, if one is.
    private(set) var online: MatchRecord?
    private(set) var onlineMatch: GlassOnlineMatch?
    /// This phone's move is on its way to Game Center.
    private(set) var sending = false
    var onlineProblem: String?
    /// The New game sheet opens on its Online side.
    var setupOnline = false
    /// The glass this player asks for in online games (they get it if no one has it yet).
    var onlineColor: Int = TGStore.get("glass-online-color") ?? 0 {
        didSet { TGStore.set("glass-online-color", onlineColor) }
    }

    struct Held: Equatable {
        var piece: Int
        var orientation: Int
        var x: Int
        var y: Int
        var move: GlassMove { GlassMove(piece: piece, orientation: orientation, x: x, y: y) }
        var shape: [GlassCell] { GlassPiece.all[piece].orientations[orientation] }
    }

    private struct Saved: Codable {
        var game: GlassGame
        var setup: GlassSetup
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-glass-reset") {
            TGStore.remove("glass-game")
            TGStore.remove("glass-setup")
        }
        fast = args.contains("-glass-fast")
        setup = TGStore.get("glass-setup") ?? GlassSetup()
        if let saved: Saved = TGStore.get("glass-game") {
            setup = saved.setup
            game = saved.game
        }
        if let i = args.firstIndex(of: "-glass-moves"), i + 1 < args.count, let n = Int(args[i + 1]) {
            setup = GlassSetup()
            if let j = args.firstIndex(of: "-glass-players"), j + 1 < args.count, let p = Int(args[j + 1]), (2...4).contains(p) {
                setup.seats = Array(setup.seats.prefix(p))
            }
            var g = GlassGame(players: setup.seats.count)
            for _ in 0..<n where !g.isOver {
                guard let m = GlassBot.choose(in: g, level: .hard) else { break }
                g.play(m)
            }
            game = g
            shatterOnResume = g.isOver
        }
        if game == nil { showingSetup = true }
        // a finished game opened again goes straight to the winner's card
        if game?.isOver == true, !shatterOnResume { winnerShowing = true }
    }

    // MARK: Who's who

    var players: Int { game?.players ?? setup.seats.count }
    func tint(_ p: Int) -> Color {
        if let m = onlineMatch, online != nil { return GlassColors.tints[m.color(p)] }
        return GlassColors.tints[setup.color(p)]
    }

    /// The local player's seat in the online game open on screen.
    var localSeat: Int? { online?.localSeat }

    /// "You" when only one person plays; otherwise each player goes by their glass color.
    /// Online: "You", and the others by their Game Center names.
    func name(_ p: Int) -> String {
        if let r = online {
            if p == r.localSeat { return "You" }
            if r.participants.indices.contains(p), let n = r.participants[p].name, !n.isEmpty { return n }
            return onlineMatch.map { GlassColors.names[$0.color(p)] } ?? "Player \(p + 1)"
        }
        let people = setup.seats.filter { $0 == .person }.count
        if people == 1, setup.seats[p] == .person { return "You" }
        return GlassColors.names[setup.color(p)]
    }

    func isPerson(_ p: Int) -> Bool {
        if let r = online { return p == r.localSeat }
        return setup.seats.indices.contains(p) && setup.seats[p] == .person
    }

    /// The person whose turn it is, if it's a person's turn (online: only this phone's player,
    /// once Game Center has given it the turn).
    var personToMove: Int? {
        guard let game, !game.isOver, isPerson(game.turn) else { return nil }
        if let r = online, !r.isLocalTurn || sending { return nil }
        return game.turn
    }

    /// Online, while someone else has the turn: what this phone is waiting for.
    var waitingFor: String? {
        guard let r = online, let game, !game.isOver, personToMove == nil else { return nil }
        if sending { return "Sending your move…" }
        let p = game.turn
        if r.participants.indices.contains(p), r.participants[p].playerID == nil {
            return "Waiting for a player to join. Game Center is finding one."
        }
        return "\(name(p))'s turn. You'll get a notification when it's yours."
    }

    // MARK: Setting up

    func newGame(_ setup: GlassSetup) {
        leaveOnlineView()
        self.setup = setup
        TGStore.set("glass-setup", setup)
        game = GlassGame(players: setup.seats.count)
        held = nil
        lastMove = nil
        shatter = nil
        winnerShowing = false
        winnerClosed = false
        showingSetup = false
        save()
        runComputers()
    }

    func playAgain() { newGame(setup) }

    func resume() {
        if shatterOnResume { shatterOnResume = false; breakLosers() }
        runComputers()
        let hub = GlassOnline.shared
        hub.onUpdate = { [weak self] r in self?.received(r) }
        Task { await hub.start() }
    }

    // MARK: Online

    /// Opens an online game on the board (this phone's own game is saved and waits).
    func open(_ r: MatchRecord) {
        guard r.localSeat != nil, (try? GlassOnlineMatch.decoded(r.data)) != nil else {
            onlineProblem = "This game needs a newer version of TarGames."
            return
        }
        if online == nil { save() }
        held = nil
        shatter = nil
        winnerShowing = false
        winnerClosed = false
        showingSetup = false
        onlineProblem = nil
        apply(r, opening: true)
    }

    /// Back to the game on this phone, if there is one.
    func backToPhone() {
        leaveOnlineView()
        let saved: Saved? = TGStore.get("glass-game")
        game = saved?.game
        if let saved { setup = saved.setup }
        lastMove = nil
        winnerShowing = game?.isOver == true
        showingSetup = game == nil
        runComputers()
    }

    private func leaveOnlineView() {
        online = nil
        onlineMatch = nil
        held = nil
        shatter = nil
        winnerShowing = false
        winnerClosed = false
    }

    /// A game changed in Game Center: if it's the one on screen, show the new turn.
    private func received(_ r: MatchRecord) {
        guard let open = online, open.id == r.id, !sending else { return }
        apply(r, opening: false)
    }

    /// Shows the match. When this phone holds the turn it first takes out anyone who missed
    /// theirs or left; if that ends the game or the turn isn't this player's, it's sent on.
    private func apply(_ r: MatchRecord, opening: Bool) {
        guard let seat = r.localSeat, var m = try? GlassOnlineMatch.decoded(r.data) else { return }
        let before = opening ? nil : game
        let g: GlassGame?
        var mustSend = false
        if r.isLocalTurn, !r.isOver {
            let left = Set(r.participants.indices.filter { r.participants[$0].status == .left })
            g = m.catchUp(localSeat: seat, left: left)
            if let g { mustSend = g.isOver || g.turn != seat }
        } else {
            g = m.replay()
        }
        guard let g else {
            onlineProblem = "This game's moves don't add up, so it can't go on."
            return
        }
        if r.isLocalTurn, !r.isOver { m.claimColor(seat: seat, preferred: onlineColor) }
        let newMove = (before?.history.count ?? -1) != g.history.count
        // the game, its players and their glass change together, never one without the others
        if opening { game = nil }
        onlineMatch = m
        online = r
        withAnimation(.spring(duration: 0.4)) {
            game = g
            if opening || newMove { lastMove = g.history.last }
        }
        if !opening, before != nil, newMove, !g.isOver, personToMove != nil { GlassHaptics.placed() }
        if mustSend { sendOnline() }
        if g.isOver {
            if opening { winnerShowing = true } else if before?.isOver == false { finishedIfOver() }
        }
    }

    private func sendOnline() {
        guard let r = online, let m = onlineMatch, let g = game else { return }
        sending = true
        let me = r.localSeat.flatMap { r.participants.indices.contains($0) ? r.participants[$0].name : nil } ?? "Your friend"
        Task {
            do {
                let sent = try await GlassOnline.shared.send(m, game: g, in: r, mover: me)
                if online?.id == sent.id { online = sent }
            } catch {
                onlineProblem = "Couldn't send your move: \(error.localizedDescription)"
                if let fresh = try? await GlassOnline.shared.reload(r.id), online?.id == fresh.id {
                    sending = false
                    apply(fresh, opening: true)
                }
            }
            sending = false
        }
    }

    // MARK: The held piece

    /// Pieces the person can still place somewhere, and the ones that fit nowhere now.
    func tray(for p: Int) -> (playable: [Int], stuck: [Int]) {
        guard let game else { return ([], []) }
        let left = GlassPiece.all.indices.filter { game.hands[p][$0] }
        let playable = left.filter { game.canPlace(piece: $0, for: p) }
        return (playable, left.filter { !playable.contains($0) })
    }

    /// Picks up a piece and puts it on the board at a spot where it fits, near the last one
    /// (or the same piece again puts it down).
    func pick(_ piece: Int) {
        guard let game, let me = personToMove else { return }
        if held?.piece == piece { held = nil; return }
        let moves = game.moves(for: me, piece: piece)
        guard !moves.isEmpty else { return }
        let keep = held?.orientation ?? 0
        let target = held.map { centre(of: $0.move.cells) } ?? lastOwnCentre(me, in: game)
        let best = moves.min { a, b in
            let pa = a.orientation == keep ? 0 : 1, pb = b.orientation == keep ? 0 : 1
            if pa != pb { return pa < pb }
            return distance(centre(of: a.cells), target) < distance(centre(of: b.cells), target)
        }!
        held = Held(piece: piece, orientation: best.orientation, x: best.x, y: best.y)
        GlassHaptics.tap()
    }

    func drop() { held = nil }

    /// Turns the held piece a quarter turn clockwise, about its middle.
    func rotate() { reshape { $0.map { GlassCell(-$0.y, $0.x) } } }

    /// Flips the held piece left to right.
    func flip() { reshape { $0.map { GlassCell(-$0.x, $0.y) } } }

    private func reshape(_ change: ([GlassCell]) -> [GlassCell]) {
        guard var h = held else { return }
        let before = h.move.cells
        let shape = GlassPiece.normalized(change(h.shape))
        guard let o = GlassPiece.all[h.piece].orientations.firstIndex(of: shape) else { return }
        let c = centre(of: before)
        h.orientation = o
        let w = shape.map(\.x).max()! + 1, ht = shape.map(\.y).max()! + 1
        h.x = Int((c.x - Double(w - 1) / 2).rounded())
        h.y = Int((c.y - Double(ht - 1) / 2).rounded())
        held = clamped(h)
        GlassHaptics.tap()
    }

    /// Moves the held piece so its top-left corner is at (x, y), kept on the board.
    func moveHeld(x: Int, y: Int) {
        guard var h = held else { return }
        h.x = x
        h.y = y
        let new = clamped(h)
        if new != held { held = new; GlassHaptics.tick() }
    }

    /// Moves the held piece, turned as it is now, so it covers this square, at a spot where it
    /// fits if there is one (the one most nearly centred on the square). With no such spot, it
    /// centres the piece on the square, showing that it doesn't fit there.
    func moveHeld(fitting c: GlassCell) {
        guard let game, let h = held, let me = personToMove else { return }
        let w = h.shape.map(\.x).max()! + 1, ht = h.shape.map(\.y).max()! + 1
        let spots = h.shape.map { s in Held(piece: h.piece, orientation: h.orientation, x: c.x - s.x, y: c.y - s.y) }
            .filter { game.isLegal($0.move, for: me) }
        func off(_ s: Held) -> Double {
            let dx = Double(s.x) + Double(w - 1) / 2 - Double(c.x), dy = Double(s.y) + Double(ht - 1) / 2 - Double(c.y)
            return dx * dx + dy * dy
        }
        if let best = spots.min(by: { off($0) < off($1) }) {
            if best != held { held = best; GlassHaptics.tick() }
        } else {
            moveHeld(centredOn: c)
        }
    }

    /// Moves the held piece so its middle is over this square.
    func moveHeld(centredOn c: GlassCell) {
        guard let h = held else { return }
        let w = h.shape.map(\.x).max()! + 1, ht = h.shape.map(\.y).max()! + 1
        moveHeld(x: c.x - (w - 1) / 2, y: c.y - (ht - 1) / 2)
    }

    private func clamped(_ h: Held) -> Held {
        var h = h
        let w = h.shape.map(\.x).max()! + 1, ht = h.shape.map(\.y).max()! + 1
        let n = game?.size ?? GlassGame.size(for: 4)
        h.x = max(0, min(n - w, h.x))
        h.y = max(0, min(n - ht, h.y))
        return h
    }

    var heldFits: Bool {
        guard let game, let h = held, let me = personToMove else { return false }
        return game.isLegal(h.move, for: me)
    }

    /// Lays the held piece down, if it fits.
    func place() {
        guard var g = game, let h = held, let me = personToMove, g.isLegal(h.move, for: me) else {
            GlassHaptics.no()
            return
        }
        withAnimation(.spring(duration: 0.35)) {
            g.play(h.move)
            game = g
            held = nil
            lastMove = g.history.last
        }
        GlassHaptics.placed()
        if var m = onlineMatch, online != nil {
            m.steps.append(.move(h.move))
            onlineMatch = m
            sendOnline()
        }
        save()
        finishedIfOver()
        runComputers()
    }

    // MARK: Computers

    private func runComputers() {
        guard online == nil, !thinking, let game, !game.isOver, !isPerson(game.turn) else { return }
        thinking = true
        let level = setup.level
        Task {
            try? await Task.sleep(for: .milliseconds(fast ? 50 : 650))
            let snapshot = self.game ?? game
            let move = await Task.detached(priority: .userInitiated) {
                GlassBot.choose(in: snapshot, level: level)
            }.value
            thinking = false
            guard var g = self.game, g == snapshot else { return }
            if let move {
                withAnimation(.spring(duration: 0.4)) {
                    g.play(move)
                    self.game = g
                    lastMove = g.history.last
                }
            } else {
                g.advance()
                self.game = g
            }
            save()
            finishedIfOver()
            runComputers()
        }
    }

    private func finishedIfOver() {
        guard let game, game.isOver else { return }
        let people = (0..<game.players).filter(isPerson)
        if people.count == 1, game.winners.contains(people[0]) {
            TGToasts.shared.confetti()
            TGSound.win.play()
        } else if people.count > 1 {
            TGToasts.shared.confetti()
        }
        breakLosers()
    }

    private func showWinner(after delay: Double, unless shatterID: UUID?) {
        let gameNow = game
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.game == gameNow, self.game?.isOver == true,
                  shatterID == nil || self.shatter?.id == shatterID else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.25)) { self.winnerShowing = true }
        }
    }

    func closeWinner() {
        withAnimation(.easeOut(duration: 0.2)) { winnerShowing = false }
        winnerClosed = true
    }

    // MARK: The losers' glass breaks

    /// Everyone who didn't win sees their glass crack and fall off the board, piece by piece,
    /// with the sound of real glass breaking. The winners' glass stays.
    private func breakLosers() {
        guard let game, game.isOver else { return }
        let winners = Set(game.winners)
        let losers = (0..<game.players).filter { !winners.contains($0) }
        guard !losers.isEmpty else { showWinner(after: 0.8, unless: nil); return }
        let s = GlassShatter.make(game: game, losers: losers, tint: tint, size: game.size)
        shatter = s
        // the winner's card comes up once the last shards are falling away
        showWinner(after: s.duration - 0.7, unless: s.id)
        // first the glass explodes, then its fragments tinkle as they fall: one as each piece
        // breaks (never two on top of each other), and a few more, fading, as the last land
        let times = s.breakTimes
        guard let first = times.first, let lastBreak = times.last else { return }
        var cues: [(at: Double, burst: Bool, volume: Double)] = [(first, true, 1)]
        var last = first
        for t in times.dropFirst() where t - last >= 0.09 {
            last = t
            cues.append((t + 0.05, false, Double.random(in: 0.35...0.7)))
        }
        var t = lastBreak + 0.25
        while t < lastBreak + 1.6 {
            let fade = 1 - (t - lastBreak) / 1.6
            cues.append((t, false, 0.5 * fade * Double.random(in: 0.6...1)))
            t += Double.random(in: 0.08...0.22)
        }
        for cue in cues {
            DispatchQueue.main.asyncAfter(deadline: .now() + cue.at) { [weak self] in
                guard self?.shatter?.id == s.id else { return }
                if cue.burst {
                    GlassSound.burst()
                    GlassHaptics.placed()
                } else {
                    GlassSound.tinkle(volume: cue.volume)
                    if cue.volume > 0.3 { GlassHaptics.crack() }
                }
            }
        }
    }

    // MARK: Saving

    func save() {
        guard online == nil else { return }
        guard let game else { TGStore.remove("glass-game"); return }
        TGStore.set("glass-game", Saved(game: game, setup: setup))
    }

    // MARK: Helpers

    private func centre(of cells: [GlassCell]) -> (x: Double, y: Double) {
        let n = Double(max(1, cells.count))
        return (Double(cells.map(\.x).reduce(0, +)) / n, Double(cells.map(\.y).reduce(0, +)) / n)
    }

    private func distance(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
    }

    /// The middle of the player's last piece, or their home corner before they've played.
    private func lastOwnCentre(_ p: Int, in game: GlassGame) -> (x: Double, y: Double) {
        if let last = game.history.last(where: { $0.player == p }) { return centre(of: last.move.cells) }
        let c = game.corner(of: p)
        return (Double(c.x), Double(c.y))
    }
}

/// Light taps for picking up, nudging and placing pieces.
@MainActor
enum GlassHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let select = UISelectionFeedbackGenerator()
    private static let note = UINotificationFeedbackGenerator()
    static func tap() { light.impactOccurred() }
    static func tick() { select.selectionChanged() }
    static func placed() { rigid.impactOccurred(intensity: 0.8) }
    static func no() { note.notificationOccurred(.warning) }
    static func crack() { rigid.impactOccurred(intensity: 0.5) }
}
