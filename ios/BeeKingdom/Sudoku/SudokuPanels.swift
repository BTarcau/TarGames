import SwiftUI

// The Leaders, Awards and Stats screens.

// MARK: - Leaderboard

struct SudokuLeadersView: View {
    let model: SudokuModel

    var body: some View {
        @Bindable var lb = model.leaders
        TGHeader("Leaderboard") {
            if let p = lb.player {
                SudokuLinkButton("Playing as \(p.name) · change") { lb.startRename() }
            }
        }
        if lb.admin {
            HStack(spacing: 10) {
                Text("Admin").fontWeight(.bold).foregroundStyle(TGTheme.bad)
                Text("Tap Remove twice to delete. Changes are permanent.").foregroundStyle(TGTheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { lb.exitAdmin() } label: {
                    Text("Exit admin").fontWeight(.medium).foregroundStyle(TGTheme.bad)
                        .padding(.horizontal, 10).frame(minHeight: 36)
                        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.bad, lineWidth: 1))
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
            }
            .font(.caption)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(TGTheme.badSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.bad, lineWidth: 1))
        }
        TGPanel {
            if lb.player == nil || lb.naming {
                HStack(spacing: 8) {
                    TextField("Your name, like Dad or Corrie", text: $lb.nameInput)
                        .textContentType(.nickname)
                        .submitLabel(.join)
                        .onSubmit { lb.join() }
                        .onChange(of: lb.nameInput) { _, new in if new.count > 20 { lb.nameInput = String(new.prefix(20)) } }
                        .sudokuField()
                    Button { lb.join() } label: {
                        Text("Join").font(.footnote.weight(.medium)).foregroundStyle(TGTheme.onAccent)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(TGTheme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            let today = TGDay.today()
            TGSeg(options: [(SudokuLeaders.Board.daily, lb.admin && lb.day != today ? "Daily" : "Today's daily"), (.best, "Best times")],
                  selection: Binding(get: { lb.tab }, set: { lb.show($0) }))
            if lb.admin && lb.tab == .daily {
                HStack {
                    SudokuSmallButton("‹ Earlier") { lb.earlier() }
                    Spacer()
                    Text(TGDay.nice(lb.day)).font(.footnote.weight(.semibold)).foregroundStyle(TGTheme.ink)
                    Spacer()
                    SudokuSmallButton("Later ›") { lb.later() }.disabled(lb.day >= today).opacity(lb.day >= today ? 0.35 : 1)
                }
            }
            if let shown = lb.shown {
                VStack(spacing: 0) {
                    if lb.rows.isEmpty {
                        Text(shown.tab == .daily ? (shown.day == today ? "No one has solved today's daily yet. Be the first." : "No scores for this day.") : "No times yet.")
                            .font(.footnote).foregroundStyle(TGTheme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
                    }
                    ForEach(Array(lb.rows.enumerated()), id: \.offset) { k, row in
                        SudokuScoreRow(lb: lb, row: row, rank: k + 1, best: shown.tab == .best)
                            .id("\(shown.day)-\(row.level ?? "")-\(row.id)-\(row.time)")
                        if k < lb.rows.count - 1 { TGTheme.line.frame(height: 1) }
                    }
                }
            }
            Text(lb.note).font(.caption).foregroundStyle(TGTheme.muted)
        }
        if lb.admin {
            TGPanel("Players", meta: "Renames and removals apply to every score") {
                if lb.playersFailed {
                    Text("Couldn't load players.").font(.footnote).foregroundStyle(TGTheme.muted)
                } else if let players = lb.players {
                    if players.isEmpty { Text("No players yet.").font(.footnote).foregroundStyle(TGTheme.muted) }
                    VStack(spacing: 0) {
                        ForEach(Array(players.enumerated()), id: \.element.id) { k, p in
                            SudokuPlayerRow(lb: lb, player: p)
                            if k < players.count - 1 { TGTheme.line.frame(height: 1) }
                        }
                    }
                }
            }
        }
    }
}

private struct SudokuScoreRow: View {
    let lb: SudokuLeaders
    var row: SudokuLeaders.Row
    var rank: Int
    var best: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(best ? SudokuModes.name(row.level ?? "") : "\(rank)")
                .font(.footnote).foregroundStyle(TGTheme.muted)
                .frame(width: best ? 62 : 22, alignment: .leading)
            HStack(spacing: 6) {
                Text(row.name).font(.body.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(row.id == lb.player?.id ? TGTheme.accent : TGTheme.ink)
                if !best {
                    if row.mistakes > 0 { pill("\(row.mistakes)", TGTheme.bad) }
                    if row.hints > 0 { pill("H", TGTheme.helped) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(TGDay.clock(row.time)).font(TGFont.display(.body)).monospacedDigit().foregroundStyle(TGTheme.ink)
            if lb.admin { SudokuArmedButton("Remove") { await lb.remove(row) } }
        }
        .padding(.vertical, 6).padding(.horizontal, 2)
        .accessibilityElement(children: lb.admin ? .contain : .ignore)
        .accessibilityLabel((best ? SudokuModes.name(row.level ?? "") : "Number \(rank)") + ", \(row.name), \(TGDay.clock(row.time))"
            + (!best && row.mistakes > 0 ? ", \(row.mistakes) mistake\(row.mistakes > 1 ? "s" : "")" : "") + (!best && row.hints > 0 ? ", used help" : ""))
    }

    private func pill(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption2.weight(.bold)).monospacedDigit().foregroundStyle(TGTheme.onBadge)
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20)
            .background(color, in: Capsule())
    }
}

private struct SudokuPlayerRow: View {
    let lb: SudokuLeaders
    var player: TGLeaderboard.Player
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
                    .sudokuField()
                    .accessibilityLabel("New name")
                SudokuSmallButton("Save") {
                    let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
                    if n.isEmpty || n == player.name { editing = false; return }
                    saving = true
                    Task {
                        if await lb.rename(player.id, to: n) { editing = false }
                        saving = false
                    }
                }
                .disabled(saving)
                SudokuSmallButton("Cancel") { editing = false }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.name).font(.body.weight(.semibold)).foregroundStyle(TGTheme.ink).lineLimit(1)
                    let dailies = player.dailies ?? 0, levels = player.levels ?? 0
                    Text("\(dailies) dail\(dailies == 1 ? "y" : "ies") · \(levels) level\(levels == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(TGTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SudokuSmallButton("Rename") { name = player.name; editing = true; focused = true }
                SudokuArmedButton("Remove") { await lb.removePlayer(player.id) }
            }
        }
        .padding(.vertical, 7)
    }
}

/// A destructive button that needs two taps: the first arms it for three seconds ("Tap again").
private struct SudokuArmedButton: View {
    var label: String
    var run: () async -> Bool
    @State private var armed = false
    @State private var working = false
    @State private var disarm: Task<Void, Never>?

