import SwiftUI
import BeeKingdomCore

/// Shown above the tray while this turn's dice wait to be thrown: each face of the die and what
/// it's for. It fades away the moment the dice leave the tray.
struct DiceLegend: View {
    let describer: Describer
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What the dice do")
                .font(.fellCaps(20, .headline))
                .foregroundStyle(Theme.ink)
            ForEach(Face.allCases, id: \.self) { face in
                HStack(alignment: typeSize.isAccessibilitySize ? .center : .top, spacing: 10) {
                    DieView(face: face, size: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(describer.faceName(face))
                            .font(.fellCaps(16, .subheadline))
                            .foregroundStyle(Theme.ink)
                        // With very large text the six explanations would run off the top of
                        // the screen: the names stay, and each die says what it does when picked.
                        if !typeSize.isAccessibilitySize {
                            Text(describer.faceText(face))
                                .font(.fell(14, .footnote))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.panel)
                .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.22), radius: 12, y: 3)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.Card.honeyLine.opacity(0.5), lineWidth: 1)
        }
    }
}
