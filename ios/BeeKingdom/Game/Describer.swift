import Foundation
import BeeKingdomCore

/// Words for the engine's moves, so the screens can list any choice the engine offers,
/// including card powers added later, without knowing each one.
struct Describer {
    let engine: Engine
    let state: GameState
    let names: [String]

    // MARK: names

    func faceName(_ f: Face) -> String {
        engine.cards.dice.first { $0.id == f.rawValue }?.name ?? f.rawValue.capitalized
    }

    func faceText(_ f: Face) -> String {
        engine.cards.dice.first { $0.id == f.rawValue }?.text ?? ""
    }

    func meadowName(_ m: Int) -> String { engine.meadow(m).name }

    func resourceName(_ r: Resource) -> String { r == .nectar ? "Nectar" : "Pollen" }

    func levelName(_ level: Int) -> String {
        engine.cards.levels.indices.contains(level) ? engine.cards.levels[level].name : "Level \(level + 1)"
    }

    /// A seat's level name: the hive's, or the Paper Nest's.
    func levelName(seat: Int) -> String {
        let p = state.players[seat]
        return p.isNest ? nestLevelName(p.level) : levelName(p.level)
    }

    func nestLevelName(_ level: Int) -> String {
        let names = engine.cards.paperNest.levelNames
        return names.indices.contains(level) ? names[level] : engine.cards.paperNest.topName
    }

    /// How far up a claim track a bee is: "at the start, 2 climbs to claim" or "1 of 2 climbs".
    /// A bee that joins a track stands at its start; it claims the meadow on its last climb.
    func climbs(_ step: Int, of m: Int) -> String {
        let n = engine.length(m)
        return step == 0 ? "at the start, \(n) \(n == 1 ? "climb" : "climbs") to claim" : "\(step) of \(n) climbs"
    }

    /// Where a bee is, e.g. "at home", "on Lavender Rows' flower", "on the Lavender Rows track, 1 of 3 climbs".
    func spot(_ s: Spot) -> String {
        switch s {
        case .home: "at home"
        case .flower(let m): "on the \(meadowName(m)) flower"
        case .track(let m, let step): "on the \(meadowName(m)) track, \(climbs(step, of: m))"
        }
    }

    /// "Bee at home", or "Mia's bee on the Thyme Rockery flower" for someone else's. Bees in the
    /// same spot are alike, so they get the same words (and the picker shows them once).
    func bee(_ b: Int, of seat: Int, chooser: Int? = nil) -> String {
        let owner = seat == chooser || chooser == nil ? "Bee" : "\(names[seat])'s bee"
        guard state.players.indices.contains(seat), state.players[seat].bees.indices.contains(b) else { return "\(owner) \(b + 1)" }
        return "\(owner) \(spot(state.players[seat].bees[b]))"
    }

    /// The same, as a step that also knows where the bee is, so pickers can show it there.
    func beeStep(_ b: Int, of seat: Int, chooser: Int? = nil) -> String {
        let words = bee(b, of: seat, chooser: chooser)
        guard state.players.indices.contains(seat), state.players[seat].bees.indices.contains(b) else { return words }
        return Step.bee(seat: seat, spot: state.players[seat].bees[b], words)
    }

    func destination(_ d: Destination) -> String {
        switch d {
        case .home: "Fly home"
        case .flower(let m): "Land on the \(meadowName(m)) flower"
        case .track(let m): "Join the \(meadowName(m)) claim track"
        }
    }

    // MARK: watches

    /// A watch in words: "Waggle Dance: climb the Clover Patch track".
    func watchText(_ w: Watch, seat: Int) -> String {
        // Gathering is all those faces do: "Sip Nectar" says it.
        if case .gather = w.effect { return faceName(w.face) }
        return "\(faceName(w.face)): " + watchAction(w, seat: seat)
    }

