import SwiftUI
import BeeKingdomCore

/// One move the engine offers, with the steps a player picks through to reach it
/// (e.g. which bee → where to → which power target) and what it would do.
struct Choice: Identifiable {
    let id: Int
    let action: Action
    let path: [String]
    let outcome: String
}

extension GameSession {
    /// Turns legal actions into picker choices. `steps` gives each action's path.
    func choices(_ actions: [Action], seat: Int, steps: (Action) -> [String]) -> [Choice] {
        // The table asks again each time it's drawn while a die is in hand, and a Fly can have
        // over a thousand moves, each previewed: kept for the game and the moves as they stand.
        if let known = choicesKnown, known.seat == seat, known.state == state, known.actions == actions { return known.choices }
        let made = makeChoices(actions, seat: seat, steps: steps)
        choicesKnown = (state, seat, actions, made)
        return made
    }

    private func makeChoices(_ actions: [Action], seat: Int, steps: (Action) -> [String]) -> [Choice] {
        let d = describer
        let paths = actions.map(steps)
        // How many different moves go on from each prefix: a power's own choices count too, so
        // "Don't use its power" stays when there is a way to use it.
        var prefixCounts: [[String]: Int] = [:]
        for p in Set(paths) where p.count > 1 {
            var seenHere = Set<[String]>()
            for k in 1..<p.count where seenHere.insert(Array(p.prefix(k))).inserted {
                prefixCounts[Array(p.prefix(k)), default: 0] += 1
            }
        }
        var seen = Set<[String]>()
        return actions.enumerated().compactMap { i, a -> Choice? in
            var path = paths[i]
            // A step that is the only option and says nothing ("Don't use its power") is skipped.
            if path.count > 1, path.last == "Don't use its power" || path.last == "Use it" || path.last == "Use its power",
               prefixCounts[Array(path.dropLast())] == 1 {
                path.removeLast()
            }
            // Moves that read the same (two bees at home, two Fly dice) are the same move. Dice
            // picked together all read "Set aside 2 dice", so for them the faces tell them apart.
            let reads = path.map { step -> String in
                if case .dice(_, let faces, let words) = Step(step) { return faces.map(\.rawValue).sorted().joined(separator: ",") + "|" + words }
                return Step.words(step)
            }
            guard seen.insert(reads).inserted else { return nil }
            let outcome = preview(a, by: seat, isLegal: true).map { d.outcome(for: seat, from: state, to: $0) } ?? ""
            return Choice(id: i, action: a, path: path, outcome: outcome)
        }
    }
}

/// A drill-down list over choices: each level shows the options left for the next step;
/// Back steps out again, so a die can be changed until its last step is picked.
struct ChoicePicker<Header: View>: View {
    let choices: [Choice]
    /// Shown under the header as a full-width button (Pass, for following).
    var passLabel: String?
    let onPick: (Action) -> Void
    var onPass: (() -> Void)?
    var onCancel: (() -> Void)?
    /// Who's choosing: what they have (Nectar, Pollen, bees at home) stays in sight at the top.
    var player: PlayerState? = nil
    /// For showing which bee as the cards the bees are on.
    var session: GameSession? = nil
    /// Why there's nothing to do, when there isn't (`Describer.whyNothing`).
    var nothingNote: String? = nil
    @ViewBuilder var header: () -> Header

    @State private var prefix: [String] = []
    /// Which steps were taken by themselves (the only option there), so Back skips over them.
    @State private var automatic: [Bool] = []

    private struct Option: Identifiable {
        let key: String
        let leaf: Choice?
        let count: Int
        var id: String { key }
    }

    /// The choices that would change something: a gather that brings in nothing isn't offered.
    private var live: [Choice] { choices.filter(\.doesSomething) }

