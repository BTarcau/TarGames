import UIKit

/// Prints nine puzzles to a page (and their answers on a second page), laid out like the web's
/// print sheet: US Letter, half-inch margins, three across.
@MainActor
enum SudokuPrint {
    static func present(level: String, puzzles: [SudokuPuzzle], answers: Bool) {
        let name = SudokuModes.name(level)
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let date = Date().formatted(.dateTime.year().month(.abbreviated).day())
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            draw(title: "Sudoku · \(name)", puzzles, answers: false, date: date)
            if answers {
                context.beginPage()
                draw(title: "Answers · \(name)", puzzles, answers: true, date: date)
            }
        }
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = "Sudoku · \(name)"
        info.outputType = .grayscale
        printer.printInfo = info
        printer.printingItem = data
        printer.present(animated: true)
    }

    private static func draw(title: String, _ puzzles: [SudokuPuzzle], answers: Bool, date: String) {
        let inch: CGFloat = 72, left = 0.5 * inch, top = 0.5 * inch, width = 7.5 * inch, height = 9.9 * inch
        let black = UIColor.black, grey = UIColor(white: 0.27, alpha: 1)
        // heading
        let head = NSAttributedString(string: title, attributes: [.font: UIFont.systemFont(ofSize: 18, weight: .bold), .foregroundColor: black])
        head.draw(at: CGPoint(x: left, y: top))
        let day = NSAttributedString(string: date, attributes: [.font: UIFont.systemFont(ofSize: 9), .foregroundColor: grey])
        day.draw(at: CGPoint(x: left + width - day.size().width, y: top + head.size().height - day.size().height - 2))
        let ruleY = top + head.size().height + 0.08 * inch
        stroke(from: CGPoint(x: left, y: ruleY), to: CGPoint(x: left + width, y: ruleY), black, 1.2)
        // footer
        let foot = NSAttributedString(string: "TarGames · Sudoku", attributes: [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor(white: 0.4, alpha: 1)])
        foot.draw(at: CGPoint(x: left + width - foot.size().width, y: top + height - foot.size().height))
        // three by three, centered between the heading and the footer
        let side = 2.3 * inch, gapX = 0.3 * inch, gapY = 0.38 * inch, labelH: CGFloat = 10 + 0.05 * inch
        let blockH = 3 * (labelH + side) + 2 * gapY
        let free = (top + height - foot.size().height) - ruleY
        let y0 = ruleY + max(0, (free - blockH) / 2)
        let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 8), .foregroundColor: grey]
        for (k, p) in puzzles.enumerated() {
            let x = left + CGFloat(k % 3) * (side + gapX), y = y0 + CGFloat(k / 3) * (labelH + side + gapY)
            NSAttributedString(string: "#\(k + 1)", attributes: small).draw(at: CGPoint(x: x, y: y))
            if !answers {
                let time = NSAttributedString(string: "Time ______", attributes: small)
                time.draw(at: CGPoint(x: x + side - time.size().width, y: y))
            }
            board(p, answers: answers, in: CGRect(x: x, y: y + labelH, width: side, height: side))
        }
    }

    private static func board(_ p: SudokuPuzzle, answers: Bool, in rect: CGRect) {
        let N = p.N, G = SudokuGeom.of(N), cell = rect.width / CGFloat(N)
        let size: CGFloat = N == 9 ? 13 : N == 6 ? 20 : 30
        for i in 0..<G.C {
            let value = p.puz[i] != 0 ? p.puz[i] : answers ? p.sol[i] : 0
            guard value != 0 else { continue }
            let clue = p.puz[i] != 0
            let text = NSAttributedString(string: "\(value)", attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: clue ? .semibold : .regular),
                .foregroundColor: clue ? UIColor.black : UIColor(white: 0.47, alpha: 1),
            ])
            let s = text.size()
            text.draw(at: CGPoint(x: rect.minX + (CGFloat(G.COL[i]) + 0.5) * cell - s.width / 2, y: rect.minY + (CGFloat(G.ROW[i]) + 0.5) * cell - s.height / 2))
        }
        for heavy in [false, true] {
            for k in 1..<N {
                let at = CGFloat(k) * cell
                if (k % G.BC == 0) == heavy { stroke(from: CGPoint(x: rect.minX + at, y: rect.minY), to: CGPoint(x: rect.minX + at, y: rect.maxY), heavy ? .black : UIColor(red: 0.6, green: 0.67, blue: 0.67, alpha: 1), heavy ? 1.3 : 0.5) }
                if (k % G.BR == 0) == heavy { stroke(from: CGPoint(x: rect.minX, y: rect.minY + at), to: CGPoint(x: rect.maxX, y: rect.minY + at), heavy ? .black : UIColor(red: 0.6, green: 0.67, blue: 0.67, alpha: 1), heavy ? 1.3 : 0.5) }
            }
        }
        let frame = UIBezierPath(rect: rect.insetBy(dx: 0.9, dy: 0.9))
        frame.lineWidth = 1.8
        UIColor.black.setStroke()
        frame.stroke()
    }

    private static func stroke(from a: CGPoint, to b: CGPoint, _ color: UIColor, _ width: CGFloat) {
        let path = UIBezierPath()
        path.move(to: a)
        path.addLine(to: b)
        path.lineWidth = width
        color.setStroke()
        path.stroke()
    }
}
