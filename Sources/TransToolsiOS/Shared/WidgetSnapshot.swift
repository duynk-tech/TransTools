import Foundation
import Security

/// The Mac app's idle activities, as far as the shared critter drawings
/// (`Sources/TransTools/CritterMascots.swift`, compiled into the app and the widget) use them.
enum MascotIdleActivity: String, CaseIterable, Identifiable {
    case writing, thinking, auto, fishing, sleeping, strolling
    case catchingButterfly = "butterfly", pickingFlowers = "flowers", listeningMusic = "music", sippingTea = "tea"
    var id: String { rawValue }
}

/// What the Home/Lock Screen widget shows: the chosen mascot and the newest translated line.
struct WidgetSnapshot: Codable, Equatable {
    /// `MascotSpecies` raw value.
    var mascot: String
    var caption: String
    var text: String
    var original: String
    var listening: Bool
    var date: Date

    static let empty = WidgetSnapshot(mascot: "sprite", caption: "Trans Tools",
                                      text: "Chạm để bắt đầu dịch hội thoại", original: "",
                                      listening: false, date: .distantPast)
}

/// Passes the snapshot from the app to the widget. App Groups need a paid developer
/// account, so it goes through a keychain item in a shared access group instead
/// (`keychain-access-groups` in TransToolsiOS.entitlements, allowed for every team).
enum WidgetSnapshotStore {
    private static let service = "com.duynk.transtools.widget"
    private static let account = "snapshot"

    /// "<team prefix>com.duynk.transtools.shared"; the prefix comes from Info.plist.
    private static var accessGroup: String? {
        guard let prefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String,
              !prefix.isEmpty, !prefix.contains("$") else { return nil }
        return prefix + "com.duynk.transtools.shared"
    }

    private static func query() -> [CFString: Any] {
        var query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ]
        if let accessGroup { query[kSecAttrAccessGroup] = accessGroup }
        return query
    }

    static func load() -> WidgetSnapshot? {
        var query = query()
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    @discardableResult
    static func save(_ snapshot: WidgetSnapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        let update: [CFString: Any] = [kSecValueData: data,
                                       kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]
        let status = SecItemUpdate(query() as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var add = query()
            add.merge(update) { $1 }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}
