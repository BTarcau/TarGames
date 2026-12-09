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

    private static let mark = "\u{1}"

    static func die(_ i: Int, _ f: Face, _ words: String) -> String { "\(mark)d:\(i):\(f.rawValue)|\(words)" }
    static func face(_ f: Face, _ words: String) -> String { "\(mark)f:\(f.rawValue)|\(words)" }
    static func amount(_ n: Int, _ words: String) -> String { "\(mark)n:\(n)|\(words)" }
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
        case .die(_, _, let w), .face(_, let w), .dice(_, _, let w), .amount(_, let w): w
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
        case .words: nil
        }
    }

    /// How a level of options is best shown: as dice in a row when every option is a die or a face.
    enum Kind { case words, dieRow, faceRow, diceSet, amount }

    static func kind(of keys: [String]) -> Kind {
        let steps = keys.map(Step.init)
        guard !steps.isEmpty else { return .words }
        if steps.allSatisfy({ if case .die = $0 { true } else { false } }) { return .dieRow }
        if steps.allSatisfy({ if case .face = $0 { true } else { false } }) { return .faceRow }
        if steps.allSatisfy({ if case .dice = $0 { true } else { false } }) { return .diceSet }
        // Two amounts read fine as two buttons; more is a number to set.
        if steps.count > 2, steps.allSatisfy({ if case .amount = $0 { true } else { false } }) { return .amount }
        return .words
    }
}

/// A row of dice to tap, one per option: pick a die, or the face to turn it to.
struct DieStepRow: View {
    let keys: [String]
    var size: CGFloat = 46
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
                            Text(Self.shortName(f))
                                .font(.fell(12, .caption))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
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

    private func face(of step: Step) -> Face {
        switch step {
        case .die(_, let f, _), .face(let f, _): f
        default: .fly
        }
    }

    /// One word under a face, so five fit across: "Nectar", "Dance".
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
                    .accessibilityLabel(DieStepRow.shortName(d.face) + " die")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Button {
                if let match { onPick(match.key) }
            } label: {
                Text(match?.words ?? (picked.isEmpty ? "Tap the dice to pick them" : "Those dice can't go together"))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PaperButtonStyle(kind: .primary, corner: 12, fontSize: 16))
            .disabled(match == nil)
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
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}
