import Foundation

// Watch tokens: following without stopping the game.
//
// In a watch game nobody is asked to follow while someone else plays. Instead each hive keeps a
// watch: one face and exactly what it does ("Dance: my bee on Clover climbs", "Garden: grow,
// paying Nectar"). Every time another hive uses a die with that face, the watch goes off on its
// own, right after their die: the watcher pays the follow cost in Pollen and it happens. It
// doesn't go off if they can't pay or what it names can't be done right now.
//
// A watch stays set until its hive changes it (online, until it goes off: then it's used up and
// its owner sets another). Changing is free, can be done at any time, and
// counts at once, in the middle of someone else's turn too: as at the table, you keep an eye on
// every die the others roll. A player who follows along has an edge on one who only drops in for
// their own turn, which is the point: it pays to keep playing.
//
// Everyone's watch is on the table for all to see, so the strategy of following stays: before
// using a Dance, the active player can see that Heather's watch would climb her bee onto a claim.

/// One hive's watch: the face it waits for and what it does then.
public struct Watch: Codable, Hashable, Sendable {
    public var face: Face
    /// Fly (no meadow power), gather, climb, or grow.
    public var effect: Effect
    /// For a climb: the meadow whose track the bee was on when the watch was set. It only climbs
    /// there, so a bee that has moved on (or come home after a claim) doesn't climb somewhere else.
    public var meadow: Int? = nil

    public init(face: Face, effect: Effect, meadow: Int? = nil) {
        self.face = face
        self.effect = effect
        self.meadow = meadow
    }
}

/// A watch that went off this turn, for the app to show.
public struct WatchFire: Codable, Hashable, Sendable {
    public var seat: Int
    public var watch: Watch
    /// Pollen it cost.
    public var cost: Int
}

extension GameState {
    /// A game played with watch tokens instead of asking each player to follow.
    public var usesWatches: Bool { watches != nil }

    /// `seat`'s watch, if they have one set.
    public func watch(of seat: Int) -> Watch? { watches?[seat] }
}

extension Engine {
    /// The watches `seat` could set now. Everything a die could do except meadow powers (which
    /// need choices made when they happen); growing is offered whether or not they can pay yet.
    public func watchOptions(for seat: Int, in s: GameState) -> [Watch] {
        guard s.usesWatches, !s.players[seat].isNest else { return [] }
        var out: [Watch] = []
        for face in Face.allCases {
            if face == .garden {
                if growCost(seat, s) != nil {
                    out += Resource.allCases.map { Watch(face: .garden, effect: .grow(pay: $0)) }
                }
                continue
            }
            for e in effects(for: face, seat: seat, in: s) {
                switch e {
                case .fly(_, _, nil), .gather: out.append(Watch(face: face, effect: e))
                case .advance(let b): out.append(Watch(face: face, effect: e, meadow: s.players[seat].bees[b].meadow))
                default: break
                }
            }
        }
        return out
    }

    /// The watch actions open to `seat` now, whether or not it's their turn: set any option, or
    /// clear the one they have.
    public func watchActions(for seat: Int, in s: GameState) -> [Action] {
        guard s.usesWatches, canChangeWatches(seat, s) else { return [] }
        let current = s.watch(of: seat)
        return watchOptions(for: seat, in: s).filter { $0 != current }.map { .watch($0) }
            + (current != nil ? [.watch(nil)] : [])
    }

    /// Watches can be changed once the missions are kept, until the game is over.
    private func canChangeWatches(_ seat: Int, _ s: GameState) -> Bool {
        guard s.players.indices.contains(seat), !s.players[seat].isNest else { return false }
        switch s.phase {
        case .playing, .following, .waspDie: return true
        case .choosingMission, .over: return false
        }
    }

    func canSetWatch(_ w: Watch?, by seat: Int, in s: GameState) -> Bool {
        guard s.usesWatches, canChangeWatches(seat, s) else { return false }
        guard let w else { return s.watch(of: seat) != nil }
        return watchOptions(for: seat, in: s).contains(w)
    }

    /// Whether `w` would go off for `seat` if another hive used its face now: they have the Pollen
    /// to pay, and what it does can be done once they've paid. The app grays out the options that
    /// wouldn't (no Pollen, a grow they can't afford yet).
    public func watchCanGoOff(_ w: Watch, seat: Int, in s: GameState) -> Bool {
        guard s.players.indices.contains(seat) else { return false }
        let cost = rules.followCost
        return s.players[seat].pollen >= cost && stillAimed(w, seat: seat, in: s)
            && followEffects(w.face, seat: seat, cost: cost, in: s).contains(w.effect)
    }

    /// The ones of `watches` that could go off now (`watchCanGoOff` for each, but what a face can
    /// do when followed is worked out once per face, not once per watch).
    public func watchesThatCanGoOff(_ watches: [Watch], seat: Int, in s: GameState) -> [Watch] {
        let cost = rules.followCost
        guard s.players.indices.contains(seat), s.players[seat].pollen >= cost else { return [] }
        var open: [Face: [Effect]] = [:]
        return watches.filter { w in
            guard stillAimed(w, seat: seat, in: s) else { return false }
            if open[w.face] == nil { open[w.face] = followEffects(w.face, seat: seat, cost: cost, in: s) }
            return open[w.face]!.contains(w.effect)
        }
    }

    /// A climb watch only goes off while its bee is still on the meadow it was set for.
    func stillAimed(_ w: Watch, seat: Int, in s: GameState) -> Bool {
        guard case .advance(let b) = w.effect, let m = w.meadow else { return true }
        return s.players[seat].bees.indices.contains(b) && s.players[seat].bees[b].isOnTrack(of: m)
    }

    /// After the active player uses a die with `face`, every watch on that face goes off, in seat
    /// order after them. Each is checked against the game as it is by then: an earlier watch can
    /// claim a meadow and send bees home.
    func fireWatches(_ face: Face, free: Bool, in s: inout GameState) {
        let n = s.players.count
        let cost = followCost(free: free, s)
        for seat in (1..<n).map({ (s.active + $0) % n }) {
            guard let w = s.watch(of: seat), w.face == face, s.players[seat].pollen >= cost,
                  stillAimed(w, seat: seat, in: s),
                  followEffects(face, seat: seat, cost: cost, in: s).contains(w.effect) else { continue }
            s.players[seat].pollen -= cost
            s.players[seat].stats.follows += 1
            if !s.followedBy.contains(seat) { s.followedBy.append(seat) }
            resolve(w.effect, face: face, ctx: PowerContext(seat: seat, die: nil, depth: 0), in: &s)
            s.watchFires = (s.watchFires ?? []) + [WatchFire(seat: seat, watch: w, cost: cost)]
            if s.watchesUsedUp == true { s.watches![seat] = nil }
            checkTarget(&s, actor: seat)
        }
    }
}
