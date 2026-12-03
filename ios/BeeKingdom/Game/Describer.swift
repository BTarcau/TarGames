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

    /// Where a bee is, e.g. "at home", "on Lavender Rows' flower", "Lavender Rows track, step 2 of 3".
    func spot(_ s: Spot) -> String {
        switch s {
        case .home: "at home"
        case .flower(let m): "on the \(meadowName(m)) flower"
        case .track(let m, let step): "on the \(meadowName(m)) track, step \(step + 1) of \(engine.trackLength(m))"
        }
    }

    /// "Bee at home", or "Mia's bee on the Thyme Rockery flower" for someone else's. Bees in the
    /// same spot are alike, so they get the same words (and the picker shows them once).
    func bee(_ b: Int, of seat: Int, chooser: Int? = nil) -> String {
        let owner = seat == chooser || chooser == nil ? "Bee" : "\(names[seat])'s bee"
        guard state.players.indices.contains(seat), state.players[seat].bees.indices.contains(b) else { return "\(owner) \(b + 1)" }
        return "\(owner) \(spot(state.players[seat].bees[b]))"
    }

    func destination(_ d: Destination) -> String {
        switch d {
        case .home: "Fly home"
        case .flower(let m): "Land on the \(meadowName(m)) flower"
        case .track(let m): "Join the \(meadowName(m)) claim track"
        }
    }

    // MARK: choices

    /// The steps of a choice, one per level of the picker: which bee, where to, which power target…
    func steps(_ effect: Effect, face: Face, seat: Int) -> [String] {
        switch effect {
        case .fly(let b, let to, let power):
            var out = [bee(b, of: seat, chooser: seat), destination(to)]
            if let power {
                out.append("Use its power: \(target(power, seat: seat))")
            } else {
                out.append("Don't use its power")
            }
            return out
        case .gather:
            return [faceName(face)]
        case .advance(let b):
            return [bee(b, of: seat, chooser: seat)]
        case .usePower(let m, let t):
            return ["\(meadowName(m))" + (engine.meadow(m).power.map { ": \($0)" } ?? ""), target(t, seat: seat)]
        }
    }

    /// A power's target in words, read from the engine's value itself, so new kinds of target
    /// still get a sensible label.
    func target(_ t: PowerTarget, seat: Int) -> String {
        let mirror = Mirror(reflecting: t)
        guard let child = mirror.children.first else {
            let name = String(describing: t)
            return name == "nothing" ? "Use it" : humanize(name)
        }
        let caseName = child.label ?? ""
        let inner = value(child.value, label: caseName, seat: seat)
        switch caseName {
        case "bee", "hive", "fly": return inner
        default: return "\(humanize(caseName)): \(inner)"
        }
    }

    private static let beeLabels: Set<String> = ["bee", "bee2", "down", "up"]
    private static let seatLabels: Set<String> = ["seat", "seat2", "hive"]
    private static let meadowLabels: Set<String> = ["meadow", "to", "swap", "table"]

    private func value(_ v: Any, label: String?, seat: Int, owner: Int? = nil) -> String {
        switch v {
        case let e as Effect: return steps(e, face: state.dice.first?.face ?? .fly, seat: seat).joined(separator: ", ")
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
            var parts: [String] = []
            var lastSeat: Int?
            for c in m.children {
                if let l = c.label, Self.seatLabels.contains(l), let n = c.value as? Int, l != "hive" {
                    lastSeat = n
                    continue
                }
                if let l = c.label, Self.beeLabels.contains(l), let n = c.value as? Int {
                    parts.append(bee(n, of: lastSeat ?? seat, chooser: seat))
                    continue
                }
                parts.append(value(c.value, label: c.label, seat: seat))
            }
            if let lastSeat, parts.isEmpty { parts.append(names[lastSeat]) }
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
        let parts = steps(effect, face: face, seat: seat).filter { $0 != "Don't use its power" && $0 != faceName(face) }
        guard !parts.isEmpty else { return "" }
        let lowered = parts.map { $0.prefix(1).lowercased() + $0.dropFirst() }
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
        }
    }
}
