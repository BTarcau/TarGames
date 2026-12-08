import Foundation

/// What a meadow's power does. The wording players see is the `power` text in cards.json; this is
/// the same power in a form the engine can play. `MeadowPowers.table` gives each meadow its power.
public enum Power: Hashable, Sendable {
    /// Gain this much.
    case gain(Resource, Int)
    /// Gain 2; every other hive gains 1.
    case gainAndShare(Resource)
    /// Pay `pay` to gain `gain`.
    case trade(pay: Resource, Int, gain: Resource, Int)
    /// Turn any amount of one resource into the other, 1 for 1.
    case convert(from: Resource, to: Resource)
    /// Once a turn, take 1 from another hive.
    case steal(Resource)
    /// One of your bees goes `steps` up a track (of `track`, or any), paying `cost` if set.
    case advance(ClaimTrack?, steps: Int, cost: Cost?)
    /// Another hive's bee goes `steps` back down a track (of `track`, or any), paying `cost` if set.
    case pushBack(ClaimTrack?, steps: Int, cost: Cost?)
    /// Bees of two different other hives go 1 step back down, for a cost.
    case pushTwo(cost: Cost)
    /// Fly two of your bees, for a cost.
    case flyTwo(cost: Cost)
    /// A bee on a claim track moves to another meadow's track, keeping its steps.
    case moveKeepingSteps
    /// A bee on a claim track comes home; gain Nectar or Pollen equal to its steps.
    case callHome
    /// One of your bees 1 step down so another of yours goes 1 step up.
    case shiftSteps
    /// Grow your hive paying with Nectar, Pollen or a mix.
    case growMixed
    /// Reroll any unused dice for free.
    case freeReroll
    /// Turn an unused die to any face.
    case setFace
    /// Use one of your used dice again.
    case reuseDie
    /// Set aside 2 unused dice to gain 2 Nectar and 2 Pollen.
    case setAside
    /// Gain 1 for each hive that followed you this turn.
    case perFollower(Resource)
    /// Gain 1 for each of your bees at home.
    case perBeeHome(Resource)
    /// Every hive moves a bee 1 step up; you move yours 2.
    case everyoneAdvances
    /// Pay another hive 1 to use the power of one of their claimed meadows.
    case borrow(pay: Resource)
    /// Use the power of a meadow on the table.
    case useTable
    /// Swap a table meadow with no bees on it for a new one; the old one goes to the bottom of the deck.
    case swapMeadow
    /// Take any action; others may follow it for free.
    case anyAction
    /// Always on: others pay 2 Pollen to follow you.
    case dearFollows
    /// Always on: while your hive is the smallest, growing costs 1 less.
    case smallHiveDiscount

    public struct Cost: Hashable, Sendable {
        public let resource: Resource
        public let amount: Int
        public init(_ resource: Resource, _ amount: Int) { self.resource = resource; self.amount = amount }
    }

    /// Always-on powers do their work by themselves and can't be used with Tend the Garden.
    public var isAlwaysOn: Bool { self == .dearFollows || self == .smallHiveDiscount }

    /// Powers that contain another action or power. They can't be reached from inside another one,
    /// so a chain of powers always ends.
    public var nests: Bool {
        switch self {
        case .anyAction, .reuseDie, .borrow, .useTable: true
        default: false
        }
    }

    /// Powers that work on the active player's dice, so only on your own turn.
    public var needsDice: Bool {
        switch self {
        case .freeReroll, .setFace, .reuseDie, .setAside: true
        default: false
        }
    }
}

