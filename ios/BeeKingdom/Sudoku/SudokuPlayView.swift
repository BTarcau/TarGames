import SwiftUI

// The Play and Kids screen: header with the clock, level picker (or Help's explanation), the win
// banner, the grid, the tools, the number pad, the options and the print row.

struct SudokuPlayView: View {
    let model: SudokuModel
    @FocusState private var keys: Bool

    /// On a wide screen (the iPad on its side): the room there is. The grid takes the height and
    /// everything else sits in a column beside it. Nil on a phone: one column, top to bottom.
    var wide: CGSize? = nil

    var body: some View {
        if let game = model.game {
            if let wide {
                let column = min(460, max(340, wide.width * 0.36))
                let side = max(300, min(wide.height, wide.width - column - 28))
                HStack(alignment: .top, spacing: 28) {
                    board(game).frame(width: side, height: side)
                    VStack(alignment: .leading, spacing: 12) {
                        top(game)
                        if game.done { SudokuBanner(model: model, game: game) }
                        SudokuTools(model: model, tall: true)
                        SudokuPad(model: model, game: game, grid: true)
                        SudokuFoot(model: model, daily: game.mode == "daily")
                        if game.mode != "daily" { SudokuPrintRow(model: model, level: game.level) }
                    }
                    .frame(width: column)
                    .tgPadText()
                }
            } else {
                top(game)
                if game.done { SudokuBanner(model: model, game: game) }
                board(game)
                SudokuTools(model: model)
                SudokuPad(model: model, game: game)
                SudokuFoot(model: model, daily: game.mode == "daily")
                if game.mode != "daily" { SudokuPrintRow(model: model, level: game.level) }
            }
        } else {
            TGHeader("Sudoku")
        }
    }

    /// The title with the clock, and the level picker (or Help's explanation in its place).
    @ViewBuilder private func top(_ game: SudokuGame) -> some View {
        let kids = SudokuModes.group(game.mode) == "kids"
        VStack(alignment: .leading, spacing: 1) {
            TGHeader(kids ? "Kids" : "Sudoku") { SudokuClockRow(model: model) }
            if game.mode == "daily", let day = game.daily { dailyLine(game, day) }
        }
        if let help = model.help {
            SudokuHelpBar(text: help.text) { model.closeHelp() }
        } else {
            SudokuSeg(options: (kids ? SudokuModes.kids : SudokuModes.play).map { mode in
                (mode, mode == "daily" ? "Daily" : SudokuModes.name(mode), mode == "daily" && !model.dailyDoneToday)
            }, selected: game.mode, columns: kids ? 2 : 5, label: "Difficulty") { mode in
                if mode != game.mode { model.openMode(mode) }
            }
        }
    }

    /// The grid, taking keys from a keyboard when there is one.
    @ViewBuilder private func board(_ game: SudokuGame) -> some View {
        if TGMac.isMac {
            // the Mac sends its keys to the whole screen, wherever the last click was
            SudokuBoardView(model: model)
                .tgKeys(down: { key($0, N: game.N) })
        } else {
            SudokuBoardView(model: model)
                .focusable()
                .focused($keys)
                .focusEffectDisabled()
                .onKeyPress(phases: .down) { press in
                    let named: TGKey.Named? = switch press.key {
                    case .upArrow: .up
                    case .downArrow: .down
                    case .leftArrow: .left
                    case .rightArrow: .right
                    case .delete, .deleteForward: .delete
                    default: nil
                    }
                    let k = TGKey(named: named, characters: press.characters, shift: press.modifiers.contains(.shift))
                    return key(k, N: game.N) ? .handled : .ignored
                }
                .onAppear { keys = true }
        }
    }

    /// "Wed, Dec 3 · Hard · Solved" under the title on the Daily.
    private func dailyLine(_ game: SudokuGame, _ day: String) -> some View {
        let date = TGDay.date(day)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? day
        return (Text(date).fontWeight(.semibold).foregroundStyle(TGTheme.ink)
            + Text(" · " + SudokuModes.name(game.level))
            + (game.done ? Text(" · ") + Text("Solved").fontWeight(.semibold).foregroundStyle(TGTheme.good) : Text("")))
            .font(.footnote)
            .foregroundStyle(TGTheme.muted)
    }

