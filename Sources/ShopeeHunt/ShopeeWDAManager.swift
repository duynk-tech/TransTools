import AppKit
import Darwin
import Foundation

// MARK: - Connected iPhone Descriptor

struct PairediPhoneDevice: Identifiable, Equatable, Hashable {
    var id: String { udid }
    let udid: String
    let name: String
    let model: String
    let state: String
}

// MARK: - Native USBMuxd Port Forwarder (127.0.0.1:8100 -> iPhone:8100 over USB, zero iproxy needed)

final class NativeUSBMuxForwarder: @unchecked Sendable {
    private var listenFD: Int32 = -1
    private var running = false
    private let queue = DispatchQueue(label: "sanshopee.usbmux.forwarder", attributes: .concurrent)

    func start(localPort: UInt16 = 8100, devicePort: UInt16 = 8100) {
        stop()
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = localPort.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindOK = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
        guard bindOK, listen(fd, 16) == 0 else {
            Darwin.close(fd)
            return
        }

        listenFD = fd
        running = true
        queue.async { [weak self] in
            self?.acceptLoop(devicePort: devicePort)
        }
    }

    func stop() {
        running = false
        if listenFD >= 0 {
            Darwin.close(listenFD)
            listenFD = -1
        }
    }

    private func acceptLoop(devicePort: UInt16) {
        while running && listenFD >= 0 {
            var clientAddr = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(listenFD, $0, &len)
                }
            }
            if clientFD < 0 { continue }
            queue.async { [weak self] in
                self?.bridge(clientFD: clientFD, devicePort: devicePort)
            }
        }
    }

    private func bridge(clientFD: Int32, devicePort: UInt16) {
        guard let deviceID = Self.firstUSBDeviceID(),
              let remoteFD = Self.connectDevicePort(deviceID: deviceID, port: devicePort) else {
            Darwin.close(clientFD)
            return
        }

        let group = DispatchGroup()
        group.enter()
        queue.async {
            Self.pipe(from: clientFD, to: remoteFD)
            Darwin.shutdown(remoteFD, SHUT_WR)
            group.leave()
        }
        group.enter()
        queue.async {
            Self.pipe(from: remoteFD, to: clientFD)
            Darwin.shutdown(clientFD, SHUT_WR)
            group.leave()
        }
        group.wait()
        Darwin.close(clientFD)
        Darwin.close(remoteFD)
    }

    private static func pipe(from src: Int32, to dst: Int32) {
        var buf = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = Darwin.read(src, &buf, buf.count)
            if n <= 0 { break }
            var sent = 0
            while sent < n {
                let w = buf.withUnsafeBytes { ptr in
                    Darwin.write(dst, ptr.baseAddress!.advanced(by: sent), n - sent)
                }
                if w <= 0 { return }
                sent += w
            }
        }
    }

    private static func openMuxSocket() -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = "/var/run/usbmuxd"
        _ = path.withCString { cstr in
            withUnsafeMutableBytes(of: &addr.sun_path) { raw in
                strncpy(raw.baseAddress!.assumingMemoryBound(to: CChar.self), cstr, raw.count - 1)
            }
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
        if !ok { Darwin.close(fd); return nil }
        return fd
    }

    private static func sendPlist(_ dict: [String: Any], fd: Int32, tag: UInt32) -> [String: Any]? {
        guard let body = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) else { return nil }
        let totalLen = UInt32(16 + body.count)
        var header = Data(capacity: 16)
        var leLen = totalLen.littleEndian
        var leVer = UInt32(1).littleEndian
        var leMsg = UInt32(8).littleEndian // plist message
        var leTag = tag.littleEndian
        header.append(Data(bytes: &leLen, count: 4))
        header.append(Data(bytes: &leVer, count: 4))
        header.append(Data(bytes: &leMsg, count: 4))
        header.append(Data(bytes: &leTag, count: 4))
        let packet = header + body
        let written = packet.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, packet.count) }
        guard written == packet.count else { return nil }

        var respHeader = [UInt8](repeating: 0, count: 16)
        guard readExact(fd: fd, into: &respHeader, count: 16) else { return nil }
        let respLen = respHeader.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self).littleEndian }
        let payloadLen = Int(respLen) - 16
        guard payloadLen > 0, payloadLen < 1_000_000 else { return nil }
        var payload = [UInt8](repeating: 0, count: payloadLen)
        guard readExact(fd: fd, into: &payload, count: payloadLen) else { return nil }
        return try? PropertyListSerialization.propertyList(from: Data(payload), format: nil) as? [String: Any]
    }

    private static func readExact(fd: Int32, into buffer: inout [UInt8], count: Int) -> Bool {
        var offset = 0
        while offset < count {
            let n = buffer.withUnsafeMutableBytes { ptr in
                Darwin.read(fd, ptr.baseAddress!.advanced(by: offset), count - offset)
            }
            if n <= 0 { return false }
            offset += n
        }
        return true
    }

    static func firstUSBDeviceID() -> Int? {
        guard let fd = openMuxSocket() else { return nil }
        defer { Darwin.close(fd) }
        let req: [String: Any] = ["MessageType": "ListDevices", "ProgName": "SanShopee", "ClientVersionString": "2.0"]
        guard let resp = sendPlist(req, fd: fd, tag: 1),
              let list = resp["DeviceList"] as? [[String: Any]] else { return nil }
        for item in list {
            if let props = item["Properties"] as? [String: Any],
               (props["ConnectionType"] as? String) == "USB",
               let devID = item["DeviceID"] as? Int {
                return devID
            }
        }
        return list.first?["DeviceID"] as? Int
    }

    /// True only for a cable-connected device (usbmuxd also lists network-paired devices).
    static func hasWiredDevice() -> Bool {
        guard let fd = openMuxSocket() else { return false }
        defer { Darwin.close(fd) }
        let req: [String: Any] = ["MessageType": "ListDevices", "ProgName": "SanShopee", "ClientVersionString": "2.0"]
        guard let resp = sendPlist(req, fd: fd, tag: 3),
              let list = resp["DeviceList"] as? [[String: Any]] else { return false }
        return list.contains { (($0["Properties"] as? [String: Any])?["ConnectionType"] as? String) == "USB" }
    }

    static func connectDevicePort(deviceID: Int, port: UInt16) -> Int32? {
        guard let fd = openMuxSocket() else { return nil }
        let swappedPort = Int(port.bigEndian)
        let req: [String: Any] = [
            "MessageType": "Connect",
            "DeviceID": deviceID,
            "PortNumber": swappedPort,
            "ProgName": "SanShopee",
            "ClientVersionString": "2.0"
        ]
        guard let resp = sendPlist(req, fd: fd, tag: 2),
              (resp["MessageType"] as? String) == "Result",
              (resp["Number"] as? Int) == 0 else {
            Darwin.close(fd)
            return nil
        }
        return fd
    }
}

