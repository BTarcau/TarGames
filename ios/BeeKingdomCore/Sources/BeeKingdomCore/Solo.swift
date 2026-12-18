import Foundation

/// The solo game: you against the Paper Nest. The rules are written out in bees/PLAN.md, Phase 3.
///
/// The nest is seat 1 in `players`, so its wasps are its "bees" (on the nest = `.home`, out on a
/// meadow = `.track`; wasps never land on flowers), and claims, push-backs and missions treat it
/// like another hive. Its turn plays itself: `runNest` rolls one wasp die at a time and carries it
/// out, stopping only when you have a choice to make (pay to reroll a wasp die, or follow one).
/// Everything it does goes into `solo.log` for the app to show.
extension Engine {
    /// A solo game: your hive against the Paper Nest at `strength` (an index into
    /// `cards.paperNest.strengths`, easiest first). You go first.
    /// You follow the wasps with watches, set before their turn and used up when they go off
    /// (games saved before that still ask after each wasp die).
    public func newSoloGame(hive: String, strength: Int, seed: UInt64) -> GameState {
        precondition(cards.paperNest.strengths.indices.contains(strength), "no such nest strength")
        var s = newGame(hives: [hive, Self.nestHive], seed: seed, watches: true)
        s.watchesUsedUp = true
        let nest = 1
        s.players[nest].nestStrength = strength
        s.players[nest].nectar = 0
        s.players[nest].pollen = 0
        s.players[nest].bees = Array(repeating: .home, count: cards.paperNest.wasps)
        s.players[nest].missionChoices = []
        s.solo = Solo(player: 0, nest: nest, log: [])
        return s
    }

    /// The hive id the nest has in `players`.
    public static let nestHive = "paper-nest"

    public func nestStrength(_ s: GameState) -> NestStrength? {
        guard let solo = s.solo, let n = s.players[solo.nest].nestStrength else { return nil }
        return cards.paperNest.strengths[n]
    }

    func nestLevel(_ strength: Int, _ level: Int) -> NestLevel {
        let levels = cards.paperNest.strengths[strength].levels
        return levels[min(level, levels.count - 1)]
    }

    /// The raid a Tend the Garden wasp die makes now.
    public func currentRaid(_ s: GameState) -> Raid? {
        guard let solo = s.solo, let n = s.players[solo.nest].nestStrength else { return nil }
        return nestLevel(n, s.players[solo.nest].level).raid
    }

    func canPayWaspReroll(_ s: GameState) -> Bool {
        guard let solo = s.solo else { return false }
        let p = s.players[solo.player]
        return cards.paperNest.rerollCost.allSatisfy { p.resource($0.key) >= $0.value }
    }

    // MARK: - The nest's turn

    /// Plays the nest's turn on from where it is: roll the next wasp die, carry it out, and so
    /// on until all its dice have gone; then the end of its turn. Stops early when you have a
    /// choice to make, or when the game ends.
    func runNest(_ s: inout GameState) {
        guard let solo = s.solo, s.active == solo.nest else { return }
        while !s.isOver {
            let count = nestLevel(s.players[solo.nest].nestStrength!, s.players[solo.nest].level).dice
            guard s.dice.count < count else { break }
            let face = roll(&s.rng)
            s.dice.append(Die(face: face))
            let i = s.dice.count - 1
            s.solo?.log.append(.rolled(die: i, face))
            if !waspCanUse(face, s) {
                discardWasp(i, &s)
                continue
            }
            if canPayWaspReroll(s) {
                s.phase = .waspDie(die: i)
                return
            }
            if actWasp(i, &s) { return }
        }
        if s.isOver { return }
        endNestTurn(&s)
        if s.isOver { return }
        endTurn(&s)
    }

    /// How many more dice the wasps roll this turn after the ones already on the table.
    public func waspDiceLeft(_ s: GameState) -> Int {
        guard let solo = s.solo, s.active == solo.nest,
              let strength = s.players[solo.nest].nestStrength else { return 0 }
        return max(0, nestLevel(strength, s.players[solo.nest].level).dice - s.dice.count)
    }