    /// A keyboard, when there is one: 1–9 enter, N toggles notes, Shift+number writes a note,
    /// arrows move, Backspace erases, Z undoes, H helps.
    private func key(_ press: TGKey, N: Int) -> Bool {
        switch press.named {
        case .up: model.move(rows: -1, cols: 0); return true
        case .down: model.move(rows: 1, cols: 0); return true
        case .left: model.move(rows: 0, cols: -1); return true
        case .right: model.move(rows: 0, cols: 1); return true
        case .delete: model.erase(); return true
        default: break
        }
        let ch = press.characters.lowercased()
        if let d = Int(ch), d >= 1, d <= N { model.place(d, asNote: press.shift); return true }
        if let first = ch.first, let k = Array("!@#$%^&*(").firstIndex(of: first), k + 1 <= N {
            model.place(k + 1, asNote: true)   // Shift+number on a US keyboard
            return true
        }
        switch ch {
        case "0": model.erase(); return true
        case "n": model.notesMode.toggle(); return true
        case "z": model.undo(); return true
        case "h": model.toggleHelp(); return true
        default: return false
        }
    }
}

// MARK: - Header numbers

/// Time, Mistakes and Best, at the right of the header. Only this redraws when the clock ticks.
private struct SudokuClockRow: View {
    let model: SudokuModel

    var body: some View {
        let best = model.game.flatMap { model.stats[$0.mode].best }
        let time = stat("Time", TGDay.clock(model.time))
        let mistakes = stat("Mistakes", "\(model.game?.mistakes ?? 0)")
        let bestTime = stat("Best", best.map(TGDay.clock) ?? "–")
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { time; mistakes; bestTime }
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 14) { time; mistakes }
                bestTime
            }
            VStack(alignment: .trailing, spacing: 2) { time; mistakes; bestTime }
        }
        .font(.footnote)
        .monospacedDigit()
    }

    private func stat(_ name: String, _ value: String) -> some View {
        (Text(name + " ").foregroundStyle(TGTheme.muted) + Text(value).fontWeight(.semibold).foregroundStyle(TGTheme.ink))
            .lineLimit(1)
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(value == "–" ? "none yet" : value)
    }
}

// MARK: - Segmented picker with a grid and an optional dot

/// The web's .seg: a row (or grid) of choices. The Daily carries a gold dot until it's done today.
struct SudokuSeg: View {
    var options: [(value: String, label: String, dot: Bool)]
    var selected: String
    var columns: Int
    var label: String
    var pick: (String) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selected
                Button { pick(option.value) } label: {
                    HStack(spacing: 5) {
                        Text(option.label).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.6)
                        if option.dot { Circle().fill(on ? TGTheme.onAccent : TGTheme.gold).frame(width: 6, height: 6) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(on ? TGTheme.onAccent : TGTheme.muted)
                    .background(on ? TGTheme.accent : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label + (option.dot ? ", not done today" : ""))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

// MARK: - Help's explanation

private struct SudokuHelpBar: View {
    var text: String
    var close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(sudokuMarkdown(text))
                .font(.footnote)
                .foregroundStyle(TGTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: close) {
                Text("Got it").font(.footnote.weight(.medium)).underline().foregroundStyle(TGTheme.muted)
                    .frame(minWidth: 44, minHeight: 44, alignment: .top)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 9)
        .background(TGTheme.goldSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.gold, lineWidth: 1))
        .onAppear { UIAccessibility.post(notification: .announcement, argument: text.replacingOccurrences(of: "**", with: "")) }
    }
}

/// Text with **bold** parts.
func sudokuMarkdown(_ text: String) -> AttributedString {
    var out = AttributedString()
    for (k, piece) in text.components(separatedBy: "**").enumerated() {
        var part = AttributedString(piece)
        if k % 2 == 1 { part.font = .footnote.weight(.semibold) }
        out += part
    }
    return out
}

// MARK: - Win banner

private struct SudokuBanner: View {
    let model: SudokuModel
    var game: SudokuGame

