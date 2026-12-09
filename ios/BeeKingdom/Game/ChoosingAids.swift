import SwiftUI
import BeeKingdomCore

/// What you have, on one line, while choosing a move: Nectar, Pollen and bees at home, each with
/// its icon and a word. It stays in sight because the deck and the lists cover the table.
struct HoldingsStrip: View {
    let player: PlayerState
    /// For the bee in the player's own color; without it, a plain one.
    var session: GameSession? = nil
    var size: CGFloat = 15

    private var home: Int { player.bees.filter { $0 == .home }.count }

    var body: some View {
        HStack(spacing: 5) {
            ResourceIcon(resource: .nectar, size: size * 0.95)
            Text("\(player.nectar) Nectar")
            dot
            ResourceIcon(resource: .pollen, size: size * 0.95)
            Text("\(player.pollen) Pollen")
            dot
            Group {
                if let session {
                    HiveToken(session: session, seat: player.seat, size: size * 0.95)
                } else {
                    BeeToken(color: Theme.muted, size: size * 0.95)
                }
            }
            .accessibilityHidden(true)
            Text(home == 1 ? "1 bee at home" : "\(home) bees at home")
        }
        .font(.fell(size, .subheadline))
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You have \(player.nectar) Nectar, \(player.pollen) Pollen and \(home == 1 ? "1 bee" : "\(home) bees") at home")
    }

    private var dot: some View {
        Text("·").foregroundStyle(Theme.muted).accessibilityHidden(true)
    }
}

/// The one way to close an overlay or panel that has no navigation bar: a filled cross at the
/// top right, 44 points to tap.
struct CloseButton: View {
    /// What closing does, for VoiceOver ("Puts the die back").
    var hint: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 28))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.muted)
        .accessibilityLabel("Close")
        .accessibilityHint(hint ?? "")
    }
}

extension Choice {
    /// Whether making this move would change anything. A gather that brings in nothing doesn't;
    /// moves that only send a bee somewhere are real moves and stay.
    var doesSomething: Bool {
        if case .gather? = MoveWords.effect(action) { return outcome.contains("+") }
        return true
    }

    /// Whether this move sends a bee somewhere (so picking the bee means it leaves where it is).
    var flies: Bool {
        if case .fly? = MoveWords.effect(action) { return true }
        return false
    }
}