    /// What a watch does, without its face: "climb the Clover Patch track".
    func watchAction(_ w: Watch, seat: Int) -> String {
        switch w.effect {
        case .gather:
            return w.face == .nectar ? "gather Nectar" : "gather Pollen"
        case .advance(let b):
            if let m = w.meadow { return "climb the \(meadowName(m)) track" }
            return lowerFirst(bee(b, of: seat, chooser: seat)) + " climbs"
        case .fly(let b, let to, _):
            // Short, to fit under a score: "bee from home → Bluebell Wood track".
            func place(_ m: Int?, flower: Bool) -> String { m.map { "\(meadowName($0)) \(flower ? "flower" : "track")" } ?? "home" }
            let from: String = {
                guard state.players.indices.contains(seat), state.players[seat].bees.indices.contains(b) else { return "a bee" }
                switch state.players[seat].bees[b] {
                case .home: return "bee from home"
                case .flower(let m): return "bee from \(place(m, flower: true))"
                case .track(let m, _): return "bee from \(place(m, flower: false))"
                }
            }()
            // A Fly watch that already went off: the bee is where it sends it.
            if state.players.indices.contains(seat), state.players[seat].bees.indices.contains(b) {
                switch (state.players[seat].bees[b], to) {
                case (.home, .home): return "bee already home"
                case (.flower(let m), .flower(let n)) where m == n: return "bee already on the \(place(m, flower: true))"
                case (.track(let m, _), .track(let n)) where m == n: return "bee already on the \(place(m, flower: false))"
                default: break
                }
            }
            switch to {
            case .home: return from + " → home"
            case .flower(let m): return from + " → " + place(m, flower: true)
            case .track(let m): return from + " → " + place(m, flower: false)
            }
        case .grow(let r):
            return "grow the hive, paying \(resourceName(r))"
        case .usePower(let m, _):
            return "use \(meadowName(m))"
        }
    }

    /// The watches that went off during a move, in words, for the log: " Mia's watch went off:
    /// climb the Clover Patch track (1 Pollen)."
    func watchFires(before: GameState, after: GameState) -> String {
        guard let fires = after.watchFires, after.turn == before.turn else { return "" }
        return fires.dropFirst(before.watchFires?.count ?? 0).map { f in
            let cost = f.cost == 0 ? "free" : "\(f.cost) Pollen"
            return " \(names[f.seat])'s watch went off: \(watchAction(f.watch, seat: f.seat)) (\(cost))."
        }.joined()
    }

    // MARK: choices

    /// The steps of a choice, one per level of the picker: which bee, where to, which power target…
    func steps(_ effect: Effect, face: Face, seat: Int) -> [String] {
        switch effect {
        case .fly(let b, let to, let power):
            var out = [beeStep(b, of: seat, chooser: seat), destination(to)]
            if let power {
                let flower: Int? = if case .flower(let m) = to { m } else { nil }
                // The power is used after the bee lands, so describe it from there. Using it or not
                // is asked first; then its own choices, one at a time.
                let what = afterFlying(b, to: to, seat: seat).targetSteps(power, seat: seat, meadow: flower)
                out.append("Use its power")
                if what != ["Use it"] { out += what }
            } else {
                out.append("Don't use its power")
            }
            return out
        case .gather:
            return [faceName(face)]
        case .advance(let b):
            return [beeStep(b, of: seat, chooser: seat)]
        case .usePower(let m, let t):
            return ["\(meadowName(m))" + (engine.meadow(m).power.map { ": \($0)" } ?? "")] + targetSteps(t, seat: seat, meadow: m)
        case .grow(let r):
            let cost = engine.growCost(seat, state) ?? 0
            return ["Grow your hive", "Pay \(cost) \(resourceName(r))"]
        }
    }

    /// The same describer once bee `b` has flown to `to` (where a landing power's choices are made).
    private func afterFlying(_ b: Int, to: Destination, seat: Int) -> Describer {
        var s = state
        guard s.players.indices.contains(seat), s.players[seat].bees.indices.contains(b) else { return self }
        switch to {
        case .home: s.players[seat].bees[b] = .home
        case .flower(let m): s.players[seat].bees[b] = .flower(m)
        case .track(let m): s.players[seat].bees[b] = .track(m, step: 0)
        }
        return Describer(engine: engine, state: s, names: names)
    }

