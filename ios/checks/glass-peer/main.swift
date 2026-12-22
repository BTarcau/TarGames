import Foundation

// The other phones in a Glass Points online test: watches the simulator test link's folder (see
// LocalTransport) and plays every seat that isn't the simulator's: it joins a seat the turn has
// passed to, plays a computer move, and passes the turn on, as the app would.
//
//   ios/glass-online-peer.sh            play until stopped
//   GLASS_PEER_SLOW=5 …                 wait 5 s before each move
//   GLASS_PEER_ALL=1 …                  play the simulator's seats too

struct Slot: Codable {
    var playerID: String?
    var name: String?
    var status: String
    var lastTurn: Date?
}

struct Stored: Codable {
    var id: String
    var data: Data
    var players: [Slot]
    var current: Int?
    var over: Bool
    var code: Int?
    var turnEnds: Date?
    var reminders: [String: Date] = [:]
    var removedBy: [String]? = nil
}

setvbuf(stdout, nil, _IOLBF, 0)
let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/BeeKingdomLocalMatches")
let names = ["Ruby Peer", "Amber Peer", "Sapphire Peer"]
let slow = Double(ProcessInfo.processInfo.environment["GLASS_PEER_SLOW"] ?? "1.5") ?? 1.5
print("Glass peer watching \(folder.path)")

while true {
    let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    for url in files where url.pathExtension == "json" {
        guard let raw = try? Data(contentsOf: url), var s = try? JSONDecoder().decode(Stored.self, from: raw),
              !s.over, GlassOnlineMatch.isGlass(s.data), let seat = s.current else { continue }
        // a seat that's empty (Game Center would find a player for it) or one of ours
        if s.players[seat].playerID == nil {
            let taken = s.players.compactMap(\.playerID).filter { $0.hasPrefix("peer-") }.count
            s.players[seat] = Slot(playerID: "peer-\(seat)", name: names[taken % names.count], status: "joined")
            print("\(s.id.prefix(6)): joined seat \(seat + 1)")
        }
        // GLASS_PEER_ALL=1: plays the simulator's seats too, to watch a game play out to the end
        let all = ProcessInfo.processInfo.environment["GLASS_PEER_ALL"] == "1"
        guard all || s.players[seat].playerID?.hasPrefix("peer-") == true else { continue }
        Thread.sleep(forTimeInterval: slow)
        guard var m = try? GlassOnlineMatch.decoded(s.data) else { continue }
        let left = Set(s.players.indices.filter { s.players[$0].status == "left" })
        m.claimColor(seat: seat, preferred: Int.random(in: 0..<6))
        guard var game = m.catchUp(localSeat: seat, left: left) else { print("bad match"); continue }
        if !game.isOver, game.turn == seat, let move = GlassBot.choose(in: game, level: .easy) {
            game.play(move)
            m.steps.append(.move(move))
            print("\(s.id.prefix(6)): seat \(seat + 1) placed \(GlassPiece.all[move.piece].name)")
        }
        s.data = m.encoded()
        s.players[seat].lastTurn = .now
        if game.isOver {
            s.over = true
            s.current = nil
            for i in s.players.indices where s.players[i].status == "joined" { s.players[i].status = "done" }
            print("\(s.id.prefix(6)): game over")
        } else {
            s.current = game.turn
            s.turnEnds = Date.now.addingTimeInterval(GlassOnlineMatch.turnLimit)
        }
        try? JSONEncoder().encode(s).write(to: url, options: .atomic)
    }
    Thread.sleep(forTimeInterval: 0.5)
}
