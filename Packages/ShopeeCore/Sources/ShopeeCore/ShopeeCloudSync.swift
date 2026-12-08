import Foundation

// MARK: - Cloud Sync Configuration & Payload (Works over Wi-Fi & 4G/5G)

public enum CloudSyncProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case githubGist = "github_gist"
    case customEndpoint = "custom_endpoint"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .githubGist: return "GitHub Private Gist (Miễn phí)"
        case .customEndpoint: return "Custom Server / Railway API"
        }
    }
}

public struct CloudSyncConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var provider: CloudSyncProvider
    /// GitHub Personal Access Token (`gist` scope) OR Bearer token for custom endpoint.
    public var token: String
    /// Existing GitHub Gist ID (leave empty to auto-create a private Gist on first push).
    public var gistID: String
    /// Custom HTTP endpoint supporting GET (fetch JSON) and PUT (save JSON).
    public var customURL: String
    public var autoSyncOnChange: Bool

    public init(
        enabled: Bool = false,
        provider: CloudSyncProvider = .githubGist,
        token: String = "",
        gistID: String = "",
        customURL: String = "",
        autoSyncOnChange: Bool = true
    ) {
        self.enabled = enabled
        self.provider = provider
        self.token = token
        self.gistID = gistID
        self.customURL = customURL
        self.autoSyncOnChange = autoSyncOnChange
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, provider, token, gistID, customURL, autoSyncOnChange
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        provider = try c.decodeIfPresent(CloudSyncProvider.self, forKey: .provider) ?? .githubGist
        // Legacy files stored the token in plain JSON; it is still read once so stores can migrate it to Keychain.
        token = try c.decodeIfPresent(String.self, forKey: .token) ?? ""
        gistID = try c.decodeIfPresent(String.self, forKey: .gistID) ?? ""
        customURL = try c.decodeIfPresent(String.self, forKey: .customURL) ?? ""
        autoSyncOnChange = try c.decodeIfPresent(Bool.self, forKey: .autoSyncOnChange) ?? true
    }

    /// The token is intentionally NOT encoded: it lives in the Keychain (`ShopeeKeychain`).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(provider, forKey: .provider)
        try c.encode(gistID, forKey: .gistID)
        try c.encode(customURL, forKey: .customURL)
        try c.encode(autoSyncOnChange, forKey: .autoSyncOnChange)
    }

    public static let keychainAccount = "cloud-sync-token"

    /// Loads the token from Keychain (migrating a legacy plain-JSON token into Keychain first).
    /// Returns `true` when a legacy token was migrated, so the caller should re-save the JSON file.
    @discardableResult
    public mutating func hydrateTokenFromKeychain() -> Bool {
        if !token.isEmpty {
            ShopeeKeychain.set(token, account: Self.keychainAccount)
            return true
        }
        token = ShopeeKeychain.string(account: Self.keychainAccount) ?? ""
        return false
    }

    public func persistTokenToKeychain() {
        ShopeeKeychain.set(token, account: Self.keychainAccount)
    }

    public var isConfigured: Bool {
        switch provider {
        case .githubGist:
            return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .customEndpoint:
            return URL(string: customURL.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
        }
    }
}

