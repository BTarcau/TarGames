import SwiftUI

// Trail's family leaderboard, as in trail/index.html: today's daily and best times, joining with
// a name, and admin mode (opened by holding the four corner squares of the board), which can
// remove scores and rename or remove players.

private struct TrailRow: Decodable, Sendable {
    var id: String
    var name: String
    var time: Int
    var hints: Int?
    var level: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        time = (try? c.decode(Int.self, forKey: .time)) ?? Int(((try? c.decode(Double.self, forKey: .time)) ?? 0).rounded())
        hints = try? c.decode(Int.self, forKey: .hints)
        level = try? c.decode(String.self, forKey: .level)
    }
    enum CodingKeys: String, CodingKey { case id, name, time, hints, level }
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
    @State private var players: [TGLeaderboard.Player]?
    @State private var playersFailed = false

    private var today: String { TGDay.today() }
    private var day: String { (model.admin ? model.boardDate : nil) ?? today }

    private struct LoadKey: Hashable { var tab: TrailBoardTab; var day: String; var admin: Bool; var reload: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TGHeader("Leaderboard") {
                if let p = model.player {
                    Button {
                        name = p.name
                        naming = true
                        nameFocused = true
                    } label: {
                        Text("Playing as \(p.name) · change")
                            .font(.caption).underline().foregroundStyle(TGTheme.muted)
                            .multilineTextAlignment(.trailing)
                            .frame(minHeight: 44, alignment: .bottom)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if model.admin { adminBar }

            TGPanel {
                if model.player == nil || naming { nameForm }
                TGSeg(options: [(value: TrailBoardTab.daily, label: model.admin && day != today ? "Daily" : "Today's daily"),
                                (value: TrailBoardTab.best, label: "Best times")],
                      selection: $model.boardTab)
                if model.admin && model.boardTab == .daily { dayNav }
                list
                if !note.isEmpty { Text(note).font(.caption).foregroundStyle(TGTheme.muted) }
            }

            if model.admin {
                TGPanel("Players", meta: "Renames and removals apply to every game") { playerList }
            }
        }
        .task(id: LoadKey(tab: model.boardTab, day: day, admin: model.admin, reload: model.boardReload)) { await load() }
        .task(id: model.admin) { if model.admin { await loadPlayers() } else { players = nil } }
    }

    // MARK: Pieces

    private var adminBar: some View {
        HStack(spacing: 10) {
            (Text("Admin ").fontWeight(.bold).foregroundStyle(TGTheme.bad)
             + Text("Tap Remove twice to delete. Changes are permanent.").foregroundStyle(TGTheme.ink))
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button { model.exitAdmin() } label: {
                Text("Exit admin")
                    .font(.footnote.weight(.medium)).foregroundStyle(TGTheme.bad)
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.bad, lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .background(TGTheme.badSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.bad, lineWidth: 1))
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
                Text("Join")
                    .font(.subheadline.weight(.medium)).foregroundStyle(TGTheme.onAccent)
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

    private var dayNav: some View {
        HStack(spacing: 8) {
            navButton("‹ Earlier", enabled: true) { model.boardDate = TGDay.before(day) }
                .accessibilityLabel("Earlier day")
            Spacer(minLength: 0)
            Text(TGDay.nice(day)).font(.subheadline.weight(.semibold)).foregroundStyle(TGTheme.ink)
            Spacer(minLength: 0)
            navButton("Later ›", enabled: day < today) { if day < today { model.boardDate = TGDay.after(day) } }
                .accessibilityLabel("Later day")
        }
    }

    private func navButton(_ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.footnote.weight(.medium)).foregroundStyle(TGTheme.ink)
                .padding(.horizontal, 10).frame(minHeight: 34)
                .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    @ViewBuilder private var list: some View {
        if rows.isEmpty {
            if note != "Loading…" && !note.hasPrefix("Couldn't") {
                Text(shownTab == .daily ? (day == today ? "No one has solved today's daily yet. Be the first." : "No scores for this day.") : "No times yet.")
                    .font(.subheadline).foregroundStyle(TGTheme.muted).padding(.vertical, 6)
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { k, r in
                    let me = r.id == model.player?.id
                    let rank = shownTab == .best ? (r.level.flatMap(TrailMode.init(rawValue:))?.name ?? "") : "\(k + 1)"
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(rank).font(.footnote).foregroundStyle(TGTheme.muted)
                            .frame(minWidth: shownTab == .best ? 50 : 20, alignment: .leading)
                        Text(r.name).font(.body.weight(.semibold)).foregroundStyle(me ? TGTheme.accent : TGTheme.ink).lineLimit(1)
                        if shownTab == .daily, (r.hints ?? 0) > 0 {
                            Text("H").font(.caption2.weight(.bold)).foregroundStyle(TGTheme.onBadge)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(TGTheme.helped, in: Capsule())
                                .accessibilityLabel("Used hints")
                        }
                        Spacer(minLength: 0)
                        Text(TGDay.clock(r.time)).font(TGFont.display(.body)).monospacedDigit().foregroundStyle(TGTheme.ink)
                        if model.admin {
                            TrailArmButton(label: "Remove", id: "\(shownTab.rawValue)-\(day)-\(r.level ?? "")-\(r.id)") {
                                if shownTab == .daily {
                                    try await TGLeaderboard.post(game: TrailModel.game, path: "/admin/delete-daily", body: ["date": day, "id": r.id])
                                } else {
                                    try await TGLeaderboard.post(game: TrailModel.game, path: "/admin/delete-best", body: ["level": r.level ?? "", "id": r.id])
                                }
                            } done: { await afterChange() } failed: { note = $0 }
                        }
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                    .accessibilityElement(children: .contain)
                    if k < rows.count - 1 { Rectangle().fill(TGTheme.line).frame(height: 1) }
                }
            }
        }
    }

    @ViewBuilder private var playerList: some View {
        if let players {
            if players.isEmpty {
                Text("No players yet.").font(.subheadline).foregroundStyle(TGTheme.muted).padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(players.enumerated()), id: \.element.id) { k, p in
                        TrailPlayerRow(player: p) { await afterChange() } failed: { note = $0 }
                        if k < players.count - 1 { Rectangle().fill(TGTheme.line).frame(height: 1) }
                    }
                }
            }
        } else if playersFailed {
            Text("Couldn't load players.").font(.subheadline).foregroundStyle(TGTheme.muted).padding(.vertical, 6)
        }
    }

    // MARK: Loading

    private func load() async {
        let tab = model.boardTab, day = day, admin = model.admin
        note = "Loading…"
        do {
            let data: TrailRows = tab == .daily
                ? try await TGLeaderboard.get(game: TrailModel.game, path: "/daily", params: ["date": day])
                : try await TGLeaderboard.get(game: TrailModel.game, path: "/best", params: admin ? ["all": "1"] : [:])
            if Task.isCancelled { return }
            rows = data.rows ?? []
            shownTab = tab
            note = admin
                ? (tab == .daily ? "Removing a daily score takes it off that day only." : "Every player's best time on each level. Removing one doesn't touch the dailies.")
                : (tab == .daily ? "Everyone gets the same puzzle today." : "Fastest solve on each level.")
        } catch {
            if Task.isCancelled { return }
            note = "Couldn't reach the leaderboard. Check your connection."
        }
    }

    private func loadPlayers() async {
        do {
            let list = try await TGLeaderboard.players()
            players = list
            playersFailed = false
            model.player = TGPlayer.current
        } catch {
            players = nil
            playersFailed = true
        }
    }

    private func afterChange() async {
        model.reloadBoard()
        if model.admin { await loadPlayers() }
    }
}

/// A destructive button that wants two taps: the first arms it ("Tap again") for three seconds.
private struct TrailArmButton: View {
    var label: String
    var id: String
    var run: () async throws -> Void
    var done: () async -> Void
    var failed: (String) -> Void

    @State private var armed = false
    @State private var running = false
    @State private var disarm: Task<Void, Never>?

    var body: some View {
        Button {
            if !armed {
                armed = true
                disarm?.cancel()
                disarm = Task {
                    try? await Task.sleep(for: .seconds(3))
                    if !Task.isCancelled { armed = false }
                }
                return
            }
            disarm?.cancel()
            running = true
            Task {
                do {
                    try await run()
                    await done()
                } catch {
                    failed(error.localizedDescription)
                }
                running = false
                armed = false
            }
        } label: {
            Text(running ? "…" : (armed ? "Tap again" : label))
                .font(.caption.weight(.medium))
                .foregroundStyle(armed ? TGTheme.onBadge : TGTheme.bad)
                .padding(.horizontal, 8).frame(minHeight: 30)
                .background(armed ? TGTheme.bad : TGTheme.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(armed ? TGTheme.bad : TGTheme.line, lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(running)
        .id(id)
    }
}

/// One player in admin mode: rename (applies to every game) or remove.
private struct TrailPlayerRow: View {
    var player: TGLeaderboard.Player
    var changed: () async -> Void
    var failed: (String) -> Void

    @State private var editing = false
    @State private var name = ""
    @State private var saving = false
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if editing {
                TextField("New name", text: $name)
                    .focused($focused)
                    .onChange(of: name) { _, new in if new.count > 20 { name = String(new.prefix(20)) } }
                    .foregroundStyle(TGTheme.ink)
                    .padding(.horizontal, 8).frame(minHeight: 40)
                    .background(TGTheme.bg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 1))
                    .accessibilityLabel("New name")
                small("Save") {
                    let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
                    if n.isEmpty || n == player.name { editing = false; return }
                    saving = true
                    Task {
                        do {
                            try await TGLeaderboard.post(game: TrailModel.game, path: "/admin/rename", body: ["id": player.id, "name": n])
                            editing = false
                            await changed()
                        } catch { failed(error.localizedDescription) }
                        saving = false
                    }
                }
                .disabled(saving)
                small("Cancel") { editing = false }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(player.name).font(.body.weight(.semibold)).foregroundStyle(TGTheme.ink).lineLimit(1)
                    let d = player.dailies ?? 0, l = player.levels ?? 0
                    Text("\(d) dail\(d == 1 ? "y" : "ies") · \(l) level\(l == 1 ? "" : "s"), all games")
                        .font(.caption).foregroundStyle(TGTheme.muted)
                }
                Spacer(minLength: 0)
                small("Rename") {
                    name = player.name
                    editing = true
                    focused = true
                }
                TrailArmButton(label: "Remove", id: player.id) {
                    try await TGLeaderboard.post(game: TrailModel.game, path: "/admin/remove-player", body: ["id": player.id])
                } done: { await changed() } failed: { failed($0) }
            }
        }
        .padding(.vertical, 3)
    }

    private func small(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium)).foregroundStyle(TGTheme.ink)
                .padding(.horizontal, 8).frame(minHeight: 30)
                .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
