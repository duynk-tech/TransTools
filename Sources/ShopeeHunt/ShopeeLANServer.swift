import Combine
import Foundation
import Network
import ShopeeCore

// MARK: - Wi-Fi control server (Bonjour `_sanshopee._tcp`)

/// Lets the iPhone app control this Mac runner over the local Wi-Fi:
/// - discovered automatically through Bonjour (no IP typing);
/// - authenticated with a 6-digit pairing code via HMAC challenge (the code never crosses the network);
/// - iPhone → Mac: add/edit/delete tasks & vouchers, run / dry-run / stop;
/// - Mac → iPhone: full live state (tasks, audit log, live status, WDA readiness) on every change.
/// The iPhone also reports its Wi-Fi IP so WDA can be reached wirelessly at `http://<ip>:8100`.
@MainActor
final class ShopeeLANServer: ObservableObject {
    static let shared = ShopeeLANServer()

    @Published var enabled: Bool = UserDefaults.standard.object(forKey: "SanShopee_LAN_Enabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "SanShopee_LAN_Enabled")
            enabled ? start() : stop()
        }
    }
    @Published private(set) var pairingCode: String
    @Published private(set) var isListening = false
    @Published private(set) var statusText = "Chưa bật"
    @Published private(set) var connectedDevices: [String] = []

    private final class Peer: @unchecked Sendable { // only mutated on the main actor
        let id = UUID()
        let connection: NWConnection
        let nonce = ShopeeLAN.makeNonce()
        var authenticated = false
        var deviceName = "iPhone"
        var buffer = LANFrameCodec.StreamBuffer()

        init(connection: NWConnection) {
            self.connection = connection
        }
    }

    private var listener: NWListener?
    private var peers: [UUID: Peer] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private let queue = DispatchQueue(label: "sanshopee.lan.server")
    private var macName: String { Host.current().localizedName ?? "Mac" }

    private init() {
        if let saved = ShopeeKeychain.string(account: ShopeeLAN.pairingKeychainAccount), saved.count == 6 {
            pairingCode = saved
        } else {
            let fresh = ShopeeLAN.makePairingCode()
            ShopeeKeychain.set(fresh, account: ShopeeLAN.pairingKeychainAccount)
            pairingCode = fresh
        }

        // Push state to iPhones whenever the store, driver or WDA manager changes (coalesced).
        let store = ShopeeMacStore.shared
        Publishers.Merge3(
            store.objectWillChange.map { _ in () },
            ShopeeWDAManager.shared.objectWillChange.map { _ in () },
            ShopeeRemoteiPhoneDriver.shared.objectWillChange.map { _ in () }
        )
        .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
        .sink { [weak self] in self?.broadcastState() }
        .store(in: &cancellables)

        if enabled { start() }
    }

    func regeneratePairingCode() {
        let fresh = ShopeeLAN.makePairingCode()
        ShopeeKeychain.set(fresh, account: ShopeeLAN.pairingKeychainAccount)
        pairingCode = fresh
        // Existing sessions were authenticated with the old code: drop them.
        for peer in peers.values { peer.connection.cancel() }
        peers.removeAll()
        refreshDevices()
    }

    // MARK: Listener

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.includePeerToPeer = true
            if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
                tcp.noDelay = true
                tcp.enableKeepalive = true
                tcp.keepaliveIdle = 10
            }
            let l = try NWListener(using: params)
            l.service = NWListener.Service(name: macName, type: ShopeeLAN.serviceType)
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in self?.handleListenerState(state) }
            }
            l.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.accept(conn) }
            }
            l.start(queue: queue)
            listener = l
            statusText = "Đang khởi động..."
        } catch {
            statusText = "Không mở được cổng Wi-Fi: \(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for peer in peers.values { peer.connection.cancel() }
        peers.removeAll()
        isListening = false
        statusText = "Đã tắt"
        refreshDevices()
    }

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            isListening = true
            statusText = "Đang phát trên Wi-Fi (Bonjour) · cổng \(listener?.port?.rawValue ?? 0)"
        case .failed(let error):
            isListening = false
            statusText = "Lỗi mạng: \(error.localizedDescription) — đang thử lại..."
            listener?.cancel()
            listener = nil
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if self.enabled { self.start() }
            }
        case .cancelled:
            isListening = false
        default:
            break
        }
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        let peer = Peer(connection: connection)
        peers[peer.id] = peer
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    self.send(.challenge(nonce: peer.nonce, macName: self.macName, protocolVersion: ShopeeLAN.protocolVersion), to: peer)
                case .failed, .cancelled:
                    self.peers.removeValue(forKey: peer.id)
                    self.refreshDevices()
                default:
                    break
                }
            }
        }
        connection.start(queue: queue)
        receive(on: peer)
    }

    private func receive(on peer: Peer) {
        peer.connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                if let data, !data.isEmpty {
                    do {
                        for frame in try peer.buffer.append(data) {
                            guard let env = try? LANFrameCodec.decode(LANEnvelope<LANClientMessage>.self, from: frame) else { continue }
                            self.handle(env, from: peer)
                        }
                    } catch {
                        peer.connection.cancel()
                        return
                    }
                }
                if isComplete || error != nil {
                    peer.connection.cancel()
                    return
                }
                self.receive(on: peer)
            }
        }
    }

    private func handle(_ env: LANEnvelope<LANClientMessage>, from peer: Peer) {
        if case let .hello(hello) = env.body {
            let expected = ShopeeLAN.proof(pairingCode: pairingCode, nonce: peer.nonce)
            guard hello.protocolVersion == ShopeeLAN.protocolVersion else {
                send(.rejected(reason: "Phiên bản app không khớp — hãy cập nhật cả Mac và iPhone."), to: peer)
                peer.connection.cancel()
                return
            }
            guard ShopeeLAN.proofsMatch(hello.proof, expected) else {
                send(.rejected(reason: "Sai mã ghép nối. Xem mã 6 số trên Mac (mục Kết nối iPhone qua Wi-Fi)."), to: peer)
                peer.connection.cancel()
                return
            }
            peer.authenticated = true
            peer.deviceName = hello.deviceName
            ShopeeWDAManager.shared.noteiPhoneWiFiAddress(hello.wifiIPv4)
            refreshDevices()
            send(.welcome(macName: macName), to: peer)
            send(.state(makeState()), to: peer)
            return
        }

        guard peer.authenticated else {
            peer.connection.cancel()
            return
        }

        let store = ShopeeMacStore.shared
        var message = "OK"
        var ok = true
        switch env.body {
        case .hello:
            break
        case let .upsertTask(task):
            store.upsertTask(task)
            message = "Đã lưu đơn trên Mac"
        case let .deleteTask(id):
            store.deleteTask(id: id)
            message = "Đã xoá đơn trên Mac"
        case let .upsertVoucher(v):
            store.upsertVoucher(v)
            message = "Đã lưu mã trên Mac"
        case let .deleteVoucher(id):
            store.deleteVoucher(id: id)
            message = "Đã xoá mã trên Mac"
        case let .runNow(taskID, dryRun):
            if store.tasks.contains(where: { $0.id == taskID }) {
                if store.runNow(taskID: taskID, forceDryRun: dryRun) {
                    message = dryRun == true ? "Mac đang chạy thử" : "Mac đang săn"
                } else {
                    ok = false
                    message = "iPhone đang săn mã — dừng săn mã trước"
                }
            } else {
                ok = false
                message = "Mac không có đơn này — hãy đồng bộ lại"
            }
        case .stop:
            store.stopActiveRun()
            message = "Đã dừng trên Mac"
        case .requestState:
            send(.state(makeState()), to: peer)
            return
        case .ping:
            send(.pong, to: peer)
            return
        }
        send(.ack(commandID: env.id, ok: ok, message: message), to: peer)
        broadcastState()
    }

    // MARK: Outgoing

    private func makeState() -> LANMacState {
        let store = ShopeeMacStore.shared
        let wda = ShopeeWDAManager.shared
        let driver = ShopeeRemoteiPhoneDriver.shared
        return LANMacState(
            macName: macName,
            tasks: store.tasks,
            vouchers: store.vouchers,
            auditLogs: Array(store.auditLogs.prefix(60)),
            runningTaskID: store.runningTaskID,
            liveStatus: store.liveStatusMessage,
            wdaReady: wda.state == .running || driver.isConnected,
            wdaEndpoint: driver.wdaBaseURL,
            clockSynced: store.clockSynced,
            clockUncertaintyMs: PrecisionClock.shared.lastUncertaintyMilliseconds,
            autoStartWDA: wda.autoStartWDA
        )
    }

    private func broadcastState() {
        let authed = peers.values.filter(\.authenticated)
        guard !authed.isEmpty else { return }
        let state = makeState()
        for peer in authed { send(.state(state), to: peer) }
    }

    private func send(_ message: LANServerMessage, to peer: Peer) {
        guard let data = try? LANFrameCodec.encode(LANEnvelope(body: message)) else { return }
        peer.connection.send(content: data, completion: .contentProcessed { _ in })
    }

    private func refreshDevices() {
        connectedDevices = peers.values.filter(\.authenticated).map(\.deviceName).sorted()
    }
}