    /// A power's choice as the steps it's picked in: a die, then its new face; a bee, then where
    /// it goes. Dice and faces are `Step` values, so the pickers show them as dice.
    func targetSteps(_ t: PowerTarget, seat: Int, meadow: Int? = nil) -> [String] {
        let power = meadow.flatMap { engine.power(of: $0) }
        let my = { (b: Int) in self.bee(b, of: seat, chooser: seat) }
        func face(_ i: Int) -> Face { state.dice.indices.contains(i) ? state.dice[i].face : .fly }
        switch t {
        case .setDie(let i, let f):
            return [Step.die(i, face(i), "The \(dieName(i))"), Step.face(f, "Turn it to \(faceName(f))")]
        case .dice(let list) where power == .freeReroll || power == .setAside:
            let verb = power == .freeReroll ? "Reroll" : "Set aside"
            return [Step.dice(list, faces: list.map(face), "\(verb) \(list.count) \(list.count == 1 ? "die" : "dice")")]
        case .reuse(let i, let e):
            // Use the landing meadow's power or not stays a choice of its own.
            let rest = steps(e, face: face(i), seat: seat)
            return [Step.die(i, face(i), "Use the \(dieName(i)) again")] + rest
        case .action(let f, let e):
            // Use the landing meadow's power or not stays a choice of its own.
            let rest = steps(e, face: f, seat: seat)
            return [Step.face(f, faceName(f))] + rest
        case .amount(let n):
            return [Step.amount(n, target(t, seat: seat, meadow: meadow))]
        case .grow(let nectar):
            return [Step.amount(nectar, target(t, seat: seat, meadow: meadow))]
        case .otherBee(let s, let b) where names.indices.contains(s) && state.players.count > 2:
            // With several other hives, the hive first.
            return ["\(names[s])'s hive", beeStep(b, of: s, chooser: seat)]
        case .otherBees(let s, let b, let s2, let b2):
            return [bee(b, of: s, chooser: seat), "And " + lowerFirst(bee(b2, of: s2, chooser: seat))]
        case .callHome(let b, let r):
            return [beeStep(b, of: seat, chooser: seat), "Gain \(resourceName(r))"]
        case .bees(let down, let up):
            return ["Down a step: \(lowerFirst(my(down)))", "Up a step: \(lowerFirst(my(up)))"]
        case .move(let b, let to):
            return [beeStep(b, of: seat, chooser: seat), "To the \(meadowName(to)) track"]
        case .flyTwo(let b, let to, let b2, let to2):
            return [beeStep(b, of: seat, chooser: seat), destination(to), "Second bee: \(lowerFirst(my(b2)))", destination(to2)]
        case .borrow(let s, let m, let inner) where names.indices.contains(s):
            let rest = targetSteps(inner, seat: seat, meadow: m)
            return ["Use \(names[s])'s \(meadowName(m))"] + (rest == ["Use it"] ? [] : rest)
        case .bee(let b):
            return [beeStep(b, of: seat, chooser: seat)]
        case .otherBee(let s, let b):
            return [beeStep(b, of: s, chooser: seat)]
        case .table(let m, let inner):
            let rest = targetSteps(inner, seat: seat, meadow: m)
            return ["Use \(meadowName(m))"] + (rest == ["Use it"] ? [] : rest)
        default:
            return [target(t, seat: seat, meadow: meadow)]
        }
    }

    /// A power's choice in words. `meadow` is the meadow whose power it is, when known.
    func target(_ t: PowerTarget, seat: Int, meadow: Int? = nil) -> String {
        wording(t, seat: seat, meadow: meadow) ?? generic(t, seat: seat)
    }

