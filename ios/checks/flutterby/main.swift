import Foundation

// Checks Flutterby's rules (ios/BeeKingdom/Flutterby/FlutterbyEngine.swift). Run by ios/check-flutterby.sh.

var failures = 0
func check(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAIL: \(what)") } }

struct Seeded: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

func T(_ s: Int, _ c: Int) -> FlutterbyTile { FlutterbyTile(shape: s, color: c) }
func P(_ s: Int, _ c: Int, _ x: Int, _ y: Int) -> FlutterbyPlacement { FlutterbyPlacement(tile: T(s, c), cell: FlutterbyCell(x, y)) }
func board(_ p: [FlutterbyPlacement]) -> [FlutterbyCell: FlutterbyTile] { Dictionary(uniqueKeysWithValues: p.map { ($0.cell, $0.tile) }) }
func legal(_ p: [FlutterbyPlacement], _ b: [FlutterbyPlacement]) -> Bool { FlutterbyGame.isLegal(p, on: board(b)) }
func points(_ p: [FlutterbyPlacement], _ b: [FlutterbyPlacement]) -> Int { FlutterbyGame.score(p, on: board(b)).points }

// The set
check(FlutterbyTile.full.count == 108, "108 tiles")
check(Dictionary(grouping: FlutterbyTile.full) { $0 }.allSatisfy { $0.value.count == 3 }, "three of each tile")
check(Set(FlutterbyTile.full).count == 36, "36 kinds")

check(FlutterbyGame(table: [P(1, 2, 0, 0), P(1, 2, 3, 3)], hands: [[], []], bag: []).left(T(1, 2)) == 1, "two laid, one left")

// Lines
check(FlutterbyGame.isValid(line: [T(0, 0), T(1, 0), T(2, 0)]), "one color, different shapes")
check(FlutterbyGame.isValid(line: [T(0, 0), T(0, 1), T(0, 2)]), "one shape, different colors")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(1, 0), T(0, 0)]), "no tile twice")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(0, 1), T(1, 1)]), "no changing from shape to color mid-line")
check(!FlutterbyGame.isValid(line: [T(0, 0), T(1, 1)]), "something must match")

// Placing
let row = [P(0, 0, 0, 0), P(1, 0, 1, 0), P(2, 0, 2, 0)]
check(legal([P(0, 0, 0, 0)], []), "the first tile")
check(legal(row, []), "three at once on an empty table")
check(legal([P(3, 0, 3, 0)], row), "on the end of a line")
check(legal([P(3, 0, 3, 0), P(4, 0, -1, 0)], row), "one on each end")
check(!legal([P(3, 0, 5, 0)], row), "must touch")
check(!legal([P(3, 0, 3, 0), P(4, 0, 5, 0)], row), "no gaps")
check(!legal([P(3, 0, 3, 0), P(0, 1, 0, 1)], row), "one line only")
check(!legal([P(3, 0, 1, 0)], row), "not on top of a tile")
check(!legal([P(0, 1, 3, 0)], row), "must match the line")
check(!legal([P(1, 0, 3, 0)], row), "no repeats in a line")
check(!legal([P(0, 1, 0, 1), P(3, 1, 1, 1)], row), "the lines across must match too")

// Scoring
check(points([P(0, 0, 0, 0)], []) == 1, "a lone first tile is 1")
check(points(row, []) == 3, "three in a line is 3")
check(points([P(3, 0, 3, 0)], row) == 4, "adding to a line scores the whole line")
check(points([P(0, 1, 0, 1), P(1, 1, 1, 1)], row) == 6, "two new tiles under a line: 2 + 2 + 2")
check(points([P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], row) == 12, "a flutterby is 12")
check(FlutterbyGame.score([P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], on: board(row)).flutterbys == 1, "one flutterby counted")
check(FlutterbyGame.sixes(made: [P(3, 0, 3, 0), P(4, 0, 4, 0), P(5, 0, 5, 0)], on: board(row)) == [(0..<6).map { FlutterbyCell($0, 0) }], "the finished row's cells, once")
check(FlutterbyGame.sixes(made: [P(3, 0, 3, 0)], on: board(row)).isEmpty, "four in a row is no flutterby")
let cross = (0..<5).map { P($0, 0, $0, 0) } + (1..<6).map { P(5, $0, 5, $0) }
check(FlutterbyGame.sixes(made: [P(5, 0, 5, 0)], on: board(cross)) == [(0..<6).map { FlutterbyCell($0, 0) }, (0..<6).map { FlutterbyCell(5, $0) }], "one tile can finish a row and a column")
check(points([P(0, 1, 0, 1)], row) == 2, "one tile under a line is only the new line")

