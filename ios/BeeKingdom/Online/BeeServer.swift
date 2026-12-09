import Foundation
import BeeKingdomCore

/// The Bee Kingdom game server (`worker/bees.js`, in the family leaderboard Worker). It keeps each
/// online game's log in order; the phones do the rest. See `OnlineTable` for how the log becomes
/// a game.
enum BeeServer {
    /// Debug builds can point at a Worker running on the Mac (`-beeServer http://localhost:8787`).
    static let base: URL = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-beeServer"), i + 1 < args.count, let url = URL(string: args[i + 1]) { return url }
        #endif
        return URL(string: TGLeaderboard.base)!
    }()

    /// The game as the server shows it to anyone.
    struct Game: Codable, Hashable, Sendable {
        var code: String
        var players: Int
        var followEachDie: Bool
        var watches: Bool
        var followSeconds: Double?
        var turnSeconds: Double?
        /// Milliseconds since 1970.
        var created: Double
        /// When the last seat filled (milliseconds since 1970), nil until then.
        var started: Double?
        /// The dice seed, once the game has started.
        var seed: String?
        var seats: [OnlineSeat]
        /// Entries in the log.
        var count: Int

        var isStarted: Bool { started != nil && seed != nil }
        var openSeats: Int { max(0, players - seats.count) }

        /// Everything every phone needs to set up the same game, once everyone has joined.
        var setup: OnlineSetup? {
            guard let started, let seed = seed.flatMap(UInt64.init) else { return nil }
            return OnlineSetup(seats: seats, seed: seed, followEachDie: followEachDie, watches: watches,
                               started: Date(timeIntervalSince1970: started / 1000),
                               followSeconds: followSeconds, turnSeconds: turnSeconds)
        }
    }

    /// This phone's place in a game: the seat, and the key that lets it post for that seat.
    struct Seat: Codable, Hashable, Sendable {
        var code: String
        var seat: Int
        var key: String
    }

    struct Problem: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private struct Seated: Decodable { var seat: Int; var key: String; var game: Game; var code: String? }
    private struct Fetched: Decodable { var game: Game; var entries: [OnlineEntry] }
    private struct Posted: Decodable { var entry: OnlineEntry }
    private struct Failure: Decodable { var error: String }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .millisecondsSince1970
        return d
    }()

    // MARK: Calls

    struct NewGame: Encodable {
        var players: Int
        var followEachDie: Bool
        var watches: Bool
        var name: String
        var hive: String
        var followSeconds: Double? = nil
        var turnSeconds: Double? = nil
        /// Testing: ask for this code (used if it's free).
        var code: String? = nil
    }

    static func create(_ new: NewGame) async throws -> (Seat, Game) {
        let r: Seated = try await call("bees/games", body: new)
        return (Seat(code: r.game.code, seat: r.seat, key: r.key), r.game)
    }

    static func join(code: String, name: String, hive: String) async throws -> (Seat, Game) {
        struct Body: Encodable { var name: String; var hive: String }
        let r: Seated = try await call("bees/games/\(code)/join", body: Body(name: name, hive: hive))
        return (Seat(code: code, seat: r.seat, key: r.key), r.game)
    }

    /// The game and the entries after `since`.
    static func fetch(_ code: String, since: Int) async throws -> (Game, [OnlineEntry]) {
        let r: Fetched = try await call("bees/games/\(code)?since=\(since)")
        return (r.game, r.entries)
    }

    /// Who should hear about a post: the seats it's now waiting on, and what to tell them.
    struct Notify: Encodable { var seats: [Int]; var text: String }

    static func post(_ seat: Seat, id: String, post: OnlinePost, notify: Notify?) async throws -> OnlineEntry {
        struct Body: Encodable { var key: String; var id: String; var post: OnlinePost; var notify: Notify? }
        let r: Posted = try await call("bees/games/\(seat.code)/post", body: Body(key: seat.key, id: id, post: post, notify: notify))
        return r.entry
    }

    static func remind(_ seat: Seat, to other: Int) async throws {
        struct Body: Encodable { var key: String; var seat: Int }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call("bees/games/\(seat.code)/remind", body: Body(key: seat.key, seat: other))
    }

    /// Tells the server where to send this seat's notifications.
    /// `player`: this phone's Game Center player, once signed up for invites, so the others can
    /// invite it again.
    static func register(_ seat: Seat, token: String, player: String?) async throws {
        struct Body: Encodable { var key: String; var token: String; var env: String; var player: String? }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call("bees/games/\(seat.code)/device", body: Body(key: seat.key, token: token, env: pushEnvironment, player: player))
    }

    /// Debug builds get their pushes from Apple's sandbox.
    private static var pushEnvironment: String {
        #if DEBUG
        "sandbox"
        #else
        "production"
        #endif
    }

    /// Invites Game Center friends (by teamPlayerID) to a game with open seats. Returns those sent.
    static func invite(_ seat: Seat, players: [String]) async throws -> [String] {
        struct Body: Encodable { var key: String; var players: [String] }
        struct Sent: Decodable { var sent: [String] }
        let r: Sent = try await call("bees/games/\(seat.code)/invite", body: Body(key: seat.key, players: players))
        return r.sent
    }

    /// Game Center's proof that this phone is signed in as `player`.
    struct Proof: Encodable { var publicKeyURL: String; var signature: String; var salt: String; var timestamp: UInt64 }

    /// Lets this phone be invited by its Game Center player.
    static func registerPlayer(_ player: String, name: String, token: String, proof: Proof) async throws {
        struct Body: Encodable { var player: String; var name: String; var token: String; var env: String; var proof: Proof }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call("bees/players", body: Body(player: player, name: name, token: token, env: pushEnvironment, proof: proof))
    }

    /// Which of these Game Center players can be invited (their phone has signed up).
    static func reachable(_ players: [String]) async throws -> Set<String> {
        struct Body: Encodable { var players: [String] }
        struct Found: Decodable { var players: [String] }
        let r: Found = try await call("bees/players/reachable", body: Body(players: players))
        return Set(r.players)
    }

    /// A WebSocket that says when the game changes.
    static func live(_ code: String) -> URLSessionWebSocketTask {
        var comps = URLComponents(url: base.appendingPathComponent("bees/games/\(code)/live"), resolvingAgainstBaseURL: false)!
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        return URLSession.shared.webSocketTask(with: comps.url!)
    }

    private static func call<T: Decodable>(_ path: String) async throws -> T {
        try await send(URLRequest(url: URL(string: path, relativeTo: base)!))
    }

    private static func call<T: Decodable, B: Encodable>(_ path: String, body: B) async throws -> T {
        var req = URLRequest(url: URL(string: path, relativeTo: base)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONEncoder().encode(body)
        return try await send(req)
    }

    private static func send<T: Decodable>(_ req: URLRequest) async throws -> T {
        var req = req
        req.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? decoder.decode(Failure.self, from: data))?.error ?? "The game server answered \(status)."
            throw Problem(message: message)
        }
        return try decoder.decode(T.self, from: data)
    }
}