public enum MeadowPowers {
    /// Each meadow's power, by meadow number. The wording is the `power` text in cards.json.
    public static let table: [Int: Power] = [
        1: .gain(.nectar, 1),
        2: .gain(.nectar, 2),
        3: .advance(.buzz, steps: 2, cost: .init(.nectar, 2)),
        4: .moveKeepingSteps,
        5: .advance(nil, steps: 1, cost: nil),
        6: .reuseDie,
        7: .pushTwo(cost: .init(.nectar, 2)),
        8: .steal(.pollen),
        9: .perBeeHome(.pollen),
        10: .smallHiveDiscount,
        11: .gainAndShare(.nectar),
        12: .anyAction,
        13: .shiftSteps,
        14: .perFollower(.nectar),
        15: .everyoneAdvances,
        16: .convert(from: .pollen, to: .nectar),
        17: .pushBack(.buzz, steps: 1, cost: nil),
        18: .borrow(pay: .pollen),
        19: .advance(.buzz, steps: 1, cost: nil),
        20: .flyTwo(cost: .init(.pollen, 2)),
        21: .dearFollows,
        22: .useTable,
        23: .gain(.pollen, 1),
        24: .gainAndShare(.pollen),
        25: .perFollower(.pollen),
        26: .setFace,
        27: .freeReroll,
        28: .pushBack(.waggleDance, steps: 1, cost: nil),
        29: .borrow(pay: .nectar),
        30: .trade(pay: .nectar, 1, gain: .pollen, 2),
        31: .convert(from: .nectar, to: .pollen),
        32: .growMixed,
        33: .pushBack(nil, steps: 2, cost: .init(.pollen, 2)),
        34: .pushBack(nil, steps: 1, cost: nil),
        35: .steal(.nectar),
        36: .advance(.waggleDance, steps: 1, cost: nil),
        37: .swapMeadow,
        38: .advance(.waggleDance, steps: 2, cost: .init(.pollen, 2)),
        39: .setAside,
        40: .callHome,
    ]
}

/// Who is using a power, and from where.
struct PowerContext {
    let seat: Int
    /// The die being used right now (so a power can't touch it), when it's the active player's die.
    let die: Int?
    /// 0 for a power used directly; 1 inside another power (Orange Grove, Linden Lane, …).
    let depth: Int

    /// Whether the user is the active player on their own turn, with dice to work on.
    func hasDice(_ s: GameState) -> Bool { s.phase == .playing && s.active == seat }
}

extension Engine {
    /// Whether the power of meadow `m` can be offered in this context at all.
    func usable(_ m: Int, _ ctx: PowerContext, _ s: GameState) -> Power? {
        guard let p = power(of: m), !p.isAlwaysOn else { return nil }
        if ctx.depth > 0 && p.nests { return nil }
        if p.needsDice && !ctx.hasDice(s) { return nil }
        return p
    }