    /// You pay to roll the waiting wasp die again.
    func rerollWasp(_ s: inout GameState) {
        guard case .waspDie(let i) = s.phase, let solo = s.solo else { return }
        for (r, n) in cards.paperNest.rerollCost { pay(n, r, seat: solo.player, in: &s) }
        s.players[solo.player].stats.rerolls += 1
        s.dice[i].face = roll(&s.rng)
        s.solo?.log.append(.rerolled(die: i, s.dice[i].face))
        if !waspCanUse(s.dice[i].face, s) {
            discardWasp(i, &s)
            s.phase = .playing
            runNest(&s)
        } else if !canPayWaspReroll(s) {
            s.phase = .playing
            if !actWasp(i, &s) { runNest(&s) }
        }
        // Otherwise it waits again: you may pay for another reroll.
    }

    /// The waiting wasp die acts.
    func letWaspGo(_ s: inout GameState) {
        guard case .waspDie(let i) = s.phase else { return }
        s.phase = .playing
        if !actWasp(i, &s) { runNest(&s) }
    }

    private func discardWasp(_ i: Int, _ s: inout GameState) {
        s.dice[i].used = true
        s.dice[i].spent = true
        s.solo?.log.append(.discarded(die: i))
    }

    /// Carries out wasp die `i`. Returns true when the nest's turn has to stop here: you may
    /// follow the die, or the game is over.
    private func actWasp(_ i: Int, _ s: inout GameState) -> Bool {
        guard let solo = s.solo else { return true }
        let face = s.dice[i].face
        s.dice[i].used = true
        s.solo?.log.append(.acted(die: i, face))
        waspAct(face, &s)
        checkTarget(&s, actor: solo.nest)
        if s.isOver { return true }

        // With watches, every watch on this face can go off (one for each wasp die).
        if s.usesWatches {
            fireWatches(face, free: false, in: &s)
            return s.isOver
        }
        // Older games: you may follow one of the first few wasp dice to act each turn.
        let acted = s.dice.filter { $0.used && !$0.spent }.count
        let cost = cards.paperNest.followCost
        if acted <= cards.paperNest.followFirst, !s.followedBy.contains(solo.player),
           s.players[solo.player].pollen >= cost,
           !followEffects(face, seat: solo.player, cost: cost, in: s).isEmpty {
            s.phase = .following(face: face, queue: [solo.player], cost: cost)
            return true
        }
        return false
    }

    /// The end of the nest's turn: full Nectar grows the nest (past the top level, the wasps
    /// win); then full Pollen sends out the swarm. Repeats while either is still full.
    func endNestTurn(_ s: inout GameState) {
        guard let solo = s.solo, let strength = nestStrength(s) else { return }
        let nest = solo.nest
        for _ in 0..<8 {
            if s.players[nest].nectar >= strength.store {
                s.players[nest].nectar = 0
                if s.players[nest].level + 1 >= strength.levels.count {
                    s.solo?.log.append(.grew(level: strength.levels.count))
                    finish(&s, solo: .nestTopped)
                    return
                }
                s.players[nest].level += 1
                s.players[nest].stats.grows += 1
                s.solo?.log.append(.grew(level: s.players[nest].level))
                checkTarget(&s, actor: nest)
                if s.isOver { return }
            } else if s.players[nest].pollen >= strength.store {
                s.players[nest].pollen = 0
                s.solo?.log.append(.swarm(strength.swarm))
                for face in strength.swarm {
                    if waspCanUse(face, s) {
                        s.solo?.log.append(.swarmActed(face))
                        waspAct(face, &s)
                        checkTarget(&s, actor: nest)
                        if s.isOver { return }
                    } else {
                        s.solo?.log.append(.swarmFizzled(face))
                    }
                }
            } else {
                return
            }
        }
    }

    // MARK: - What a wasp die does

    /// Whether a wasp die with this face would do anything now. One that wouldn't is put aside.
    public func waspCanUse(_ face: Face, _ s: GameState) -> Bool {
        guard let solo = s.solo else { return false }
        let nest = s.players[solo.nest]
        let atNest = nest.bees.filter { $0 == .home }.count
        switch face {
        case .fly:
            return atNest > 0 && openMeadow(s) != nil
        case .nectar, .pollen:
            let r: Resource = face == .nectar ? .nectar : .pollen
            return atNest > 0 && nest.resource(r) < maxResource(of: nest)
        case .dance, .buzz:
            return !beesOnTracks(of: face == .dance ? .waggleDance : .buzz, player: nest).isEmpty
        case .garden:
            guard let raid = currentRaid(s) else { return false }
            return raidDoesSomething(raid, s)
        }
    }

