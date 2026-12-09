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

/// Which bee: the meadows the bees are on, as the small cards on the table, and the hive for the
/// bees at home. Tap a card to pick the bee there.
struct BeePicker: View {
    let keys: [String]
    let session: GameSession
    /// The bee picked flies off, so each card says what leaving costs.
    var flying = false
    /// The key picked, and where on screen (global) its bee was.
    let onPick: (String, CGPoint?) -> Void
    @State private var frames: [String: CGRect] = [:]

    private struct Option: Identifiable {
        let key: String
        let seat: Int
        let spot: Spot
        let words: String
        var id: String { key }
    }

    private var options: [Option] {
        let list = keys.compactMap { k -> Option? in
            if case .bee(let seat, let spot, let words) = Step(k) { Option(key: k, seat: seat, spot: spot, words: words) } else { nil }
        }
        // Home first, then the meadows in the order they lie on the table.
        let table = session.shown.table
        func rank(_ o: Option) -> (Int, Int, Int) {
            switch o.spot {
            case .home: (0, o.seat, 0)
            case .flower(let m): (1, table.firstIndex(of: m) ?? 99, 0)
            case .track(let m, let step): (1, table.firstIndex(of: m) ?? 99, 1 + step)
            }
        }
        return list.sorted { rank($0) < rank($1) }
    }

    /// Three cards across, as on the table.
    private var width: CGFloat {
        let screen = min(UIScreen.main.bounds.width, 520) - 32
        return floor((screen - 16) / 3)
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(width), spacing: 8, alignment: .top), count: 3), alignment: .leading, spacing: 12) {
            ForEach(options) { o in
                Button { onPick(o.key, start(o)) } label: {
                    VStack(spacing: 4) {
                        Group {
                            if case .home = o.spot { home(o) } else if let m = meadow(o.spot) {
                                MeadowSlot(session: session, meadow: m, width: width)
                            }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames[o.key] = $0 }
                        Text(caption(o))
                            .font(.fellItalic(14, .footnote))
                            .foregroundStyle(Theme.accent)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .fixedSize(horizontal: false, vertical: true)
                        if let cost = leaving(o) {
                            Text(cost)
                                .font(.fellItalic(13, .caption))
                                .foregroundStyle(Theme.muted)
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .minimumScaleFactor(0.8)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(leaving(o).map { "\(o.words), \($0)" } ?? o.words)
                .accessibilityAddTraits(.isButton)
            }
        }
    }

    /// Where the picked bee sits on its card, on screen.
    private func start(_ o: Option) -> CGPoint? {
        guard let f = frames[o.key] else { return nil }
        if case .home = o.spot { return CGPoint(x: f.midX, y: f.minY + Self.homeBeeY(f.width)) }
        let length = meadow(o.spot).map { session.engine.length($0) } ?? 0
        return MeadowSlot.beePoint(o.spot, in: f, length: length, compact: true)
    }

    private func meadow(_ s: Spot) -> Int? {
        switch s {
        case .home: nil
        case .flower(let m), .track(let m, _): m
        }
    }

    /// Under the card: which bee on it ("On the flower", "On the track, 1 of 2 climbs").
    private func caption(_ o: Option) -> String {
        let whose = o.seat == session.shown.decider ? "" : "\(session.names[o.seat])'s bee "
        let text: String = switch o.spot {
        case .home:
            whose + (homeCount(o.seat) == 1 ? "1 bee at home" : "\(homeCount(o.seat)) bees at home")
        case .flower: "\(whose)on the flower"
        case .track(let m, let step): "\(whose)on the track, " + session.describer.climbs(step, of: m)
        }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// What a flying bee gives up where it is: "leaves a Nectar meadow", and on a track its
    /// climbs too, "leaves a Pollen meadow · gives up 1 of 2 climbs". Bees on a flower or a track
    /// both gather for their meadow. Nil for bees at home, or when the bee isn't leaving.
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
    /// below it where a meadow has its track, so the captions line up).
    @ViewBuilder
    private func home(_ o: Option) -> some View {
        let n = homeCount(o.seat)
        let hive = session.shown.players.indices.contains(o.seat) ? session.engine.cards.hives.first { $0.id == session.shown.players[o.seat].hive } : nil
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
                        HiveToken(session: session, seat: o.seat, size: 26)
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