    /// Words for each kind of choice the engine has today. Anything else (a kind added later)
    /// is read from the value itself by `generic`, so it still shows up, just plainer.
    private func wording(_ t: PowerTarget, seat: Int, meadow: Int?) -> String? {
        let power = meadow.flatMap { engine.power(of: $0) }
        let my = { (b: Int) in self.bee(b, of: seat, chooser: seat) }
        let theirs = { (s: Int, b: Int) in self.bee(b, of: s, chooser: seat) }
        if case .nothing = t { return "Use it" }
        if case .bee(let b) = t { return my(b) }
        if case .bees(let down, let up) = t { return "\(my(down)) down a step, \(lowerFirst(my(up))) up a step" }
        if case .otherBee(let s, let b) = t { return theirs(s, b) }
        if case .otherBees(let s, let b, let s2, let b2) = t { return "\(theirs(s, b)), and \(theirs(s2, b2))" }
        if case .flyTwo(let b, let to, let b2, let to2) = t {
            return "\(my(b)): \(lowerFirst(destination(to))); \(lowerFirst(my(b2))): \(lowerFirst(destination(to2)))"
        }
        if case .move(let b, let to) = t { return "\(my(b)), to the \(meadowName(to)) track" }
        if case .callHome(let b, let r) = t { return "\(my(b)), for \(resourceName(r))" }
        if case .amount(let n) = t {
            if case .convert(let from, let to)? = power { return "Turn \(n) \(resourceName(from)) into \(resourceName(to))" }
            return "\(n)"
        }
        if case .hive(let h) = t, names.indices.contains(h) { return "From \(names[h])" }
        if case .grow(let nectar) = t {
            let total = engine.growCost(seat, state) ?? nectar
            if nectar == 0 { return "Pay all \(total) in Pollen" }
            if nectar >= total { return "Pay all \(total) in Nectar" }
            return "Pay \(nectar) Nectar and \(total - nectar) Pollen"
        }
        if case .dice(let list) = t {
            let verb = power == .freeReroll ? "Reroll" : power == .setAside ? "Set aside" : "Dice:"
            return "\(verb) the \(diceList(list))"
        }
        if case .setDie(let i, let f) = t { return "Turn the \(dieName(i)) to \(faceName(f))" }
        if case .reuse(let i, let e) = t {
            let face = state.dice.indices.contains(i) ? state.dice[i].face : .fly
            return "Use the \(dieName(i)) again: \(nested(e, face: face, seat: seat))"
        }
        if case .action(let f, let e) = t { return "\(faceName(f)): \(nested(e, face: f, seat: seat))" }
        if case .borrow(let s, let m, let inner) = t, names.indices.contains(s) {
            return "Use \(names[s])'s \(meadowName(m))" + innerSuffix(inner, seat: seat, meadow: m)
        }
        if case .table(let m, let inner) = t { return "Use \(meadowName(m))" + innerSuffix(inner, seat: seat, meadow: m) }
        if case .swap(let m) = t { return "Swap out \(meadowName(m))" }
        return nil
    }

    private func innerSuffix(_ t: PowerTarget, seat: Int, meadow: Int) -> String {
        let text = target(t, seat: seat, meadow: meadow)
        return text == "Use it" ? "" : ": \(lowerFirst(text))"
    }

    /// A move inside a power (Linden Lane, Orange Grove), on one line.
    private func nested(_ e: Effect, face: Face, seat: Int) -> String {
        steps(e, face: face, seat: seat).filter { $0 != "Don't use its power" }.map { lowerFirst(Step.words($0)) }.joined(separator: " › ")
    }

    /// "Fly die"; dice showing the same face are alike, so no numbers.
    private func dieName(_ i: Int) -> String {
        state.dice.indices.contains(i) ? "\(faceName(state.dice[i].face)) die" : "die \(i + 1)"
    }

    /// "Sip Nectar and Buzz dice".
    private func diceList(_ list: [Int]) -> String {
        let faces = list.map { state.dice.indices.contains($0) ? faceName(state.dice[$0].face) : "die \($0 + 1)" }
        return ListFormatter.localizedString(byJoining: faces) + (faces.count == 1 ? " die" : " dice")
    }

    /// "Bee at home" → "bee at home", but names stay capitalised ("Mia's bee", "Lavender Rows").
    func lowerFirst(_ s: String) -> String {
        let firstWord = s.prefix { $0 != " " && $0 != "'" && $0 != "’" && $0 != ":" }
        let keep = names.contains(String(firstWord))
            || engine.cards.meadows.contains { s.hasPrefix($0.name) }
            || engine.cards.dice.contains { s.hasPrefix($0.name + ":") }
        return keep ? s : s.prefix(1).lowercased() + s.dropFirst()
    }

    /// Reads a choice straight from the engine's value: case names and the values they carry.
    private func generic(_ t: PowerTarget, seat: Int) -> String {
        let mirror = Mirror(reflecting: t)
        guard let child = mirror.children.first else {
            let name = String(describing: t)
            return name == "nothing" ? "Use it" : humanize(name)
        }
        let caseName = child.label ?? ""
        return "\(humanize(caseName)): \(value(child.value, label: caseName, seat: seat))"
    }

    private static let beeLabels: Set<String> = ["bee", "bee2", "down", "up"]
    private static let seatLabels: Set<String> = ["seat", "seat2", "hive"]
    private static let meadowLabels: Set<String> = ["meadow", "to", "swap", "table"]

