import SwiftUI
import BeeKingdomCore

/// A painted meadow card, matching bees/meadow-card.css: the painting across the card on faded ivory
/// paper, points and resource down the left, the claim track down the right, name at the bottom with
/// the Latin name and the card's catalogue number ("No. 8") under it.
/// Everything scales with `width` (one unit `u` is a twentieth of the card's width, like the web's 1em).
/// `compact` hides the power and flavor text for small cards on the table.
struct MeadowCardView: View {
    let meadow: Meadow
    var width: CGFloat = 240
    var compact = false
    @State private var explaining = false

    private var u: CGFloat { width / 20 }
    private var height: CGFloat { width * 7 / 5 }

    var body: some View {
        ZStack {
            paper
            painting
            LinearGradient(stops: [.init(color: Theme.Card.paper.opacity(0), location: 0), .init(color: Theme.Card.paper, location: 0.42)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height * 0.42)
                .frame(maxHeight: .infinity, alignment: .bottom)
            leftColumn
                .padding(.leading, 0.7 * u).padding(.top, 0.75 * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            rightColumn
                .padding(.trailing, 0.7 * u).padding(.top, 0.75 * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            footer
                .padding(.horizontal, u).padding(.bottom, 0.8 * u)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: width * 0.045, style: .continuous))
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.12), radius: 0.1 * u, y: 0.05 * u)
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.35), radius: 0.8 * u, y: 0.6 * u)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(meadow.name), \(meadow.res == .nectar ? "Nectar" : "Pollen") meadow, claimed by \(meadow.track.name)")
        .accessibilityValue(compact ? "" : meadow.power ?? "")
        .modifier(ExplainAction(enabled: !compact && meadow.plain != nil, explaining: $explaining))
    }

    // MARK: paper and painting

    private var paper: some View {
        EllipticalGradient(stops: [.init(color: Theme.Card.paperMid, location: 0),
                                   .init(color: Theme.Card.paper, location: 0.7),
                                   .init(color: Theme.Card.paperEdge, location: 1)],
                           center: UnitPoint(x: 0.5, y: 0.42), startRadiusFraction: 0, endRadiusFraction: 0.85)
    }

    /// The painting's paper is whitened (design/whiten-paper.py), so multiplying it onto the card's paper
    /// leaves only the plant. Scaled back a little and anchored low; left, right and bottom edges feathered.
    @ViewBuilder private var painting: some View {
        if let image = Paintings.image(meadow.painting) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
                .saturation(0.92)
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                                     .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                }
                .scaleEffect(0.88, anchor: UnitPoint(x: 0.5, y: 0.8))
                .blendMode(.multiply)
        }
    }

    // MARK: left: points, what the meadow gives

    private var leftColumn: some View {
        VStack(spacing: 0.45 * u) {
            ZStack {
                Hexagon().fill(Theme.Card.honey)
                Hexagon().strokeBorderLike(Theme.Card.honeyLine, width: 0.11 * u)
                Hexagon().stroke(Theme.Card.honeyInner.opacity(0.8), style: StrokeStyle(lineWidth: 0.05 * u, lineJoin: .round)).padding(0.2 * u)
                Text(meadow.points.map(String.init) ?? "?")
                    .font(.custom(Fell.roman, fixedSize: 1.25 * u))
                    .foregroundStyle(Theme.Card.ink)
                    .offset(y: 0.08 * u)
            }
            .frame(width: 1.95 * u, height: 2.2 * u)

            ZStack {
                Circle().fill(meadow.res == .nectar
                              ? LinearGradient(colors: [Theme.Card.nectarTop, Theme.Card.nectarBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                              : LinearGradient(colors: [Theme.Card.pollenTop, Theme.Card.pollenBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: .black.opacity(0.3), radius: 0.12 * u, y: 0.05 * u)
                Group {
                    if meadow.res == .nectar { NectarDrop().fill(.white) } else { PollenGrain().fill(.white) }
                }
                .frame(width: 0.95 * u, height: 0.95 * u)
            }
            .frame(width: 1.65 * u, height: 1.65 * u)
        }
    }

    // MARK: right: claim track, read from the bottom up to the dance at the top

    /// A hexagon per climb, as on the table, with the start below them: a small honey dot, like
    /// the honey start box the table draws before the climbs. The table's boxes and these marks
    /// count the same (start + climbs).

    private var rightColumn: some View {
        let isDance = meadow.track == .waggleDance
        return VStack(spacing: 0.18 * u) {
            ZStack {
                Circle().fill(Theme.Card.paper.opacity(0.85))
                Circle().strokeBorder(isDance ? Theme.Card.danceRing : Theme.Card.buzzRing, lineWidth: 0.1 * u)
                TrackIcon(isDance: isDance, size: 1.45 * u)
            }
            .frame(width: 2.2 * u, height: 2.2 * u)

            ForEach(0..<(meadow.trackLen ?? 3), id: \.self) { _ in
                ZStack {
                    Hexagon().fill(Theme.Card.paper.opacity(0.85))
                    Hexagon().strokeBorderLike(Theme.Card.trackLine, width: 0.08 * u)
                }
                .frame(width: 1.05 * u, height: 1.2 * u)
            }
            ZStack {
                Circle().fill(Theme.Card.honey)
                Circle().strokeBorder(Theme.Card.honeyLine, lineWidth: 0.08 * u)
            }
            .frame(width: 0.7 * u, height: 0.7 * u)

            SidewaysText(text: meadow.track.name, size: 1.3 * u)
                .padding(.top, 0.2 * u)
        }
    }

    // MARK: bottom: name, Latin name, power, flavor

    private var footer: some View {
        VStack(spacing: 0) {
            Text(meadow.name)
                .font(.custom(Fell.smallCaps, fixedSize: 1.55 * u))
                .foregroundStyle(Theme.Card.ink)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            // The card's number is a catalogue mark, not a stat: small and quiet, after the Latin name.
            Text("\(meadow.latin) · No. \(meadow.num)")
                .font(.custom(Fell.italic, fixedSize: 0.72 * u))
                .foregroundStyle(Theme.Card.soft)
                .padding(.top, 0.1 * u)
            if !compact {
                powerText
                    .padding(.vertical, 0.22 * u)
                    .frame(maxWidth: 15 * 0.66 * u)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.Card.rule).frame(height: max(0.5, 0.04 * u)) }
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.Card.rule).frame(height: max(0.5, 0.04 * u)) }
                    .padding(.top, 0.45 * u)
                Text(meadow.flavor)
                    .font(.custom(Fell.italic, fixedSize: 0.62 * u))
                    .foregroundStyle(Theme.Card.flavor)
                    .multilineTextAlignment(.center)
                    .padding(.top, 0.35 * u)
            }
        }
    }

    /// The power as printed, with an (i) when there's an everyday explanation: tap it to read that.
    @ViewBuilder private var powerText: some View {
        let text = Text(meadow.power ?? "Power · from the original #\(meadow.num)")
            .font(.custom(Fell.roman, fixedSize: 0.66 * u))
            .foregroundStyle(Theme.Card.soft)
        if let plain = meadow.plain {
            Button { explaining = true } label: {
                (text + Text("  ") + Text(Image(systemName: "info.circle"))
                    .font(.system(size: 0.7 * u, weight: .semibold))
                    .foregroundStyle(Theme.Card.danceRing))
                    .multilineTextAlignment(.leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $explaining) {
                PowerExplanation(meadow: meadow, plain: plain)
                    .presentationCompactAdaptation(.popover)
            }
        } else {
            text
        }
    }
}

