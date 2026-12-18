import SwiftUI
import BeeKingdomCore

/// The tray pinned to the bottom of the screen on your turn: your dice (waiting to be thrown,
/// then ready to use), the comb they drop into once used, and the turn's buttons. What to do
/// next stands out: dice waiting to be thrown wobble, unused dice bob, the picked die lifts, and
/// End turn only turns purple once there's nothing left to use.
struct TurnTray: View {
    let session: GameSession
    let seat: Int
    /// This turn's dice haven't been thrown yet.
    let needsThrow: Bool
    /// Dice being thrown in 3D right now (drawn there, not here).
    let inTheAir: Set<Int>
    /// The die picked, while its targets glow on the table.
    let aiming: Int?
    /// The deck of meadow cards is open above the tray.
    let deckOpen: Bool
    let diceSpace: Namespace.ID
    @Binding var slots: [Int: CGRect]
    let onThrow: () -> Void
    let onPick: (Int) -> Void
    let onReroll: () -> Void
    let onPress: () -> Void
    let onEnd: () -> Void
    /// "End turn", or against the Paper Nest "Set watches" while there's Pollen for one.
    var endTitle = "End turn"
    /// iPad: the tray is a panel this wide in the left column, not a drawer across the bottom.
    var sideWidth: CGFloat? = nil
    /// iPad: what the die in hand can do that isn't about a meadow, shown under the dice.
    var inHand: AnyView? = nil
    /// A die that can do nothing was tapped: the table puts any die in hand back.
    var onIdle: () -> Void = {}

    /// The dice's size in the tray: as big as 52 points on a phone, smaller when there are many to
    /// fit across. The row has the tray's padding on each side and, on a phone, the tray's inset
    /// from the screen's edges as well: a row any wider would widen the whole table past the screen.
    /// On the iPad they're bigger, up to 68 points, in two rows when one row would make them small.
    static func dieSize(count: Int, across width: CGFloat? = nil) -> CGFloat {
        guard let width else {
            let n = CGFloat(max(1, count))
            let room = UIScreen.main.bounds.width - 2 * (16 + inset) - spacing * (n - 1)
            return min(52, floor(room / n))
        }
        let n = CGFloat(perRow(count: count, across: width))
        // A few points spare on each side: the dice tilt a little.
        return min(68, floor((width - 2 * 24 - spacing * (n - 1)) / n))
    }