// Going on after a six
let five = (0..<5).map { P($0, 0, $0, 0) }
let close = P(5, 0, 5, 0)
check(legal([close, P(5, 1, 5, 1), P(2, 3, 2, 1)], five), "after a six, more tiles beside the row")
check(points([close, P(5, 1, 5, 1), P(2, 3, 2, 1)], five) == 16, "the six (12), then two lines of two")
check(legal([close, P(1, 1, 1, 1), P(2, 1, 2, 1)], five) && points([close, P(1, 1, 1, 1), P(2, 1, 2, 1)], five) == 18, "two beside the row and each other: 12 + 2 + 2 + 2")
check(legal([P(1, 1, 1, 1), close], five), "the order they're listed in doesn't matter")
check(legal([P(1, 1, 1, 1), P(4, 0, 4, 0), close], Array(five.prefix(4))), "a six finished with two tiles can go on")
check(!legal([P(4, 0, 4, 0), P(1, 1, 1, 1)], Array(five.prefix(4))), "a line of five can't")
check(!legal([close, P(2, 3, 2, 2)], five), "a tile that doesn't touch the six can't go")
check(!legal([close, P(1, 1, 1, 1), P(1, 2, 1, 2)], five), "nor one that only touches a tile beside it")
check(!legal([close, P(1, 1, 2, 1)], five), "it must still match")
check(!legal([close, P(0, 1, 6, 0)], five), "a seventh in the row can't go")
check(FlutterbyGame.spots(for: T(1, 1), with: [close], on: board(five)) == [FlutterbyCell(1, 1), FlutterbyCell(1, -1)], "the spaces beside a six light up")
check(FlutterbyBot.plays(hand: [T(5, 0), T(1, 1)], on: board(five)).contains { $0.count == 2 && Set($0.map(\.cell)) == [FlutterbyCell(5, 0), FlutterbyCell(1, 1)] }, "the computer goes on too")

