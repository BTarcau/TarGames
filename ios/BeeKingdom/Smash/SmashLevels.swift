import Foundation

// Brick Smash's boards: 120 levels that unlock in order (1 to 36 here, the rest in
// SmashLevelsMore.swift), and the Daily, made from the date so everyone in the family gets the same one. Letters are explained on SmashLevel.

enum SmashLevels {
    static let all: [SmashLevel] = first + more

    private static let first: [SmashLevel] = [
        SmashLevel(name: "First Light", rows: [
            "................",
            "rrrrrrrrrrrrrrrr",
            "oooooooooooooooo",
            "yyyyyyyyyyyyyyyy",
            "gggggggggggggggg",
        ], speed: 200),
        SmashLevel(name: "Presents", rows: [
            "................",
            ".bbbbbbbbbbbbbb.",
            ".b*bbbbbbbbbb*b.",
            ".cccccccccccccc.",
            ".ggggg*gg*ggggg.",
            ".yyyyyyyyyyyyyy.",
        ], speed: 205),
        SmashLevel(name: "Tough Crowd", rows: [
            "2222222222222222",
            "r.r.r.r..r.r.r.r",
            "2222222222222222",
            "o.o.o.o..o.o.o.o",
            "yyyyyyyyyyyyyyyy",
        ], speed: 210),
        SmashLevel(name: "Pyramid", rows: [
            ".......33.......",
            "......2222......",
            ".....yy**yy.....",
            "....SSSSSSSS....",
            "...cccc**cccc...",
            "..bbbbbbbbbbbb..",
            ".pppppppppppppp.",
        ], speed: 212),
        SmashLevel(name: "Kaboom", rows: [
            "................",
            "rrrrrrrrrrrrrrrr",
            "rrTrrrrTTrrrrTrr",
            "ooFooooooooooFoo",
            "ooFFTooooooTFFoo",
            "yyyyyyyyyyyyyyyy",
        ], speed: 214),
        SmashLevel(name: "Glasshouse", rows: [
            "GGGGGGGGGGGGGGGG",
            "ccEEccccccccEEcc",
            "GGGGGGGGGGGGGGGG",
            "bbbbbbb**bbbbbbb",
            "GGGGGGGGGGGGGGGG",
        ], speed: 216),
        SmashLevel(name: "Steel Bars", rows: [
            "................",
            "#.rrrr.##.rrrr.#",
            "#.oooo.##.oooo.#",
            "#.y*yy.##.yy*y.#",
            "#.gggg....gggg.#",
            "..cccc....cccc..",
        ], speed: 218),
        SmashLevel(name: "Sliders", rows: [
            "................",
            "M...............",
            "...............M",
            "rrrrrrrrrrrrrrrr",
            ".......M........",
            "oooooooooooooooo",
        ], speed: 220),
        SmashLevel(name: "Lock and Key", rows: [
            "LLLLLLLLLLLLLLLL",
            "L......K.......L",
            "L.yyyyyyyyyyyy.L",
            "L.gggggggggggg.L",
            "L..............L",
            "cccccccccccccccc",
        ], speed: 222),
        SmashLevel(name: "Ghosts", rows: [
            "................",
            "IIIIIIIIIIIIIIII",
            "pppppppppppppppp",
            "I.I.I.I..I.I.I.I",
            "bbbbbbbbbbbbbbbb",
        ], speed: 224),
        SmashLevel(name: "Bumper Garden", rows: [
            "................",
            "..U...U..U...U..",
            "gggggggggggggggg",
            "U......**......U",
            "yyyyyyyyyyyyyyyy",
            "....U......U....",
        ], speed: 226),
        SmashLevel(name: "Wormholes", rows: [
            "O..............Q",
            "rrrrrrrrrrrrrrrr",
            "rrrrrrrrrrrrrrrr",
            "..##........##..",
            "oooooooooooooooo",
            "Q..............O",
        ], speed: 228),
        SmashLevel(name: "Grow Back", rows: [
            "................",
            "gggggggRRggggggg",
            "gggggggggggggggg",
            "yyyyyyyyyyyyyyyy",
            "yyyyyyyyyyyyyyyy",
        ], speed: 230),
        SmashLevel(name: "Ball Pit", rows: [
            "................",
            "bbbbbbbbbbbbbbbb",
            "bbXbbbbXXbbbbXbb",
            "cccccccccccccccc",
            "cccXccccccccXccc",
        ], speed: 232),
        SmashLevel(name: "Fortress", rows: [
            "................",
            "..##........##..",
            "..#3333**3333#..",
            "...2222222222...",
            "..#yyyyyyyyyy#..",
            "..##........##..",
            "rrrrrrrrrrrrrrrr",
        ], speed: 234),
        SmashLevel(name: "Chain Reaction", rows: [
            "TrTrTrTrTrTrTrTr",
            "rTrTrTrTrTrTrTrT",
            "TrTrTrTrTrTrTrTr",
            "oooooooooooooooo",
            "gFFFFFFggFFFFFFg",
            "2222222222222222",
        ], speed: 236),
        SmashLevel(name: "Checker", rows: [
            "r.r.r.r.r.r.r.r.",
            ".o.o.o.o.o.o.o.o",
            "y.y.y*y.y.y*y.y.",
            ".g.g.g.g.g.g.g.g",
            "c.c.c.c.c.c.c.c.",
            ".b.b.b.b.b.b.b.b",
        ], speed: 238),
        SmashLevel(name: "Invaders", rows: [
            "...g........g...",
            "....g......g....",
            "...gggggggggg...",
            "..gg.gggggg.gg..",
            ".gggggggggggggg.",
            ".g.gggggggggg.g.",
            ".g.g........g.g.",
            "....gg....gg....",
        ], speed: 240),
        SmashLevel(name: "Vault", rows: [
            "................",
            ".####......####.",
            ".#**L..K...L**#.",
            ".#LL#......#LL#.",
            "rrrrrrrrrrrrrrrr",
            "oooooooooooooooo",
        ], speed: 242),
        SmashLevel(name: "Heart", rows: [
            "...rrr....rrr...",
            "..rrrrr..rrrrr..",
            ".rrrr*rrrr*rrrr.",
            ".rrrrrrrrrrrrrr.",
            "..wwwwAwwAwwww..",
            "...wwwwwwwwww...",
            ".....rrrrrr.....",
            ".......rr.......",
        ], speed: 244),
        SmashLevel(name: "Maze", rows: [
            "N..#...22...#..N",
            "2..#.y.22.y.#..2",
            "...#.y....y.#...",
            ".###.y.##.y.###.",
            ".....y.##.y.....",
            "oooooo....oooooo",
        ], speed: 246),
        SmashLevel(name: "Mixed Bag", rows: [
            "..U..........U..",
            "GGGGGGGGGGGGGGGG",
            "r2r2r2rTTr2r2r2r",
            "IIIIIIIXXIIIIIII",
            "bbb*bbbbbbbb*bbb",
            "M...FFFFFFFF....",
        ], speed: 248),
        SmashLevel(name: "Gauntlet", rows: [
            "3333333333333333",
            "#3#3#3#3#3#3#3#3",
            "2222222222222222",
            "T..............T",
            "ggg*gggggggg*ggg",
            "......M.........",
        ], speed: 250),
        SmashLevel(name: "Finale", rows: [
            "O..U...KK...U..Q",
            "3333LLLLLLLL3333",
            "2*22LLLLLLLL22*2",
            "rrrrrrTrrTrrrrrr",
            "GGGGGGGGGGGGGGGG",
            "IIIIXIIIIIIXIIII",
            "Q..............O",
        ], speed: 254),

        // Pictures: each board draws something, easiest first. They come after Finale so level
        // numbers already saved (best scores, the level unlocked) keep pointing at the same boards.
        SmashLevel(name: "Sunrise", rows: [
            ".......o........",
            "..o...yyyy...o..",
            ".....yyyyyy.....",
            "o...yyy**yyy...o",
            "...oyyyyyyyyo...",
            "bb..yyyyyyyy..bb",
            "bbbbbbyyyybbbbbb",
            "gggbbbbbbbbbbggg",
            "ggggggg*gggggggg",
        ], speed: 238),
        SmashLevel(name: "Toadstool", rows: [
            "......rrrr......",
            "....rrGrrrrr....",
            "..rrrrrrrGrrrr..",
            ".rrGrrrrrrrrGrr.",
            ".rrrrrGrrGrrrrr.",
            "...2222222222...",
            "......2222......",
            "......2*22......",
            "......2222......",
            "..gggggggggggg..",
        ], speed: 240),
        SmashLevel(name: "Goldfish", rows: [
            ".c..............",
            "...c....yy......",
            "c.....ooyyo...oo",
            "....oooyoooo.ooo",
            "..oo3oyooyoooooo",
            "..ooooyooyoooooo",
            "....oooyoooo.ooo",
            "......ooyoo...oo",
            "........yy......",
        ], speed: 242),
        SmashLevel(name: "Apple Tree", rows: [
            "......gggg......",
            "....gggggggg....",
            "...ggrggggrggg..",
            "..gggggggggrgg..",
            "..ggrgg*ggggggg.",
            "...ggggrgggggg..",
            "....gggggggg....",
            ".......33.......",
            ".......33.......",
            "..ggggg33ggggg..",
        ], speed: 244),
        SmashLevel(name: "Balloon", rows: [
            "......ryry......",
            ".....ryryry.....",
            "GG..ryryryry..GG",
            "GGG.ryry*yry.GGG",
            ".....ryryry.....",
            "......ryry......",
            ".......ry.......",
            "......#..#......",
            "......3333......",
            "......3333......",
        ], speed: 246),
        SmashLevel(name: "Sailboat", rows: [
            ".......#........",
            ".......#G.......",
            ".....G.#GG......",
            "....GG.#GGG.....",
            "...GGG.#GGGG....",
            "..GGGG.#GGGGG...",
            "..rrrrrrr*rrrr..",
            "...2222222222...",
            "cc.cc.cc.cc.cc.c",
            "bbbbbbbbbbbbbbbb",
        ], speed: 248),
        SmashLevel(name: "Cactus", rows: [
            "......ww.....yyy",
            "......gg....yyyy",
            "...g..gg.....yyy",
            "...g..gg..g.....",
            "...g..g*..g.....",
            "...gggggggg.....",
            "......gg........",
            "..#...gg.....#..",
            "yyoyyyggyyyyoyyy",
            "oooooooooooooooo",
        ], speed: 250),
        SmashLevel(name: "Snail", rows: [
            ".3..3...........",
            "..2.2...........",
            "..2.2...pppp....",
            "..222.ppwwwwpp..",
            "..222pwwppppwwp.",
            "..222pwpw**wpwp.",
            "..222pwwppppwwp.",
            "..2222ppwwwwpp2.",
            ".22222222222222.",
        ], speed: 250),
        SmashLevel(name: "Beehive", rows: [
            "......oooo......",
            ".*...yyyyyy.....",
            ".....oooooo...*.",
            "....yyyyyyyy....",
            "....oooooooo....",
            "...yyyy33yyyy*..",
            "...oooo33oooo...",
            "..############..",
            "..#..........#..",
        ], speed: 252),
        SmashLevel(name: "Lighthouse", rows: [
            "yy.....33.....yy",
            "..yy..*yy*..yy..",
            "......3333......",
            ".......rr.......",
            ".......GG.......",
            "......rrrr......",
            "......GGGG......",
            "......rrrr......",
            "....########....",
            "bbbcbbbbbbbbcbbb",
        ], speed: 254),
        SmashLevel(name: "Rocket", rows: [
            ".*..........*...",
            "...rr...........",
            "....rr2222222...",
            "oy.22222bb2222r.",
            "yoT2222bccb22rrr",
            "oy.22222bb2222r.",
            "....rr2222222...",
            "...rr...........",
            "........*.....*.",
        ], speed: 256),
        SmashLevel(name: "Castle", rows: [
            ".K............p.",
            "3.3..........3.3",
            "333.2.2..2.2.333",
            "3*322222222223*3",
            "33322y2222y22333",
            "333222LLLL222333",
            "333222LLLL222333",
            "###cccccccccc###",
        ], speed: 258),
    ]

