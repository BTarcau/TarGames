import SwiftUI
import BeeKingdomCore

/// A hive as a painted card, matching the Hives section of bees/card-gallery.html: its painting
/// (art/hives/<id>.jpg) on faded ivory paper, a bee seal in the hive's color, its name and where
/// it stands, and what every hive starts with. The Paper Nest (the wasps, for solo games) is the
/// same card with a striped seal and no starting line. Everything scales with `width`.
struct HiveCardView: View {
    let name: String
    let text: String
    /// The file in art/hives, without ".jpg".
    let picture: String
    /// The hive's color; nil for the Paper Nest.
    let color: Color?
    /// What each hive starts with; nil for the Paper Nest.
    let start: Start?
    /// The bees a hive starts with at home: its first level's bees, as the game deals them.
    /// (`Start.bees` in the card data is a different, larger number.) Nil shows `start.bees`.
    let startBees: Int?
    var width: CGFloat = 240
    var compact = false

    init(hive: Hive, start: Start, startBees: Int? = nil, width: CGFloat = 240, compact: Bool = false) {
        name = hive.name; text = hive.text; picture = hive.id
        color = Color(hexString: hive.color)
        self.start = start
        self.startBees = startBees
        self.width = width; self.compact = compact
    }

    init(nest: PaperNest, width: CGFloat = 240, compact: Bool = false) {
        name = nest.name; text = nest.text; picture = "paper-nest"
        color = nil; start = nil; startBees = nil
        self.width = width; self.compact = compact
    }

    private var u: CGFloat { width / 20 }
    private var height: CGFloat { width * 7 / 5 }

    var body: some View {
        VStack(spacing: 0) {
            painting
            Text(name)
                .font(.custom(Fell.smallCaps, fixedSize: 1.75 * u))
                .foregroundStyle(Theme.Card.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, -0.5 * u)
            Text(text)
                .font(.custom(Fell.italic, fixedSize: (start == nil ? 0.8 : 1.0) * u))
                .foregroundStyle(Theme.Card.flavor)
                .multilineTextAlignment(.center)
                .lineLimit(start == nil ? 4 : 2)
                .minimumScaleFactor(0.7)
                .padding(.top, 0.2 * u)
                .padding(.horizontal, 1.1 * u)
            if let start {
                Rectangle().fill(Theme.Card.rule).frame(height: max(0.5, 0.04 * u))
                    .padding(.horizontal, 1.2 * u)
                    .padding(.top, 0.7 * u)
                HStack(spacing: 1.1 * u) {
                    startItem(startBees ?? start.bees) { BeeToken(color: color ?? Theme.Card.honeyLine, size: 1.25 * u) }
                    startItem(start.nectar) { ResourceIcon(resource: .nectar, size: 1.0 * u) }
                    startItem(start.pollen) { ResourceIcon(resource: .pollen, size: 1.0 * u) }
                }
                .padding(.top, 0.45 * u)
            }
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height)
        .background {
            EllipticalGradient(stops: [.init(color: Theme.Card.paperMid, location: 0),
                                       .init(color: Theme.Card.paper, location: 0.7),
                                       .init(color: Theme.Card.paperEdge, location: 1)],
                               center: UnitPoint(x: 0.5, y: 0.42), startRadiusFraction: 0, endRadiusFraction: 0.85)
        }
        .overlay(alignment: .topLeading) { seal.padding(0.9 * u) }
        .clipShape(RoundedRectangle(cornerRadius: width * 0.045, style: .continuous))
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.12), radius: 0.1 * u, y: 0.05 * u)
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(0.35), radius: 0.8 * u, y: 0.6 * u)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name). \(text)")
        .accessibilityValue(start.map { "Starts with \(startBees ?? $0.bees) bees, \($0.nectar) Nectar and \($0.pollen) Pollen" } ?? "")
    }

    /// The painting, square across the top. Its paper is whitened like the meadows', so multiplying
    /// it onto the card leaves only the picture; the bottom and sides are feathered into the paper.
    @ViewBuilder private var painting: some View {
        if let image = Paintings.image("art/hives/\(picture).jpg") {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: width)
                .clipped()
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                                     .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                                             startPoint: .leading, endPoint: .trailing))
                }
                .blendMode(.multiply)
        } else {
            // Until a painting arrives, a cell of comb stands in.
            Hexagon().stroke(Theme.Card.rule, lineWidth: 0.15 * u)
                .frame(width: 8 * u, height: 9 * u)
                .frame(width: width, height: width)
        }
    }

    /// The hive's color as a round seal with a bee; the wasps' is striped.
    private var seal: some View {
        ZStack {
            if let color {
                Circle().fill(RadialGradient(colors: [color.mix(with: .white, by: 0.45), color], center: UnitPoint(x: 0.35, y: 0.3),
                                             startRadius: 0, endRadius: 1.6 * u))
            } else {
                Circle().fill(Color(hex: 0xd9b032))
                    .overlay {
                        HStack(spacing: 0.3 * u) {
                            ForEach(0..<5, id: \.self) { _ in Rectangle().fill(Color(hex: 0x2a2418)).frame(width: 0.3 * u) }
                        }
                        .rotationEffect(.degrees(45))
                    }
                    .clipShape(Circle())
            }
            Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.12 * u)
            if color != nil { BeeGlyph().padding(0.4 * u) }
        }
        .frame(width: 2.3 * u, height: 2.3 * u)
        .shadow(color: .black.opacity(0.3), radius: 0.15 * u, y: 0.06 * u)
    }

    private func startItem(_ n: Int, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 0.25 * u) {
            Text("\(n)").font(.custom(Fell.roman, fixedSize: 0.95 * u)).foregroundStyle(Theme.Card.soft)
            icon()
        }
    }
}