    /// Every way the power of meadow `m` can be used. Empty when it can't be used now.
    func targets(_ m: Int, _ ctx: PowerContext, _ s: GameState) -> [PowerTarget] {
        guard let power = usable(m, ctx, s) else { return [] }
        let me = s.players[ctx.seat]
        let others = s.players.indices.filter { $0 != ctx.seat }
        func afford(_ c: Power.Cost?) -> Bool { c.map { me.resource($0.resource) >= $0.amount } ?? true }
        let unused = s.dice.indices.filter { !s.dice[$0].used && $0 != ctx.die }

        switch power {
        case .gain, .gainAndShare, .perBeeHome, .perFollower:
            return [.nothing]
        case .trade(let pay, let n, _, _):
            return me.resource(pay) >= n ? [.nothing] : []
        case .convert(let from, _):
            return me.resource(from) > 0 ? (1...me.resource(from)).map { .amount($0) } : []
        case .steal(let r):
            if s.onceUsed.contains(ctx.seat * 100 + m) { return [] }
            return others.filter { s.players[$0].resource(r) > 0 }.map { .hive($0) }
        case .advance(let kind, _, let cost):
            return afford(cost) ? beesOnTracks(of: kind, player: me).map { .bee($0) } : []
        case .pushBack(let kind, _, let cost):
            return afford(cost) ? others.flatMap { o in pushable(kind, s.players[o]).map { .otherBee(seat: o, bee: $0) } } : []
        case .pushTwo(let cost):
            guard afford(cost) else { return [] }
            var out: [PowerTarget] = []
            for (i, a) in others.enumerated() {
                for b in others[(i + 1)...] {
                    for x in pushable(nil, s.players[a]) {
                        for y in pushable(nil, s.players[b]) { out.append(.otherBees(seat: a, bee: x, seat2: b, bee2: y)) }
                    }
                }
            }
            return out
        case .flyTwo(let cost):
            guard afford(cost) else { return [] }
            var out: [PowerTarget] = []
            let order = beesHomeFirst(me)
            for (i, a) in order.enumerated() {
                for b in order[(i + 1)...] {
                    // One bee per track and per flower, judged on where the bees end up: the others
                    // (not these two) hold their places, and the two can't both go to the same one.
                    let held = Set(me.bees.indices.compactMap { i -> Int? in
                        guard i != a, i != b, case .track(let m, _) = me.bees[i] else { return nil }
                        return m
                    })
                    let heldFlowers = Set(me.bees.indices.compactMap { i -> Int? in
                        guard i != a, i != b, case .flower(let m) = me.bees[i] else { return nil }
                        return m
                    })
                    func open(_ d: Destination) -> Bool {
                        switch d {
                        case .track(let m): !held.contains(m)
                        case .flower(let m): !heldFlowers.contains(m)
                        case .home: true
                        }
                    }
                    let d1s = destinations(from: me.bees[a], in: s).filter(open)
                    let d2s = destinations(from: me.bees[b], in: s).filter(open)
                    for d1 in d1s {
                        for d2 in d2s {
                            if case .track(let m1) = d1, case .track(let m2) = d2, m1 == m2 { continue }
                            if case .flower(let m1) = d1, case .flower(let m2) = d2, m1 == m2 { continue }
                            out.append(.flyTwo(bee: a, to: d1, bee2: b, to2: d2))
                        }
                    }
                }
            }
            return out
        case .moveKeepingSteps:
            return me.bees.indices.flatMap { b -> [PowerTarget] in
                guard case .track(let from, let step) = me.bees[b] else { return [] }
                // Only to a track long enough that the bee doesn't claim on arrival.
                // Not to a track another of your bees is on: one bee per track.
                return s.table.filter { m in
                    m != from && step < length(m) && !me.bees.contains { $0.isOnTrack(of: m) }
                }.map { .move(bee: b, to: $0) }
            }
        case .callHome:
            return beesOnTracks(of: nil, player: me).flatMap { b in Resource.allCases.map { .callHome(bee: b, gain: $0) } }
        case .shiftSteps:
            let onTracks = beesOnTracks(of: nil, player: me)
            return onTracks.flatMap { down -> [PowerTarget] in
                guard case .track(_, let step) = me.bees[down], step > 0 else { return [] }
                return onTracks.filter { $0 != down }.map { .bees(down: down, up: $0) }
            }
        case .growMixed:
            guard let cost = growCost(ctx.seat, s) else { return [] }
            let low = max(0, cost - me.pollen), high = min(me.nectar, cost)
            return low <= high ? (low...high).map { .grow(nectar: $0) } : []
        case .freeReroll:
            return subsets(of: unused).map { .dice($0) }
        case .setFace:
            return unused.flatMap { d in Face.allCases.filter { $0 != s.dice[d].face }.map { .setDie(d, $0) } }
        case .setAside:
            var out: [PowerTarget] = []
            for (i, a) in unused.enumerated() { for b in unused[(i + 1)...] { out.append(.dice([a, b])) } }
            return out
        case .reuseDie:
            let inner = PowerContext(seat: ctx.seat, die: ctx.die, depth: 1)
            return s.dice.indices.filter { s.dice[$0].used && !s.dice[$0].spent && $0 != ctx.die }.flatMap { d in
                effects(for: s.dice[d].face, ctx: inner, in: s).map { .reuse(die: d, $0) }
            }
        case .everyoneAdvances:
            let mine = beesOnTracks(of: nil, player: me)
            return mine.isEmpty ? [.nothing] : mine.map { .bee($0) }
        case .borrow(let pay):
            guard me.resource(pay) >= 1 else { return [] }
            let inner = PowerContext(seat: ctx.seat, die: ctx.die, depth: 1)
            var paid = s
            return others.flatMap { o -> [PowerTarget] in
                // Choices are worked out after paying, since paying changes what you can afford.
                paid = s
                transfer(1, pay, from: ctx.seat, to: o, in: &paid)
                return s.players[o].claimed.flatMap { cm in targets(cm, inner, paid).map { .borrow(seat: o, meadow: cm, $0) } }
            }
        case .useTable:
            let inner = PowerContext(seat: ctx.seat, die: ctx.die, depth: 1)
            return s.table.flatMap { tm in targets(tm, inner, s).map { .table(meadow: tm, $0) } }
        case .swapMeadow:
            guard !s.deck.isEmpty else { return [] }
            return s.table.filter { tm in !s.players.contains { $0.bees.contains { $0.meadow == tm } } }.map { .swap(meadow: $0) }
        case .anyAction:
            let inner = PowerContext(seat: ctx.seat, die: ctx.die, depth: 1)
            return Face.allCases.flatMap { f in effects(for: f, ctx: inner, in: s).map { .action(f, $0) } }
        case .dearFollows, .smallHiveDiscount:
            return []
        }
    }