    /// iPad: how many dice to a row. One row unless that would make them smaller than 52 points.
    static func perRow(count: Int, across width: CGFloat) -> Int {
        let n = max(1, count)
        let one = (width - 2 * 24 - spacing * CGFloat(n - 1)) / CGFloat(n)
        return one >= 52 || n <= 4 ? n : (n + 1) / 2
    }
    static let spacing: CGFloat = 8
    private var size: CGFloat { Self.dieSize(count: state.dice.count, across: sideWidth) }
    private var side: Bool { sideWidth != nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The turn a die was first picked in: the dice legend is put away from then on.
    @State private var pickedTurn: Int?
    /// The die that can do nothing that was tapped last: the prompt says why.
    @State private var idleTap: IdleTap?
    /// iPad: what each face does, opened from the (i) beside the dice.
    @State private var showLegend = false

    private struct IdleTap: Equatable {
        let die: Int
        let face: Face
        let turn: Int
    }

    private var state: GameState { session.state }
    private var legal: [Action] { session.legal(for: seat) }

    /// How far the phone's tray sits in from the edges of the screen.
    static let inset: CGFloat = 8

    var body: some View {
        // Worked out once for everything below: the engine lists every move each time.
        let legal = self.legal
        let usable = session.usableFaces(in: legal)
        VStack(alignment: .leading, spacing: 10) {
            if needsThrow && !side { throwHint }
            if side {
                HStack(alignment: .top, spacing: 8) {
                    prompt(legal: legal, usable: usable)
                    legendButton
                }
            } else {
                prompt(legal: legal, usable: usable)
            }
            diceRow(usable: usable)
            if let inHand, aiming != nil { inHand }
            // On the phone, with a die in hand the cards need the room.
            if !needsThrow && (aiming == nil || side) {
                comb
                buttons(legal: legal)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, side ? 14 : 8)
        .frame(maxWidth: .infinity)
        .background {
            if side {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.panel)
                    .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.18), radius: 10, y: 2)
            } else {
                // Inset from the edges of the screen, so the player's frame shows all the way
                // round; the bottom corners follow the screen's own.
                let bottom = PlayerFrame.cornerRadius > 0 ? PlayerFrame.cornerRadius - Self.inset : 20
                UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: bottom,
                                       bottomTrailingRadius: bottom, topTrailingRadius: 24, style: .continuous)
                    .fill(Theme.panel)
                    .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.18), radius: 14, y: -3)
                    .padding(.bottom, Self.inset)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
        .padding(.horizontal, side ? 0 : Self.inset)
        .overlay(alignment: .top) {
            if !side { Capsule().fill(Theme.Card.honeyLine.opacity(0.6)).frame(width: 40, height: 4).padding(.top, 5) }
        }
        // What each face of the die is for floats above the tray until the dice are thrown.
        .overlay(alignment: .top) {
            ZStack(alignment: .top) {
                // Only for everyone's first turn: after that it would cover the table every turn, and
                // How to play (in the game menu) and the die in hand say what each face does.
                if !side && showsLegend && needsThrow && inTheAir.isEmpty && !deckOpen && state.turn <= state.players.count {
                    DiceLegend(describer: session.describer)
                        .padding(.horizontal, side ? 0 : 12)
                        .fixedSize(horizontal: false, vertical: true)
                        // A zero-high frame on the tray's top edge: the legend hangs up from it.
                        .frame(height: 0, alignment: .bottom)
                        .offset(y: -10)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            // Gone the moment the dice leave the tray, not once they've landed. Only the legend
            // fades with it: the dice themselves leave the tray at once.
            .animation(.easeOut(duration: 0.15), value: inTheAir.isEmpty)
        }
        .animation(.easeOut(duration: 0.25), value: showsLegend)
    }

    /// Up from the start of the turn, through the throw, until a die is picked.
    private var showsLegend: Bool { pickedTurn != state.turn && !state.dice.contains(where: \.used) }

    // MARK: dice

    /// A die with no move now: it never opens the deck, and tapping it says why in the prompt.
    private func isIdle(_ i: Int, usable: Set<Face>) -> Bool {
        !needsThrow && state.dice.indices.contains(i) && !usable.contains(state.dice[i].face)
    }

    private func diceRow(usable: Set<Face>) -> some View {
        // One snapshot of the dice, as in the comb.
        let dice = state.dice
        let unused = dice.indices.filter { !dice[$0].used }
        let across = sideWidth.map { Self.perRow(count: dice.count, across: $0) } ?? max(1, unused.count)
        let rows = stride(from: 0, to: unused.count, by: across).map { Array(unused[$0..<min($0 + across, unused.count)]) }
        return VStack(alignment: .leading, spacing: Self.spacing + 4) {
          ForEach(rows.isEmpty ? [[]] : rows, id: \.self) { row in
           HStack(spacing: Self.spacing) {
            ForEach(row, id: \.self) { i in
                let idle = isIdle(i, usable: usable)
                Button {
                    if needsThrow {
                        onThrow()
                    } else if idle {
                        idleTap = IdleTap(die: i, face: dice[i].face, turn: state.turn)
                        onIdle()
                        if UIAccessibility.isVoiceOverRunning {
                            AccessibilityNotification.Announcement(session.idleReason(dice[i].face, seat: seat)).post()
                        }
                    } else {
                        idleTap = nil
                        pickedTurn = state.turn
                        onPick(i)
                    }
                } label: {
                    Group {
                        if needsThrow {
                            BlankDie(size: size, index: i, wobble: !reduceMotion)
                        } else if idle {
                            // Resting: no bob, faded, with a small mark in the corner.
                            DieView(face: dice[i].face, size: size)
                                .saturation(0.3)
                                .opacity(0.55)
                                .overlay(alignment: .topTrailing) { IdleMark(size: size * 0.36).offset(x: 4, y: -4) }
                                .matchedGeometryEffect(id: i, in: diceSpace)
                        } else {
                            DieView(face: dice[i].face, size: size, highlighted: aiming == i)
                                .modifier(Bob(index: i, on: !reduceMotion && aiming == nil))
                                .offset(y: aiming == i ? -10 : 0)
                                .scaleEffect(aiming == i ? 1.08 : 1)
                                .opacity(aiming != nil && aiming != i ? 0.45 : 1)
                                .matchedGeometryEffect(id: i, in: diceSpace)
                        }
                    }
                    .opacity(inTheAir.contains(i) || session.awaitingThrow.contains(i) ? 0 : 1)
                    .frame(width: size, height: size)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { slots[i] = $0 }
                }
                .buttonStyle(.plain)
                // Only while the dice are in the air (and not drawn here).
                .disabled(!inTheAir.isEmpty)
                .accessibilityLabel(needsThrow ? "Roll the dice" : "Die: \(session.describer.faceName(dice[i].face))\(idle ? ", can't be used now" : "")")
                .accessibilityHint(needsThrow ? (side ? "" : "Or shake the \(Device.name)")
                                   : idle ? session.idleReason(dice[i].face, seat: seat) : session.describer.faceText(dice[i].face))
            }
            Spacer(minLength: 0)
            if unused.isEmpty {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(Theme.Card.honeyLine)
                    .accessibilityLabel("All your dice are used")
            }
           }
           .frame(minHeight: size + 12)
          }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.3), value: aiming)
    }

    /// Why the die tapped last can't be used, while it's still there showing the same face.
    private func idleNote(usable: Set<Face>) -> String? {
        guard let tap = idleTap, aiming == nil, tap.turn == state.turn, state.dice.indices.contains(tap.die),
              !state.dice[tap.die].used, state.dice[tap.die].face == tap.face, !usable.contains(tap.face) else { return nil }
        return "\(session.describer.faceName(tap.face)): \(session.describer.lowerFirst(session.idleReason(tap.face, seat: seat)))"
    }

    /// One line saying what to do next.
    private func prompt(legal: [Action], usable: Set<Face>) -> some View {
        let canUse = !usable.isEmpty
        let diceLeft = state.dice.contains { !$0.used }
        let canReroll = legal.contains { if case .reroll = $0 { true } else { false } }
        let canPress = legal.contains { if case .press = $0 { true } else { false } }
        // Only what can be done now: no reroll without the Nectar for it, no press once it's used.
        let others = (canReroll ? ["reroll"] : []) + (canPress ? ["press"] : [])
        let stuck = others.isEmpty ? "These dice can't do anything now: end your turn"
            : "These dice can't do anything now: \(others.joined(separator: ", ")), or end your turn"
        let text = if needsThrow { side ? "Tap the dice to roll" : "Tap the dice, or shake the \(Device.name), to roll" }
            else if aiming != nil { side ? (deckOpen ? "Choose what it does on the card in the middle, or tap the die again to put it back"
                                                     : "Choose what it does under a meadow or below, or tap the die again to put it back")
                                         : "Choose what it does on a card above, or tap the die again to put it back" }
            else if let note = idleNote(usable: usable) { note }
            else if canUse { "Tap a die to see what it can do" }
            else if diceLeft { stuck }
            else { "All done: end your turn" }
        return Text(text)
            .font(.fellItalic(15, .subheadline))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: needsThrow ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: text)
    }

    /// iPad: the (i) beside the dice, for what each face does.
    private var legendButton: some View {
        Button { showLegend = true } label: {
            Image(systemName: "info.circle")
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, -6)
        .padding(.trailing, -10)
        .accessibilityLabel("What the dice do")
        .popover(isPresented: $showLegend, arrowEdge: .trailing) {
            ScrollView {
                DiceLegend(describer: session.describer)
                    .padding(6)
            }
            .frame(width: 380)
            .frame(maxHeight: 640)
            .fixedSize(horizontal: false, vertical: true)
            .presentationBackground(Theme.panel)
            .presentationCompactAdaptation(.popover)
        }
    }

    /// Tap or shake: shown as pictures (VoiceOver reads the dice as "Roll the dice").
    private var throwHint: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.tap.fill")
            Image(systemName: "iphone.gen3.radiowaves.left.and.right")
        }
        .font(.title3)
        .foregroundStyle(Theme.accent)
        .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.6)), isActive: !reduceMotion)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    /// The comb: each used die drops into a honeycomb cell.
    private var comb: some View {
        // One snapshot of the dice: a row drawn while the dice change (a new turn with a different
        // number of dice, online) must not read past the end.
        let dice = state.dice
        let used = dice.indices.filter { dice[$0].used }
        let cells = used.map { (index: $0, die: dice[$0]) }
        return HStack(spacing: 3) {
            ForEach(0..<dice.count, id: \.self) { k in
                ZStack {
                    Hexagon().fill(k < cells.count ? Theme.Card.honeyInner : Theme.background)
                    Hexagon().stroke(Theme.Card.honeyLine.opacity(0.7), lineWidth: 1.2)
                    if k < cells.count {
                        FaceIcon(face: cells[k].die.face, size: 18)
                            .opacity(cells[k].die.spent ? 0.35 : 1)
                            .matchedGeometryEffect(id: cells[k].index, in: diceSpace)
                    }
                }
                .frame(width: 30, height: 34)
            }
            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(used.isEmpty ? "The comb is empty" : "Used this turn: " + cells.map { session.describer.faceName($0.die.face) }.joined(separator: ", "))
    }

    // MARK: buttons

    /// Reroll and Press only when they can be used now; End turn always.
    private func buttons(legal: [Action]) -> some View {
        let canReroll = legal.contains { if case .reroll = $0 { true } else { false } }
        let canPress = legal.contains { if case .press = $0 { true } else { false } }
        // Nothing left to do with the dice: End turn is the next step.
        let done = !legal.contains { if case .useDie = $0 { true } else { false } }
        // The iPad's column is narrow: End turn gets a row to itself.
        // So does very large text, or the buttons' words would be cut short.
        let stacked = side || typeSize.isAccessibilitySize
        let row = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return row {
          HStack(spacing: 8) {
            if canReroll {
                let price = session.engine.rerollPrice(state)
                Button(price == 0 ? "Reroll · free" : "Reroll", action: onReroll)
                    .buttonStyle(PaperButtonStyle(kind: .outline))
                    .accessibilityHint(price == 0 ? "Roll some of your dice again. Your first reroll each turn is free"
                                                  : "Pay \(price) Nectar to roll some of your dice again")
            }
            if canPress {
                // "Honey Press" doesn't fit beside Reroll and End turn on a small phone.
                Button("Press", action: onPress)
                    .buttonStyle(PaperButtonStyle(kind: .honey))
                    .accessibilityHint("The Honey Press: put two dice in to set a third to any face")
            }
            if session.undoState != nil {
                Button { session.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(PaperButtonStyle(kind: .quiet))
                    .accessibilityLabel("Undo")
                    .accessibilityHint("Takes back your last move")
            }
            Spacer(minLength: 0)
          }
            Button(action: onEnd) { Text(endTitle).frame(maxWidth: stacked ? .infinity : nil) }
                .buttonStyle(PaperButtonStyle(kind: done ? .primary : .outline))
                .modifier(Pulse(on: done && !reduceMotion))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// The mark on a die that can do nothing now: a small resting moon.
private struct IdleMark: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "moon.zzz.fill")
            .font(.system(size: size * 0.6, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .frame(width: size, height: size)
            .background(Theme.panel, in: Circle())
            .overlay(Circle().strokeBorder(Theme.line))
            .accessibilityHidden(true)
    }
}

/// A die not yet thrown: plain paper, wobbling to be picked up.
private struct BlankDie: View {
    let size: CGFloat
    let index: Int
    let wobble: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .fill(LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .strokeBorder(Theme.Card.rule, lineWidth: 1.2)
            Image(systemName: "questionmark")
                .font(.system(size: size * 0.38, weight: .semibold, design: .serif))
                .foregroundStyle(Theme.Card.soft.opacity(0.5))
        }
        .frame(width: size, height: size)
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.25), radius: 3, y: 2)
        .phaseAnimator(wobble ? [0.0, -7, 6, 0, 0, 0] : [0.0]) { content, angle in
            content.rotationEffect(.degrees(angle)).offset(y: angle == 0 ? 0 : -3)
        } animation: { _ in .easeInOut(duration: 0.12).delay(Double(index) * 0.03) }
    }
}

/// Unused dice bob gently, each a little out of step, so they look ready to pick up.
private struct Bob: ViewModifier {
    let index: Int
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.phaseAnimator([0.0, 1.0]) { view, phase in
                view.offset(y: -3 * phase)
            } animation: { _ in .easeInOut(duration: 0.9 + Double(index % 3) * 0.15) }
        } else {
            content
        }
    }
}

/// A slow pulse on the button to press next.
private struct Pulse: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on {
            content.phaseAnimator([1.0, 1.06]) { view, s in
                view.scaleEffect(s)
            } animation: { _ in .easeInOut(duration: 0.8) }
        } else {
            content
        }
    }
}