    // MARK: - The Daily

    /// Today's board, the same on every phone: 6 to 9 rows in a mirror-image shape, with four
    /// kinds of special brick picked for the day.
    static func daily(_ day: String) -> SmashLevel {
        var rng = SmashRandom(seed: SmashRandom.seed("smash-" + day))
        let rows = 6 + rng.int(4)
        let half = SmashField.cols / 2
        let shape = rng.int(6)
        var specials: [Character] = ["T", "G", "*", "R", "I", "U", "X", "2", "3", "#", "O", "K"]
        for i in stride(from: specials.count - 1, to: 0, by: -1) { specials.swapAt(i, rng.int(i + 1)) }
        let picked = Array(specials.prefix(4))
        let colors = Array("roygcbpw")
        let start = rng.int(8)

        var grid = Array(repeating: Array(repeating: Character("."), count: half), count: rows)
        func present(_ r: Int, _ c: Int) -> Bool {
            switch shape {
            case 0: return true                                         // full wall
            case 1: return c + r >= 3 && c >= r - rows + 4              // diamond-ish
            case 2: return r % 2 == 0 || c % 3 != 1                     // stripes with windows
            case 3: return (r + c) % 2 == 0 || r == rows - 1            // checker on a base
            case 4: return r == 0 || r == rows - 1 || c == 0 || c == half - 1 || (r == rows / 2 && c > 2) // frames
            default: return (c + (r % 3)) % 4 != 0                      // waves
            }
        }
        // counts for one half (the board is mirrored, so double them)
        var portal = false, key = false, regrowers = 0, steel = 0, bumpers = 0
        for r in 0..<rows {
            for c in 0..<half where present(r, c) {
                var ch = colors[(start + r) % 8]
                if rng.chance(0.28) {
                    let s = picked[rng.int(picked.count)]
                    switch s {
                    case "#":
                        // steel never on the bottom row and never under other steel, so nothing is walled in
                        if r < rows - 1 && (r == 0 || grid[r - 1][c] != "#") && c > 0 && steel < 3 { ch = s; steel += 1 }
                    case "U":
                        if bumpers < 2 { ch = s; bumpers += 1 }
                    case "O":
                        if !portal && c < half - 2 { ch = s; portal = true }
                    case "R":
                        // a few at most: they all have to be down at once to clear the board
                        if regrowers < 1 { ch = s; regrowers += 1 }
                    case "K":
                        // the day's key (mirrored, so two) and locks after it
                        if !key { ch = "K"; key = true } else { ch = "L" }
                    default:
                        ch = s
                    }
                }
                grid[r][c] = ch
            }
        }
        // From Jan 1, 2027 (so every phone has the update first), one of the newer bricks too: a material scattered in, or a fuse line.
        // It has its own random numbers, so every Daily before that day stays exactly the same.
        if day >= "2027-01-01" {
            var more = SmashRandom(seed: SmashRandom.seed("smash-more-" + day))
            let plain = Set("roygcbpw")
            let extra = Array("FSENA")[more.int(5)]
            if extra == "F" {
                // a fuse along one row, from the middle outward (mirrored, so it meets itself)
                let r = 1 + more.int(max(1, rows - 2))
                let length = 3 + more.int(3)
                for c in stride(from: half - 1, through: max(0, half - length), by: -1) where plain.contains(grid[r][c]) { grid[r][c] = "F" }
            } else {
                // a handful per half; marble, the toughest, fewer
                var left = extra == "A" ? 2 : extra == "N" ? 3 : 4
                for _ in 0..<40 where left > 0 {
                    let r = more.int(rows), c = more.int(half)
                    if plain.contains(grid[r][c]) { grid[r][c] = extra; left -= 1 }
                }
            }
        }
        let lines = grid.map { left in String(left) + String(left.reversed()) }
        let day = TGDayName.short(day)
        return SmashLevel(name: "Daily · " + day, rows: lines, speed: 232)
    }
}

/// "Dec 18" from "2026-12-18", without needing SwiftUI (the engine check builds this file alone).
enum TGDayName {
    static func short(_ day: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return day }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[p[1] - 1]) \(p[2])"
    }
}
