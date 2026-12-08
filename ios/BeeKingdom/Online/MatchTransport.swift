import Foundation

/// One player's place in an online match. The seat is their index in `MatchRecord.participants`.
struct MatchParticipant: Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Invited, or a seat waiting for someone to join with the code.
        case waiting
        /// In the game.
        case joined
        /// Quit or declined: the host passes for them.
        case left
        /// The game is over for them.
        case done
    }

    var playerID: String?
    var name: String?
    var status: Status
    var isLocal: Bool
    /// When they last took a turn (Game Center's record), for "last seen".
    var lastTurn: Date?
}

/// An online match as the transport sees it: the saved game plus who's in it.
struct MatchRecord: Identifiable, Hashable, Sendable {
    var id: String
    /// `OnlineMatch.encoded()`, or empty before the first player has set the game up.
    var data: Data
    var participants: [MatchParticipant]
    /// The seat the transport lets write the match now (Game Center's current participant).
    var currentSeat: Int?
    var isOver: Bool
    /// The join code it was started with, if any.
    var code: Int?
    /// Side moves waiting for the phone holding the game to apply them (watch changes sent from
    /// the others' phones mid-turn, as Game Center exchanges). Only filled in for that phone.
    var sideMoves: [SideMove] = []

    var localSeat: Int? { participants.firstIndex(where: \.isLocal) }
    var isLocalTurn: Bool { currentSeat != nil && currentSeat == localSeat }
}

/// A move sent from a phone that isn't holding the game, for the one that is to apply: a watch
/// change mid-turn (a Game Center exchange).
struct SideMove: Hashable, Sendable {
    /// The exchange's id, so it's applied once.
    var id: String
    /// The sender's seat, as the transport knows it (nil if it can't tell).
    var seat: Int?
    /// A `SeatMove`, JSON.
    var data: Data
}

enum MatchEvent: Sendable {
    /// A match changed (someone took a turn, joined or left). `becameActive`: the app opened
    /// because the player tapped a notification for it.
    case updated(MatchRecord, becameActive: Bool)
    case ended(MatchRecord)
    /// The local player accepted an invite or opened a match from Game Center's own screens.
    case opened(MatchRecord)
    /// Another phone sent a side move (a watch change) to this one, which holds the game.
    case sideMove(MatchRecord)
}

enum MatchTransportError: LocalizedError {
    case notSignedIn
    case notYourTurn
    case noMatchFound
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "Sign in to Game Center (in the Settings app) to play online."
        case .notYourTurn: "Another phone is holding the game right now."
        case .noMatchFound: "No game found."
        case .failed(let why): why
        }
    }
}

/// What online play needs from the network. Game Center's turn-based matches in the app; a
/// folder shared by the simulators for testing two phones on one Mac (debug builds only).
@MainActor
protocol MatchTransport: AnyObject {
    /// Shown on the Play screen, e.g. "Game Center".
    var name: String { get }
    var isSignedIn: Bool { get }
    /// The local player's name, used as their name in the game.
    var playerName: String { get }
    /// Game Center's invite screen can be shown (not in the simulator test transport).
    var canInvite: Bool { get }
    var events: AsyncStream<MatchEvent> { get }

    func signIn() async
    func loadMatches() async throws -> [MatchRecord]
    func reload(_ id: String) async throws -> MatchRecord
    /// Starts a match for `players`, or with `code` joins (or opens) one started with the same code.
    func findMatch(players: Int, code: Int?) async throws -> MatchRecord
    /// Saves the game while the local player keeps the turn.
    func save(_ data: Data, in id: String) async throws
    /// Saves the game and hands the turn to `seat`, with this much time before Game Center
    /// passes it on to the next seat. `message` shows in their notification.
    func pass(_ data: Data, in id: String, to seat: Int, timeout: TimeInterval, message: String) async throws
    /// Saves the finished game. `winners` are seats.
    func end(_ data: Data, in id: String, winners: [Int]) async throws
    /// Sends a side move to the phone holding the game, from a phone that isn't.
    func sendSideMove(_ data: Data, in id: String) async throws
    /// On the phone holding the game: saves `data` (with the side moves applied) and marks those
    /// side moves done, so they aren't sent again.
    func resolveSideMoves(_ ids: [String], data: Data, in id: String) async throws -> Set<String>
    /// A nudge notification to `seat`'s phone.
    func remind(seat: Int, in id: String) async throws
    /// The local player leaves the game.
    func quit(_ id: String, data: Data?, nextSeat: Int?) async throws
    func remove(_ id: String) async throws
}
