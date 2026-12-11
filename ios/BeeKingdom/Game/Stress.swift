#if DEBUG
import Foundation
import BeeKingdomCore

/// -stress N: plays N random games without drawing them and times, at every position, what the
/// screens work out there (the moves of each die, their wording, the cards and lists they're
/// shown on). Prints the slowest of each, to find positions that would make the game lag.
extension GameSession {
    static func stress(cards: CardSet, games: Int) {
        let clock = ContinuousClock()
        struct Worst { var seconds = 0.0; var n = 0; var at = ""; var total = 0.0; var runs = 0; var over = 0 }
        var worst: [String: Worst] = [:]
        var where_ = ""
        func timed<T>(_ label: String, n: Int = 0, _ work: () -> T) -> T {
            var out: T!
            let d = clock.measure { out = work() }
            let s = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
            var w = worst[label] ?? Worst()
            w.total += s; w.runs += 1
            if s > 0.05 { w.over += 1 }
            if s > w.seconds { w.seconds = s; w.n = n; w.at = where_ }
            worst[label] = w
            return out
        }
        func secs(_ s: Double) -> String { String(format: "%8.1f ms", s * 1000) }

        var rng = SystemRandomNumberGenerator()
        var positions = 0, mostMoves = 0
        for g in 0..<games {
            let seed = UInt64(1000 + g)
            let hives = cards.hives.map(\.id).shuffled(using: &rng)
            let session: GameSession
            let kind: String
            if g % 3 == 0 {
                let n = 2 + (g / 3) % 3
                kind = "\(n) players\(g % 2 == 0 ? ", watches" : "")"
                session = .new(cards: cards, players: (0..<n).map { ("P\($0)", hives[$0]) }, watches: g % 2 == 0, seed: seed, saving: false)
            } else {
                kind = "solo \(g % 4)"
                session = .newSolo(cards: cards, name: "P0", hive: hives[0], strength: g % 4, seed: seed, saving: false)
            }
            let engine = session.engine
            var state = session.state
            var steps = 0
            while state.result == nil, let seat = state.decider, steps < 3000 {
                steps += 1; positions += 1
                where_ = "game \(g) (\(kind), seed \(seed)) move \(steps) turn \(state.turn) table \(state.table)"
                let s = GameSession(engine: engine, names: session.names, state: state, viewer: seat)
                s.savesToDisk = false
                let d = s.describer
                let legal = timed("legal moves") { s.legal(for: seat) }
                mostMoves = max(mostMoves, legal.count)
                _ = timed("usable faces", n: legal.count) { s.usableFaces(in: legal) }

                func screens(_ choices: [Choice], face: Face?, _ tag: String) {
                    // The deck: a card per meadow, each with its own moves.
                    var pages: [String: [Choice]] = [:]
                    timed("\(tag): cards", n: choices.count) {
                        for c in choices where c.doesSomething {
                            let key: String
                            switch MoveWords.effect(c.action) {
                            case .fly(_, let to, _)?:
                                switch to {
                                case .flower(let m), .track(let m): key = "m\(m)"
                                case .home: key = "die"
                                }
                            case .advance(let bee)?:
                                let bees = state.players[seat].bees
                                key = (bees.indices.contains(bee) ? bees[bee].meadow : nil).map { "m\($0)" } ?? "die"
                            case .usePower(let m, _)?: key = "m\(m)"
                            default: key = "die"
                            }
                            pages[key, default: []].append(c)
                        }
                    }
                    for (_, page) in pages {
                        // What PageMoves works out when a card is drawn, then as each step is picked.
                        timed("\(tag): card's moves", n: page.count) {
                            let live = page.filter(\.doesSomething)
                            let paths = live.map { MoveWords.steps(for: $0, alone: live.count == 1) }
                            var path: [String] = []
                            var open = Array(live.indices)
                            while let next = open.first(where: { paths[$0].count > path.count }) {
                                _ = Set(open.compactMap { paths[$0].count > path.count ? paths[$0][path.count] : nil })
                                path.append(paths[next][path.count])
                                open = open.filter { paths[$0].starts(with: path) }
                            }
                        }
                        _ = timed("\(tag): card's labels", n: page.count) { MoveWords.labels(for: page, face: face, describer: d) }
                    }
                    // The list (ChoicePicker): the options at each level down the first branch.
                    timed("\(tag): list", n: choices.count) {
                        var prefix: [String] = []
                        while true {
                            let live = choices.filter(\.doesSomething)
                            let k = prefix.count
                            let matching = live.filter { $0.path.count > k && Array($0.path.prefix(k)) == prefix }
                            var order: [String] = []
                            var groups: [String: Int] = [:]
                            for c in matching {
                                if groups[c.path[k]] == nil { order.append(c.path[k]) }
                                groups[c.path[k], default: 0] += 1
                            }
                            _ = Step.prompt(for: order); _ = Step.kind(of: order)
                            guard let first = order.first, prefix.count < 12 else { break }
                            prefix.append(first)
                        }
                    }
                }

                switch state.phase {
                case .playing:
                    var faces = Set<Face>()
                    for i in state.dice.indices where !state.dice[i].used && faces.insert(state.dice[i].face).inserted {
                        let face = state.dice[i].face
                        let actions = legal.filter { if case .useDie(let j, _) = $0 { j == i } else { false } }
                        guard !actions.isEmpty else { continue }
                        let choices = timed("die: choices", n: actions.count) {
                            s.choices(actions, seat: seat) { a in
                                if case .useDie(_, let e) = a { return d.steps(e, face: face, seat: seat) }
                                return []
                            }
                        }
                        screens(choices, face: face, "die")
                        if let a = actions.randomElement(using: &rng) {
                            _ = timed("die: wasted warning", n: actions.count) { s.wastedWarning(a, by: seat) }
                        }
                        _ = timed("die: why nothing") { d.whyNothing(face, seat: seat) }
                    }
                case .following(let face, _, _):
                    let follows = timed("follow: useful follows", n: legal.count) { s.usefulFollows(for: seat) }
                    let choices = timed("follow: choices", n: follows.count) {
                        s.choices(follows, seat: seat) { a in
                            if case .follow(let e) = a { return d.steps(e, face: face, seat: seat) }
                            return []
                        }.filter(\.doesSomething)
                    }
                    screens(choices, face: face, "follow")
                default:
                    break
                }
                if state.usesWatches {
                    for p in state.players.indices {
                        let options = timed("watch: options") { engine.watchOptions(for: p, in: state) }
                        _ = timed("watch: wording", n: options.count) { options.map { d.watchText($0, seat: p) } }
                    }
                }
                for p in state.players.indices { _ = timed("hive: stage") { d.stage(seat: p, full: true) } }

                // On to the next position: mostly dice and follows, so games get somewhere.
                let strong = legal.filter { a in
                    switch a {
                    case .useDie, .follow, .grow: true
                    default: false
                    }
                }
                let pick = (!strong.isEmpty && Int.random(in: 0..<10, using: &rng) < 8 ? strong : legal).randomElement(using: &rng)
                guard let pick, let next = timed("making the move", n: legal.count, { try? engine.apply(pick, by: seat, to: state) }) else { break }
                state = next
            }
        }
        print("STRESS \(games) games, \(positions) positions, most legal moves at once \(mostMoves)")
        print("STRESS worst        mean      >50ms  moves  what / where the worst was")
        for (label, w) in worst.sorted(by: { $0.value.seconds > $1.value.seconds }) {
            print("STRESS \(secs(w.seconds)) \(secs(w.total / Double(max(w.runs, 1)))) \(String(format: "%5d", w.over)) \(String(format: "%6d", w.n))  \(label)  @ \(w.at)")
        }
    }
}
#endif
