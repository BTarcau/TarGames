import SwiftUI

// Brick Smash's family leaderboard: today's Daily (fastest clear first, 30 s added for each ball
// lost past 3) and the fastest Daily ever. The server is the shared one (worker/leaderboard.js).

private struct SmashRow: Decodable, Sendable {
    var id: String
    var name: String
    var time: Int
    var penalty: Int
    var mistakes: Int?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        time = (try? c.decode(Int.self, forKey: .time)) ?? Int(((try? c.decode(Double.self, forKey: .time)) ?? 0).rounded())
        penalty = Int(((try? c.decode(Double.self, forKey: .penalty)) ?? 0).rounded())
        mistakes = try? c.decode(Int.self, forKey: .mistakes)
    }
    enum CodingKeys: String, CodingKey { case id, name, time, penalty, mistakes }
}
private struct SmashRows: Decodable, Sendable { var rows: [SmashRow]? }

struct SmashLeadersView: View {
    @Bindable var model: SmashModel

    @State private var rows: [SmashRow] = []
    @State private var shownTab: SmashBoardTab = .daily
    @State private var note = ""
    @State private var naming = false
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private struct LoadKey: Hashable { var tab: SmashBoardTab; var reload: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .lastTextBaseline) {
                Text("Leaderboard").font(TGFont.display(.title3)).foregroundStyle(TGTheme.ink)
                Spacer()
                if let p = model.player {
                    Button {
                        name = p.name
                        naming = true
                        nameFocused = true
                    } label: {
                        Text("Playing as \(p.name) · change").font(.caption).underline().foregroundStyle(TGTheme.muted)
                            .frame(minHeight: 44, alignment: .bottom).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            TGPanel {
                if model.player == nil || naming { nameForm }
                TGSeg(options: [(value: SmashBoardTab.daily, label: "Today's daily"), (value: SmashBoardTab.best, label: "Fastest ever")],
                      selection: $model.boardTab)
                list
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(TGTheme.muted) }
            }
        }
        .task(id: LoadKey(tab: model.boardTab, reload: model.boardReload)) { await load() }
    }

    private var nameForm: some View {
        HStack(spacing: 8) {
            TextField("Your name, like Dad or Corrie", text: $name)
                .textContentType(.nickname)
                .submitLabel(.join)
                .focused($nameFocused)
                .onSubmit(join)
                .onChange(of: name) { _, new in if new.count > 20 { name = String(new.prefix(20)) } }
                .foregroundStyle(TGTheme.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(TGTheme.bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 1))
            Button(action: join) {
                Text("Join").font(.subheadline.weight(.medium)).foregroundStyle(TGTheme.onAccent)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(TGTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func join() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.join(as: name)
        naming = false
        nameFocused = false
    }

    @ViewBuilder private var list: some View {
        if rows.isEmpty {
            if note != "Loading…" && !note.hasPrefix("Couldn't") {
                Text(shownTab == .daily ? "No one has cleared today's Daily yet. Be the first." : "No times yet.")
                    .font(.subheadline).foregroundStyle(TGTheme.muted).padding(.vertical, 6)
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { k, r in
                    let me = r.id == model.player?.id
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(k + 1)").font(.footnote).foregroundStyle(TGTheme.muted).frame(minWidth: 20, alignment: .leading)
                        Text(r.name).font(.body.weight(.semibold)).foregroundStyle(me ? TGTheme.accent : TGTheme.ink).lineLimit(1)
                        if let lost = r.mistakes, lost > 0, shownTab == .daily {
                            Text("\(lost) lost").font(.caption2).foregroundStyle(TGTheme.muted)
                        }
                        Spacer(minLength: 0)
                        if r.penalty > 0 {
                            Text("+\(TGDay.clock(r.penalty))").font(.caption).monospacedDigit().foregroundStyle(TGTheme.bad)
                                .accessibilityLabel("including \(TGDay.clock(r.penalty)) for balls lost past 3")
                        }
                        Text(TGDay.clock(r.time)).font(TGFont.display(.body)).monospacedDigit().foregroundStyle(TGTheme.ink)
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .contain)
                    if k < rows.count - 1 { Rectangle().fill(TGTheme.line).frame(height: 1) }
                }
            }
        }
    }

    private func load() async {
        let tab = model.boardTab
        note = "Loading…"
        if model.player == nil { model.player = TGPlayer.fromGameCenter() }
        do {
            let data: SmashRows = tab == .daily
                ? try await TGLeaderboard.get(game: SmashModel.game, path: "/daily", params: ["date": TGDay.today()])
                : try await TGLeaderboard.get(game: SmashModel.game, path: "/best", params: [:])
            if Task.isCancelled { return }
            rows = data.rows ?? []
            shownTab = tab
            note = tab == .daily ? "Everyone gets the same board today. Each ball lost past 3 adds 30 seconds."
                                 : "The fastest Daily each player has cleared."
        } catch {
            if Task.isCancelled { return }
            note = "Couldn't reach the leaderboard. Check your connection."
        }
    }
}
