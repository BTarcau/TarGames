import Foundation
import BeeKingdomCore

/// The Bee Kingdom watch server (`worker/bees.js`, in the family leaderboard Worker): each online
/// game's watches, news of watches that went off, and votes to end the game. Turns go through
/// Game Center (`MatchTransport`); this is the part any player may change at any time, from any
/// phone, without holding the match.
enum WatchServer {
    /// Debug builds can point at a Worker running on the Mac (`-beeServer http://127.0.0.1:8787`).
    static let base: URL = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-beeServer"), i + 1 < args.count, let url = URL(string: args[i + 1]) { return url }
        #endif
        return URL(string: TGLeaderboard.base)!
    }()

    /// What every phone in a match may see.
    struct Book: Codable, Hashable, Sendable {
        struct Slot: Codable, Hashable, Sendable {
            /// The seat's watches. (The server keeps whatever JSON it's sent; a single watch or
            /// null, from before watches stacked, reads as a list of one or none.)
            var watch: WatchStack
            /// Goes up whenever the watches change, so a claim on old ones is refused.
            var version: Int
        }
        var players: Int
        var watches: [Slot]
        var vote: EndVote?
        var names: [String?]

        /// Each seat's watches.
        var list: [WatchStack] { watches.map(\.watch) }
    }

    /// A watch of this phone's player that went off, not yet shown.
    struct News: Codable, Hashable, Identifiable, Sendable {
        var id: String
        /// The match's move count before the die that set it off.
        var move: Int
        var text: String
        /// Milliseconds since 1970.
        var time: Double
    }

    /// A watch the phone holding the game says went off.
    struct Fire: Encodable, Sendable {
        var seat: Int
        var version: Int
        var text: String
        /// The seat's watches left once this one is used up.
        var left: WatchStack
    }

    struct Problem: LocalizedError {
        var message: String
        /// The server turned a claim down because a watch changed meanwhile.
        var book: Book?
        /// The server doesn't know this phone's seat key (it lost the match, or the key is old):
        /// forget the key and take the seat again.
        var unseated = false
        var errorDescription: String? { message }
    }

    private struct Failure: Decodable { var error: String?; var conflict: Bool?; var book: Book? }

    // MARK: Seat keys

    /// This phone's key for its seat in each match, kept on the phone.
    static func key(for match: String) -> String? { keys[match] }

    private static var keys: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "beeWatchKeys") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "beeWatchKeys") }
    }

    static func forget(_ match: String) { keys[match] = nil }

    // MARK: Calls

    /// Takes this phone's seat (the same player gets the same key again). `token`: for pushes.
    static func takeSeat(match: String, seat: Int, players: Int, name: String, player: String,
                         proof: PlayerProof?, token: String?) async throws -> (key: String, book: Book) {
        struct Body: Encodable {
            var seat: Int; var players: Int; var name: String; var player: String
            var proof: PlayerProof?; var token: String?; var env: String
        }
        struct Seated: Decodable { var key: String; var book: Book }
        let r: Seated = try await call(path(match, "seat"), body: Body(seat: seat, players: players, name: name, player: player,
                                                                       proof: proof, token: token, env: pushEnvironment))
        keys[match] = r.key
        return (r.key, r.book)
    }

    /// The match's watches and vote (nil before anyone has taken a seat).
    static func book(_ match: String) async throws -> Book? {
        struct Got: Decodable { var book: Book? }
        let r: Got = try await call(path(match, ""))
        return r.book
    }

    /// Saves the seat's whole list. `version` is the one the change was made from: if a watch
    /// went off since, the server refuses (a `Problem` with the book as it is now).
    static func setWatches(_ watches: [Watch], version: Int?, match: String, key: String) async throws -> Book {
        struct Body: Encodable { var key: String; var watch: WatchStack; var version: Int? }
        return try await bookCall(path(match, "watch"), Body(key: key, watch: WatchStack(watches), version: version))
    }

    /// Uses up the watches that went off for one die. Throws a `Problem` carrying the book as it
    /// is now when one of them changed meanwhile. `id` is the same when the claim is sent again.
    static func claim(_ fires: [Fire], id: String, move: Int, match: String, key: String) async throws -> Book {
        struct Body: Encodable { var key: String; var id: String; var move: Int; var fires: [Fire] }
        return try await bookCall(path(match, "claim"), Body(key: key, id: id, move: move, fires: fires))
    }

    static func news(match: String, key: String) async throws -> [News] {
        struct Body: Encodable { var key: String }
        struct Got: Decodable { var news: [News] }
        let r: Got = try await call(path(match, "news"), body: Body(key: key))
        return r.news
    }

    static func seen(_ ids: [String], match: String, key: String) async throws {
        struct Body: Encodable { var key: String; var ids: [String] }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call(path(match, "seen"), body: Body(key: key, ids: ids))
    }

    /// Asks to end the game (or agrees), or with false, keeps playing.
    static func vote(_ agree: Bool, match: String, key: String) async throws -> Book {
        struct Body: Encodable { var key: String; var agree: Bool }
        return try await bookCall(path(match, "vote"), Body(key: key, agree: agree))
    }

    /// Tells the phones with the game open that the match changed. With `next` (the seat the turn
    /// went to) and `text`, the server also pushes "your turn" to that seat's phones: Game Center
    /// sends its own, but it doesn't always show.
    static func moved(match: String, key: String, next: Int? = nil, text: String? = nil) async throws {
        struct Body: Encodable { var key: String; var next: Int?; var text: String? }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call(path(match, "moved"), body: Body(key: key, next: next, text: text))
    }

    /// Where this seat's notifications go.
    static func device(_ token: String, match: String, key: String) async throws {
        struct Body: Encodable { var key: String; var token: String; var env: String }
        struct Ok: Decodable { var ok: Bool }
        let _: Ok = try await call(path(match, "device"), body: Body(key: key, token: token, env: pushEnvironment))
    }

    /// What the live connection sends: what changed, and the book as it is now.
    struct Change: Decodable, Sendable {
        var changed: String
        var book: Book?
    }

    /// A WebSocket that says when the watches, the news or the match changed.
    static func live(_ match: String) -> URLSessionWebSocketTask {
        var comps = URLComponents(url: URL(string: path(match, "live"), relativeTo: base)!.absoluteURL, resolvingAgainstBaseURL: false)!
        comps.scheme = comps.scheme == "http" ? "ws" : "wss"
        return URLSession.shared.webSocketTask(with: comps.url!)
    }

    /// Which of Apple's push services this build's token belongs to. A build installed from the
    /// Mac (debug or release) is signed for development and gets sandbox pushes; TestFlight and
    /// App Store builds get production ones. The signing profile inside the app says which; App
    /// Store builds carry none.
    private static let pushEnvironment: String = {
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .isoLatin1),
           let key = text.range(of: "<key>aps-environment</key>") {
            return text[key.upperBound...].prefix(80).contains("development") ? "sandbox" : "production"
        }
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }()

    // MARK: Plumbing

    private static func path(_ match: String, _ action: String) -> String {
        let id = match.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._"))) ?? match
        return action.isEmpty ? "bees/matches/\(id)" : "bees/matches/\(id)/\(action)"
    }

    private struct GotBook: Decodable { var book: Book }

    private static func bookCall<B: Encodable>(_ path: String, _ body: B) async throws -> Book {
        let r: GotBook = try await call(path, body: body)
        return r.book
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
        req.timeoutInterval = 8
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let f = try? JSONDecoder().decode(Failure.self, from: data)
            if f?.conflict == true { throw Problem(message: "A watch changed meanwhile.", book: f?.book) }
            let seatCall = req.url?.lastPathComponent == "seat"
            throw Problem(message: f?.error ?? "The watch server answered \(status).",
                          unseated: !seatCall && req.httpMethod == "POST" && (status == 403 || status == 404))
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
