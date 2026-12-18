import Foundation

// Watch tokens: following without stopping the game.
//
// In a watch game nobody is asked to follow while someone else plays. Instead each hive keeps
// watches: each one a face and exactly what it does ("Dance: my bee on Clover climbs", "Garden:
// grow, paying Nectar"). When another hive uses a die with that face, one of them goes off on its
// own, right after their die: the watcher pays the follow cost in Pollen and it happens. It
// doesn't go off if they can't pay or what it names can't be done right now.
//
// Watches stack: a hive may keep one for every follow cost of Pollen it holds (3 Pollen, 3
// watches), several on the same face too (two Dance watches climbing the same bee, or two
// different bees). Each die another hive uses sets off at most one watch of each hive, the first
// set of those that can go off, so two Dance watches go off on two Dance dice.
//
// Pass-and-play, watches stay set until their hive changes them. Online and against the Paper
// Nest, a watch is used up when it goes off and its owner sets another. Changing is free, can be done at any time, and
// counts at once, in the middle of someone else's turn too: as at the table, you keep an eye on
// every die the others roll. A player who follows along has an edge on one who only drops in for
// their own turn, which is the point: it pays to keep playing.
//
// Watches are secret (the app shows each player only their own); one going off is seen by all.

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

/// One hive's watches, oldest first. Reads a single watch or none too (saved games and watch
/// server data from before watches stacked), and always writes a list.
public struct WatchStack: Codable, Hashable, Sendable, ExpressibleByArrayLiteral {
    public var list: [Watch]