    var body: some View {
        let daily = game.mode == "daily"
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(daily ? "Daily solved" : "Solved").font(TGFont.display(.headline)).foregroundStyle(TGTheme.good)
                detail.font(.footnote).foregroundStyle(TGTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button { model.again() } label: {
                Text(daily ? "Play Classic" : "New puzzle")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(TGTheme.good, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.good, lineWidth: 1))
    }

    private var detail: Text {
        let level = SudokuModes.name(game.level)
        let name = game.mode == "daily" ? "Daily (\(level))" : level
        var text = Text("\(name) in \(TGDay.clock(game.time)) with \(game.mistakes) mistake\(game.mistakes == 1 ? "" : "s"). ")
        if game.isBest == true {
            text = text + Text("New best time!").fontWeight(.semibold).foregroundStyle(TGTheme.good)
        } else if game.bestOk == false {
            text = text + Text("No best time: more than \(SudokuModel.maxHelps) Helps or \(SudokuModel.maxReveals) Reveals.")
        } else if let prev = game.prevBest {
            text = text + Text("Best: \(TGDay.clock(prev)).")
        }
        if game.mode == "daily" { text = text + Text(" A new one arrives tomorrow.") }
        return text
    }
}

// MARK: - Tools

private struct SudokuTools: View {
    let model: SudokuModel
    /// Taller buttons, for the column beside the grid on an iPad.
    var tall = false

    var body: some View {
        HStack(spacing: 6) {
            tool("Undo", SudokuIcon.undo, hint: "Takes back the last change") { model.undo() }
            tool("Erase", SudokuIcon.erase, hint: "Clears the selected square") { model.erase() }
            tool("Notes", SudokuIcon.notes, on: model.notesMode, value: model.notesMode ? "on" : "off", hint: "Write-in notes") { model.notesMode.toggle() }
            tool("Help", SudokuIcon.help, on: model.help != nil, hint: "Shows why a square must be a number") { model.toggleHelp() }
            tool("Reveal", SudokuIcon.reveal, hint: "Reveals the selected square") { model.reveal() }
        }
    }

    private func tool(_ name: String, _ icon: [SudokuIcon.Part], on: Bool = false, value: String? = nil, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { SudokuIcon(parts: icon).frame(width: 18, height: 18); Text(name).fixedSize() }
                VStack(spacing: 2) { SudokuIcon(parts: icon).frame(width: 18, height: 18); Text(name).minimumScaleFactor(0.6) }
            }
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: tall ? 56 : 44)
            .foregroundStyle(on ? TGTheme.onAccent : TGTheme.ink)
            .background(on ? TGTheme.accent : TGTheme.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(on ? TGTheme.accent : TGTheme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? "")
        .accessibilityHint(hint)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Number pad

private struct SudokuPad: View {
    let model: SudokuModel
    var game: SudokuGame
    /// Big keys in rows of three (two for the 4×4), for the column beside the grid on an iPad.
    var grid = false

    var body: some View {
        let N = game.N
        var counts = [Int](repeating: 0, count: N + 1)
        for i in game.vals.indices where game.vals[i] != 0 && game.vals[i] == game.sol[i] { counts[game.vals[i]] += 1 }
        let left = (0...N).map { N - counts[$0] }
        return Group {
            if grid {
                let across = N == 4 ? 2 : 3
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: across), spacing: 8) {
                    ForEach(1...N, id: \.self) { d in key(d, left: left[d], size: 36, small: 13).frame(height: N == 9 ? 68 : 84) }
                }
            } else {
                GeometryReader { box in
                    let vw = (box.size.width + 32) / 100
                    let size: CGFloat = N == 9 ? min(25.6, max(18.4, 5 * vw)) : N == 6 ? min(30.4, max(22.4, 6.5 * vw)) : min(36.8, max(27.2, 8 * vw))
                    HStack(spacing: 5) {
                        ForEach(1...N, id: \.self) { d in key(d, left: left[d], size: size, small: 9.6) }
                    }
                }
                .frame(height: N == 9 ? 54 : N == 6 ? 60 : 68)
            }
        }
    }