// Going out, and being skipped
var g = FlutterbyGame(table: row, hands: [[T(3, 0)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.isOver && g.scores == [10, 0] && g.winners == [0], "the last tile: 4 + 6, and the game ends")
g = FlutterbyGame(table: row, hands: [[T(3, 0), T(4, 0)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.turn == 0 && !g.isOver && g.last?.kind == .skipped, "a player with nothing to play and no bag is skipped")
g = FlutterbyGame(table: row, hands: [[T(3, 0), T(4, 4)], [T(5, 5)]], bag: [])
check(g.play([P(3, 0, 3, 0)]) && g.isOver, "when nobody can play the game ends")
g = FlutterbyGame(table: row, hands: [[T(3, 0)], [T(5, 5)]], bag: [T(1, 1)])
check(!g.swap([T(3, 0), T(3, 0)]) && !g.swap([T(2, 2)]), "only your own tiles can be swapped")
check(g.swap([T(3, 0)]) && g.hands[0] == [T(1, 1)] && g.bag == [T(3, 0)] && g.turn == 1, "a swap is the whole turn")
check(!g.play([P(3, 0, 3, 0)]), "you can't play a tile you don't hold")

// Who goes first: the most tiles of one color, and every tied player gets their share of starts
check(FlutterbyGame.mostOfOneColor([T(0, 1), T(0, 1), T(3, 1), T(2, 2), T(2, 3), T(2, 4)]) == 3, "the same tile twice counts twice, and shapes don't count")
do {
    var r = Seeded(s: 99), ties = 0, place = [0, 0]
    for n in 0..<6000 {
        let g = FlutterbyGame(players: 2 + n % 5, using: &r)
        let most = g.hands.map { h in Dictionary(grouping: h, by: \.color).values.map(\.count).max()! }
        check(most[g.turn] == most.max()!, "deal \(n): the most of one color goes first")
        let tied = most.indices.filter { most[$0] == most.max()! }
        if tied.count == 2 { ties += 1; place[tied.firstIndex(of: g.turn)!] += 1 }
    }
    check(ties > 500 && place.allSatisfy { abs(Double($0) / Double(ties) - 0.5) < 0.06 }, "ties are picked evenly: \(place)")
}

// Whole games between computers, every move checked
let count = Int(ProcessInfo.processInfo.environment["FLUTTERBY_GAMES"] ?? "") ?? 60
// FLUTTERBY_PART: 0 to 3 for a quarter of the games, "online" for the online ones, or all of it
let part = ProcessInfo.processInfo.environment["FLUTTERBY_PART"]
let mine = (0..<count).filter { part == nil || Int(part!) == $0 / 15 % 4 }
var turns = 0, flutterbys = 0, total = 0, widest = 0, hardWins = 0.0, duels = 0, slowest = 0.0, firstWins = 0.0
for n in mine {
    var r = Seeded(s: UInt64(n))
    let players = 2 + n % 5
    let duel = players == 2
    let levels: [FlutterbyBot.Level] = duel ? (n % 4 == 0 ? [.hard, .easy] : [.easy, .hard]) : Array(repeating: .hard, count: players)
    var game = FlutterbyGame(players: players, using: &r)
    let first = game.turn
    var guardTurns = 0
    while !game.isOver, guardTurns < 500 {
        guardTurns += 1
        let began = Date()
        guard let move = FlutterbyBot.choose(in: game, level: levels[game.turn], using: &r) else { check(false, "game \(n): nothing to do but not over"); break }
        slowest = max(slowest, Date().timeIntervalSince(began))
        switch move {
        case .play(let p): check(game.play(p), "game \(n): a legal play")
        case .swap(let t): check(game.swap(t, using: &r), "game \(n): a legal swap")
        }
        check(game.table.count + game.bag.count + game.hands.joined().count == 108, "game \(n): no tile lost")
    }
    check(game.isOver, "game \(n) ends")
    let b = game.board
    for c in b.keys {
        check(FlutterbyGame.isValid(line: FlutterbyGame.line(through: c, across: true, on: b)) && FlutterbyGame.isValid(line: FlutterbyGame.line(through: c, across: false, on: b)), "game \(n): every line on the table is right")
    }
    check((0..<players).allSatisfy { p in game.history.filter { $0.player == p }.reduce(0) { $0 + $1.points } == game.scores[p] }, "game \(n): the scores add up")
    check((try? JSONDecoder().decode(FlutterbyGame.self, from: JSONEncoder().encode(game))) == game, "game \(n): saves and loads")
    turns += game.history.count
    flutterbys += game.history.reduce(0) { $0 + $1.flutterbys }
    total += game.scores.reduce(0, +) / players
    widest = max(widest, b.keys.map(\.x).max()! - b.keys.map(\.x).min()! + 1, b.keys.map(\.y).max()! - b.keys.map(\.y).min()! + 1)
    if duel {
        duels += 1
        hardWins += game.winners.count > 1 ? 0.5 : levels[game.winners[0]] == .hard ? 1 : 0
    } else if game.winners.contains(first) { firstWins += 1 / Double(game.winners.count) }
}
if !mine.isEmpty { print("\(mine.count) games: \(turns / mine.count) turns, \(flutterbys / mine.count) flutterbys and \(total / mine.count) points a player in an average one; widest table \(widest); Clever beat Easy \(Int(100 * hardWins / Double(max(1, duels))))% of \(duels); slowest move \(Int(slowest * 1000)) ms") }
// Online: phones taking turns through a pretend Game Center
do {
    let m = FlutterbyOnlineMatch(players: 3, seed: 7)
    check(FlutterbyOnlineMatch.isFlutterby(m.encoded()) && (try? FlutterbyOnlineMatch.decoded(m.encoded())) == m, "online: data reads back")
    let six = FlutterbyOnlineMatch(players: 6, seed: 7)
    check(m.version == 1 && six.version == 2 && (try? FlutterbyOnlineMatch.decoded(six.encoded())) == six, "online: only five and six need a newer build")
    check(!GlassOnlineMatch.isGlass(m.encoded()) && !GlassOnlineMatch.isBeeKingdom(m.encoded()), "online: the other games leave it alone")
    check(!FlutterbyOnlineMatch.isFlutterby(GlassOnlineMatch(players: 2).encoded()) && !FlutterbyOnlineMatch.isFlutterby(Data()), "online: Glass Points' data isn't Flutterby's")
    // the magic that builds 16 to 24 look for before they quit a match
    check(m.encoded().starts(with: Data("GLASSPOINTS\n".utf8)), "online: older builds leave it alone")
    var newer = m
    newer.version = 99
    do { _ = try FlutterbyOnlineMatch.decoded(newer.encoded()); check(false, "online: a newer version is refused") }
    catch { check((error as? FlutterbyOnlineMatch.ReadError) == .newerVersion, "online: a newer version says so") }
    // the deal must never change, or phones on different builds would hold different tiles
    let deal = m.replay()!
    check(deal.turn == 0 && deal.hands[0].map { $0.shape * 6 + $0.color } == [30, 10, 3, 24, 20, 3], "online: the same deal as ever: \(deal.hands[0].map { $0.shape * 6 + $0.color })")
    var g = deal, bad = m
    check(!bad.take(.play([P(0, 0, 0, 0), P(1, 1, 1, 0)]), in: &g) && bad == m && g == deal, "online: a move against the rules is refused")
}
do {
    // leaving while holding a turn that someone before you let run out takes them out too
    var two = FlutterbyOnlineMatch(players: 2, seed: 7)
    let end = two.leave(localSeat: 1, left: [])!
    check(end.isOver && end.isOut(0) && end.winners == [1] && two.replay() == end, "online: the one who ran out of time doesn't win when the other leaves")
    var three = FlutterbyOnlineMatch(players: 3, seed: 7)
    let on = three.leave(localSeat: 1, left: [])!
    check(on.isOver && on.isOut(0) && on.isOut(1) && on.winners == [2] && three.replay() == on, "online: leaving after a missed turn leaves the last player the winner")
    var four = FlutterbyOnlineMatch(players: 4, seed: 7)
    let goes = four.leave(localSeat: 1, left: [])!
    check(!goes.isOver && goes.isOut(0) && goes.turn == 2 && four.replay() == goes, "online: the turn goes on past both of them")
    var plain = FlutterbyOnlineMatch(players: 3, seed: 7)
    let left = plain.leave(localSeat: 0, left: [])!
    check(!left.isOver && left.isOut(0) && left.turn == 1, "online: leaving on your own turn passes it on")
    // a forged move far off the table is refused, not a crash
    let far = FlutterbyOnlineMatch(players: 2, seed: 7).replay()!
    for c in [FlutterbyCell(.max, 0), FlutterbyCell(0, .min)] {
        check(!FlutterbyGame.isLegal([FlutterbyPlacement(tile: far.hands[0][0], cell: c)], on: [:]), "a cell off the end of the world is refused")
    }
}
var timeouts = 0, quits = 0, biggest = 0
for n in 0..<(part == nil || part == "online" ? 24 : 0) {
    var r = Seeded(s: 1000 + UInt64(n))
    let players = 2 + n % 5
    var data = FlutterbyOnlineMatch(players: players, seed: UInt64(n + 1)).encoded()
    var current = 0, left = Set<Int>(), late = Set<Int>(), ended = false
    for _ in 0..<500 {
        // the phone holding the turn sometimes lets it run out, or quits: Game Center passes it on
        let roll = Int.random(in: 0..<200, using: &r)
        if roll < 3, left.count < players - 1 {
            if roll == 0 { left.insert(current); quits += 1 } else { late.insert(current); timeouts += 1 }
            current = (1...players).map { (current + $0) % players }.first { !left.contains($0) }!
            continue
        }
        guard var m = try? FlutterbyOnlineMatch.decoded(data), var g = m.catchUp(localSeat: current, left: left) else { check(false, "online \(n): replays"); break }
        check(left.allSatisfy { g.isOver || g.isOut($0) }, "online \(n): players who left are out")
        if !g.isOver, g.turn == current, let move = FlutterbyBot.choose(in: g, level: .easy, using: &r) {
            switch move {
            case .play(let p): check(m.take(.play(p), in: &g), "online \(n): a legal play")
            case .swap(let t): check(m.take(.swap(t), in: &g), "online \(n): a legal swap")
            }
        }
        check(m.replay() == g, "online \(n): every phone gets the same game")
        check(g.table.count + g.bag.count + g.hands.joined().count == 108, "online \(n): no tile lost")
        data = m.encoded()
        biggest = max(biggest, data.count)
        if g.isOver {
            ended = true
            check(!g.winners.isEmpty && !g.winners.contains(where: g.isOut), "online \(n): someone still in it wins")
            break
        }
        check(!g.isOut(g.turn), "online \(n): the turn never goes to a player who's out")
        current = g.turn
    }
    check(ended, "online \(n) ends")
}
check(biggest < 60_000, "online: a whole game fits in a Game Center match")
if part == nil || part == "online" { print("24 online games: \(timeouts) turns ran out, \(quits) players left; the biggest match \(biggest / 1000) KB") }

// On the TV: who may sit, start and play, and what each phone gets to see
if part == nil || part == "online" {
    typealias Table = FlutterbyTVTable
    func seated(_ names: [String]) -> Table {
        var t = Table(code: 4321)
        for n in names { check(t.join(id: n, name: n, code: 4321, version: Table.version) == nil, "tv: \(n) sits down") }
        return t
    }
    var t = seated(["A"])
    check(t.join(id: "x", name: "x", code: 1111, version: Table.version) != nil, "tv: the wrong code is refused")
    check(t.join(id: "x", name: "x", code: 4321, version: Table.version + 1) != nil, "tv: another version is refused")
    check(!t.take(.start, from: "A"), "tv: nobody plays alone")
    t = seated(["A", "B", "C", "D", "E", "F"])
    check(t.join(id: "G", name: "G", code: 4321, version: Table.version) != nil, "tv: a seventh is refused")
    check(t.take(.start, from: "A") && t.game?.players == 6 && t.game?.bag.count == 72, "tv: six can play")
    t = seated(["A", "B", "C", "D"])
    check(t.host == 0 && !t.take(.start, from: "B") && t.take(.start, from: "A") && t.game?.players == 4, "tv: only the host starts")
    check(t.join(id: "E", name: "E", code: 4321, version: Table.version) != nil, "tv: nobody new joins a game going on")
    // a phone sees its own hand and nothing else it shouldn't
    let real = t.game!, mine = t.view(for: "B")!.game!
    check(mine.hands[1] == real.hands[1] && mine.bag.count == real.bag.count, "tv: you see your hand")
    check(Set(mine.bag).count == 1 && [0, 2, 3].allSatisfy { Set(mine.hands[$0]).count == 1 && mine.hands[$0].count == real.hands[$0].count }, "tv: the other hands and the bag are blank")
    check(t.view(for: "nobody") == nil, "tv: a stranger sees nothing")
    // the tile being moved: only the player's own, on their own turn
    do {
        let ids = ["A", "B", "C", "D"], who = ids[real.turn], other = ids[(real.turn + 1) % 4], hand = real.hands[real.turn]
        typealias Moving = Table.Moving
        let first = FlutterbyPlacement(tile: hand[0], cell: FlutterbyCell(0, 0))
        check(t.shows(Moving(at: 0, tile: hand[0], x: 1.5, y: -2), from: who), "tv: a moving tile shows")
        check(t.shows(Moving(at: 0, tile: hand[1], x: 1, y: 0, laid: [first]), from: who), "tv: and the ones laid")
        check(!t.shows(Moving(at: 0, tile: hand[0]), from: other) || real.hands[(real.turn + 1) % 4].isEmpty, "tv: not out of turn")
        check(!t.shows(Moving(at: 1, tile: hand[0]), from: who), "tv: not from another turn")
        check(!t.shows(Moving(at: 0, tile: hand[0], x: .infinity), from: who), "tv: not off the end of the world")
        check(t.shows(Moving(at: 0, zoom: 2.5, midX: 3, midY: -1), from: who), "tv: zoomed in, with no tile in hand")
        check(!t.shows(Moving(at: 0, zoom: 2.5, midX: 3, midY: -1), from: other), "tv: only the player whose turn it is zooms")
        check(!t.shows(Moving(at: 0, zoom: 40), from: who) && !t.shows(Moving(at: 0, zoom: 0), from: who) && !t.shows(Moving(at: 0, zoom: 2, midX: 5000), from: who), "tv: not too close or far away")
        // phones on build 27 don't say how far they've zoomed
        check((try? JSONDecoder().decode(Moving.self, from: Data(#"{"at":0,"x":1,"y":2,"laid":[],"refused":false}"#.utf8))) == Moving(at: 0, x: 1, y: 2), "tv: a phone that can't zoom is understood")
        let held = FlutterbyTile.full.first { !hand.contains($0) }!
        check(!t.shows(Moving(at: 0, tile: held), from: who), "tv: not a tile they don't hold")
        check(!t.shows(Moving(at: 0, laid: [first, FlutterbyPlacement(tile: hand[1], cell: FlutterbyCell(5, 5))]), from: who), "tv: not tiles laid against the rules")
        let before = t
        check(!t.take(.moving(Moving(at: 0, tile: hand[0])), from: who) && t == before, "tv: moving a tile changes nothing")
    }
    // dropping off and coming back
    t.lost("A")
    check(t.host == 1, "tv: the next player hosts while the host is gone")
    check(t.join(id: "A", name: "New", code: 4321, version: Table.version) == nil && t.host == 0 && t.seats[0].name == "A", "tv: a seat is kept")
    check(!t.take(.goOn, from: "A") && !t.take(.goOn, from: "B"), "tv: nobody who's here is put out")
    // whole games, from what each phone sees, with players dropping off, leaving and playing again
    for n in 0..<12 {
        var r = Seeded(s: 5000 + UInt64(n))
        let ids = Array(["A", "B", "C", "D", "E", "F"].prefix(2 + n % 5))
        var t = seated(ids)
        check(t.take(.start, from: "A"), "tv \(n): starts")
        var turns = 0
        while t.playing, turns < 400 {
            turns += 1
            let id = ids[t.game!.turn], other = ids[(t.game!.turn + 1) % ids.count]
            guard let g = t.view(for: id)?.game, let move = FlutterbyBot.choose(in: g, level: .easy, using: &r) else { check(false, "tv \(n): has a move"); break }
            let step: FlutterbyOnlineMatch.Step = switch move { case .play(let p): .play(p); case .swap(let s): .swap(s) }
            check(!t.take(.turn(step, at: g.history.count), from: other), "tv \(n): not out of turn")
            if turns == 9, ids.count > 2 {
                t.lost(id)
                check(t.take(.goOn, from: ids[t.host!]) && t.game!.isOut(ids.firstIndex(of: id)!), "tv \(n): goes on without a lost player")
            } else if turns == 14, ids.count > 3 {
                check(t.take(.leave, from: id), "tv \(n): leaves")
            } else {
                check(t.take(.turn(step, at: g.history.count), from: id), "tv \(n): a legal turn")
                check(!t.take(.turn(step, at: g.history.count), from: id), "tv \(n): a turn sent twice counts once")
            }
            check(t.game!.table.count + t.game!.bag.count + t.game!.hands.joined().count == 108, "tv \(n): no tile lost")
            check((try? JSONDecoder().decode(Table.self, from: JSONEncoder().encode(t))) == t, "tv \(n): saves")
        }
        check(t.game!.isOver, "tv \(n): ends")
        if n % 2 == 0 {
            check(t.take(.start, from: ids[t.host!]) && t.playing && t.game!.players == t.seats.count, "tv \(n): plays again")
        } else if t.seats.count < Table.most {
            check(t.join(id: "New", name: "", code: 4321, version: Table.version) == nil && t.game == nil && t.view(for: "New")!.seat == t.seats.count - 1, "tv \(n): someone new after the game waits with the rest")
        }
    }
    print("12 games on the TV")
}

if failures > 0 { print("\(failures) FAILED"); exit(1) }
