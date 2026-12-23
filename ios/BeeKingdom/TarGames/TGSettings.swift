import SwiftUI

/// Settings, opened from the gear on the home screen: the choices that belong to the whole app
/// or that a game keeps out of its own screens. For now, the look Trail wears.
///
/// A new Trail look appears here by itself once it is a case of `TrailSkin` (TrailLook.swift).
struct TGSettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrailSkin.key) private var trailSkin = TrailSkin.earthworm.rawValue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Settings").font(TGFont.display(.title2)).foregroundStyle(TGTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                section("Trail theme") {
                    ForEach(TrailSkin.allCases) { skin in
                        choice(skin.name, skin.about, on: skin.rawValue == trailSkin) { trailSkin = skin.rawValue } sample: {
                            Image(skin.tile).resizable().scaledToFill()
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .tgPadText()
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).kerning(0.6).foregroundStyle(TGTheme.muted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// One thing to pick, with a small picture of it; the one that's chosen is outlined and checked.
    private func choice(_ name: String, _ about: String, on: Bool, pick: @escaping () -> Void, @ViewBuilder sample: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button(action: pick) {
            HStack(spacing: 12) {
                sample()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body.weight(.semibold)).foregroundStyle(TGTheme.ink)
                    Text(about).font(.footnote).foregroundStyle(TGTheme.muted)
                }
                Spacer(minLength: 0)
                if on {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(TGTheme.accent)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TGTheme.paper, in: shape)
            .overlay(shape.strokeBorder(on ? TGTheme.accent : TGTheme.line, lineWidth: on ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
