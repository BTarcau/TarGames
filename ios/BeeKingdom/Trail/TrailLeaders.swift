import SwiftUI

// Trail's family leaderboard, as in trail/index.html: today's daily and best times, and the
// player's name (taken from Game Center when there isn't one yet).

private struct TrailRow: Decodable, Sendable {
    var id: String
    var name: String
    var time: Int
    var hints: Int?
    /// Seconds added for hints past the first 3 (already inside `time`).
    var penalty: Int
    var level: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        time = (try? c.decode(Int.self, forKey: .time)) ?? Int(((try? c.decode(Double.self, forKey: .time)) ?? 0).rounded())
        hints = try? c.decode(Int.self, forKey: .hints)
        penalty = Int(((try? c.decode(Double.self, forKey: .penalty)) ?? 0).rounded())
        level = try? c.decode(String.self, forKey: .level)
    }
    enum CodingKeys: String, CodingKey { case id, name, time, hints, penalty, level }
}
private struct TrailRows: Decodable, Sendable { var rows: [TrailRow]? }

struct TrailLeadersView: View {
    @Bindable var model: TrailModel

    @State private var rows: [TrailRow] = []
    @State private var shownTab: TrailBoardTab = .daily
    @State private var note = ""
    @State private var naming = false
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private var today: String { TGDay.today() }
    private var day: String { today }

    private struct LoadKey: Hashable { var tab: TrailBoardTab; var day: String; var reload: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TrailPanel { TrailHeader("Leaders") {
                if let p = model.player {
                    Button {
                        name = p.name
                        naming = true
                        nameFocused = true
                    } label: {
                        Text("Playing as \(p.name) · change")
                            .font(.trail(15, .caption)).underline().foregroundStyle(TrailTheme.muted)
                            .multilineTextAlignment(.trailing)
                            .frame(minHeight: 44, alignment: .bottom)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } }

            TrailPanel {
                if model.player == nil || naming { nameForm }
                TrailSeg(options: [(value: TrailBoardTab.daily, label: "Today's daily"),
                                (value: TrailBoardTab.best, label: "Best times")],
                      selection: $model.boardTab)
                list
                if !note.isEmpty { Text(note).font(.trail(15, .caption)).foregroundStyle(TrailTheme.muted) }
            }
        }
        .task(id: LoadKey(tab: model.boardTab, day: day, reload: model.boardReload)) { await load() }
    }

    // MARK: Pieces

    private var nameForm: some View {
        HStack(spacing: 8) {
            TextField("Your name, like Dad or Corrie", text: $name)
                .font(.trail(18))
                .textContentType(.nickname)
                .submitLabel(.join)
                .focused($nameFocused)
                .onSubmit(join)
                .onChange(of: name) { _, new in if new.count > 20 { name = String(new.prefix(20)) } }
                .foregroundStyle(TrailTheme.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(TrailTheme.bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TrailTheme.lineStrong, lineWidth: 1))
            Button(action: join) {
                Text("Join")
                    .font(.trailCaps(18, .subheadline)).foregroundStyle(TrailTheme.onAccent)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .background(TrailTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                Text(shownTab == .daily ? (day == today ? "No one has solved today's daily yet. Be the first." : "No scores for this day.") : "No times yet.")
                    .font(.trail(18, .subheadline)).foregroundStyle(TrailTheme.muted).padding(.vertical, 6)
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { k, r in
                    let me = r.id == model.player?.id
                    let rank = shownTab == .best ? (r.level.flatMap(TrailMode.init(rawValue:))?.name ?? "") : "\(k + 1)"
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rank).font(shownTab == .best ? .trail(16, .footnote) : TrailTheme.digits(.footnote, .regular)).foregroundStyle(TrailTheme.muted)
                            .frame(minWidth: shownTab == .best ? 50 : 20, alignment: .leading)
                        Text(r.name).font(.trailCaps(19, .body)).foregroundStyle(me ? TrailTheme.accent : TrailTheme.ink).lineLimit(1)
                        if shownTab == .daily, (r.hints ?? 0) > 0 {
                            Text("H").font(.trailCaps(14, .caption2)).foregroundStyle(TrailTheme.onBadge)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(TrailTheme.helped, in: Capsule())
                                .accessibilityLabel("Used hints")
                        }
                        Spacer(minLength: 0)
                        if r.penalty > 0 {
                            Text("+\(TGDay.clock(r.penalty))").font(TrailTheme.digits(.caption, .regular)).monospacedDigit().foregroundStyle(TrailTheme.bad)
                                .accessibilityLabel("including \(TGDay.clock(r.penalty)) for hints past 3")
                        }
                        Text(TGDay.clock(r.time)).font(TrailTheme.digits(.body)).monospacedDigit().foregroundStyle(TrailTheme.ink)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .accessibilityElement(children: .contain)
                    if k < rows.count - 1 { Rectangle().fill(TrailTheme.line).frame(height: 1) }
                }
            }
        }
    }

    // MARK: Loading

    private func load() async {
        let tab = model.boardTab, day = day
        note = "Loading…"
        if model.player == nil { model.player = TGPlayer.fromGameCenter() }
        do {
            let data: TrailRows = tab == .daily
                ? try await TGLeaderboard.get(game: TrailModel.game, path: "/daily", params: ["date": day])
                : try await TGLeaderboard.get(game: TrailModel.game, path: "/best", params: [:])
            if Task.isCancelled { return }
            rows = data.rows ?? []
            shownTab = tab
            note = (tab == .daily ? "Everyone gets the same puzzle today." : "Fastest solve on each level.")
                + " Each hint past 3 adds 30 seconds."
        } catch {
            if Task.isCancelled { return }
            note = "Couldn't reach the leaderboard. Check your connection."
        }
    }
}
