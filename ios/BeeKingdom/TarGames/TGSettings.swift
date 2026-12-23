import SwiftUI

/// Settings, opened from the gear on the home screen: the choices that belong to the whole app
/// or that a game keeps out of its own screens: the look Trail wears, and starting Webs over.
///
/// A new Trail look appears here by itself once it is a case of `TrailSkin` (TrailLook.swift).
struct TGSettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(TrailSkin.key) private var trailSkin = TrailSkin.earthworm.rawValue
    /// Webs solved, in all levels; with none, starting over isn't offered.
    @State private var websSolved = 0
    @State private var websReset = false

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
                if websSolved > 0 {
                    section("Webs") { startOver }
                }
                Text(build).font(.footnote).foregroundStyle(TGTheme.muted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .padding(20)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .tgPadText()
        }
        .background(TGTheme.bg.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .onAppear { websSolved = WebsProgress.solved }
        .alert("Start Webs over?", isPresented: $websReset) {
            Button("Start over", role: .destructive) {
                WebsProgress.startOver()
                websSolved = 0
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(warning)
        }
    }

    /// The build that is running, read from the app itself, so it is right in every build.
    private var build: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let number = info?["CFBundleVersion"] as? String ?? ""
        return "TarGames \(version), build \(number)"
    }

    private var warning: String {
        var text = "Every web in Easy, Medium and Hard can be solved again. This won't change the leaderboards: they keep your best totals, and only move once new totals pass them."
        if websSolved < WebsProgress.total {
            text += " You've solved \(websSolved) of \(WebsProgress.total), so that progress is lost: you start again from the first webs with no points."
        }
        return text
    }

    private var startOver: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { websReset = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Completed webs").font(.body.weight(.semibold)).foregroundStyle(TGTheme.ink)
                    Text("\(websSolved) of \(WebsProgress.total) solved, all levels").font(.footnote).foregroundStyle(TGTheme.muted)
                }
                Spacer(minLength: 0)
                Text("Start over").font(.body.weight(.semibold)).foregroundStyle(.red)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(TGTheme.paper, in: shape)
            .overlay(shape.strokeBorder(TGTheme.line, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Asks first")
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