    /// The first meadow on the table (in table order) with no wasp on it.
    func openMeadow(_ s: GameState) -> Int? {
        guard let solo = s.solo else { return nil }
        let taken = Set(s.players[solo.nest].bees.compactMap(\.meadow))
        return s.table.first { !taken.contains($0) }
    }

    func waspAct(_ face: Face, _ s: inout GameState) {
        guard let solo = s.solo else { return }
        let nest = solo.nest
        switch face {
        case .fly:
            waspFlies(&s)
        case .nectar, .pollen:
            // The nest gathers both Nectar and Pollen: 1 for each wasp at the nest.
            let r: Resource = face == .nectar ? .nectar : .pollen
            let n = s.players[nest].bees.filter { $0 == .home }.count
            nestGains(n, r, &s)
        case .dance, .buzz:
            waspsClimb(face == .dance ? .waggleDance : .buzz, &s)
        case .garden:
            if let raid = currentRaid(s) { doRaid(raid, &s) }
        }
    }

    /// One wasp leaves the nest for the bottom step of the first meadow without a wasp.
    @discardableResult
    private func waspFlies(_ s: inout GameState) -> Bool {
        guard let solo = s.solo, let m = openMeadow(s),
              let w = s.players[solo.nest].bees.firstIndex(of: .home) else { return false }
        s.players[solo.nest].bees[w] = .track(m, step: 0)
        s.solo?.log.append(.flew(wasp: w, meadow: m))
        return true
    }

    /// Every wasp on a claim track of this kind climbs a step; one that climbs off the top claims
    /// the meadow for the nest.
    private func waspsClimb(_ kind: ClaimTrack, _ s: inout GameState) {
        guard let solo = s.solo else { return }
        for w in beesOnTracks(of: kind, player: s.players[solo.nest]) {
            guard case .track(let m, let step) = s.players[solo.nest].bees[w] else { continue }
            advance(w, steps: 1, seat: solo.nest, in: &s)
            if s.players[solo.nest].claimed.last == m, s.players[solo.nest].bees[w] == .home {
                s.solo?.log.append(.claimed(meadow: m))
            } else {
                s.solo?.log.append(.climbed(wasp: w, meadow: m, step: step + 1))
            }
        }
    }

    private func nestGains(_ n: Int, _ r: Resource, _ s: inout GameState) {
        guard let solo = s.solo, n > 0 else { return }
        let before = s.players[solo.nest].resource(r)
        gain(n, r, seat: solo.nest, in: &s)
        let got = s.players[solo.nest].resource(r) - before
        if got > 0 { s.solo?.log.append(.gained(r, got)) }
    }

    func raidDoesSomething(_ raid: Raid, _ s: GameState) -> Bool {
        guard let solo = s.solo else { return false }
        let you = s.players[solo.player], nest = s.players[solo.nest]
        switch raid.kind {
        case .lose, .steal:
            return Resource.allCases.contains { raid.amount($0) > 0 && you.resource($0) > 0 }
        case .gain:
            return Resource.allCases.contains { raid.amount($0) > 0 && nest.resource($0) < maxResource(of: nest) }
        case .push:
            return pushTarget(s) != nil
        case .climb:
            return !beesOnTracks(of: raid.track, player: nest).isEmpty
        case .flyAll:
            return nest.bees.contains(.home) && openMeadow(s) != nil
        }
    }

    func doRaid(_ raid: Raid, _ s: inout GameState) {
        guard let solo = s.solo else { return }
        switch raid.kind {
        case .lose, .steal:
            for r in Resource.allCases where raid.amount(r) > 0 {
                let n = min(raid.amount(r), s.players[solo.player].resource(r))
                guard n > 0 else { continue }
                pay(n, r, seat: solo.player, in: &s)
                s.solo?.log.append(.youLost(r, n, stolen: raid.kind == .steal))
                if raid.kind == .steal { nestGains(n, r, &s) }
            }
        case .gain:
            for r in Resource.allCases where raid.amount(r) > 0 { nestGains(raid.amount(r), r, &s) }
        case .push:
            guard let b = pushTarget(s), case .track(let m, let step) = s.players[solo.player].bees[b] else { return }
            let to = max(0, step - raid.steps)
            s.players[solo.player].bees[b] = .track(m, step: to)
            s.solo?.log.append(.pushed(bee: b, meadow: m, toStep: to))
        case .climb:
            if let track = raid.track { waspsClimb(track, &s) }
        case .flyAll:
            while s.players[solo.nest].bees.contains(.home), waspFlies(&s) {}
        }
    }

