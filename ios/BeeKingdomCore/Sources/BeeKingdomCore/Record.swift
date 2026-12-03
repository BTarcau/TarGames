import Foundation

/// The awards one finished game earns a seat. Awards that need more than one game (Clean Sweep)
/// or other games (TarGames Champion) are worked out by `PlayerRecord`.
public enum Awards {
    public static let notADropSpilled = "not-a-drop-spilled"
    public static let byAWhisker = "by-a-whisker"
    public static let emptyCombs = "empty-combs"
    public static let smallButMighty = "small-but-mighty"
    public static let onlyTheFinest = "only-the-finest"
    public static let wildflowerMix = "wildflower-mix"
    public static let queenOfTheMeadow = "queen-of-the-meadow"
    public static let overflowing = "overflowing"
    public static let nightShift = "night-shift"
    public static let noSecondTries = "no-second-tries"
    public static let ownPath = "own-path"
    public static let waspSwatter = "wasp-swatter"
    public static let fullHiveHouse = "full-hive-house"
    public static let cleanSweep = "clean-sweep"
    public static let targamesChampion = "targames-champion"

    /// Wins in a row for Clean Sweep.
    public static let sweepLength = 3

    /// Whether `seat` won the finished game `s`. A shared win counts; in solo, only beating the nest.
    public static func won(_ s: GameState, seat: Int) -> Bool {
        guard let r = s.result, s.players.indices.contains(seat), !s.players[seat].isNest else { return false }
        return r.winners.contains(seat) && !r.nestWon
    }

    /// The awards `seat` earned in the finished game `s`, ended at `hour` (0–23, the phone's clock).
    public static func earned(in s: GameState, seat: Int, engine: Engine, hour: Int) -> Set<String> {
        guard let r = s.result, won(s, seat: seat) else { return [] }
        let p = s.players[seat]
        let cards = engine.cards
        let score = r.scores[seat]
        let values = p.claimed.map(engine.value)
        let top = cards.meadows.compactMap(\.points).max() ?? 0
        let others = s.players.indices.filter { $0 != seat }.map { r.scores[$0] }

        var got: Set<String> = []
        if score == cards.target { got.insert(notADropSpilled) }
        if r.wonOnTiebreak { got.insert(byAWhisker) }
        if p.nectar == 0 && p.pollen == 0 { got.insert(emptyCombs) }
        if p.stats.grows <= 2 { got.insert(smallButMighty) }
        if !values.isEmpty && values.allSatisfy({ $0 == top }) { got.insert(onlyTheFinest) }
        if !values.isEmpty && values.allSatisfy({ $0 <= 2 }) { got.insert(wildflowerMix) }
        if let best = others.max(), score - best >= 10 { got.insert(queenOfTheMeadow) }
        if p.nectar >= cards.maxResource && p.pollen >= cards.maxResource { got.insert(overflowing) }
        if hour >= 20 || hour < 6 { got.insert(nightShift) }
        if p.stats.rerolls == 0 { got.insert(noSecondTries) }
        if p.stats.follows == 0 { got.insert(ownPath) }
        if s.solo != nil { got.insert(waspSwatter) }
        if s.solo == nil && s.players.count >= 4 { got.insert(fullHiveHouse) }
        return got
    }
}

/// One phone owner's Bee Kingdom record: stats over every finished game and the awards earned.
/// A plain value, saved by the app as JSON.
public struct PlayerRecord: Codable, Hashable, Sendable {
    public var games = 0
    public var wins = 0
    public var bestScore = 0
    public var totalScore = 0
    public var meadowsClaimed = 0
    /// Games played with each hive, by hive id.
    public var hiveGames: [String: Int] = [:]
    public var soloGames = 0
    public var soloWins = 0
    public var soloBest = 0
    public var onlineGames = 0
    public var onlineWins = 0
    /// Wins in a row right now, and the longest run.
    public var streak = 0
    public var bestStreak = 0
    /// Award id → when it was first earned.
    public var earned: [String: Date] = [:]
    /// The last games counted, so a game seen twice (an online game reopened) counts once.
    public var counted: [String] = []

    public init() {}

    public var favoriteHive: String? {
        hiveGames.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    /// Counts the finished game `s` for `seat`. Returns the awards earned for the first time,
    /// or nil if this game was already counted (or isn't over).
    @discardableResult
    public mutating func record(_ s: GameState, seat: Int, gameID: String, engine: Engine,
                                at date: Date = Date(), calendar: Calendar = .current) -> [String]? {
        guard let r = s.result, s.players.indices.contains(seat), !counted.contains(gameID) else { return nil }
        counted.append(gameID)
        if counted.count > 200 { counted.removeFirst(counted.count - 200) }

        let p = s.players[seat]
        let score = r.scores[seat]
        let won = Awards.won(s, seat: seat)
        games += 1
        totalScore += score
        bestScore = max(bestScore, score)
        meadowsClaimed += p.claimed.count
        hiveGames[p.hive, default: 0] += 1
        if s.solo != nil {
            soloGames += 1
            if won { soloWins += 1; soloBest = max(soloBest, score) }
        }
        if s.online != nil {
            onlineGames += 1
            if won { onlineWins += 1 }
        }
        if won {
            wins += 1
            streak += 1
            bestStreak = max(bestStreak, streak)
        } else {
            streak = 0
        }

        var got = Awards.earned(in: s, seat: seat, engine: engine, hour: calendar.component(.hour, from: date))
        if streak >= Awards.sweepLength { got.insert(Awards.cleanSweep) }
        let order = engine.cards.awards.map(\.id)
        let new = got.filter { earned[$0] == nil }.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
        for id in new { earned[id] = date }
        return new
    }
}