/// The everyday explanation of a meadow's power, shown from the (i) on the card.
private struct PowerExplanation: View {
    let meadow: Meadow
    let plain: String

    private var alwaysOn: Bool { meadow.power?.hasPrefix("Always on") == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(meadow.name).font(.fellCaps(19, .headline)).foregroundStyle(Theme.ink)
            Text(plain).font(.fell(18)).foregroundStyle(Theme.ink)
            Text(alwaysOn
                 ? "It works by itself once you've claimed this meadow."
                 : "To use it, land a bee on this flower, or roll Tend the Garden once you've claimed the meadow.")
                .font(.fellItalic(16, .footnote))
                .foregroundStyle(Theme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 300, alignment: .leading)
        .padding(18)
        .background(Theme.background)
    }
}

/// VoiceOver: the card reads as one element, so its explanation is an action on it.
private struct ExplainAction: ViewModifier {
    let enabled: Bool
    @Binding var explaining: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: "Explain the power") { explaining = true }
        } else {
            content
        }
    }
}

// MARK: - helpers

/// Text set sideways, reading top to bottom, laid out at its rotated size.
private struct SidewaysText: View {
    let text: String
    let size: CGFloat
    var body: some View {
        RotatedLayout {
            Text(text)
                .font(.custom(Fell.smallCaps, fixedSize: size))
                .foregroundStyle(Theme.Card.soft)
                .fixedSize()
                .padding(.horizontal, 0.08 * size)
                .paperPatch(size / 1.3)
                .rotationEffect(.degrees(90))
        }
    }
}

/// Gives its one child a frame with width and height swapped, so a 90° rotation fits.
private struct RotatedLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let s = child.sizeThatFits(.unspecified)
        return CGSize(width: s.height, height: s.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
    }
}

private extension View {
    /// The soft, see-through patch of paper under side text, so it reads over the painting.
    func paperPatch(_ u: CGFloat) -> some View {
        background(
            Capsule().fill(Theme.Card.paper.opacity(0.72))
                .blur(radius: 0.25 * u)
                .padding(-0.2 * u)
        )
    }
}

private extension Shape {
    /// A stroke kept inside the shape's frame (Hexagon isn't an InsettableShape).
    func strokeBorderLike(_ color: Color, width: CGFloat) -> some View {
        self.stroke(color, style: StrokeStyle(lineWidth: width, lineJoin: .round)).padding(width / 2)
    }
}
