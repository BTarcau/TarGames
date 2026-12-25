import SwiftUI

// Brick Smash's play screen, made for landscape: the field fills the height, with the score and
// balls on the left and pause, sound and the power-ups caught on the right. Drag anywhere to move
// the paddle (it moves with your finger, not under it, so your hand never hides the ball); tap
// the field to launch, let go of a caught ball, or loop a pollen ball. A tap outside it pauses.
//
// On the Mac the paddle sits under the pointer, with or without the button down, and a click does
// what a tap does. The arrow keys move the paddle too, Space is a tap, and P or Escape pauses.

struct SmashPlayView: View {
    let model: SmashModel
    @State private var drag: Drag?

    private struct Drag { var finger: Double; var paddle: Double; var began: Date; var far = 0.0 }

    var body: some View {
        GeometryReader { box in
            // an iPad on its side has height to spare: the score and buttons go in a bar across the
            // top, and the field takes the whole width
            let pad = TGPad.isWide(box.size)
            let bar: CGFloat = 72
            let side = max(84, min(130, box.size.width * 0.11))
            let edges: CGFloat = TGMac.isMac ? 24 : 0
            let fieldH = pad
                ? min(box.size.height - bar - 34, (box.size.width - 40) * SmashField.height / SmashField.width)
                : min(box.size.height - 12, (box.size.width - 2 * side - 24 - edges) * SmashField.height / SmashField.width)
            let fieldW = fieldH * SmashField.width / SmashField.height
            let scale = fieldW / SmashField.width
            // the field is centred, so this is where its left edge is
            let fieldX = (box.size.width - fieldW) / 2
            let fieldY = pad ? (box.size.height - bar - 10 - fieldH) / 2 + bar + 10 : (box.size.height - fieldH) / 2
            let field = CGRect(x: fieldX, y: fieldY, width: fieldW, height: fieldH)
            Group {
                if pad {
                    VStack(spacing: 10) {
                        HStack(spacing: 20) {
                            SmashLeftPanel(model: model, across: true)
                            Spacer(minLength: 0)
                            SmashRightPanel(model: model, across: true)
                        }
                        .frame(width: fieldW, height: bar)
                        .tgPadText()
                        SmashFieldView(model: model)
                            .frame(width: fieldW, height: fieldH)
                            .overlay { SmashFieldOverlay(model: model).tgPadText() }
                    }
                } else {
                    HStack(spacing: 12) {
                        // a phone's safe area keeps the panels off the edges; a Mac window has none
                        SmashLeftPanel(model: model).frame(width: side).padding(.leading, TGMac.isMac ? 12 : 0)
                        SmashFieldView(model: model)
                            .frame(width: fieldW, height: fieldH)
                            .overlay { SmashFieldOverlay(model: model) }
                        SmashRightPanel(model: model).frame(width: side).padding(.trailing, TGMac.isMac ? 12 : 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if drag == nil { drag = Drag(finger: Double(v.startLocation.x), paddle: model.paddleX, began: v.time) }
                        drag?.far = max(drag?.far ?? 0, hypot(v.translation.width, v.translation.height))
                        if TGMac.isMac {
                            model.movePaddle(to: Double((v.location.x - fieldX) / scale))
                        } else if let d = drag {
                            model.movePaddle(to: d.paddle + (Double(v.location.x) - d.finger) / Double(scale) * 1.25)
                        }
                    }
                    .onEnded { v in
                        let d = drag
                        drag = nil
                        if field.contains(v.startLocation) {
                            if hypot(v.translation.width, v.translation.height) < 10 { model.tap() }
                        } else if let d, d.far < 10, v.time.timeIntervalSince(d.began) < 0.35 {
                            // a quick tap only: a thumb resting out here is steering the paddle
                            model.tappedOutside()
                        }
                    }
            )
            .tgPointer { at in
                if drag == nil { model.movePaddle(to: Double((at.x - fieldX) / scale)) }
            }
        }
        .tgKeys(down: keyDown, up: keyUp)
        .onDisappear { model.keySlide = 0 }
        // the strips beside the notch are outside the field too
        .background(SmashDraw.bg.ignoresSafeArea().onTapGesture { model.tappedOutside() })
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        // the paddle is slid along the bottom edge: don't let that swipe switch apps
        .defersSystemGestures(on: .bottom)
        .accessibilityElement(children: .contain)
    }
}

extension SmashPlayView {
    private func keyDown(_ key: TGKey) -> Bool {
        switch key.named {
        case .left: model.keySlide = -1; return true
        case .right: model.keySlide = 1; return true
        case .space, .enter: model.tap(); return true
        case .escape: model.togglePause(); return true
        default: break
        }
        if key.characters.lowercased() == "p" { model.togglePause(); return true }
        return false
    }

    private func keyUp(_ key: TGKey) {
        if key.named == .left, model.keySlide < 0 { model.keySlide = 0 }
        if key.named == .right, model.keySlide > 0 { model.keySlide = 0 }
    }
}

/// The field itself, redrawn every frame.
struct SmashFieldView: View {
    let model: SmashModel

    var body: some View {
        let frame = model.frame
        Canvas { ctx, size in
            _ = frame
            guard let e = model.engine else { return }
            ctx.scaleBy(x: size.width / SmashField.width, y: size.height / SmashField.height)
            SmashDraw.field(&ctx, e, clock: CACurrentMediaTime())
        }
        .accessibilityLabel("Brick Smash field")
        .accessibilityValue("\(model.engine?.bricksLeft ?? 0) bricks left")
    }
}

/// Words over the field: tap to launch, Tap! for a pollen loop, paused, and the result card.
private struct SmashFieldOverlay: View {
    let model: SmashModel

    var body: some View {
        ZStack {
            if let r = model.result, model.endFaded {
                SmashResultCard(model: model, result: r)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if model.result != nil {
                // the field is fading to dark; the result card comes when it's done
                Color.clear
            } else if model.paused {
                VStack(spacing: 12) {
                    Text("Paused").font(TGFont.display(.title)).foregroundStyle(.white)
                    HStack(spacing: 10) {
                        pill("Go on", filled: true) { model.togglePause() }
                        pill("Menu", filled: false) { model.leave() }
                    }
                }
                .padding(22)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else if model.phase == .ready {
                VStack(spacing: 4) {
                    Text(TGMac.isMac ? "Click to launch" : "Tap here to launch").font(.headline).foregroundStyle(.white)
                    if let hint = model.engine?.level.hint {
                        Text(hint).font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: 0xFFD93B))
                    }
                    Text(TGMac.isMac ? "Move the pointer or use the arrow keys to move the paddle" : "Drag anywhere to move the paddle")
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.black.opacity(0.35), in: Capsule())
                .offset(y: 40)
                .allowsHitTesting(false)
            } else if model.canLoop {
                Text(TGMac.isMac ? "Click!" : "Tap!")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color(hex: 0x3A2A00))
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Color(hex: 0xFFD93B), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 36)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.phase)
        .animation(.easeOut(duration: 0.3), value: model.endFaded)
        .animation(.easeOut(duration: 0.15), value: model.canLoop)
    }

    private func pill(_ label: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline)
                .foregroundStyle(filled ? Color(hex: 0x0B1026) : .white)
                .padding(.horizontal, 20).frame(minHeight: 44)
                .background(filled ? Color.white : Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Level cleared, Daily cleared or out of balls.
private struct SmashResultCard: View {
    let model: SmashModel
    let result: SmashResult

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(TGFont.display(.title)).foregroundStyle(result.kind == .cleared ? Color(hex: 0x6EF0A4) : .white)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                if result.hasNext { button("Next level", filled: true) { model.nextLevel() } }
                if result.kind == .over { button("Try again", filled: true) { model.retry() } }
                if result.daily && result.kind == .cleared { button("Practice", filled: false) { model.retry() } }
                if !result.daily && result.kind == .cleared { button("Replay", filled: false) { model.retry() } }
                button("Menu", filled: false) { model.leave() }
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 26).padding(.vertical, 18)
        .frame(maxWidth: 380)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1))
    }

    private var title: String {
        switch (result.kind, result.daily) {
        case (.cleared, true): result.practice ? "Cleared!" : "Daily cleared!"
        case (.cleared, false): "Level \(result.level) cleared!"
        case (.over, _): "Out of balls"
        }
    }

    private var detail: String {
        if result.daily {
            let lost = result.lost == 0 ? "no balls lost" : "\(result.lost) ball\(result.lost == 1 ? "" : "s") lost"
            var s = "\(TGDay.clock(result.time)), \(lost)."
            if result.practice { s += " Practice: not sent to the leaderboard." }
            else {
                if result.lost > 3 { s += " +\(TGDay.clock((result.lost - 3) * 30)) on the leaderboard for balls past 3." }
                s += " A new one arrives tomorrow."
            }
            return s
        }
        if result.kind == .over { return "Score \(result.score). Every level starts with 3 balls." }
        return "Score \(result.score)" + (result.newBest ? ", a new best!" : ".")
            + (result.level == SmashLevels.all.count ? " That was the last level. Well smashed!" : "")
    }

    private func button(_ label: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline.weight(.semibold))
                .foregroundStyle(filled ? Color(hex: 0x0B1026) : .white)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(filled ? Color.white : Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A pick-up's icon: its SF Symbol, or the drawn one for power-ups SF Symbols has nothing for.
struct SmashPickupIcon: View {
    let item: SmashPickup

    var body: some View {
        if case .power(let p) = item, [.rocket, .magnet, .cannon].contains(p) {
            Canvas { ctx, size in SmashDraw.powerIcon(&ctx, p, in: CGRect(origin: .zero, size: size)) }
        } else {
            Image(systemName: item.symbol).resizable().scaledToFit().fontWeight(.bold)
        }
    }
}

// MARK: - Side panels

private struct SmashLeftPanel: View {
    let model: SmashModel
    /// Laid out in a row, for the bar across the top on an iPad.
    var across = false

    var body: some View {
        if across {
            HStack(spacing: 26) {
                menu
                name
                score
                balls
            }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                menu
                name
                score
                balls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
    }

    private var menu: some View {
        Button { model.leave() } label: {
            Label("Menu", systemImage: "chevron.left")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to the Brick Smash menu")
    }

    private var name: some View {
        Text(model.engine?.level.name ?? "")
            .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            .lineLimit(2)
    }

    private var score: some View {
        stat(model.isDaily ? "TIME" : "SCORE", model.isDaily ? TGDay.clock(model.seconds) : "\(model.score)")
    }

    @ViewBuilder private var balls: some View {
        if model.isDaily {
            stat("BALLS LOST", "\(model.lost)")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("BALLS").font(.caption2).kerning(0.6).foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 4) {
                    ForEach(0..<max(0, model.lives), id: \.self) { _ in
                        Circle().fill(.white).frame(width: across ? 14 : 10, height: across ? 14 : 10)
                    }
                }
                .frame(minHeight: across ? 26 : 10)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.lives) balls left")
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption2).kerning(0.6).foregroundStyle(.white.opacity(0.55))
            Text(value).font(TGFont.display(size: 22, relativeTo: .title3)).monospacedDigit().foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.capitalized)
        .accessibilityValue(value)
    }
}

