import SwiftUI

// The web Sudoku's line icons (tab bar and tools), drawn from the same SVG shapes on a 24-unit
// square, so they look as they do on the web.

struct SudokuIcon: View {
    enum Part {
        case path(String)
        case circle(Double, Double, Double)                    // cx, cy, r
        case rect(Double, Double, Double, Double, Double)      // x, y, width, height, corner radius
    }

    var parts: [Part]
    /// The stroke width on the 24-unit square (the web uses 1.8, and 2.2 for the tab that's open).
    var weight: CGFloat = 1.8

    var body: some View {
        GeometryReader { box in
            let scale = min(box.size.width, box.size.height) / 24
            IconShape(parts: parts)
                .stroke(style: StrokeStyle(lineWidth: weight * scale, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private struct IconShape: Shape {
        var parts: [Part]

        func path(in rect: CGRect) -> Path {
            var all = Path()
            for part in parts {
                switch part {
                case .path(let d): all.addPath(SudokuSVG.path(d))
                case .circle(let cx, let cy, let r): all.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                case .rect(let x, let y, let w, let h, let rx):
                    all.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h), cornerSize: CGSize(width: rx, height: rx), style: .circular)
                }
            }
            let scale = min(rect.width, rect.height) / 24
            return all.applying(CGAffineTransform(scaleX: scale, y: scale))
        }
    }
}

extension SudokuIcon {
    // tab bar
    static let play: [Part] = [.rect(3.5, 3.5, 17, 17, 2), .path("M9.2 3.5v17M14.8 3.5v17M3.5 9.2h17M3.5 14.8h17")]
    static let kids: [Part] = [.rect(3.5, 3.5, 17, 17, 3), .path("M12 3.5v17M3.5 12h17"), .path("M7.7 7.2v1.6M16.3 15.2v1.6")]
    static let leaders: [Part] = [.path("M8 21h8M12 17v4"), .path("M7 4h10v5a5 5 0 0 1-10 0z"), .path("M7 6H4v1a3 3 0 0 0 3 3M17 6h3v1a3 3 0 0 1-3 3")]
    static let awards: [Part] = [.circle(12, 14, 6), .path("M9 8.6 6.5 3h4l1.5 3.2L13.5 3h4L15 8.6"),
                                 .path("m12 11.3.9 1.8 2 .3-1.4 1.4.3 2-1.8-1-1.8 1 .3-2-1.4-1.4 2-.3z")]
    static let stats: [Part] = [.path("M4 20h16"), .path("M7 16v-5M12 16V6M17 16v-8")]
    // tools
    static let undo: [Part] = [.path("M9 14 4 9l5-5"), .path("M4 9h11a5 5 0 0 1 0 10h-4")]
    static let erase: [Part] = [.path("M20 20H8l-5-5 10-10 8 8-7 7"), .path("m6 12 6 6")]
    static let notes: [Part] = [.path("M4 20h4L19 9l-4-4L4 16z"), .path("m13 7 4 4")]
    static let help: [Part] = [.circle(12, 12, 9), .path("M9.5 9.3a2.6 2.6 0 0 1 5 .9c0 1.7-2.5 2.2-2.5 3.8"), .path("M12 17.2h.01")]
    static let reveal: [Part] = [.path("M2.5 12s3.5-6.5 9.5-6.5S21.5 12 21.5 12s-3.5 6.5-9.5 6.5S2.5 12 2.5 12z"), .circle(12, 12, 2.8)]
    static let print: [Part] = [.path("M6 9V3h12v6"), .rect(3, 9, 18, 8, 2), .path("M6 14h12v7H6z")]
}

/// Reads the SVG path commands these icons use: M L H V C S A Z, absolute and relative.
enum SudokuSVG {
    static func path(_ d: String) -> Path {
        var tokens: [Token] = []
        let chars = Array(d)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isLetter { tokens.append(.command(ch)); i += 1; continue }
            if ch == "-" || ch == "+" || ch == "." || ch.isNumber {
                var text = String(ch)
                var dot = ch == "."
                i += 1
                while i < chars.count, chars[i].isNumber || (chars[i] == "." && !dot) {
                    if chars[i] == "." { dot = true }
                    text.append(chars[i]); i += 1
                }
                tokens.append(.number(Double(text) ?? 0))
                continue
            }
            i += 1
        }

        var p = Path()
        var at = CGPoint.zero, start = CGPoint.zero
        var lastControl: CGPoint?
        var command: Character = "M"
        var k = 0
        func more() -> Bool { if k < tokens.count, case .number = tokens[k] { return true } else { return false } }
        func num() -> Double {
            guard k < tokens.count, case .number(let v) = tokens[k] else { return 0 }
            k += 1
            return v
        }
        while k < tokens.count {
            if case .command(let c) = tokens[k] { command = c; k += 1 }
            let rel = command.isLowercase
            func point() -> CGPoint {
                let x = num(), y = num()
                return rel ? CGPoint(x: at.x + x, y: at.y + y) : CGPoint(x: x, y: y)
            }
            switch command.uppercased() {
            case "M":
                at = point(); start = at
                p.move(to: at)
                command = rel ? "l" : "L"   // more pairs after a move are lines
                lastControl = nil
            case "L":
                at = point(); p.addLine(to: at); lastControl = nil
            case "H":
                let x = num(); at.x = rel ? at.x + x : x; p.addLine(to: at); lastControl = nil
            case "V":
                let y = num(); at.y = rel ? at.y + y : y; p.addLine(to: at); lastControl = nil
            case "C":
                let c1 = point(), c2 = point(), end = point()
                p.addCurve(to: end, control1: c1, control2: c2)
                lastControl = c2; at = end
            case "S":
                let c1 = lastControl.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at
                let c2 = point(), end = point()
                p.addCurve(to: end, control1: c1, control2: c2)
                lastControl = c2; at = end
            case "A":
                let r = num()
                _ = num(); _ = num()             // y radius and rotation: these icons only use circles
                let large = num() != 0, sweep = num() != 0
                let end = point()
                arc(&p, from: at, to: end, radius: r, large: large, sweep: sweep)
                at = end; lastControl = nil
            case "Z":
                p.closeSubpath(); at = start; lastControl = nil
            default:
                k += 1
            }
            if command.uppercased() == "Z" { while more() { k += 1 } }   // nothing follows a close
        }
        return p
    }

    private enum Token { case command(Character), number(Double) }

    /// An SVG circular arc from one point to another (endpoint form to center form).
    private static func arc(_ p: inout Path, from a: CGPoint, to b: CGPoint, radius: Double, large: Bool, sweep: Bool) {
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let half = (dx * dx + dy * dy).squareRoot()
        guard half > 0 else { return }
        let r = max(radius, half)
        let reach = (max(0, r * r - half * half)).squareRoot() / half * (large != sweep ? 1 : -1)
        let center = CGPoint(x: (a.x + b.x) / 2 + reach * dy, y: (a.y + b.y) / 2 - reach * dx)
        let from = Angle(radians: atan2(a.y - center.y, a.x - center.x))
        let to = Angle(radians: atan2(b.y - center.y, b.x - center.x))
        // SVG's sweep goes the way angles grow with y down, which SwiftUI calls "not clockwise"
        p.addArc(center: center, radius: r, startAngle: from, endAngle: to, clockwise: !sweep)
    }
}