    private func value(_ v: Any, label: String?, seat: Int, owner: Int? = nil) -> String {
        switch v {
        case let e as Effect: return steps(e, face: state.dice.first?.face ?? .fly, seat: seat).map(Step.words).joined(separator: ", ")
        case let d as Destination: return destination(d)
        case let f as Face: return faceName(f)
        case let r as Resource: return resourceName(r)
        case let t as PowerTarget: return target(t, seat: seat)
        case let n as Int:
            let l = label ?? ""
            if Self.beeLabels.contains(l) { return bee(n, of: owner ?? seat, chooser: seat) }
            if Self.seatLabels.contains(l), names.indices.contains(n) { return names[n] }
            if Self.meadowLabels.contains(l), engine.cards.meadows.contains(where: { $0.num == n }) { return meadowName(n) }
            if l == "die" || l == "setDie", state.dice.indices.contains(n) { return "die \(n + 1) (\(faceName(state.dice[n].face)))" }
            return "\(n)"
        case let list as [Int]:
            if label == "dice" { return list.map { state.dice.indices.contains($0) ? faceName(state.dice[$0].face) : "die \($0 + 1)" }.joined(separator: ", ") }
            return list.map(String.init).joined(separator: ", ")
        case let s as String: return s
        default: break
        }
        let m = Mirror(reflecting: v)
        if m.displayStyle == .tuple {
            // Read left to right, carrying what earlier values say about later ones: a seat
            // owns the bee or meadow after it, and a face or die gives the move after it its face.
            var parts: [String] = []
            var pendingSeat: Int?
            var face: Face?
            for (i, c) in m.children.enumerated() {
                let l = c.label ?? ""
                if Self.seatLabels.contains(l), l != "hive", let n = c.value as? Int, names.indices.contains(n) {
                    pendingSeat = n
                    continue
                }
                if Self.beeLabels.contains(l), let n = c.value as? Int {
                    parts.append(bee(n, of: pendingSeat ?? seat, chooser: seat))
                    pendingSeat = nil
                    continue
                }
                // Goldenrod Ditch's setDie(Int, Face): the unlabelled Int is a die.
                let dieLabel = l == "die" || (label == "setDie" && i == 0)
                if dieLabel, let n = c.value as? Int, state.dice.indices.contains(n) {
                    face = state.dice[n].face
                    parts.append("die \(n + 1) (\(faceName(state.dice[n].face)))")
                    continue
                }
                if let f = c.value as? Face { face = f }
                var text: String
                if let e = c.value as? Effect {
                    text = steps(e, face: face ?? .fly, seat: seat).filter { $0 != "Don't use its power" }.map(Step.words).joined(separator: ", ")
                } else {
                    text = value(c.value, label: c.label, seat: seat)
                }
                if let owner = pendingSeat {
                    text = "\(names[owner])'s \(text)"
                    pendingSeat = nil
                }
                parts.append(text)
            }
            if let pendingSeat { parts.append(names[pendingSeat]) }
            return parts.joined(separator: ", ")
        }
        if m.displayStyle == .enum {
            guard let c = m.children.first else { return humanize(String(describing: v)) }
            return "\(humanize(c.label ?? "")) \(value(c.value, label: c.label, seat: seat))"
        }
        return String(describing: v)
    }

