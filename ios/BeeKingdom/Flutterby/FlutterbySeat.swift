import SwiftUI
import Network

/// This phone's seat at a game on the Apple TV: finds the TV showing the code, joins, and gets its
/// seat back by itself if the connection drops (the phone was locked, say).
@MainActor @Observable
final class FlutterbySeat {
    /// Kept while the app runs, so going to another game and back doesn't lose the seat.
    static let shared = FlutterbySeat()

    /// The table as this phone may see it, once it has joined.
    private(set) var view: FlutterbyTVTable.View?
    private(set) var connected = false
    /// The code it's joining or has joined with.
    private(set) var code: Int?
    private(set) var problem: String?
    /// Told when the table changes, and with nil when this phone is no longer at it.
    var onChange: ((FlutterbyTVTable.View?) -> Void)?

    private var name = ""
    private var browser: NWBrowser?
    private var wire: FlutterbyWire?
    private var tries = 0

    private let id: String = {
        if let known: String = TGStore.get("flutterby-seat") { return known }
        let new = UUID().uuidString
        TGStore.set("flutterby-seat", new)
        return new
    }()

    var isHost: Bool { view.map { $0.host == $0.seat } ?? false }
    /// Two or more are at the table, so the host can start.
    var enoughToStart: Bool { (view?.here.filter { $0 }.count ?? 0) >= 2 }

    func join(code: Int, name: String) {
        hangUp()
        self.code = code
        self.name = name
        view = nil
        problem = nil
        look()
    }

    func send(_ ask: FlutterbyTVTable.Ask) { wire?.send(ask) }

    /// Gives up the seat, or stops looking.
    func leave() {
        let old = wire
        wire = nil
        old?.onEnd = nil
        old?.send(FlutterbyTVTable.Ask.leave) { old?.close() }
        hangUp()
        code = nil
        view = nil
        problem = nil
    }

    /// Back from the background, where the line may have died without a word: join again.
    func wake() { if code != nil { hangUp(); look() } }

    private func hangUp() {
        tries += 1
        browser?.cancel()
        browser = nil
        wire?.close()
        wire = nil
        connected = false
    }

    private func look() {
        guard let code else { return }
        tries += 1
        let this = tries
        if let port = FlutterbyNet.testPort { connect(.hostPort(host: "127.0.0.1", port: port)); return }
        let b = NWBrowser(for: .bonjour(type: FlutterbyNet.service, domain: nil), using: FlutterbyNet.parameters)
        browser = b
        b.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.tries == this else { return }
                switch state {
                case .waiting(let error), .failed(let error):
                    // -65570 is Bonjour's "not allowed"
                    if case .dns(let code) = error, code == -65570 {
                        self.problem = "Allow Local Network for TarGames in Settings, so it can find the TV."
                    } else {
                        self.problem = "Can't look for the TV. Is Wi-Fi on?"
                    }
                case .ready: self.problem = nil
                default: break
                }
            }
        }
        b.browseResultsChangedHandler = { [weak self] found, _ in
            MainActor.assumeIsolated {
                guard let self, self.tries == this, self.wire == nil else { return }
                // (Bonjour adds " (2)" to a name that's still around from before)
                let tv = found.map(\.endpoint).first {
                    if case .service(let name, _, _, _) = $0 { name.hasPrefix(FlutterbyNet.name(code: code)) } else { false }
                }
                if let tv { self.connect(tv) }
            }
        }
        b.start(queue: .main)
        Task {
            try? await Task.sleep(for: .seconds(7))
            if tries == this, wire == nil, problem == nil { problem = "No TV shows that code. Is it on the same Wi-Fi?" }
        }
    }

    private func connect(_ tv: NWEndpoint) {
        guard let code else { return }
        let w = FlutterbyWire(NWConnection(to: tv, using: FlutterbyNet.parameters))
        wire = w
        w.onReady = { [weak self, weak w] in
            guard let self else { return }
            w?.send(FlutterbyTVTable.Ask.join(id: self.id, name: self.name, code: code, version: FlutterbyTVTable.version))
        }
        w.onMessage = { [weak self] in self?.got($0) }
        w.onEnd = { [weak self] in
            guard let self else { return }
            if !self.connected { self.problem = "Can't reach the TV. Trying again…" }
            self.hangUp()
            let this = self.tries
            Task {
                try? await Task.sleep(for: .seconds(1))
                if self.tries == this { self.look() }
            }
        }
        w.open()
    }

    private func got(_ data: Data) {
        guard let answer = try? JSONDecoder().decode(FlutterbyTVTable.Answer.self, from: data) else { return }
        switch answer {
        case .table(let v):
            browser?.cancel()
            browser = nil
            connected = true
            problem = nil
            view = v
            onChange?(v)
        case .no(let why):
            hangUp()
            code = nil
            view = nil
            problem = why
            onChange?(nil)
        }
    }
}