    /// The bee a raid pushes down: yours that's closest to claiming its meadow (fewest steps
    /// left), lowest-numbered on a tie. Only bees above the bottom step can slip.
    func pushTarget(_ s: GameState) -> Int? {
        guard let solo = s.solo else { return nil }
        let bees = s.players[solo.player].bees
        let candidates = bees.indices.compactMap { b -> (Int, Int)? in
            guard case .track(let m, let step) = bees[b], step > 0 else { return nil }
            return (b, length(m) - step)
        }
        return candidates.min { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }?.0
    }

    // MARK: - Showing the nest's turn

    /// Does what `event` records to `s`, so the app can show the nest's turn a step at a time:
    /// start from the state before the move that set the nest going and replay the new events
    /// in order, and the meadows, wasps, bees, Nectar, Pollen and levels end up as the engine left
    /// them. (Whose turn it is and the next dice don't change here.)
    public func replay(_ event: NestEvent, on s: inout GameState) {
        guard let solo = s.solo else { return }
        let nest = solo.nest, you = solo.player
        switch event {
        case .rolled(let die, let face):
            if s.active != nest { s.active = nest; s.dice = [] }
            if die >= s.dice.count { s.dice.append(Die(face: face)) } else { s.dice[die].face = face }
        case .rerolled(let die, let face):
            for (r, n) in cards.paperNest.rerollCost { pay(n, r, seat: you, in: &s) }
            if s.dice.indices.contains(die) { s.dice[die].face = face }
        case .discarded(let die):
            if s.dice.indices.contains(die) { s.dice[die].used = true; s.dice[die].spent = true }
        case .acted(let die, _):
            if s.dice.indices.contains(die) { s.dice[die].used = true }
        case .flew(let w, let m):
            s.players[nest].bees[w] = .track(m, step: 0)
        case .climbed(let w, let m, let step):
            s.players[nest].bees[w] = .track(m, step: step)
        case .claimed(let m):
            claim(m, seat: nest, in: &s)
        case .gained(let r, let n):
            gain(n, r, seat: nest, in: &s)
        case .youLost(let r, let n, _):
            pay(n, r, seat: you, in: &s)
        case .pushed(let b, let m, let step):
            s.players[you].bees[b] = .track(m, step: step)
        case .grew(let level):
            s.players[nest].nectar = 0
            s.players[nest].level = min(level, cards.paperNest.strengths[s.players[nest].nestStrength!].levels.count - 1)
        case .swarm:
            s.players[nest].pollen = 0
        case .swarmActed, .swarmFizzled:
            break
        case .watched(let w, let cost):
            pay(cost, .pollen, seat: you, in: &s)
            // used up, so it leaves your hive as the wasps' turn plays out
            if s.watchesUsedUp == true, let all = s.watches, all.indices.contains(you) { s.watches![you] = all[you].removingOne(w) }
            resolve(w.effect, face: w.face, ctx: PowerContext(seat: you, die: nil, depth: 0), in: &s)
        }
    }

    // MARK: - Winning

    /// In a solo game, reaching the target ends the game at once: you win, or the wasps do.
    func checkSoloTarget(_ s: inout GameState, actor: Int) {
        guard let solo = s.solo else { return }
        let you = targetScore(solo.player, in: s) >= cards.target
        let nest = targetScore(solo.nest, in: s) >= cards.target
        guard you || nest else { return }
        if s.firstToTarget == nil { s.firstToTarget = you && (actor == solo.player || !nest) ? solo.player : solo.nest }
        let youFirst = you && (!nest || actor == solo.player)
        finish(&s, solo: youFirst ? .youReachedTarget : .nestReachedTarget)
    }
}

extension Engine {
    /// The words for the raid a Tend the Garden wasp die makes now (from cards.json).
    public func currentRaidText(_ s: GameState) -> String? {
        guard let solo = s.solo, let n = s.players[solo.nest].nestStrength else { return nil }
        return nestLevel(n, s.players[solo.nest].level).text
    }
}

extension Engine {
    /// What a wasp die with this face would do now, on its own (no follow, no end of turn),
    /// for the app to say before you choose whether to reroll it.
    public func waspPreview(_ face: Face, in s: GameState) -> GameState {
        var copy = s
        if waspCanUse(face, copy) { waspAct(face, &copy) }
        return copy
    }
}