private struct SmashRightPanel: View {
    @Bindable var model: SmashModel
    /// Laid out in a row, for the bar across the top on an iPad.
    var across = false

    var body: some View {
        if across {
            HStack(spacing: 10) {
                ForEach(model.powers, id: \.self) { item in chip(item) }
                buttons
            }
        } else {
            VStack(alignment: .trailing, spacing: 10) {
                buttons
                ForEach(model.powers, id: \.self) { item in chip(item) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.vertical, 8)
        }
    }

    private var buttons: some View {
        HStack(spacing: across ? 10 : 6) {
            iconButton(model.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: model.soundOn ? "Sound on" : "Sound off") {
                model.soundOn.toggle()
            }
            if model.result == nil {
                iconButton(model.paused ? "play.fill" : "pause.fill", label: model.paused ? "Go on" : "Pause") { model.togglePause() }
            }
        }
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: across ? 20 : 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: across ? 54 : 44, height: across ? 54 : 44)
                .background(.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func chip(_ item: SmashPickup) -> some View {
        let tint = Color(hex: SmashDraw.tint(item))
        return VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 5) {
                SmashPickupIcon(item: item).frame(width: 12, height: 12)
                Text(item.name).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if let t = model.powerTimes[item] { Text("\(t)").font(.caption2.weight(.bold)).monospacedDigit() }
            }
            if item == .power(.rocket) { rocketRow }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(tint.opacity(0.85), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityValue(item == .power(.rocket) ? "\(model.rockets) left" : "")
    }

    /// One small rocket for each left to fire, in rows of four.
    private var rocketRow: some View {
        let n = model.rockets
        return Canvas { ctx, size in
            for k in 0..<n {
                let x = size.width - 5 - Double(k % 4) * 10, y = 7 + Double(k / 4) * 13
                SmashDraw.rocket(&ctx, x: x, y: y, scale: 0.75, flame: nil)
            }
        }
        .frame(width: 42, height: n > 4 ? 26 : 13)
        .accessibilityHidden(true)
    }
}