    /// "callHome" → "Call home".
    func humanize(_ s: String) -> String {
        var out = ""
        for ch in s {
            if ch.isUppercase { out += " " + ch.lowercased() } else { out.append(ch) }
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    // MARK: what a move did

    /// What changed for `seat` between two states, e.g. "+2 Nectar · claims Lavender Rows".
    func outcome(for seat: Int, from a: GameState, to b: GameState) -> String {
        var parts: [String] = []
        let p = a.players[seat], q = b.players[seat]
        let dn = q.nectar - p.nectar, dp = q.pollen - p.pollen
        if dn != 0 { parts.append("\(dn > 0 ? "+" : "−")\(abs(dn)) Nectar") }
        if dp != 0 { parts.append("\(dp > 0 ? "+" : "−")\(abs(dp)) Pollen") }
        if q.level > p.level { parts.append("grows to \(levelName(q.level))") }
        for m in q.claimed where !p.claimed.contains(m) { parts.append("claims \(meadowName(m))") }
        let ds = engine.score(q) - engine.score(p)
        if ds != 0 { parts.append("\(ds > 0 ? "+" : "−")\(abs(ds)) points") }
        for other in a.players.indices where other != seat {
            let lost = a.players[other].claimed.filter { !b.players[other].claimed.contains($0) }
            if !lost.isEmpty { parts.append("takes \(lost.map(meadowName).joined(separator: ", ")) from \(names[other])") }
            let dn2 = b.players[other].nectar - a.players[other].nectar
            let dp2 = b.players[other].pollen - a.players[other].pollen
            if dn2 < 0 { parts.append("\(names[other]) −\(-dn2) Nectar") }
            if dp2 < 0 { parts.append("\(names[other]) −\(-dp2) Pollen") }
        }
        return parts.joined(separator: " · ")
    }

    /// "Fly" + " (bee at home → join the Thyme Rockery claim track)"; nothing for a plain Sip Nectar.
    private func detail(_ effect: Effect, face: Face, seat: Int) -> String {
        // A power in one phrase: "(Goldenrod Ditch: turn the Fly die to Buzz)".
        if case .usePower(let m, let t) = effect {
            let what = target(t, seat: seat, meadow: m)
            return " (\(meadowName(m))" + (what == "Use it" ? ")" : ": \(lowerFirst(what)))")
        }
        let parts = steps(effect, face: face, seat: seat).map(Step.words).filter { $0 != "Don't use its power" && $0 != faceName(face) }
        guard !parts.isEmpty else { return "" }
        var lowered = parts.map(lowerFirst)
        // A power's own choices read as one: "use its power: the Fly die, turn it to Buzz".
        if let k = lowered.firstIndex(of: "use its power"), k + 1 < lowered.count {
            lowered = Array(lowered[..<k]) + ["use its power: " + lowered[(k + 1)...].joined(separator: ", ")]
        }
        return " (" + lowered.joined(separator: " → ") + ")"
    }

    /// One line for the log.
    func logLine(_ action: Action, by seat: Int, before: GameState, after: GameState) -> String {
        let who = names[seat]
        let result = outcome(for: seat, from: before, to: after)
        let tail = result.isEmpty ? "." : ": \(result)."
        switch action {
        case .keepMission:
            return "\(who) kept a mission."
        case .useDie(let i, let effect):
            let face = before.dice[i].face
            return "\(who) used \(faceName(face))\(detail(effect, face: face, seat: seat))\(tail)"
                + Describer(engine: engine, state: before, names: names).watchFires(before: before, after: after)
        case .reroll(let dice):
            return "\(who) rerolled \(dice.count) \(dice.count == 1 ? "die" : "dice")\(tail)"
        case .press(_, let die, let face):
            return "\(who) used the Honey Press: die \(die + 1) is now \(faceName(face))."
        case .grow(let r):
            return "\(who) grew the hive, paying \(resourceName(r))\(tail)"
        case .endTurn:
            return "\(who) ended the turn."
        case .follow(let effect):
            let face = before.followingFace ?? .fly
            return "\(who) followed with \(faceName(face))\(detail(effect, face: face, seat: seat))\(tail)"
        case .pass:
            return "\(who) passed."
        case .rerollWasp:
            return "\(who) paid \(waspRerollPrice) to make the wasps roll again."
        case .letWaspGo:
            return "\(who) let the wasp die be."
        case .watch(let w?):
            return "\(who) is now watching \(watchText(w, seat: seat))."
        case .watch(nil):
            return "\(who) stopped watching."
        }
    }

    // MARK: the Paper Nest

    var waspRerollPrice: String {
        Resource.allCases.compactMap { r in
            engine.cards.paperNest.rerollCost[r].map { "\($0) \(resourceName(r))" }
        }.joined(separator: " and ")
    }

    /// What a wasp die with this face does.
    func waspFaceText(_ f: Face) -> String {
        switch f {
        case .fly: "A wasp leaves the nest for the first meadow without a wasp."
        case .nectar: "The nest gains 1 Nectar for each wasp at the nest."
        case .pollen: "The nest gains 1 Pollen for each wasp at the nest."
        case .dance: "Every wasp on a Waggle Dance track climbs a step."
        case .buzz: "Every wasp on a Buzz track climbs a step."
        case .garden: "A raid: " + lowerFirst(engine.currentRaidText(state) ?? "nothing")
        }
    }

    /// What a wasp die would do right now, e.g. "the nest +4 Nectar" or "Ann −1 Nectar".
    func waspOutcome(_ f: Face) -> String {
        guard let solo = state.solo else { return "" }
        let after = engine.waspPreview(f, in: state)
        var parts: [String] = []
        func change(_ seat: Int) -> [String] {
            let p = state.players[seat], q = after.players[seat]
            return Resource.allCases.compactMap { r in
                let d = q.resource(r) - p.resource(r)
                return d == 0 ? nil : "\(d > 0 ? "+" : "−")\(abs(d)) \(resourceName(r))"
            }
        }
        let nest = change(solo.nest), you = change(solo.player)
        if !nest.isEmpty { parts.append("the nest " + nest.joined(separator: ", ")) }
        if !you.isEmpty { parts.append("you " + you.joined(separator: ", ")) }
        for m in after.players[solo.nest].claimed where !state.players[solo.nest].claimed.contains(m) {
            parts.append("the wasps claim \(meadowName(m))")
        }
        let before = state.players[solo.nest].bees, moved = after.players[solo.nest].bees
        for w in before.indices where before[w] != moved[w] {
            if case .track(let m, let step) = moved[w] {
                parts.append(step == 0 ? "a wasp flies to \(meadowName(m))" : "a wasp climbs \(meadowName(m))")
            }
        }
        let pushed = zip(state.players[solo.player].bees, after.players[solo.player].bees).filter { $0 != $1 }
        if let (_, to) = pushed.first, case .track(let m, let step) = to {
            parts.append("your bee on \(meadowName(m)) slips back (\(climbs(step, of: m)))")
        }
        return parts.joined(separator: " · ")
    }

    /// The "What happened" lines for what the wasps did: one per die, plus growing and swarming.
    func nestLines(_ events: [NestEvent]) -> [String] {
        var lines: [String] = []
        var head: String?
        var parts: [String] = []
        var rolled: [Int: Face] = [:]
        func flush() {
            guard let h = head else { return }
            lines.append(parts.isEmpty ? "\(h)." : "\(h): \(parts.joined(separator: ", ")).")
            head = nil
            parts = []
        }
        for e in events {
            switch e {
            case .rolled(let die, let face), .rerolled(let die, let face):
                rolled[die] = face
            case .discarded(let die):
                flush()
                let face = rolled[die].map(faceName) ?? "a die"
                lines.append("The wasps rolled \(face): nothing to do, so it's put aside.")
            case .acted(_, let face):
                flush()
                head = face == .garden ? "The wasps raid" : "The wasps used \(faceName(face))"
            case .swarm(let faces):
                flush()
                lines.append("The nest's Pollen is full: the swarm comes out (\(faces.map(faceName).joined(separator: ", "))).")
            case .swarmActed(let face):
                flush()
                head = face == .garden ? "The swarm raids" : "The swarm used \(faceName(face))"
            case .swarmFizzled(let face):
                flush()
                lines.append("The swarm's \(faceName(face)) has nothing to do.")
            case .grew(let level):
                flush()
                let top = level >= engine.cards.paperNest.levelNames.count
                lines.append(top ? "The nest's Nectar is full at the top: the wasps swarm out and win!"
                                 : "The nest's Nectar is full: it grows to \(nestLevelName(level)).")
            case .flew(_, let m): parts.append("a wasp flies to \(meadowName(m))")
            case .climbed(_, let m, let step): parts.append("a wasp climbs \(meadowName(m)) (\(climbs(step, of: m)))")
            case .claimed(let m): parts.append("the wasps claim \(meadowName(m))")
            case .gained(let r, let n): parts.append("the nest +\(n) \(resourceName(r))")
            case .youLost(let r, let n, let stolen): parts.append(stolen ? "they take \(n) \(resourceName(r)) from \(names[0])" : "\(names[0]) loses \(n) \(resourceName(r))")
            case .pushed(_, let m, let step): parts.append("\(names[0])'s bee on \(meadowName(m)) slips back (\(climbs(step, of: m)))")
            }
        }
        flush()
        return lines
    }
}