    private var options: [Option] {
        let k = prefix.count
        let matching = live.filter { $0.path.count > k && Array($0.path.prefix(k)) == prefix }
        var order: [String] = []
        var groups: [String: [Choice]] = [:]
        for c in matching {
            let key = c.path[k]
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(c)
        }
        return order.map { key in
            let g = groups[key]!
            let leaf = g.count == 1 && g[0].path.count == k + 1 ? g[0] : nil
            return Option(key: key, leaf: leaf, count: g.count)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                header()
                Spacer(minLength: 8)
                if let onCancel {
                    CloseButton(hint: "Puts the die back", action: onCancel)
                }
            }

            if let player, !player.isNest {
                HoldingsStrip(player: player, session: session, size: 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !prefix.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(prefix.enumerated()), id: \.offset) { _, step in
                        Label(Step.words(step), systemImage: "checkmark")
                            .font(.fell(16, .subheadline))
                            .foregroundStyle(Theme.muted)
                    }
                }
                // Nothing to go back to when every step so far was the only option.
                if automatic.contains(false) {
                Button {
                    prefix.removeLast()
                    automatic.removeLast()
                    // Back over steps that had only one option, too.
                    while automatic.last == true { prefix.removeLast(); automatic.removeLast() }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.fellCaps(17))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(Theme.accent)
                .accessibilityHint("Changes the last choice")
                }
            }

            ScrollView {
                VStack(spacing: 8) {
                    if let prompt = Step.prompt(for: options.map(\.key)) {
                        Text(prompt)
                            .font(.fellItalic(16, .subheadline))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    switch Step.kind(of: options.map(\.key)) {
                    case .words where session.map { PlacePicker.places(options.map(\.key), session: $0) != nil } == true:
                        PlacePicker(keys: options.map(\.key), session: session!,
                                    detail: { key in options.first { $0.key == key }?.leaf?.outcome }) { key in options.first { $0.key == key }.map(choose) }
                    case .beeRow where session != nil:
                        BeePicker(keys: options.map(\.key), session: session!, flying: flying) { key, _ in options.first { $0.key == key }.map(choose) }
                    case .dieRow, .faceRow:
                        DieStepRow(keys: options.map(\.key), describer: session?.describer) { key in options.first { $0.key == key }.map(choose) }
                    case .diceSet:
                        DiceSetPicker(keys: options.map(\.key), describer: session?.describer) { key in options.first { $0.key == key }.map(choose) }
                    case .amount:
                        AmountPicker(keys: options.map(\.key)) { key in options.first { $0.key == key }.map(choose) }
                    case .words, .beeRow:
                    ForEach(options) { option in
                        Button {
                            choose(option)
                        } label: {
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Step.words(option.key))
                                        .font(.fell(18))
                                        .foregroundStyle(Theme.ink)
                                        .multilineTextAlignment(.leading)
                                    if let leaf = option.leaf, !leaf.outcome.isEmpty {
                                        Text(leaf.outcome)
                                            .font(.fellItalic(15, .subheadline))
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                                Spacer(minLength: 4)
                                Image(systemName: option.leaf == nil ? "chevron.right" : "checkmark.circle")
                                    .foregroundStyle(option.leaf == nil ? Theme.muted : Theme.accent)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(option.leaf == nil ? "\(option.count) choices" : "Does it now")
                    }
                    }
                    if options.isEmpty {
                        Text(nothingNote ?? "Nothing this die can do right now.")
                            .font(.fellItalic(16))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }

            if let passLabel, let onPass {
                Button(action: onPass) { Text(passLabel).frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
            }
        }
        .padding(18)
        .background(Theme.panel.ignoresSafeArea())
        .onAppear(perform: skipSingleSteps)
        .onChange(of: prefix) { skipSingleSteps() }
    }

    /// Every move still open sends a bee somewhere, so picking a bee means it leaves.
    private var flying: Bool {
        let open = live.filter { Array($0.path.prefix(prefix.count)) == prefix }
        return !open.isEmpty && open.allSatisfy(\.flies)
    }

    private func choose(_ option: Option) {
        if let leaf = option.leaf { onPick(leaf.action) } else { prefix.append(option.key); automatic.append(false) }
    }

    /// A step with only one way on (one bee at home, say) is taken without asking.
    private func skipSingleSteps() {
        while options.count == 1, options[0].leaf == nil {
            prefix.append(options[0].key)
            automatic.append(true)
        }
    }
}
