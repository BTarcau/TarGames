import SwiftUI
import BeeKingdomCore

/// One step of a choice's path. Most steps are words; a step that picks a die, a face or a set of
/// dice carries what it picks too, so the pickers can show it as dice to tap instead of a sentence.
/// Paths stay plain strings (they group and compare as before): such a step starts with `mark`.
enum Step: Equatable {
    case text(String)
    /// One die: its index and face, and how it reads.
    case die(Int, Face, words: String)
    /// A face to turn a die to, or to act as.
    case face(Face, words: String)
    /// Several dice at once (reroll them, set them aside).
    case dice([Int], faces: [Face], words: String)
    /// How many: a number picked with − and +.
    case amount(Int, words: String)
    /// A bee: whose (seat) and where it is, so the picker can show it on its meadow or at home.
    case bee(seat: Int, spot: Spot, words: String)

    private static let mark = "\u{1}"

    static func die(_ i: Int, _ f: Face, _ words: String) -> String { "\(mark)d:\(i):\(f.rawValue)|\(words)" }
    static func face(_ f: Face, _ words: String) -> String { "\(mark)f:\(f.rawValue)|\(words)" }
    static func amount(_ n: Int, _ words: String) -> String { "\(mark)n:\(n)|\(words)" }
    static func bee(seat: Int, spot: Spot, _ words: String) -> String {
        let where_: String = switch spot {
        case .home: "h"
        case .flower(let m): "f.\(m)"
        case .track(let m, let step): "t.\(m).\(step)"
        }
        return "\(mark)b:\(seat):\(where_)|\(words)"
    }
    static func dice(_ list: [Int], faces: [Face], _ words: String) -> String {
        "\(mark)s:\(list.map(String.init).joined(separator: ",")):\(faces.map(\.rawValue).joined(separator: ","))|\(words)"
    }

    init(_ s: String) {
        guard s.hasPrefix(Self.mark), let bar = s.firstIndex(of: "|") else { self = .text(s); return }
        let words = String(s[s.index(after: bar)...])
        let parts = s[s.index(after: s.startIndex)..<bar].split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch parts.first {
        case "d" where parts.count == 3:
            if let i = Int(parts[1]), let f = Face(rawValue: parts[2]) { self = .die(i, f, words: words); return }
        case "f" where parts.count == 2:
            if let f = Face(rawValue: parts[1]) { self = .face(f, words: words); return }
        case "b" where parts.count == 3:
            let w = parts[2].split(separator: ".").map(String.init)
            let nums = w.dropFirst().compactMap { Int($0) }
            let spot: Spot? = switch (w.first, nums.count) {
            case ("h", 0): .home
            case ("f", 1): .flower(nums[0])
            case ("t", 2): .track(nums[0], step: nums[1])
            default: nil
            }
            if let seat = Int(parts[1]), let spot { self = .bee(seat: seat, spot: spot, words: words); return }
        case "n" where parts.count == 2:
            if let n = Int(parts[1]) { self = .amount(n, words: words); return }
        case "s" where parts.count == 3:
            let list = parts[1].split(separator: ",").compactMap { Int($0) }
            let faces = parts[2].split(separator: ",").compactMap { Face(rawValue: String($0)) }
            self = .dice(list, faces: faces, words: words); return
        default: break
        }
        self = .text(words)
    }

    /// How the step reads, for buttons, breadcrumbs and VoiceOver.
    var words: String {
        switch self {
        case .text(let s): s
        case .die(_, _, let w), .face(_, let w), .dice(_, _, let w), .amount(_, let w), .bee(_, _, let w): w
        }
    }

    static func words(_ s: String) -> String { Step(s).words }

    /// The question a row of dice answers.
    static func prompt(for keys: [String]) -> String? {
        switch kind(of: keys) {
        case .dieRow: "Which die?"
        case .faceRow: keys.allSatisfy({ Step($0).words.hasPrefix("Turn it to") }) ? "Turn it to which face?" : "Which action?"
        case .diceSet: "Which dice?"
        case .amount: "How many?"
        case .beeRow: "Which bee?"
        case .words: nil
        }
    }

    /// How a level of options is best shown: as dice in a row when every option is a die or a face.
    enum Kind { case words, dieRow, faceRow, diceSet, amount, beeRow }

    static func kind(of keys: [String]) -> Kind {
        let steps = keys.map(Step.init)
        guard !steps.isEmpty else { return .words }
        if steps.allSatisfy({ if case .die = $0 { true } else { false } }) { return .dieRow }
        if steps.allSatisfy({ if case .face = $0 { true } else { false } }) { return .faceRow }
        if steps.allSatisfy({ if case .dice = $0 { true } else { false } }) { return .diceSet }
        if steps.count > 1, steps.allSatisfy({ if case .bee = $0 { true } else { false } }) { return .beeRow }
        // Two amounts read fine as two buttons; more is a number to set.
        if steps.count > 2, steps.allSatisfy({ if case .amount = $0 { true } else { false } }) { return .amount }
        return .words
    }
}

