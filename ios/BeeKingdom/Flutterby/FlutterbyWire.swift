import Foundation
import Network

// The line between a phone and the Apple TV, over the home network. The TV announces itself by Bonjour under the code on its screen; a phone
// looks for that name. Messages are JSON, each after its length.

enum FlutterbyNet {
    static let service = "_targames._tcp"
    #if DEBUG
    /// -flutterby-tv-port <n>: the TV listens there, and phones on the same Mac's simulators go
    /// straight to it, for testing without Bonjour.
    static let testPort: NWEndpoint.Port? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-flutterby-tv-port"), i + 1 < args.count, let n = UInt16(args[i + 1]) else { return nil }
        return NWEndpoint.Port(rawValue: n)
    }()
    #else
    static let testPort: NWEndpoint.Port? = nil
    #endif

    static func name(code: Int) -> String { "Flutterby-\(code)" }

    static var parameters: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        // notice within about ten seconds when the other end has gone without a word
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 4
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        tcp.connectionTimeout = 6
        let p = NWParameters(tls: nil, tcp: tcp)
        // not peer-to-peer: looking for devices off the Wi-Fi makes the radio keep leaving it, and the
        // tile on the TV then moves in jerks
        p.serviceClass = .responsiveData
        return p
    }
}

@MainActor
final class FlutterbyWire {
    private let connection: NWConnection
    var onReady: (() -> Void)?
    var onMessage: ((Data) -> Void)?
    /// Called once, when the line is gone for any reason but `close`.
    var onEnd: (() -> Void)?
    private var ended = false

    init(_ connection: NWConnection) { self.connection = connection }

    func open() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.onReady?(); self?.listen()
                case .failed, .cancelled: self?.end()
                // no way there just now: give up on this line, and whoever owns it tries again
                case .waiting: self?.end()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func close() {
        ended = true
        connection.stateUpdateHandler = nil
        connection.cancel()
    }

    private func end() {
        guard !ended else { return }
        close()
        onEnd?()
    }

    func send<T: Encodable>(_ message: T, then done: (@MainActor @Sendable () -> Void)? = nil) {
        guard !ended, let body = try? JSONEncoder().encode(message) else { return }
        var size = UInt32(body.count).bigEndian
        connection.send(content: Data(bytes: &size, count: 4) + body, completion: .contentProcessed { _ in
            MainActor.assumeIsolated { done?() }
        })
    }

    private func listen() {
        read(4) { [weak self] head in
            let size = head.reduce(0) { $0 << 8 | Int($1) }
            // far more than any game needs: whoever this is, it isn't a phone with TarGames
            guard size > 0, size < 1_000_000 else { self?.end(); return }
            self?.read(size) { body in
                self?.onMessage?(body)
                self?.listen()
            }
        }
    }

    private func read(_ count: Int, _ then: @escaping @MainActor (Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, !self.ended else { return }
                if let data, data.count == count { then(data) } else { self.end() }
            }
        }
    }
}