    /// Uses the power of meadow `m`. Returns the face chosen with Orange Grove, which the
    /// others may then follow for free.
    @discardableResult
    func use(_ m: Int, _ target: PowerTarget, _ ctx: PowerContext, _ s: inout GameState) -> Face? {
        guard let power = power(of: m) else { return nil }
        let seat = ctx.seat
        let inner = PowerContext(seat: seat, die: ctx.die, depth: 1)
        func payCost(_ c: Power.Cost?) { if let c { pay(c.amount, c.resource, seat: seat, in: &s) } }

        switch (power, target) {
        case (.gain(let r, let n), _):
            gain(n, r, seat: seat, in: &s)
        case (.gainAndShare(let r), _):
            gain(2, r, seat: seat, in: &s)
            for o in s.players.indices where o != seat { gain(1, r, seat: o, in: &s) }
        case (.trade(let payR, let payN, let gainR, let gainN), _):
            pay(payN, payR, seat: seat, in: &s)
            gain(gainN, gainR, seat: seat, in: &s)
        case (.convert(let from, let to), .amount(let n)):
            pay(n, from, seat: seat, in: &s)
            gain(n, to, seat: seat, in: &s)
        case (.steal(let r), .hive(let o)):
            s.onceUsed.append(seat * 100 + m)
            transfer(1, r, from: o, to: seat, in: &s)
        case (.advance(_, let steps, let cost), .bee(let b)):
            payCost(cost)
            advance(b, steps: steps, seat: seat, in: &s)
        case (.pushBack(_, let steps, let cost), .otherBee(let o, let b)):
            payCost(cost)
            pushBack(seat: o, bee: b, steps: steps, in: &s)
        case (.pushTwo(let cost), .otherBees(let o1, let b1, let o2, let b2)):
            payCost(cost)
            pushBack(seat: o1, bee: b1, steps: 1, in: &s)
            pushBack(seat: o2, bee: b2, steps: 1, in: &s)
        case (.flyTwo(let cost), .flyTwo(let b1, let d1, let b2, let d2)):
            payCost(cost)
            fly(b1, to: d1, seat: seat, in: &s)
            fly(b2, to: d2, seat: seat, in: &s)
        case (.moveKeepingSteps, .move(let b, let to)):
            if case .track(_, let step) = s.players[seat].bees[b] { s.players[seat].bees[b] = .track(to, step: step) }
        case (.callHome, .callHome(let b, let r)):
            if case .track(_, let step) = s.players[seat].bees[b] { gain(step, r, seat: seat, in: &s) }
            s.players[seat].bees[b] = .home
        case (.shiftSteps, .bees(let down, let up)):
            if case .track(let dm, let step) = s.players[seat].bees[down] { s.players[seat].bees[down] = .track(dm, step: step - 1) }
            advance(up, steps: 1, seat: seat, in: &s)
        case (.growMixed, .grow(let n)):
            let cost = growCost(seat, s)!
            pay(n, .nectar, seat: seat, in: &s)
            pay(cost - n, .pollen, seat: seat, in: &s)
            grow(seat, in: &s)
        case (.freeReroll, .dice(let dice)):
            for d in dice { s.dice[d].face = roll(&s.rng) }
        case (.setFace, .setDie(let d, let f)):
            s.dice[d].face = f
        case (.setAside, .dice(let dice)):
            for d in dice { s.dice[d].used = true; s.dice[d].spent = true }
            gain(2, .nectar, seat: seat, in: &s)
            gain(2, .pollen, seat: seat, in: &s)
        case (.reuseDie, .reuse(let d, let effect)):
            resolve(effect, face: s.dice[d].face, ctx: inner, in: &s)
        case (.perFollower(let r), _):
            if ctx.hasDice(s) && s.followsAfterTurn {
                // Following after the turn, so this pays out once they're in.
                s.online!.perFollower.append(r)
            } else {
                gain(ctx.hasDice(s) ? s.followedBy.count : 0, r, seat: seat, in: &s)
            }
        case (.perBeeHome(let r), _):
            gain(s.players[seat].bees.filter { $0 == .home }.count, r, seat: seat, in: &s)
        case (.everyoneAdvances, _):
            if case .bee(let b) = target { advance(b, steps: 2, seat: seat, in: &s) }
            for o in s.players.indices where o != seat {
                // The others' bee closest to claiming its meadow (lowest-numbered on a tie).
                let onTracks = beesOnTracks(of: nil, player: s.players[o])
                let best = onTracks.min { a, b in stepsLeft(s.players[o].bees[a]) < stepsLeft(s.players[o].bees[b]) }
                if let best { advance(best, steps: 1, seat: o, in: &s) }
            }
        case (.borrow(let payR), .borrow(let o, let cm, let t)):
            transfer(1, payR, from: seat, to: o, in: &s)
            use(cm, t, inner, &s)
        case (.useTable, .table(let tm, let t)):
            use(tm, t, inner, &s)
        case (.swapMeadow, .swap(let tm)):
            // The old meadow goes to the bottom of the deck, so swapping never runs the deck down.
            if let i = s.table.firstIndex(of: tm), let next = s.deck.popLast() {
                s.table[i] = next
                s.deck.insert(tm, at: 0)
            }
        case (.anyAction, .action(let f, let effect)):
            resolve(effect, face: f, ctx: inner, in: &s)
            return ctx.depth == 0 && ctx.hasDice(s) ? f : nil
        default:
            break
        }
        return nil
    }

    /// Bees of `p` on a track (of `kind`, or any) that are above the bottom step.
    private func pushable(_ kind: ClaimTrack?, _ p: PlayerState) -> [Int] {
        beesOnTracks(of: kind, player: p).filter { if case .track(_, let step) = p.bees[$0] { step > 0 } else { false } }
    }

    private func stepsLeft(_ spot: Spot) -> Int {
        if case .track(let m, let step) = spot { length(m) - step } else { .max }
    }

    func pushBack(seat: Int, bee: Int, steps: Int, in s: inout GameState) {
        if case .track(let m, let step) = s.players[seat].bees[bee] {
            s.players[seat].bees[bee] = .track(m, step: max(0, step - steps))
        }
    }

    func transfer(_ n: Int, _ r: Resource, from: Int, to: Int, in s: inout GameState) {
        let amount = min(n, s.players[from].resource(r))
        pay(amount, r, seat: from, in: &s)
        gain(amount, r, seat: to, in: &s)
    }
}