    init(_ label: String, run: @escaping () async -> Bool) {
        self.label = label
        self.run = run
    }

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
            working = true
            Task {
                _ = await run()
                working = false
                armed = false
            }
        } label: {
            Text(working ? "…" : armed ? "Tap again" : label)
                .font(.caption.weight(.medium))
                .foregroundStyle(armed ? TGTheme.onBadge : TGTheme.bad)
                .padding(.horizontal, 8).frame(minHeight: 32)
                .background(armed ? TGTheme.bad : TGTheme.paper, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(armed ? TGTheme.bad : TGTheme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(working)
    }
}

/// A small outlined button (the web's .pbtn and the day arrows).
private struct SudokuSmallButton: View {
    var label: String
    var action: () -> Void

    init(_ label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(TGTheme.ink)
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// An underlined text button (the web's .linkbtn); red and bold when armed.
struct SudokuLinkButton: View {
    var label: String
    var armed = false
    var action: () -> Void

    init(_ label: String, armed: Bool = false, action: @escaping () -> Void) {
        self.label = label
        self.armed = armed
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(armed ? .semibold : .regular))
                .underline()
                .foregroundStyle(armed ? TGTheme.bad : TGTheme.muted)
                .multilineTextAlignment(.trailing)
                .frame(minHeight: 30, alignment: .bottom)
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    /// The web's text boxes: 16-point text on the page color with a strong outline.
    func sudokuField() -> some View {
        self.font(.system(size: 16))
            .foregroundStyle(TGTheme.ink)
            .autocorrectionDisabled()
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .background(TGTheme.bg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 1))
    }
}

// MARK: - Awards

struct SudokuAwardsView: View {
    let model: SudokuModel

    var body: some View {
        let all = SudokuAward.all
        let got = all.filter { model.earned[$0.id] != nil }, rest = all.filter { model.earned[$0.id] == nil }
        TGHeader("Awards") {
            Text("\(got.count) of \(all.count) earned").font(.footnote).foregroundStyle(TGTheme.muted)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
            ForEach(got + rest) { a in
                TGBadge(name: a.name, detail: a.desc, earned: model.earned[a.id] != nil)
                    .frame(maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Stats

struct SudokuStatsView: View {
    let model: SudokuModel
    @State private var armed = false
    @State private var disarm: Task<Void, Never>?

    var body: some View {
        let mode = model.statMode ?? model.game?.mode ?? "easy"
        let st = model.stats[mode], daily = mode == "daily"
        TGHeader("Stats")
        SudokuSeg(options: SudokuModes.all.map { ($0, SudokuModes.name($0), false) }, selected: mode, columns: 4, label: "Which stats") { picked in
            model.statMode = picked
            armed = false
        }
        TGPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("\(SudokuModes.name(mode)) stats").font(TGFont.display(.headline)).foregroundStyle(TGTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 10)
                SudokuLinkButton(armed ? "Tap again to reset \(SudokuModes.name(mode)) stats" : "Reset", armed: armed) {
                    disarm?.cancel()
                    if armed {
                        armed = false
                        model.resetStats(mode)
                    } else {
                        armed = true
                        disarm = Task {
                            try? await Task.sleep(for: .seconds(3.5))
                            if !Task.isCancelled { armed = false }
                        }
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .topLeading), count: 3), alignment: .leading, spacing: 12) {
                cell("Played", "\(st.played)")
                cell("Solved", "\(st.solved)", st.played > 0 ? "\(Int((100 * Double(st.solved) / Double(st.played)).rounded()))% solved" : nil)
                cell("Best time", st.best.map(TGDay.clock) ?? "–")
                cell("Average time", st.solved > 0 ? TGDay.clock(Int((Double(st.time) / Double(st.solved)).rounded())) : "–")
                cell("Perfect", "\(st.perfect)", "no mistakes/hints")
                cell(daily ? "Day streak" : "Win streak", "\(daily ? model.dailyStreakNow(st) : st.streak)", "longest \(st.bestStreak)")
            }
        }
    }

    private func cell(_ label: String, _ value: String, _ note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.caption2).kerning(0.6).foregroundStyle(TGTheme.muted)
            Text(value).font(TGFont.display(size: 21.6, relativeTo: .title2)).monospacedDigit().foregroundStyle(TGTheme.ink)
            if let note { Text(note).font(.caption2).foregroundStyle(TGTheme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value == "–" ? "none yet" : value + (note.map { ", " + $0 } ?? ""))
    }
}