/// A row of dice to tap, one per option: pick a die, or the face to turn it to.
struct DieStepRow: View {
    let keys: [String]
    var size: CGFloat = 46
    /// For the faces' full names ("Sip Nectar") when there's room for them.
    var describer: Describer? = nil
    let onPick: (String) -> Void

    var body: some View {
        // Side by side in the middle; six faces still fit across a phone.
        HStack(alignment: .top, spacing: keys.count > 4 ? 4 : 12) {
            ForEach(keys, id: \.self) { key in
                let step = Step(key)
                Button { onPick(key) } label: {
                    VStack(spacing: 3) {
                        DieView(face: face(of: step), size: size)
                        if case .face(let f, _) = step {
                            Text(name(f))
                                .font(.fell(12, .caption))
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: keys.count > 3 ? nil : 96)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(step.words)
            }
        }
    }

    /// The face's full name when three or fewer are side by side; the one-word name when more
    /// must fit across a phone. VoiceOver always hears the step's full words.
    private func name(_ f: Face) -> String {
        if keys.count <= 3, let describer { return describer.faceName(f) }
        return Self.shortName(f)
    }

    private func face(of step: Step) -> Face {
        switch step {
        case .die(_, let f, _), .face(let f, _): f
        default: .fly
        }
    }

    /// One word under a face, so six fit across: "Nectar", "Dance". Only where six must fit: the
    /// full name ("Sip Nectar", from `Describer.faceName`) everywhere else, and always for VoiceOver.
    static func shortName(_ f: Face) -> String {
        switch f {
        case .fly: "Fly"
        case .nectar: "Nectar"
        case .pollen: "Pollen"
        case .dance: "Dance"
        case .buzz: "Buzz"
        case .garden: "Garden"
        }
    }
}

/// Several dice picked at once: tap the dice to pick them, then the button does it. Dice showing
/// the same face are alike, so the choice is matched by faces, not by which die was tapped.
struct DiceSetPicker: View {
    let keys: [String]
    var size: CGFloat = 46
    /// For the dice's full names, for VoiceOver.
    var describer: Describer? = nil
    let onPick: (String) -> Void
    @State private var picked: Set<Int> = []

    private var options: [(key: String, list: [Int], faces: [Face], words: String)] {
        keys.compactMap { k in
            if case .dice(let l, let f, let w) = Step(k) { (k, l, f, w) } else { nil }
        }
    }

    /// Every die that turns up in some option, with its face.
    private var dice: [(index: Int, face: Face)] {
        var seen: [Int: Face] = [:]
        for o in options { for (i, f) in zip(o.list, o.faces) { seen[i] = f } }
        // An option names one die of each face it uses; the other dice of that face are offered too.
        return seen.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private var match: (key: String, words: String)? {
        let all = dice
        let faces = picked.compactMap { i in all.first { $0.index == i }?.face }.map(\.rawValue).sorted()
        guard !faces.isEmpty else { return nil }
        return options.first { $0.faces.map(\.rawValue).sorted() == faces }.map { ($0.key, $0.words) }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(dice, id: \.index) { d in
                    let on = picked.contains(d.index)
                    Button {
                        if on { picked.remove(d.index) } else { picked.insert(d.index) }
                    } label: {
                        DieView(face: d.face, size: size, highlighted: on)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((describer?.faceName(d.face) ?? DieStepRow.shortName(d.face)) + " die")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            // The button only once the dice picked are a move; until then, what to do.
            if let match {
                Button { onPick(match.key) } label: {
                    Text(match.words)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PaperButtonStyle(kind: .primary, corner: 12, fontSize: 16))
            } else {
                Text(picked.isEmpty ? "Tap the dice to pick them" : "Those dice don't go together: tap another")
                    .font(.fellItalic(15, .subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 46)
            }
        }
    }
}

/// A number picked with − and +, then the button does it: "Turn 3 Pollen into Nectar".
struct AmountPicker: View {
    let keys: [String]
    var compact = false
    let onPick: (String) -> Void
    @State private var at: Int?

    private var options: [(key: String, n: Int, words: String)] {
        keys.compactMap { k in if case .amount(let n, let w) = Step(k) { (k, n, w) } else { nil } }.sorted { $0.n < $1.n }
    }

    var body: some View {
        let options = options
        // Starts on the most, the usual pick.
        let i = min(at ?? options.count - 1, options.count - 1)
        VStack(spacing: 8) {
            HStack(spacing: 16) {
                stepButton("minus", enabled: i > 0) { at = i - 1 }
                Text("\(options[i].n)")
                    .font(.fellCaps(compact ? 24 : 30, .title))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .frame(minWidth: 44)
                    .accessibilityHidden(true)
                stepButton("plus", enabled: i < options.count - 1) { at = i + 1 }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(options[i].words)
            .accessibilityAdjustableAction { dir in
                switch dir {
                case .increment: if i < options.count - 1 { at = i + 1 }
                case .decrement: if i > 0 { at = i - 1 }
                @unknown default: break
                }
            }
            Button { onPick(options[i].key) } label: {
                Text(options[i].words).lineLimit(2).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .primary, corner: 12, fontSize: compact ? 15 : 17))
        }
    }

    private func stepButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.semibold)).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .background(Theme.background, in: Circle())
        .overlay(Circle().strokeBorder(Theme.line))
        // At the end of the range it isn't there (its place kept, so the number doesn't move).
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0)
        .accessibilityHidden(!enabled)
    }
}

/// Which bee: each place a bee can go from, once — the meadow cards the bees are on, as on the
/// table, and the hive card for the bees at home. The bees that can go wear a ring; tap one.
struct BeePicker: View {
    let keys: [String]
    let session: GameSession
    /// The bee picked flies off, so each bee says (to VoiceOver) what leaving costs.
    var flying = false
    /// The iPad's card size, the cards big and side by side in the middle; nil: three across, as
    /// on the iPhone's table.
    var cardWidth: CGFloat? = nil
    /// The key picked, and where on screen (global) its bee was.
    let onPick: (String, CGPoint?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [String: CGRect] = [:]
    @State private var pulse = false

    private struct Option: Identifiable {
        let key: String
        let seat: Int
        let spot: Spot
        let words: String
        var id: String { key }
    }

    /// A card on the panel: a player's hive (its bees at home) or a meadow, with the bees on it
    /// that can go.
    private struct Place: Identifiable {
        let id: String
        let home: Int?
        let meadow: Int?
        var options: [Option]
    }

    private var places: [Place] {
        let list = keys.compactMap { k -> Option? in
            if case .bee(let seat, let spot, let words) = Step(k) { Option(key: k, seat: seat, spot: spot, words: words) } else { nil }
        }
        var out: [Place] = []
        for o in list {
            let id: String, home: Int?, meadow: Int?
            switch o.spot {
            case .home: (id, home, meadow) = ("home-\(o.seat)", o.seat, nil)
            case .flower(let m), .track(let m, _): (id, home, meadow) = ("meadow-\(m)", nil, m)
            }
            if let i = out.firstIndex(where: { $0.id == id }) { out[i].options.append(o) } else {
                out.append(Place(id: id, home: home, meadow: meadow, options: [o]))
            }
        }
        // Hives first, then the meadows in the order they lie on the table.
        let table = session.shown.table
        func rank(_ p: Place) -> (Int, Int) {
            if let seat = p.home { return (0, seat) }
            return (1, p.meadow.flatMap { table.firstIndex(of: $0) } ?? 99)
        }
        return out.sorted { rank($0) < rank($1) }
    }

    /// Three cards across, as on the table.
    private var width: CGFloat {
        if let cardWidth { return cardWidth }
        let screen = min(UIScreen.main.bounds.width, 520) - 32
        return floor((screen - 16) / 3)
    }

    private var height: CGFloat { width * 7 / 5 + 4 + MeadowSlot.trackHeight }

    var body: some View {
        let across = cardWidth == nil ? 3 : max(1, min(places.count, 4))
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: cardWidth == nil ? 8 : 20, alignment: .top), count: across),
                  alignment: cardWidth == nil ? .leading : .center, spacing: 12) {
            ForEach(places) { place in
                ZStack(alignment: .topLeading) {
                    Group {
                        if let seat = place.home { home(seat) } else if let m = place.meadow {
                            MeadowSlot(session: session, meadow: m, width: width)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    ForEach(place.options) { o in
                        let r = ring(o)
                        Button { onPick(o.key, start(o, in: place)) } label: {
                            Capsule()
                                .strokeBorder(Theme.accent, lineWidth: 2.5)
                                .frame(width: r.width, height: r.height)
                                .scaleEffect(pulse ? 1.12 : 1)
                                .frame(width: max(44, r.width + 8), height: max(44, r.height + 8))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(r.center)
                        .accessibilityLabel(leaving(o).map { "\(o.words), \($0)" } ?? o.words)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .contentShape(Rectangle())
                // A card with just one bee to send: the whole card sends it.
                .onTapGesture {
                    if place.options.count == 1, let o = place.options.first { onPick(o.key, start(o, in: place)) }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[place.id] = $0 }
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    /// Where the picked bee sits, on screen.
    private func start(_ o: Option, in place: Place) -> CGPoint? {
        guard let f = frames[place.id] else { return nil }
        let c = ring(o).center
        return CGPoint(x: f.minX + c.x, y: f.minY + c.y)
    }

    /// The ring around a bee that can go (all that player's bees in that spot), on its card:
    /// its centre and size, in the card's own space.
    private func ring(_ o: Option) -> (center: CGPoint, width: CGFloat, height: CGFloat) {
        let s = session.shown
        if case .home = o.spot {
            let n = max(1, min(homeCount(o.seat), 3))
            return (CGPoint(x: width / 2, y: Self.homeBeeY(width)), 26 + CGFloat(n - 1) * 16 + 8, 34)
        }
        let m = meadow(o.spot) ?? 0
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let centre = MeadowSlot.beePoint(o.spot, in: frame, length: session.engine.length(m), compact: true)
        // The pieces in that spot, in the order the table draws them.
        let pieces = s.players.indices.flatMap { seat in
            s.players[seat].bees.indices.filter { s.players[seat].bees[$0] == o.spot }.map { (seat: seat, bee: $0) }
        }
        let size: CGFloat, step: CGFloat
        switch o.spot {
        case .flower: (size, step) = (26, 20)
        default:
            if pieces.count > 2 { return (centre, 22, 22) }
            size = pieces.count == 2 ? 14 : 16
            step = size * 0.75
        }
        let mine = pieces.indices.filter { pieces[$0].seat == o.seat }
        guard let first = mine.first, let last = mine.last else { return (centre, size + 6, size + 6) }
        let total = size + CGFloat(pieces.count - 1) * step
        let left = centre.x - total / 2 + size / 2
        let x0 = left + CGFloat(first) * step, x1 = left + CGFloat(last) * step
        return (CGPoint(x: (x0 + x1) / 2, y: centre.y), x1 - x0 + size + 6, size + 6)
    }

    private func meadow(_ s: Spot) -> Int? {
        switch s {
        case .home: nil
        case .flower(let m), .track(let m, _): m
        }
    }

    /// What a flying bee gives up where it is: "leaves a Nectar meadow", and on a track its
    /// climbs too, "leaves a Pollen meadow · gives up 1 of 2 climbs". Nil for bees at home, or
    /// when the bee isn't leaving.
    private func leaving(_ o: Option) -> String? {
        guard flying else { return nil }
        switch o.spot {
        case .home:
            return nil
        case .flower(let m):
            return "leaves a \(session.describer.resourceName(session.engine.meadow(m).res)) meadow"
        case .track(let m, let step):
            let kind = "leaves a \(session.describer.resourceName(session.engine.meadow(m).res)) meadow"
            return step == 0 ? kind : kind + " · gives up " + session.describer.climbs(step, of: m)
        }
    }

    private func homeCount(_ seat: Int) -> Int {
        session.shown.players.indices.contains(seat) ? session.shown.players[seat].bees.filter { $0 == .home }.count : 1
    }

    /// Bees at home: that player's own hive card, with the bees sitting on its painting (a gap
    /// below it where a meadow has its track, so the cards line up).
    @ViewBuilder
    private func home(_ seat: Int) -> some View {
        let n = homeCount(seat)
        let hive = session.shown.players.indices.contains(seat) ? session.engine.cards.hives.first { $0.id == session.shown.players[seat].hive } : nil
        VStack(spacing: 4) {
            ZStack(alignment: .top) {
                if let hive {
                    HiveCardView(hive: hive, start: session.engine.cards.start, startBees: session.engine.cards.levels.first?.bees, width: width, compact: true)
                } else {
                    RoundedRectangle(cornerRadius: width * 0.06, style: .continuous)
                        .fill(Theme.Card.paperMid)
                        .frame(width: width, height: width * 7 / 5)
                }
                HStack(spacing: -10) {
                    ForEach(0..<max(1, min(n, 3)), id: \.self) { _ in
                        HiveToken(session: session, seat: seat, size: 26)
                    }
                }
                .offset(y: Self.homeBeeY(width) - 13)
            }
            .frame(width: width, height: width * 7 / 5)
            Color.clear.frame(height: MeadowSlot.trackHeight)
        }
    }

    /// How far down the hive card its bees at home sit: on the painting.
    static func homeBeeY(_ width: CGFloat) -> CGFloat { width * 7 / 5 * 0.36 }
}