// MARK: - 1-Click WebDriverAgent Manager

@MainActor
final class ShopeeWDAManager: ObservableObject {
    static let shared = ShopeeWDAManager()

    enum WDAState: String {
        case stopped = "Chưa chạy"
        case starting = "Đang khởi động WDA lên iPhone..."
        case running = "WDA đang chạy & sẵn sàng"
        case failed = "Lỗi khởi động WDA"
    }

    @Published var state: WDAState = .stopped
    @Published var devices: [PairediPhoneDevice] = []
    @Published var selectedUDID: String = UserDefaults.standard.string(forKey: "SanShopee_WDA_UDID") ?? "00008110-00123CC0217A201E" {
        didSet { UserDefaults.standard.set(selectedUDID, forKey: "SanShopee_WDA_UDID") }
    }
    @Published var developmentTeam: String = UserDefaults.standard.string(forKey: "SanShopee_WDA_Team") ?? "WEL42X2SV7" {
        didSet { UserDefaults.standard.set(developmentTeam, forKey: "SanShopee_WDA_Team") }
    }
    @Published var wdaProjectPath: String = UserDefaults.standard.string(forKey: "SanShopee_WDA_Path")
        ?? "/Users/duynguyen/.appium/node_modules/appium-xcuitest-driver/node_modules/appium-webdriveragent/WebDriverAgent.xcodeproj" {
        didSet { UserDefaults.standard.set(wdaProjectPath, forKey: "SanShopee_WDA_Path") }
    }
    @Published var activeEndpointURL: String = "http://127.0.0.1:8100"
    /// Start WebDriverAgent automatically before a scheduled hunt when it is not reachable.
    @Published var autoStartWDA: Bool = UserDefaults.standard.object(forKey: "SanShopee_WDA_AutoStart") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoStartWDA, forKey: "SanShopee_WDA_AutoStart") }
    }
    /// Keeps the iPhone screen on while WDA runs: a status-bar tap every 20 s (paused during hunts).
    @Published var keepScreenAwake: Bool = UserDefaults.standard.object(forKey: "SanShopee_WDA_KeepAwake") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: "SanShopee_WDA_KeepAwake")
            restartKeepAwakeLoop()
        }
    }
    private var keepAwakeTask: Task<Void, Never>?

    private func restartKeepAwakeLoop() {
        keepAwakeTask?.cancel()
        guard keepScreenAwake else { return }
        keepAwakeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, self.keepScreenAwake, self.state == .running else { continue }
                let store = ShopeeMacStore.shared
                if store.runningTaskID != nil || store.voucherHuntRunning { continue } // hunts tap on their own
                await ShopeeRemoteiPhoneDriver.shared.keepAwakeTick()
            }
        }
    }

    /// Last Wi-Fi IPv4 reported by the iPhone app (LAN link) or by WDA's ServerURLHere log line.
    @Published var lastKnowniPhoneIP: String = UserDefaults.standard.string(forKey: "SanShopee_iPhone_IP") ?? "" {
        didSet { UserDefaults.standard.set(lastKnowniPhoneIP, forKey: "SanShopee_iPhone_IP") }
    }
    @Published var statusDetail: String = "Bấm 'Khởi động WDA' để kết nối iPhone 14 Plus"
    @Published var recentLogs: [String] = []
    @Published var previewImage: NSImage?

    private var xcodebuildProcess: Process?
    private let forwarder = NativeUSBMuxForwarder()
    private let mjpegForwarder = NativeUSBMuxForwarder()
    private var usbAvailable = false

    /// Reused across runs so xcodebuild only rebuilds WDA incrementally (much faster auto-start).
    private var derivedDataPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SanShopee/WDADerivedData", isDirectory: true).path
    }

    var wifiEndpointURL: String? {
        let ip = lastKnowniPhoneIP.trimmingCharacters(in: .whitespacesAndNewlines)
        return ip.isEmpty ? nil : "http://\(ip):8100"
    }

    /// Called when the iPhone app connects over Wi-Fi and reports its address.
    func noteiPhoneWiFiAddress(_ ip: String?) {
        guard let ip, !ip.isEmpty, ip != lastKnowniPhoneIP else { return }
        lastKnowniPhoneIP = ip
    }

    /// Starts WDA unless it is already starting/running.
    func ensureRunning() {
        if state == .starting || state == .running { return }
        startWDA()
    }
    private var healthTask: Task<Void, Never>?

    private init() {
        Task { await refreshDevices() }
        restartKeepAwakeLoop()
    }

    var isProjectInstalled: Bool {
        FileManager.default.fileExists(atPath: wdaProjectPath)
    }

    // MARK: - Device Discovery

    func refreshDevices() async {
        let output = await runCommandCapture("/usr/bin/xcrun", args: ["devicectl", "list", "devices"])
        var found: [PairediPhoneDevice] = []
        for line in output.components(separatedBy: .newlines) {
            guard line.contains("iPhone"), line.contains("(UDID)") || line.contains("-") else { continue }
            let regex = try? NSRegularExpression(pattern: #"([0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})"#)
            let ns = line as NSString
            if let m = regex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let udid = ns.substring(with: m.range(at: 1))
                let parts = line.components(separatedBy: "   ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                let name = parts.first ?? "iPhone"
                let model = parts.first(where: { $0.contains("iPhone") }) ?? "iPhone"
                let devState = line.contains("available") ? "Sẵn sàng" : "Chưa kết nối"
                found.append(PairediPhoneDevice(udid: udid, name: name, model: model, state: devState))
            }
        }
        devices = found
        if let first = found.first, selectedUDID.isEmpty {
            selectedUDID = first.udid
        }
    }

    // MARK: - 1-Click Start / Stop WDA

    func startWDA() {
        guard isProjectInstalled else {
            state = .failed
            statusDetail = "Không tìm thấy WebDriverAgent.xcodeproj tại \(wdaProjectPath)"
            return
        }
        stopWDA()
        state = .starting
        recentLogs = []
        statusDetail = "Đang khởi chạy WebDriverAgent lên iPhone (\(selectedUDID))..."
        usbAvailable = NativeUSBMuxForwarder.hasWiredDevice()
        if usbAvailable {
            forwarder.start(localPort: 8100, devicePort: 8100)
            mjpegForwarder.start(localPort: 9100, devicePort: 9100)
            activeEndpointURL = "http://127.0.0.1:8100"
        } else if let wifi = wifiEndpointURL {
            // Wireless: the iPhone must be paired with Xcode "Connect via network" and on the same Wi-Fi.
            activeEndpointURL = wifi
            statusDetail = "Không thấy cáp USB — đang khởi chạy WDA qua Wi-Fi (\(wifi))..."
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcodebuild")
        proc.arguments = [
            "-project", wdaProjectPath,
            "-scheme", "WebDriverAgentRunner",
            "-destination", "id=\(selectedUDID)",
            "-derivedDataPath", derivedDataPath,
            "-allowProvisioningUpdates",
            "DEVELOPMENT_TEAM=\(developmentTeam)",
            "CODE_SIGN_STYLE=Automatic",
            "PRODUCT_BUNDLE_IDENTIFIER=com.duynk.WebDriverAgentRunner",
            "USE_PORT=8100",
            "test"
        ]

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = chunk.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for line in lines {
                    self.appendLog(line)
                    if let rangeStart = line.range(of: "ServerURLHere->"),
                       let rangeEnd = line.range(of: "<-ServerURLHere") {
                        let detected = String(line[rangeStart.upperBound..<rangeEnd.lowerBound])
                        if !detected.isEmpty {
                            if let host = URL(string: detected)?.host, host != "127.0.0.1", host != "localhost" {
                                self.lastKnowniPhoneIP = host
                            }
                            // Prefer USB localhost tunnel if USB connected, otherwise detected Wi-Fi URL
                            if self.usbAvailable {
                                self.activeEndpointURL = "http://127.0.0.1:8100"
                            } else {
                                self.activeEndpointURL = detected
                            }
                            ShopeeRemoteiPhoneDriver.shared.wdaBaseURL = self.activeEndpointURL
                            ShopeeRemoteiPhoneDriver.shared.transport = .webDriverAgent
                        }
                    }
                    if line.contains("TEST FAILED") || line.contains("Testing failed:") {
                        self.state = .failed
                        self.statusDetail = "xcodebuild báo lỗi — xem log chi tiết bên dưới (kiểm tra mở khóa iPhone & tin cậy chứng chỉ)."
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] p in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.state != .stopped {
                    self.state = p.terminationStatus == 0 ? .stopped : .failed
                    if p.terminationStatus != 0 {
                        self.statusDetail = "WDA đã thoát (mã \(p.terminationStatus)). Hãy mở khóa màn hình iPhone và thử lại."
                    }
                }
            }
        }

        do {
            try proc.run()
            xcodebuildProcess = proc
            startHealthPoller()
        } catch {
            state = .failed
            statusDetail = "Không khởi chạy được xcodebuild: \(error.localizedDescription)"
        }
    }

    func stopWDA() {
        healthTask?.cancel()
        healthTask = nil
        if let proc = xcodebuildProcess, proc.isRunning {
            proc.terminate()
        }
        xcodebuildProcess = nil
        forwarder.stop()
        mjpegForwarder.stop()
        state = .stopped
        statusDetail = "WDA đã dừng."
        ShopeeRemoteiPhoneDriver.shared.isConnected = false
    }

    private func startHealthPoller() {
        healthTask?.cancel()
        healthTask = Task { [weak self] in
            for _ in 0..<90 {
                guard !Task.isCancelled, let self else { return }
                if await self.pingStatus() {
                    self.state = .running
                    self.statusDetail = "WDA đã kết nối thành công (\(self.activeEndpointURL)) — sẵn sàng săn App Shopee!"
                    ShopeeRemoteiPhoneDriver.shared.wdaBaseURL = self.activeEndpointURL
                    ShopeeRemoteiPhoneDriver.shared.transport = .webDriverAgent
                    ShopeeRemoteiPhoneDriver.shared.isConnected = true
                    ShopeeRemoteiPhoneDriver.shared.connectionStatus = "WDA sẵn sàng (\(self.activeEndpointURL))"
                    await self.refreshPreviewSnapshot()
                    return
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    /// False when CoreDevice lists the iPhone as "unavailable" (cable unplugged, asleep, not trusted).
    func isDeviceReachable() async -> Bool {
        let out = await runCommandCapture("/usr/bin/xcrun", args: ["devicectl", "list", "devices"])
        guard let line = out.components(separatedBy: .newlines).first(where: { $0.contains(selectedUDID) }) else { return false }
        return !line.contains("unavailable")
    }

    /// True when the iPhone currently requires the passcode (WDA cannot start or act while locked).
    func isDeviceLocked() async -> Bool {
        let out = await runCommandCapture("/usr/bin/xcrun", args: ["devicectl", "device", "info", "lockState", "--device", selectedUDID])
        return out.contains("passcodeRequired: true")
    }

    func pingStatus() async -> Bool {
        var candidates = [activeEndpointURL, "http://127.0.0.1:8100"]
        if let wifi = wifiEndpointURL { candidates.append(wifi) }
        var seen = Set<String>()
        for base in candidates where seen.insert(base).inserted {
            guard let url = URL(string: "\(base)/status") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 1.8
            if let (_, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                activeEndpointURL = base
                if base.contains("127.0.0.1"), !usbAvailable, NativeUSBMuxForwarder.hasWiredDevice() {
                    // WDA was started outside this app: make sure the MJPEG port is tunnelled too.
                    usbAvailable = true
                    mjpegForwarder.start(localPort: 9100, devicePort: 9100)
                }
                return true
            }
        }
        return false
    }

    func refreshPreviewSnapshot() async {
        guard let url = URL(string: "\(activeEndpointURL)/screenshot"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let b64 = obj["value"] as? String,
              let imgData = Data(base64Encoded: b64),
              let img = NSImage(data: imgData) else { return }
        previewImage = img
    }

    private func appendLog(_ line: String) {
        recentLogs.append(line)
        if recentLogs.count > 80 {
            recentLogs.removeFirst(recentLogs.count - 80)
        }
    }

    private func runCommandCapture(_ path: String, args: [String]) async -> String {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                try? p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: String(data: data, encoding: .utf8) ?? "")
            }
        }
    }
}
