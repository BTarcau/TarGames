import Foundation
import Testing
@testable import BeeKingdomCore

/// A finished game shaped by `edit` before the scores are worked out. No missions are kept, so
/// scores are hive level plus meadows only.
private func finished(players: Int = 2, solo: Bool = false, _ edit: (inout GameState) -> Void) throws -> GameState {
    let engine = Engine(cards: cardSet)
    var s = solo ? engine.newSoloGame(hive: hiveIDs[0], strength: 0, seed: 3) : try started(engine, players: players, seed: 3)
    for i in s.players.indices { s.players[i].mission = nil; s.players[i].claimed = [] }
    edit(&s)
    engine.finish(&s, solo: solo ? .outOfMeadows : nil)
    return s
}

private let engine = Engine(cards: cardSet)
private func meadows(worth points: Int) -> [Int] { cardSet.meadows.filter { $0.points == points }.map(\.num) }
private func at(hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date())! }

@Test func everyAwardInTheCardsIsKnown() {
    let ids: Set = [Awards.notADropSpilled, Awards.byAWhisker, Awards.emptyCombs, Awards.smallButMighty,
                    Awards.onlyTheFinest, Awards.wildflowerMix, Awards.queenOfTheMeadow, Awards.overflowing,
                    Awards.nightShift, Awards.noSecondTries, Awards.ownPath, Awards.waspSwatter,
                    Awards.fullHiveHouse, Awards.cleanSweep, Awards.targamesChampion]
    #expect(Set(cardSet.awards.map(\.id)) == ids)
}

@Test func losingEarnsNothing() throws {
    let s = try finished { $0.players[1].claimed = meadows(worth: 7) }
    #expect(Awards.won(s, seat: 1) && !Awards.won(s, seat: 0))
    #expect(Awards.earned(in: s, seat: 0, engine: engine, hour: 23).isEmpty)
}

@Test func singleGameAwards() throws {
    // Seat 0 wins big with only 7-point meadows, nothing left over, no rerolls or follows, at night.
    let s = try finished { s in
        s.players[0].claimed = Array(meadows(worth: 7).prefix(2))
        s.players[0].nectar = 0; s.players[0].pollen = 0
        s.players[0].stats = PlayerStats()
        s.players[1].stats.rerolls = 2
    }
    let got = Awards.earned(in: s, seat: 0, engine: engine, hour: 22)
    #expect(got.isSuperset(of: [Awards.onlyTheFinest, Awards.emptyCombs, Awards.queenOfTheMeadow, Awards.nightShift,
                                Awards.noSecondTries, Awards.ownPath, Awards.smallButMighty]))
    #expect(!got.contains(Awards.wildflowerMix) && !got.contains(Awards.overflowing) && !got.contains(Awards.waspSwatter))
    #expect(!Awards.earned(in: s, seat: 0, engine: engine, hour: 12).contains(Awards.nightShift))
    #expect(Awards.earned(in: s, seat: 0, engine: engine, hour: 5).contains(Awards.nightShift))
}

@Test func countedHabitsTakeAwardsAway() throws {
    let s = try finished { s in
        s.players[0].claimed = meadows(worth: 2)
        s.players[0].nectar = cardSet.maxResource; s.players[0].pollen = cardSet.maxResource
        s.players[0].stats.rerolls = 1; s.players[0].stats.follows = 1; s.players[0].stats.grows = 3
    }
    let got = Awards.earned(in: s, seat: 0, engine: engine, hour: 12)
    #expect(got.contains(Awards.wildflowerMix) && got.contains(Awards.overflowing))
    #expect(!got.contains(Awards.noSecondTries) && !got.contains(Awards.ownPath) && !got.contains(Awards.smallButMighty))
}