    public init(_ list: [Watch] = []) { self.list = list }
    public init(arrayLiteral elements: Watch...) { list = elements }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { list = [] } else if let many = try? c.decode([Watch].self) { list = many } else {
            list = [try c.decode(Watch.self)]
        }
    }

    /// None is written as null and one as a single watch, the way apps from before stacking
    /// read them, so a game still opens on an older app until someone holds two.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch list.count {
        case 0: try c.encodeNil()
        case 1: try c.encode(list[0])
        default: try c.encode(list)
        }
    }

    /// The list with one `w` taken out (the one that went off).
    public func removingOne(_ w: Watch) -> WatchStack {
        var out = list
        if let i = out.firstIndex(of: w) { out.remove(at: i) }
        return WatchStack(out)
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

    /// `seat`'s watches, oldest first.
    public func watches(of seat: Int) -> [Watch] {
        guard let w = watches, w.indices.contains(seat) else { return [] }
        return w[seat].list
    }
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

    /// What one watch costs when it goes off (the Paper Nest's own price in a solo game).
    public func watchCost(_ s: GameState) -> Int {
        s.solo != nil ? cards.paperNest.followCost : rules.followCost
    }

    /// How many watches `seat` may keep: one for every watch's cost of Pollen they hold.
    public func maxWatches(for seat: Int, in s: GameState) -> Int {
        guard s.players.indices.contains(seat) else { return 0 }
        return s.players[seat].pollen / max(1, watchCost(s))
    }

    /// The watch actions open to `seat` now, whether or not it's their turn: add any option while
    /// they have the Pollen for one more, take one away, or clear them all. (The app sets the
    /// whole list at once; these are the single steps, for the computer players and tests.)
    public func watchActions(for seat: Int, in s: GameState) -> [Action] {
        guard s.usesWatches, canChangeWatches(seat, s) else { return [] }
        let current = s.watches(of: seat)
        var out: [Action] = []
        if current.count < maxWatches(for: seat, in: s) {
            out += watchOptions(for: seat, in: s).map { .watches(current + [$0]) }
        }
        for i in current.indices {
            var less = current
            less.remove(at: i)
            if !out.contains(.watches(less)) { out.append(.watches(less)) }
        }
        if current.count > 1 { out.append(.watches([])) }
        return out
    }

    /// Watches can be changed once the missions are kept, until the game is over.
    private func canChangeWatches(_ seat: Int, _ s: GameState) -> Bool {
        guard s.players.indices.contains(seat), !s.players[seat].isNest else { return false }
        switch s.phase {
        case .playing, .following, .waspDie: return true
        case .choosingMission, .over: return false
        }
    }

    /// A new list of watches is fine if it's no longer than the Pollen allows (or than the list
    /// already set: Pollen spent since doesn't take watches away), and each watch in it is one
    /// that can be set now or was already set.
    func canSetWatches(_ list: [Watch], by seat: Int, in s: GameState) -> Bool {
        guard s.usesWatches, canChangeWatches(seat, s) else { return false }
        let current = s.watches(of: seat)
        guard list != current, list.count <= max(current.count, maxWatches(for: seat, in: s)) else { return false }
        var kept = current
        var options: [Watch]? = nil
        for w in list {
            if let i = kept.firstIndex(of: w) { kept.remove(at: i); continue }
            if options == nil { options = watchOptions(for: seat, in: s) }
            if !options!.contains(w) { return false }
        }
        return true
    }

    /// Whether `w` would go off for `seat` if another hive used its face now: they have the Pollen
    /// to pay, and what it does can be done once they've paid. The app grays out the options that
    /// wouldn't (no Pollen, a grow they can't afford yet).
    public func watchCanGoOff(_ w: Watch, seat: Int, in s: GameState) -> Bool {
        guard s.players.indices.contains(seat) else { return false }
        let cost = watchCost(s)
        return s.players[seat].pollen >= cost && stillAimed(w, seat: seat, in: s)
            && followEffects(w.face, seat: seat, cost: cost, in: s).contains(w.effect)
    }

    /// The ones of `watches` that could go off now (`watchCanGoOff` for each, but what a face can
    /// do when followed is worked out once per face, not once per watch).
    public func watchesThatCanGoOff(_ watches: [Watch], seat: Int, in s: GameState) -> [Watch] {
        let cost = watchCost(s)
        guard s.players.indices.contains(seat), s.players[seat].pollen >= cost else { return [] }
        var open: [Face: [Effect]] = [:]
        return watches.filter { w in
            guard stillAimed(w, seat: seat, in: s) else { return false }
            if open[w.face] == nil { open[w.face] = followEffects(w.face, seat: seat, cost: cost, in: s) }
            return open[w.face]!.contains(w.effect)
        }
    }

    /// `seat`'s watches that can never go off again: climb watches set for a meadow that is no
    /// longer on the table (it was claimed, and every bee on it flew home).
    public func expiredWatches(of seat: Int, in s: GameState) -> [Watch] {
        s.watches(of: seat).filter { w in
            guard case .advance = w.effect, let m = w.meadow else { return false }
            return !s.table.contains(m)
        }
    }

    /// A climb watch only goes off while its bee is still on the meadow it was set for.
    func stillAimed(_ w: Watch, seat: Int, in s: GameState) -> Bool {
        guard case .advance(let b) = w.effect, let m = w.meadow else { return true }
        return s.players[seat].bees.indices.contains(b) && s.players[seat].bees[b].isOnTrack(of: m)
    }

    /// After the active player uses a die with `face`, one watch of each other hive on that face
    /// goes off (the first set that can), in seat order after them. Each is checked against the
    /// game as it is by then: an earlier watch can claim a meadow and send bees home.
    func fireWatches(_ face: Face, free: Bool, in s: inout GameState) {
        let n = s.players.count
        let cost = s.solo != nil ? (free ? 0 : watchCost(s)) : followCost(free: free, s)
        for seat in (1..<n).map({ (s.active + $0) % n }) {
            guard s.players[seat].pollen >= cost else { continue }
            let stack = s.watches(of: seat)
            guard stack.contains(where: { $0.face == face }) else { continue }
            let open = followEffects(face, seat: seat, cost: cost, in: s)
            guard let i = stack.firstIndex(where: { $0.face == face && stillAimed($0, seat: seat, in: s) && open.contains($0.effect) })
            else { continue }
            let w = stack[i]
            s.players[seat].pollen -= cost
            s.players[seat].stats.follows += 1
            if !s.followedBy.contains(seat) { s.followedBy.append(seat) }
            resolve(w.effect, face: face, ctx: PowerContext(seat: seat, die: nil, depth: 0), in: &s)
            s.watchFires = (s.watchFires ?? []) + [WatchFire(seat: seat, watch: w, cost: cost)]
            s.solo?.log.append(.watched(w, cost: cost))
            if s.watchesUsedUp == true {
                var left = stack
                left.remove(at: i)
                s.watches![seat] = WatchStack(left)
            }
            checkTarget(&s, actor: seat)
        }
    }
}
