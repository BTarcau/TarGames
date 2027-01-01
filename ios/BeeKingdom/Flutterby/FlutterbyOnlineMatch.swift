import Foundation

// Flutterby online: what's saved in a Game Center turn-based match. It holds the number the tiles
// were shuffled from and every step since. Each phone deals and replays them with the same rules,
// so the game is the same everywhere and a bad move can't get in. Pure Foundation (no UI), so
// ios/check-flutterby.sh checks it with the engine.

struct FlutterbyOnlineMatch: Codable, Equatable, Sendable {
    enum Step: Codable, Equatable, Sendable {
        case play([FlutterbyPlacement])
        case swap([FlutterbyTile])
        /// A player taken out because they left the game or let their turn run out.
        case out(Int)
    }

    /// Match data starts with this. It opens with Glass Points' own mark on purpose: builds from
    /// before Flutterby went online (16 to 24) quit any match they don't know, but leave Glass
    /// Points' alone, so an old build on another of your devices can't drop you from a game.
    static let magic = Data("GLASSPOINTS\nFLUTTERBY\n".utf8)
    /// 2: five or six players, which builds up to 26 can't show. Smaller games stay 1, so they still can.
    static let currentVersion = 2
    /// How long a player has for their turn before they're out of the game.
    static let turnLimit: TimeInterval = 48 * 60 * 60

    var version: Int
    var players: Int
    /// What the tiles are shuffled from.
    var seed: UInt64
    private(set) var steps: [Step] = []

    init(players: Int, seed: UInt64 = .random(in: 1..<1 << 53)) {
        version = players > 4 ? 2 : 1
        self.players = players
        self.seed = seed
    }

    static func isFlutterby(_ data: Data) -> Bool { data.starts(with: magic) }

    func encoded() -> Data { Self.magic + ((try? JSONEncoder().encode(self)) ?? Data()) }

    enum ReadError: Error { case notFlutterby, newerVersion, bad }

    static func decoded(_ data: Data) throws -> FlutterbyOnlineMatch {
        guard isFlutterby(data) else { throw ReadError.notFlutterby }
        let json = data.dropFirst(magic.count)
        if let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
           let v = object["version"] as? Int, v > currentVersion { throw ReadError.newerVersion }
        guard let m = try? JSONDecoder().decode(FlutterbyOnlineMatch.self, from: json), (2...FlutterbyGame.most).contains(m.players) else { throw ReadError.bad }
        return m
    }

    // MARK: The game

    /// The same random numbers on every phone: a fresh run of them for the deal and for each step.
    private struct Numbers: RandomNumberGenerator {
        var s: UInt64
        init(_ seed: UInt64, step: Int) { s = seed &+ UInt64(step) &* 0xD1B54A32D192ED03 }
        mutating func next() -> UInt64 {
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    /// The game after every step, or nil if a step breaks the rules (a damaged or forged match).
    /// Whoever started the match plays first: Game Center gives them the first turn.
    func replay() -> FlutterbyGame? {
        var g = Numbers(seed, step: 0)
        var game = FlutterbyGame(players: players, first: 0, using: &g)
        for (i, step) in steps.enumerated() {
            guard run(step, at: i, in: &game) else { return nil }
        }
        return game
    }

    private func run(_ step: Step, at i: Int, in game: inout FlutterbyGame) -> Bool {
        var g = Numbers(seed, step: i + 1)
        switch step {
        case .play(let placed): return game.play(placed)
        case .swap(let tiles): return game.swap(tiles, using: &g)
        case .out(let p):
            guard (0..<players).contains(p), !game.isOver, !game.isOut(p) else { return false }
            game.resign(p, using: &g)
            return true
        }
    }

    /// Takes a step in the game and adds it to the match. False, changing nothing, if it isn't legal.
    @discardableResult
    mutating func take(_ step: Step, in game: inout FlutterbyGame) -> Bool {
        guard run(step, at: steps.count, in: &game) else { return false }
        steps.append(step)
        return true
    }

    /// Game Center gave this phone the turn. Takes out the players who left the match, and those
    /// who missed their turn (Game Center passes a turn that runs out to the next player in line),
    /// so the game is in step with who holds the turn. Returns the game now.
    mutating func catchUp(localSeat: Int, left: Set<Int>) -> FlutterbyGame? {
        guard var game = replay() else { return nil }
        // the turn as Game Center last passed it; whoever sits from there to here let it go
        var s = game.turn
        for p in left.sorted() where p != localSeat { take(.out(p), in: &game) }
        while s != localSeat, !game.isOver {
            take(.out(s), in: &game)
            s = (s + 1) % players
        }
        return game
    }

    /// The player holding the turn leaves the game. Whoever left or missed their turn before them is
    /// taken out first, as when they play. Returns the game now, which may be over.
    mutating func leave(localSeat: Int, left: Set<Int>) -> FlutterbyGame? {
        guard var game = catchUp(localSeat: localSeat, left: left) else { return nil }
        take(.out(localSeat), in: &game)
        return game
    }
}