@Test func exactTargetAndTiebreak() throws {
    // Level points plus meadows adding up to exactly the target.
    let base = engine.score(try finished { _ in }.players[0])
    var need = cardSet.target - base
    var picks: [Int] = []
    for m in cardSet.meadows.sorted(by: { $0.points! > $1.points! }) where m.points! <= need {
        picks.append(m.num); need -= m.points!
        if need == 0 { break }
    }
    let s = try finished { $0.players[0].claimed = picks }
    #expect(s.result!.scores[0] == cardSet.target)
    #expect(Awards.earned(in: s, seat: 0, engine: engine, hour: 12).contains(Awards.notADropSpilled))

    // Same points, but seat 1 has more Nectar and Pollen left: seat 1 wins on the tiebreaker.
    let tie = try finished { s in
        s.players[0].claimed = [meadows(worth: 3)[0]]; s.players[1].claimed = [meadows(worth: 3)[1]]
        s.players[0].nectar = 0; s.players[0].pollen = 0; s.players[1].nectar = 2
    }
    #expect(tie.result!.winners == [1] && tie.result!.wonOnTiebreak)
    #expect(Awards.earned(in: tie, seat: 1, engine: engine, hour: 12).contains(Awards.byAWhisker))

    // Same points and meadows claimed: the higher hive level wins before Nectar and Pollen count.
    let levels = try finished { s in
        s.players[0].level += 1
        let gap = engine.score(s.players[0]) - engine.score(s.players[1])
        s.players[0].claimed = [meadows(worth: 1)[0]]; s.players[1].claimed = [meadows(worth: 1 + gap)[0]]
        s.players[0].nectar = 0; s.players[0].pollen = 0; s.players[1].nectar = 5
    }
    #expect(levels.result!.scores[0] == levels.result!.scores[1])
    #expect(levels.result!.winners == [0] && levels.result!.wonOnTiebreak)
}

@Test func soloAndBigGameAwards() throws {
    let solo = try finished(solo: true) { s in s.players[0].claimed = meadows(worth: 5) }
    #expect(Awards.won(solo, seat: 0))
    #expect(Awards.earned(in: solo, seat: 0, engine: engine, hour: 12).contains(Awards.waspSwatter))
    let lost = try finished(solo: true) { s in s.players[1].claimed = meadows(worth: 5) }
    #expect(!Awards.won(lost, seat: 0) && !Awards.won(lost, seat: 1))

    let four = try finished(players: 4) { s in s.players[2].claimed = meadows(worth: 5) }
    #expect(Awards.earned(in: four, seat: 2, engine: engine, hour: 12).contains(Awards.fullHiveHouse))
    let two = try finished { s in s.players[0].claimed = meadows(worth: 5) }
    #expect(!Awards.earned(in: two, seat: 0, engine: engine, hour: 12).contains(Awards.fullHiveHouse))
}

@Test func recordCountsEachGameOnceAndTracksStreaks() throws {
    let win = try finished { $0.players[0].claimed = meadows(worth: 5) }
    let loss = try finished { $0.players[1].claimed = meadows(worth: 5) }
    var r = PlayerRecord()
    let noon = at(hour: 12)

    let first = r.record(win, seat: 0, gameID: "a", engine: engine, at: noon)
    #expect(first?.contains(Awards.cleanSweep) == false)
    #expect(r.record(win, seat: 0, gameID: "a", engine: engine, at: noon) == nil, "the same game counts once")
    #expect(r.games == 1 && r.wins == 1 && r.streak == 1)

    #expect(r.record(win, seat: 0, gameID: "b", engine: engine, at: noon) == [])
    let third = r.record(win, seat: 0, gameID: "c", engine: engine, at: noon)
    #expect(third == [Awards.cleanSweep])
    #expect(r.record(loss, seat: 0, gameID: "d", engine: engine, at: noon) == [])
    #expect(r.games == 4 && r.wins == 3 && r.streak == 0 && r.bestStreak == 3)
    #expect(r.bestScore == win.result!.scores[0])
    #expect(r.meadowsClaimed == 3 * meadows(worth: 5).count)
    #expect(r.favoriteHive == hiveIDs[0])
    #expect(r.earned[Awards.cleanSweep] == noon)

    // It saves and loads.
    let back = try JSONDecoder().decode(PlayerRecord.self, from: JSONEncoder().encode(r))
    #expect(back == r)
}

@Test func soloRecord() throws {
    var r = PlayerRecord()
    let solo = try finished(solo: true) { s in s.players[0].claimed = meadows(worth: 5) }
    let new = r.record(solo, seat: 0, gameID: "s", engine: engine)
    #expect(new?.contains(Awards.waspSwatter) == true)
    #expect(r.soloGames == 1 && r.soloWins == 1 && r.soloBest == solo.result!.scores[0])
}

@Test func randomGamesRecordWithoutTrouble() async {
    var r = PlayerRecord()
    let games = await inParallel(UInt64(1)...40) { playRandomGame(engine, players: Int($0 % 3) + 2, seed: $0) }
    for (seed, s) in zip(UInt64(1)...40, games) {
        r.record(s, seat: 0, gameID: "g\(seed)", engine: engine)
    }
    #expect(r.games == 40)
    #expect(r.wins <= 40 && r.earned.count <= cardSet.awards.count)
}
