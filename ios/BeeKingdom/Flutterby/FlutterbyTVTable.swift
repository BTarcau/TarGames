import Foundation

// Flutterby on the TV: who's at the table and what each of them may do. The Apple TV runs the game
// and is the only one that knows every tile; a phone is sent the game with the other hands and the
// bag blanked out. Pure Foundation (no network, no UI), so ios/check-flutterby.sh checks it.

struct FlutterbyTVTable: Codable, Equatable, Sendable {
    struct Seat: Codable, Equatable, Sendable {
        /// The phone's own made-up ID, so it gets its seat back if it drops off.
        var id: String
        var name: String
        /// Its phone is connected.
        var here = true
    }

    /// What a phone asks for.
    enum Ask: Codable, Sendable {
        case join(id: String, name: String, code: Int, version: Int)
        case start
        /// `at`: how many turns had been taken, so a turn sent twice counts once.
        case turn(FlutterbyOnlineMatch.Step, at: Int)
        /// Go on without the player whose turn it is, whose phone has gone.
        case goOn
        case leave
        /// The player is moving a tile, for the TV to show. Changes nothing in the game.
        case moving(Moving)
    }

    /// A turn being made: the tile under the finger and the ones already laid, not yet scored.
    struct Moving: Codable, Equatable, Sendable {
        /// How many turns had been taken, so a late one doesn't show on the next turn.
        var at: Int
        /// The tile under the finger, if there is one, and where it is, counted in cells.
        var tile: FlutterbyTile?
        var x = 0.0, y = 0.0
        var laid: [FlutterbyPlacement] = []
        /// It was just let go where it doesn't fit.
        var refused = false
        /// How far the player has zoomed in, 1 being the whole table, and the place in the middle.
        /// Nil when they haven't, and from phones that can't.
        var zoom: Double?
        var midX: Double?, midY: Double?
    }

    /// As far as a player can zoom in.
    static let closest = 4.0

    /// What the TV sends back.
    enum Answer: Codable, Sendable {
        case table(View)
        case no(String)
    }

    /// The table as one phone may see it.
    struct View: Codable, Equatable, Sendable {
        var seat: Int
        var names: [String]
        var here: [Bool]
        /// Who starts the game: whoever joined first, of those connected.
        var host: Int?
        var game: FlutterbyGame?
    }

    /// 2: the phone is a blank pad, and the TV shows the tile being moved.
    static let version = 2
    static let most = FlutterbyGame.most

    let code: Int
    private(set) var seats: [Seat] = []
    private(set) var game: FlutterbyGame?

    init(code: Int = .random(in: 1000...9999)) { self.code = code }

    /// A game is going on.
    var playing: Bool { game.map { !$0.isOver } ?? false }

    var host: Int? { seats.indices.first { seats[$0].here && !(playing && game!.isOut($0)) } }

    var canStart: Bool { !playing && seats.filter(\.here).count >= 2 }

    func view(for id: String) -> View? {
        guard let seat = seat(of: id) else { return nil }
        return View(seat: seat, names: seats.map(\.name), here: seats.map(\.here), host: host, game: game?.seen(by: seat))
    }

    private func seat(of id: String) -> Int? { seats.firstIndex { $0.id == id } }

    // MARK: Coming and going

    /// Seats a phone, or gives it its seat back. Returns why not, if it can't.
    mutating func join(id: String, name: String, code: Int, version: Int) -> String? {
        guard version == Self.version else { return "The TV and your \(version < Self.version ? "device" : "TV app") aren't on the same version. Update TarGames on both." }
        guard code == self.code else { return "That isn't the code on the TV." }
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let s = seat(of: id) {
            seats[s].here = true
            if !playing, !typed.isEmpty { seats[s].name = String(typed.prefix(16)) }
            return nil
        }
        if playing { return "They've already started. You can join the next game." }
        // someone new after a finished game: its scores go by seat, so they go, and so do empty seats
        if game != nil || seats.count >= Self.most { clearEmptySeats() }
        guard seats.count < Self.most else { return "The table is full." }
        seats.append(Seat(id: id, name: typed.isEmpty ? "Player \(seats.count + 1)" : String(typed.prefix(16))))
        return nil
    }

    /// A phone dropped off. Its seat is kept.
    mutating func lost(_ id: String) {
        if let s = seat(of: id) { seats[s].here = false }
    }

    private mutating func clearEmptySeats() {
        game = nil
        seats.removeAll { !$0.here }
    }

    // MARK: Playing

    /// Whether the TV should show this: it's from the player whose turn it is, with their own tiles.
    func shows(_ m: Moving, from id: String) -> Bool {
        guard playing, let game, let me = seat(of: id), game.turn == me, seats[me].here, game.history.count == m.at,
              abs(m.x) < 1000, abs(m.y) < 1000,
              (1...Self.closest).contains(m.zoom ?? 1), abs(m.midX ?? 0) < 1000, abs(m.midY ?? 0) < 1000 else { return false }
        var hand = game.hands[me]
        for t in m.laid.map(\.tile) + (m.tile.map { [$0] } ?? []) {
            guard let i = hand.firstIndex(of: t) else { return false }
            hand.remove(at: i)
        }
        return m.laid.isEmpty || FlutterbyGame.isLegal(m.laid, on: game.board)
    }

    /// Does what a seated phone asks. False, changing nothing, if it may not.
    @discardableResult
    mutating func take(_ ask: Ask, from id: String) -> Bool {
        guard let me = seat(of: id) else { return false }
        var g = SystemRandomNumberGenerator()
        switch ask {
        case .join, .moving: return false
        case .start:
            guard me == host, canStart else { return false }
            clearEmptySeats()
            game = FlutterbyGame(players: seats.count)
            return true
        case .turn(let step, let at):
            guard playing, game!.turn == me, game!.history.count == at else { return false }
            switch step {
            case .play(let placed): return game!.play(placed)
            case .swap(let tiles): return game!.swap(tiles, using: &g)
            case .out: return false
            }
        case .goOn:
            guard playing, me == host, !seats[game!.turn].here else { return false }
            game!.resign(game!.turn, using: &g)
            return true
        case .leave:
            if playing { game!.resign(me, using: &g) }
            if game == nil { seats.remove(at: me) } else { seats[me].here = false }
            return true
        }
    }
}
