import Foundation

// Glass Points online: what's saved in a Game Center turn-based match. Every phone replays the
// steps with the same rules, so the game is always the same everywhere and a bad move can't get
// in. Pure Foundation (no UI), so ios/check-glass.sh checks it with the engine.

struct GlassOnlineMatch: Codable, Equatable, Sendable {
    /// What a step can be: a piece laid by the player whose turn it was, or a player taken out
    /// because they left the game or let their turn run out.
    enum Step: Codable, Equatable, Sendable {
        case move(GlassMove)
        case out(Int)
    }

    /// Match data starts with this, so Bee Kingdom (whose matches are in the same Game Center
    /// list) can tell Glass Points games apart and leave them alone.
    static let magic = Data("GLASSPOINTS\n".utf8)
    static let currentVersion = 1
    /// How long a player has for their turn before they're out of the game.
    static let turnLimit: TimeInterval = 48 * 60 * 60

    var version = GlassOnlineMatch.currentVersion
    var players: Int
    /// Each seat's glass (index into GlassColors), nil until that player takes their first turn.
    var colors: [Int?]
    var steps: [Step] = []

    init(players: Int) {
        self.players = players
        colors = Array(repeating: nil, count: players)
    }

    /// Glass Points' own data goes straight on to its JSON; Flutterby's starts with the same mark
    /// and then its own name (see FlutterbyOnlineMatch).
    static func isGlass(_ data: Data) -> Bool { data.starts(with: magic + Data("{".utf8)) }

    /// Bee Kingdom's matches have no mark; every other game's start with this one.
    static func isBeeKingdom(_ data: Data) -> Bool { !data.starts(with: magic) }

    func encoded() -> Data {
        Self.magic + ((try? JSONEncoder().encode(self)) ?? Data())
    }

    enum ReadError: Error { case notGlass, newerVersion, bad }

    static func decoded(_ data: Data) throws -> GlassOnlineMatch {
        guard isGlass(data) else { throw ReadError.notGlass }
        let json = data.dropFirst(magic.count)
        if let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
           let v = object["version"] as? Int, v > currentVersion { throw ReadError.newerVersion }
        guard let m = try? JSONDecoder().decode(GlassOnlineMatch.self, from: json),
              (2...4).contains(m.players), m.colors.count == m.players else { throw ReadError.bad }
        return m
    }

    /// The game after every step, or nil if a step breaks the rules (a damaged or forged match).
    func replay() -> GlassGame? {
        var game = GlassGame(players: players)
        for step in steps {
            switch step {
            case .move(let m): guard game.play(m) else { return nil }
            case .out(let p):
                guard (0..<players).contains(p) else { return nil }
                game.resign(p)
            }
        }
        return game
    }

    // MARK: Colours

    /// Seat p's glass: the one they chose, or for a player who hasn't played yet, the first
    /// glass no one has (so everyone always shows in a colour of their own).
    func color(_ p: Int) -> Int {
        guard colors.indices.contains(p) else { return p % 6 }
        if let c = colors[p] { return c }
        var used = Set(colors.compactMap { $0 })
        for q in 0..<players where colors[q] == nil {
            let c = (0..<6).first { !used.contains($0) } ?? q
            if q == p { return c }
            used.insert(c)
        }
        return p
    }

    /// The local player's first turn: they take the glass they like if it's free, else the
    /// first free one.
    mutating func claimColor(seat: Int, preferred: Int) {
        guard colors.indices.contains(seat), colors[seat] == nil else { return }
        let used = Set(colors.compactMap { $0 })
        colors[seat] = used.contains(preferred) ? (0..<6).first { !used.contains($0) } ?? seat : preferred
    }

    // MARK: Turns

    /// Game Center gave this phone the turn. Takes out the players who missed theirs (Game Center
    /// passes a turn that times out to the next player in line) and those who left the match, so
    /// the game is in step with who holds the turn. Returns the game now.
    mutating func catchUp(localSeat: Int, left: Set<Int>) -> GlassGame? {
        guard var game = replay() else { return nil }
        for p in left.sorted() where !game.out[p] {
            steps.append(.out(p))
            game.resign(p)
        }
        if !game.isOver, game.turn != localSeat {
            // everyone from the player who should have moved up to this one had the turn and let it go
            var s = game.turn
            while s != localSeat {
                if !game.out[s] {
                    steps.append(.out(s))
                    game.resign(s)
                }
                s = (s + 1) % players
            }
        }
        return game
    }
}