    private func key(_ d: Int, left: Int, size: CGFloat, small: CGFloat) -> some View {
        Button { model.place(d) } label: {
            VStack(spacing: 0) {
                Text("\(d)").font(.system(size: size)).foregroundStyle(model.notesMode ? TGTheme.note : TGTheme.accent)
                Text(left > 0 ? "\(left)" : " ").font(.system(size: small)).foregroundStyle(TGTheme.muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(left <= 0 || game.done)
        .opacity(left <= 0 || game.done ? 0.22 : 1)
        .accessibilityLabel(left <= 0 ? "\(d), all placed" : "\(d), \(left) left")
        .accessibilityHint(model.notesMode ? "Writes a note" : "")
    }
}

// MARK: - Options and New puzzle

private struct SudokuFoot: View {
    @Bindable var model: SudokuModel
    var daily: Bool

    var body: some View {
        SudokuFootLayout {
            SudokuFlow(spacing: 14, lineSpacing: 0) {
                SudokuCheck("Fill all notes", isOn: Binding(get: { model.autoNotes }, set: { model.setAutoNotes($0) }))
                SudokuCheck("Flag wrong numbers", isOn: $model.showMistakes)
                SudokuCheck("Sound", isOn: $model.soundOn)
            }
            if !daily {
                Button { model.newGame() } label: {
                    Text("New puzzle")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(TGTheme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The options on the left and the button on the right; when the options need the whole width
/// (large text), the button goes on its own line below.
private struct SudokuFootLayout: Layout {
    private let gap: CGFloat = 12

    private func plan(_ subviews: Subviews, width: CGFloat) -> (options: CGSize, button: CGSize, stacked: Bool) {
        guard subviews.count > 1 else {
            return (subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero, .zero, false)
        }
        let button = subviews[1].sizeThatFits(.unspecified)
        let room = max(0, width - button.width - gap)
        let beside = subviews[0].sizeThatFits(ProposedViewSize(width: room, height: nil))
        if beside.width <= room + 0.5 { return (beside, button, false) }
        return (subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil)), button, true)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 408
        let p = plan(subviews, width: width)
        return CGSize(width: width, height: p.stacked ? p.options.height + 4 + p.button.height : max(p.options.height, p.button.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let p = plan(subviews, width: bounds.width)
        guard let options = subviews.first else { return }
        let room = p.stacked || subviews.count < 2 ? bounds.width : bounds.width - p.button.width - gap
        options.place(at: CGPoint(x: bounds.minX, y: p.stacked ? bounds.minY : bounds.midY), anchor: p.stacked ? .topLeading : .leading,
                      proposal: ProposedViewSize(width: room, height: nil))
        if subviews.count > 1 {
            subviews[1].place(at: CGPoint(x: bounds.maxX, y: p.stacked ? bounds.maxY : bounds.midY), anchor: p.stacked ? .bottomTrailing : .trailing, proposal: .unspecified)
        }
    }
}

/// A checkbox with its label, like the web's.
struct SudokuCheck: View {
    var title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(isOn ? TGTheme.accent : TGTheme.paper)
                    .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(isOn ? TGTheme.accent : TGTheme.muted, lineWidth: 1))
                    .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(TGTheme.onAccent) } }
                    .frame(width: 16, height: 16)
                Text(title).font(.caption).foregroundStyle(TGTheme.muted).lineLimit(1)
            }
            .frame(minHeight: 36)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Lays views out in a row, wrapping to the next line when they don't fit.
struct SudokuFlow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, width: bounds.width).spots) {
            view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified)
        }
    }

    private func place(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, spots: [CGPoint]) {
        var spots: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += line + lineSpacing; line = 0 }
            spots.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: widest, height: y + line), spots)
    }
}

// MARK: - Print

private struct SudokuPrintRow: View {
    @Bindable var model: SudokuModel
    var level: String

    var body: some View {
        VStack(spacing: 0) {
            TGTheme.line.frame(height: 1)
            SudokuFootLayout {
                SudokuFlow { SudokuCheck("Include answer page", isOn: $model.printAnswers) }
                Button { model.printPuzzles() } label: {
                    HStack(spacing: 8) {
                        SudokuIcon(parts: SudokuIcon.print).frame(width: 18, height: 18)
                        Text("Print 9 \(SudokuModes.name(level)) puzzles").font(.footnote.weight(.medium)).lineLimit(1)
                    }
                    .foregroundStyle(TGTheme.paper)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(TGTheme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 8)
        }
        .padding(.top, 2)
    }
}
