import Darwin
import Foundation
import Network
import ShopeeCore
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Wi-Fi link to the Mac runner

/// Finds the Mac runner through Bonjour, authenticates with the pairing code (HMAC challenge),
/// mirrors its live state and sends control commands. Reconnects automatically with backoff and
/// whenever the app returns to the foreground.
@MainActor
final class ShopeeLANClient: ObservableObject {
    static let shared = ShopeeLANClient()

    enum LinkState: Equatable {
        case off
        case searching
        case connecting(String)
        case connected(String)
        case rejected(String)

        var label: String {
            switch self {
            case .off: return "Chưa bật"
            case .searching: return "Đang tìm Mac trên Wi-Fi..."
            case .connecting(let name): return "Đang kết nối \(name)..."
            case .connected(let name): return "Đã kết nối \(name)"
            case .rejected(let reason): return reason
            }
        }
    }

    @Published private(set) var state: LinkState = .off
    @Published private(set) var macState: LANMacState?
    @Published private(set) var lastAck: String = ""
    @Published var pairingCode: String = ShopeeKeychain.string(account: ShopeeLAN.pairingKeychainAccount) ?? ""

    var isConnected: Bool {
        if case .connected = state { return true }
        return false
    }

    /// Called on the main actor with every state pushed by the Mac.
    var onMacState: ((LANMacState) -> Void)?

    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var buffer = LANFrameCodec.StreamBuffer()
    private var reconnectTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var backoff: Double = 1
    private let queue = DispatchQueue(label: "sanshopee.lan.client")

    private init() {}

    var hasPairingCode: Bool { pairingCode.count == 6 }

    func savePairingCode(_ code: String) {
        let digits = String(code.filter(\.isNumber).prefix(6))
        pairingCode = digits
        ShopeeKeychain.set(digits, account: ShopeeLAN.pairingKeychainAccount)
        restart()
    }

    func forgetPairing() {
        savePairingCode("")
        stop()
    }

    // MARK: Lifecycle

    func start() {
        guard hasPairingCode else {
            state = .off
            return
        }
        guard browser == nil, connection == nil else { return }
        state = .searching
        let params = NWParameters()
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjour(type: ShopeeLAN.serviceType, domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor in self?.handleResults(results) }
        }
        b.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                if case .failed = st { self?.scheduleReconnect() }
            }
        }
        b.start(queue: queue)
        browser = b
    }

    func stop() {
        reconnectTask?.cancel()
        pingTask?.cancel()
        browser?.cancel()
        browser = nil
        connection?.cancel()
        connection = nil
        state = .off
    }

    func restart() {
        stop()
        backoff = 1
        start()
    }

    private func handleResults(_ results: Set<NWBrowser.Result>) {
        guard connection == nil, let first = results.first else { return }
        var name = "Mac"
        if case let .service(serviceName, _, _, _) = first.endpoint { name = serviceName }
        connect(to: first.endpoint, name: name)
    }

    private func connect(to endpoint: NWEndpoint, name: String) {
        state = .connecting(name)
        buffer = LANFrameCodec.StreamBuffer()
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 10
        }
        let conn = NWConnection(to: endpoint, using: params)
        connection = conn
        conn.stateUpdateHandler = { [weak self] st in
            Task { @MainActor in
                guard let self, self.connection === conn else { return }
                switch st {
                case .failed, .cancelled:
                    self.connection = nil
                    if case .rejected = self.state { return }
                    self.state = .searching
                    self.scheduleReconnect()
                default:
                    break
                }
            }
        }
        conn.start(queue: queue)
        receive(on: conn)
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        let delay = backoff
        backoff = min(backoff * 2, 15)
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.browser?.cancel()
            self.browser = nil
            self.connection?.cancel()
            self.connection = nil
            self.start()
        }
    }

    private func receive(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024 * 1024) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self, self.connection === conn else { return }
                if let data, !data.isEmpty {
                    do {
                        for frame in try self.buffer.append(data) {
                            if let env = try? LANFrameCodec.decode(LANEnvelope<LANServerMessage>.self, from: frame) {
                                self.handle(env.body, on: conn)
                            }
                        }
                    } catch {
                        conn.cancel()
                        return
                    }
                }
                if isComplete || error != nil {
                    conn.cancel()
                    return
                }
                self.receive(on: conn)
            }
        }
    }

    private func handle(_ message: LANServerMessage, on conn: NWConnection) {
        switch message {
        case let .challenge(nonce, macName, _):
            state = .connecting(macName)
            let hello = LANHello(
                deviceName: Self.deviceName,
                proof: ShopeeLAN.proof(pairingCode: pairingCode, nonce: nonce),
                wifiIPv4: Self.wifiIPv4Address()
            )
            send(.hello(hello))
        case let .welcome(macName):
            state = .connected(macName)
            backoff = 1
            startPing()
        case let .rejected(reason):
            state = .rejected(reason)
            conn.cancel()
        case let .state(s):
            macState = s
            onMacState?(s)
        case let .ack(_, ok, msg):
            lastAck = ok ? msg : "Mac báo lỗi: \(msg)"
        case .pong:
            break
        }
    }

    private func startPing() {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, self.isConnected else { return }
                self.send(.ping)
            }
        }
    }

    // MARK: Commands

    @discardableResult
    func send(_ message: LANClientMessage) -> Bool {
        guard let conn = connection,
              let data = try? LANFrameCodec.encode(LANEnvelope(body: message)) else { return false }
        conn.send(content: data, completion: .contentProcessed { _ in })
        return true
    }

    // MARK: Device info

    static var deviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return "iPhone"
        #endif
    }

    /// IPv4 address of the Wi-Fi interface (en0), used by the Mac to reach WDA wirelessly.
    static func wifiIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let iface = cur.pointee
            if let addr = iface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET), String(cString: iface.ifa_name) == "en0" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    return String(cString: host)
                }
            }
            ptr = iface.ifa_next
        }
        return nil
    }
}
