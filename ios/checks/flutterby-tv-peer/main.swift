import Foundation
import Network

// Plays at a Flutterby game on the Apple TV (or its simulator) from this Mac: see ios/flutterby-tv-peer.sh.
let args = CommandLine.arguments
guard args.count > 2, let code = Int(args[1]) else { print("usage: flutterby-tv-peer <code> <name> [<name> ...]"); exit(2) }
let seats = args.dropFirst(2).map { (name: $0, code: code) }
let pause = Double(ProcessInfo.processInfo.environment["FLUTTERBY_PEER_SLOW"] ?? "") ?? 1.5
let starts = ProcessInfo.processInfo.environment["FLUTTERBY_PEER_START"].flatMap(Int.init)

@MainActor final class Player {
    let name: String, code: Int
    var wire: FlutterbyWire?
    var answered = -1
    init(_ name: String, code: Int) { self.name = name; self.code = code }

    func join(_ tv: NWEndpoint) {
        let w = FlutterbyWire(NWConnection(to: tv, using: FlutterbyNet.parameters))
        wire = w
        w.onReady = { w.send(FlutterbyTVTable.Ask.join(id: "peer-" + self.name, name: self.name, code: self.code, version: FlutterbyTVTable.version)) }
        w.onEnd = { print("\(self.name): the line ended"); exit(1) }
        w.onMessage = { data in
            guard let a = try? JSONDecoder().decode(FlutterbyTVTable.Answer.self, from: data) else { print("unreadable"); return }
            switch a {
            case .no(let why): print("\(self.name): \(why)"); exit(1)
            case .table(let v): self.look(v)
            }
        }
        w.open()
    }

    func look(_ v: FlutterbyTVTable.View) {
        guard let g = v.game else {
            answered = -1
            if v.host == v.seat, let starts, v.here.filter({ $0 }).count >= starts { wire?.send(FlutterbyTVTable.Ask.start) }
            return
        }
        if g.isOver { print("\(name): over, \(g.scores)"); return }
        let at = g.history.count
        if at < answered { answered = -1 }
        guard g.turn == v.seat, at != answered else { return }
        answered = at
        Task {
            try? await Task.sleep(for: .seconds(pause))
            guard let move = FlutterbyBot.choose(in: g, level: .hard) else { return }
            let step: FlutterbyOnlineMatch.Step = switch move { case .play(let p): .play(p); case .swap(let s): .swap(s) }
            // slide each tile in first, as a finger on a phone would
            if case .play(let placed) = step {
                for (i, p) in placed.enumerated() {
                    for k in 0...20 {
                        let far = 1 - Double(k) / 20
                        self.wire?.send(FlutterbyTVTable.Ask.moving(.init(at: at, tile: p.tile, x: Double(p.cell.x) + 3 * far, y: Double(p.cell.y) + 2 * far, laid: Array(placed.prefix(i)))))
                        try? await Task.sleep(for: .milliseconds(35))
                    }
                    self.wire?.send(FlutterbyTVTable.Ask.moving(.init(at: at, laid: Array(placed.prefix(i + 1)))))
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            self.wire?.send(FlutterbyTVTable.Ask.turn(step, at: at))
        }
    }
}

let players = seats.map { Player($0.name, code: $0.code) }
var found = false
let browser = NWBrowser(for: .bonjour(type: FlutterbyNet.service, domain: nil), using: FlutterbyNet.parameters)
browser.browseResultsChangedHandler = { results, _ in
    MainActor.assumeIsolated {
        guard !found, let tv = results.map(\.endpoint).first(where: { if case .service(let n, _, _, _) = $0 { n.hasPrefix(FlutterbyNet.name(code: code)) } else { false } }) else { return }
        found = true
        print("found \(tv)")
        for (i, p) in players.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.5) { p.join(tv) } }
    }
}
if let port = ProcessInfo.processInfo.environment["FLUTTERBY_PEER_PORT"].flatMap(UInt16.init) {
    // straight to a simulator on this Mac started with -flutterby-tv-port
    for (i, p) in players.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.5) { p.join(.hostPort(host: "127.0.0.1", port: .init(rawValue: port)!)) } }
} else { browser.start(queue: .main) }
setvbuf(stdout, nil, _IOLBF, 0)
dispatchMain()
