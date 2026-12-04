import Foundation

// Help: explain the easiest next move. The Swift twin of findHelp() in sudoku/index.html,
// in the same order with the same wording. Words to show in bold are wrapped in ** **.

struct SudokuHelp: Sendable, Equatable {
    enum Kind: Sendable { case wrong, hidden, naked, lock, none }
    var kind: Kind
    /// The square to look at, or -1 when there is no move to show.
    var target: Int
    var digit = 0
    /// The box, row or column being explained (tinted).
    var unit: [Int] = []
    /// The placed numbers that rule the others out (gold).
    var why: [Int] = []
    /// Open squares the number can't go in (crossed out).
    var x: [Int] = []
    /// The squares that lock a number into a line or box (green).
    var lock: [Int]?
    var text: String

    static func find(G: SudokuGeom, vals: [Int], sol: [Int], given: [Bool], sel: Int) -> SudokuHelp {
        let N = G.N, C = G.C
        func known(_ i: Int) -> Int { vals[i] != 0 && vals[i] == sol[i] ? vals[i] : 0 }
        for i in 0..<C where vals[i] != 0 && !given[i] && vals[i] != sol[i] {
            return SudokuHelp(kind: .wrong, target: i, text: "This **\(vals[i])** isn't right. Erase it, then tap Help again.")
        }
        func can(_ i: Int, _ d: Int) -> Bool { known(i) == 0 && !G.PEERS[i].contains { known($0) == d } }
        // a placed d that rules out square o, outside the unit being explained
        func seesD(_ o: Int, _ d: Int, _ skip: [Int]) -> Int? {
            G.PEERS[o].first { known($0) == d && !skip.contains($0) } ?? G.PEERS[o].first { known($0) == d }
        }
        func near(_ i: Int) -> Int { sel < 0 ? 0 : abs(G.ROW[i] - G.ROW[sel]) + abs(G.COL[i] - G.COL[sel]) }
        let kinds: [(name: String, units: [[Int]], pen: Double)] = [("box", G.boxes, 0), ("row", G.rows, 0.5), ("column", G.cols, 0.5)]

        var best: SudokuHelp?
        var bestScore = 0.0
        for (name, units, pen) in kinds {
            for u in units {
                let open = u.filter { known($0) == 0 }
                if open.isEmpty { continue }
                for d in 1...N {
                    if u.contains(where: { known($0) == d }) { continue }
                    let spots = open.filter { can($0, d) }
                    if spots.count != 1 { continue }
                    let score = Double(open.count) + pen + Double(near(spots[0])) * 0.01
                    if best != nil && bestScore <= score { continue }
                    var why: [Int] = [], x: [Int] = []
                    for o in open {
                        if o == spots[0] { continue }
                        x.append(o)
                        if why.contains(where: { G.PEERS[o].contains($0) }) { continue }
                        if let b = seesD(o, d, u) { why.append(b) }
                    }
                    bestScore = score
                    best = SudokuHelp(kind: .hidden, target: spots[0], digit: d, unit: u, why: why, x: x,
                        text: !x.isEmpty
                            ? "Only one open square in this \(name) can hold a **\(d)**. The gold \(d)s block all the others, so \(d) goes in the outlined square."
                            : "The outlined square is the last open one in this \(name), and **\(d)** is the only number the \(name) is missing.")
                }
            }
        }
        if let best { return best }

        for i in 0..<C {
            if known(i) != 0 { continue }
            let c = (1...N).filter { can(i, $0) }
            if c.count != 1 { continue }
            var why: [Int] = []
            for e in 1...N where e != c[0] {
                if let p = G.PEERS[i].first(where: { known($0) == e }) { why.append(p) }
            }
            let score = Double(near(i))
            if best != nil && bestScore <= score { continue }
            bestScore = score
            best = SudokuHelp(kind: .naked, target: i, digit: c[0], why: why,
                text: "The gold numbers in this square's row, column and box use up every number except **\(c[0])**, so \(c[0]) is the only one that fits.")
        }
        if let best { return best }

        // Two-step move: a number's spots in a box sit in one line (or a line's spots sit in one box),
        // which crosses it off the rest of that line (or box) and leaves a single spot somewhere.
        var cand = [Int](repeating: 0, count: C)
        for i in 0..<C where known(i) == 0 { for d in 1...N where can(i, d) { cand[i] |= 1 << d } }
        let named: [(name: String, units: [[Int]])] = [("box", G.boxes), ("row", G.rows), ("column", G.cols)]

        // After crossing numbers off some squares (elim: square -> numbers removed, in the order
        // given), find a square that is now forced, and explain it in two steps.
        func afterElim(_ elim: [(square: Int, mask: Int)], _ P: [Int], _ step1: String) -> SudokuHelp? {
            var gone = [Int](repeating: 0, count: C)
            for e in elim { gone[e.square] = e.mask }
            for d in 1...N {
                let bit = 1 << d
                for (name, units) in named {
                    for u in units {
                        if !u.contains(where: { gone[$0] & bit != 0 }) { continue }
                        if u.contains(where: { known($0) == d }) { continue }
                        let open = u.filter { known($0) == 0 }
                        let spots = open.filter { cand[$0] & bit != 0 && gone[$0] & bit == 0 }
                        if spots.count != 1 { continue }
                        let t = spots[0], x = open.filter { $0 != t }
                        var why: [Int] = []
                        for o in x {
                            if gone[o] & bit != 0 || P.contains(o) { continue }
                            if why.contains(where: { G.PEERS[o].contains($0) }) { continue }
                            if let b = seesD(o, d, u) { why.append(b) }
                        }
                        return SudokuHelp(kind: .lock, target: t, digit: d, unit: u, why: why, x: x, lock: P,
                            text: "Two steps. \(step1) With those crossed off, only the outlined square in this \(name) can hold a **\(d)**.")
                    }
                }
            }
            for (e, mask) in elim {
                let left = cand[e] & ~mask
                if left.nonzeroBitCount != 1 { continue }
                let d = left.trailingZeroBitCount
                var why: [Int] = []
                for o in 1...N where o != d && mask & (1 << o) == 0 {
                    if let p = G.PEERS[e].first(where: { known($0) == o }) { why.append(p) }
                }
                return SudokuHelp(kind: .lock, target: e, digit: d, why: why, lock: P,
                    text: "Two steps. \(step1) That leaves only **\(d)** for the outlined square, since the gold numbers rule out the rest.")
            }
            return nil
        }

        for d in 1...N {
            let bit = 1 << d
            for b in G.boxes { // a box's spots for d sit in one line
                let P = b.filter { cand[$0] & bit != 0 }
                if P.count < 2 { continue }
                let lines: [(lines: [[Int]], key: [Int], name: String)] = [(G.rows, G.ROW, "row"), (G.cols, G.COL, "column")]
                for (lines, key, ln) in lines {
                    if !P.allSatisfy({ key[$0] == key[P[0]] }) { continue }
                    let E = lines[key[P[0]]].filter { G.BOX[$0] != G.BOX[P[0]] && cand[$0] & bit != 0 }
                    if E.isEmpty { continue }
                    if let r = afterElim(E.map { ($0, bit) }, P,
                        "In the green box, a **\(d)** can only go in one \(ln), so no other square in that \(ln) can be \(d).") { return r }
                }
            }
            let lined: [(lines: [[Int]], name: String)] = [(G.rows, "row"), (G.cols, "column")]
            for (lines, ln) in lined {
                for line in lines { // a line's spots for d sit in one box
                    let P = line.filter { cand[$0] & bit != 0 }
                    if P.count < 2 || !P.allSatisfy({ G.BOX[$0] == G.BOX[P[0]] }) { continue }
                    let E = G.boxes[G.BOX[P[0]]].filter { !line.contains($0) && cand[$0] & bit != 0 }
                    if E.isEmpty { continue }
                    if let r = afterElim(E.map { ($0, bit) }, P,
                        "In the green \(ln), a **\(d)** can only go inside one box, so no other square in that box can be \(d).") { return r }
                }
            }
        }
        for (name, units) in named { // two squares that share the same two options
            for u in units {
                let open = u.filter { known($0) == 0 && cand[$0].nonzeroBitCount == 2 }
                for a in 0..<open.count {
                    var b2 = a + 1
                    while b2 < open.count {
                        defer { b2 += 1 }
                        let m = cand[open[a]]
                        if cand[open[b2]] != m { continue }
                        var elim: [(square: Int, mask: Int)] = []
                        for i in u where i != open[a] && i != open[b2] && known(i) == 0 && cand[i] & m != 0 { elim.append((i, cand[i] & m)) }
                        if elim.isEmpty { continue }
                        let ds = (1...N).filter { m & (1 << $0) != 0 }
                        if let r = afterElim(elim, [open[a], open[b2]],
                            "The two green squares in this \(name) can only be **\(ds[0])** or **\(ds[1])**, so no other square in this \(name) can be \(ds[0]) or \(ds[1]).") { return r }
                    }
                }
            }
        }
        return SudokuHelp(kind: .none, target: -1,
            text: "There's no one-step move right now. Turn on **Fill all notes** and look for a box where a number's notes all sit in one row or column. That number can then be crossed off the rest of that row or column.")
    }
}