public struct ShopeeSyncPayload: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var updatedAt: Date
    public var sourceDevice: String
    public var tasks: [HuntTaskItem]
    public var vouchers: [VaultVoucher]
    public var auditLogs: [HuntAuditEntry]
    public var deletedTaskIDs: Set<UUID>
    public var deletedVoucherIDs: Set<UUID>

    public init(
        schemaVersion: Int = 1,
        updatedAt: Date = Date(),
        sourceDevice: String = "",
        tasks: [HuntTaskItem] = [],
        vouchers: [VaultVoucher] = [],
        auditLogs: [HuntAuditEntry] = [],
        deletedTaskIDs: Set<UUID> = [],
        deletedVoucherIDs: Set<UUID> = []
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.sourceDevice = sourceDevice
        self.tasks = tasks
        self.vouchers = vouchers
        self.auditLogs = auditLogs
        self.deletedTaskIDs = deletedTaskIDs
        self.deletedVoucherIDs = deletedVoucherIDs
    }

    /// Deterministic per-item merge between local and remote state, honoring tombstones.
    /// Each task/voucher is resolved independently by its own `updatedAt` (last writer wins),
    /// so an edit made on the iPhone is never overwritten by a stale copy on the Mac just because
    /// the Mac happened to sync later. Ties prefer the local copy.
    public static func merge(local: ShopeeSyncPayload, remote: ShopeeSyncPayload) -> ShopeeSyncPayload {
        let deletedTasks = local.deletedTaskIDs.union(remote.deletedTaskIDs)
        let deletedVouchers = local.deletedVoucherIDs.union(remote.deletedVoucherIDs)

        var taskMap: [UUID: HuntTaskItem] = [:]
        for t in remote.tasks where !deletedTasks.contains(t.id) {
            taskMap[t.id] = t
        }
        for t in local.tasks where !deletedTasks.contains(t.id) {
            if let existing = taskMap[t.id], existing.updatedAt > t.updatedAt { continue }
            taskMap[t.id] = t
        }

        var voucherMap: [UUID: VaultVoucher] = [:]
        for v in remote.vouchers where !deletedVouchers.contains(v.id) {
            voucherMap[v.id] = v
        }
        for v in local.vouchers where !deletedVouchers.contains(v.id) {
            if let existing = voucherMap[v.id], existing.updatedAt > v.updatedAt { continue }
            voucherMap[v.id] = v
        }

        var auditMap: [UUID: HuntAuditEntry] = [:]
        for a in remote.auditLogs { auditMap[a.id] = a }
        for a in local.auditLogs { auditMap[a.id] = a }

        let mergedTasks = taskMap.values.sorted { $0.saleTime < $1.saleTime }
        let mergedVouchers = voucherMap.values.sorted { $0.createdAt > $1.createdAt }
        let mergedAudits = Array(auditMap.values.sorted { $0.timestamp > $1.timestamp }.prefix(200))

        return ShopeeSyncPayload(
            schemaVersion: max(local.schemaVersion, remote.schemaVersion),
            updatedAt: max(local.updatedAt, remote.updatedAt),
            sourceDevice: local.sourceDevice,
            tasks: mergedTasks,
            vouchers: mergedVouchers,
            auditLogs: mergedAudits,
            deletedTaskIDs: deletedTasks,
            deletedVoucherIDs: deletedVouchers
        )
    }
}

public enum CloudSyncError: LocalizedError {
    case notConfigured
    case invalidURL
    case httpError(statusCode: Int, body: String)
    case decodingFailed

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "Chưa cấu hình Token hoặc URL Cloud Sync."
        case .invalidURL: return "URL Cloud Sync không hợp lệ."
        case let .httpError(code, body): return "Lỗi đồng bộ HTTP \(code): \(body.prefix(120))"
        case .decodingFailed: return "Không đọc được dữ liệu JSON từ Cloud."
        }
    }
}

public struct CloudSyncResult: Sendable {
    public let mergedPayload: ShopeeSyncPayload
    public let createdGistID: String?
    public let syncedAt: Date
}

// MARK: - Cloud Sync Engine

public final class ShopeeCloudSyncClient: @unchecked Sendable {
    public static let shared = ShopeeCloudSyncClient()
    private static let gistFilename = "san-shopee-sync.json"

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init() {}

    /// Performs a 2-way sync: Pull remote -> Merge with local -> Push merged payload back to cloud.
    public func sync(local: ShopeeSyncPayload, config: CloudSyncConfig, session: URLSession = .shared) async throws -> CloudSyncResult {
        guard config.isConfigured else { throw CloudSyncError.notConfigured }

        switch config.provider {
        case .githubGist:
            return try await syncViaGitHubGist(local: local, config: config, session: session)
        case .customEndpoint:
            return try await syncViaCustomEndpoint(local: local, config: config, session: session)
        }
    }

    // MARK: - GitHub Private Gist Backend

    private func syncViaGitHubGist(local: ShopeeSyncPayload, config: CloudSyncConfig, session: URLSession) async throws -> CloudSyncResult {
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)
        let gistID = config.gistID.trimmingCharacters(in: .whitespacesAndNewlines)

        var merged = local
        if !gistID.isEmpty {
            if let remote = try await fetchGist(gistID: gistID, token: token, session: session) {
                merged = ShopeeSyncPayload.merge(local: local, remote: remote)
            }
            try await updateGist(gistID: gistID, payload: merged, token: token, session: session)
            return CloudSyncResult(mergedPayload: merged, createdGistID: nil, syncedAt: Date())
        } else {
            let newID = try await createPrivateGist(payload: merged, token: token, session: session)
            return CloudSyncResult(mergedPayload: merged, createdGistID: newID, syncedAt: Date())
        }
    }

    private func fetchGist(gistID: String, token: String, session: URLSession) async throws -> ShopeeSyncPayload? {
        guard let url = URL(string: "https://api.github.com/gists/\(gistID)") else { throw CloudSyncError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 12

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudSyncError.decodingFailed }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else {
            throw CloudSyncError.httpError(statusCode: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let files = obj["files"] as? [String: Any],
              let file = files[Self.gistFilename] as? [String: Any],
              let content = file["content"] as? String,
              let contentData = content.data(using: .utf8) else {
            return nil
        }
        return try? decoder.decode(ShopeeSyncPayload.self, from: contentData)
    }

    private func createPrivateGist(payload: ShopeeSyncPayload, token: String, session: URLSession) async throws -> String {
        guard let url = URL(string: "https://api.github.com/gists") else { throw CloudSyncError.invalidURL }
        let jsonStr = String(data: try encoder.encode(payload), encoding: .utf8) ?? "{}"
        let bodyObj: [String: Any] = [
            "description": "Săn Shopee Cloud Sync (Mac ↔ iPhone)",
            "public": false,
            "files": [
                Self.gistFilename: ["content": jsonStr]
            ]
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)
        req.timeoutInterval = 15

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudSyncError.decodingFailed }
        guard (200...299).contains(http.statusCode) else {
            throw CloudSyncError.httpError(statusCode: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = obj["id"] as? String else {
            throw CloudSyncError.decodingFailed
        }
        return id
    }

    private func updateGist(gistID: String, payload: ShopeeSyncPayload, token: String, session: URLSession) async throws {
        guard let url = URL(string: "https://api.github.com/gists/\(gistID)") else { throw CloudSyncError.invalidURL }
        let jsonStr = String(data: try encoder.encode(payload), encoding: .utf8) ?? "{}"
        let bodyObj: [String: Any] = [
            "files": [
                Self.gistFilename: ["content": jsonStr]
            ]
        ]
        var req = URLRequest(url: url)
        req.httpMethod = "PATCH"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: bodyObj)
        req.timeoutInterval = 15

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw CloudSyncError.decodingFailed }
        guard (200...299).contains(http.statusCode) else {
            throw CloudSyncError.httpError(statusCode: http.statusCode, body: String(data: data, encoding: .utf8) ?? "")
        }
    }

    // MARK: - Custom Endpoint Backend (Railway / Cloudflare Worker)

    private func syncViaCustomEndpoint(local: ShopeeSyncPayload, config: CloudSyncConfig, session: URLSession) async throws -> CloudSyncResult {
        guard let url = URL(string: config.customURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CloudSyncError.invalidURL
        }
        let token = config.token.trimmingCharacters(in: .whitespacesAndNewlines)

        var merged = local
        // 1. Pull remote
        var getReq = URLRequest(url: url)
        getReq.httpMethod = "GET"
        if !token.isEmpty { getReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        getReq.timeoutInterval = 12

        if let (data, resp) = try? await session.data(for: getReq),
           let http = resp as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           let remote = try? decoder.decode(ShopeeSyncPayload.self, from: data) {
            merged = ShopeeSyncPayload.merge(local: local, remote: remote)
        }

        // 2. Push merged
        var putReq = URLRequest(url: url)
        putReq.httpMethod = "PUT"
        putReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { putReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        putReq.httpBody = try encoder.encode(merged)
        putReq.timeoutInterval = 15

        let (putData, putResp) = try await session.data(for: putReq)
        guard let http = putResp as? HTTPURLResponse else { throw CloudSyncError.decodingFailed }
        guard (200...299).contains(http.statusCode) else {
            throw CloudSyncError.httpError(statusCode: http.statusCode, body: String(data: putData, encoding: .utf8) ?? "")
        }
        return CloudSyncResult(mergedPayload: merged, createdGistID: nil, syncedAt: Date())
    }
}
