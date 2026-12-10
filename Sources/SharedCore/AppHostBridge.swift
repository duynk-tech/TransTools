import AppKit
import Foundation

/// Lightweight host bridge allowing SharedCore and MacTools views/services
/// to interact with whichever app (`TransTools` or `MacTools`) is hosting them,
/// without coupling to `MeetingModel` or `AppDelegate`.
public enum AppHostBridge {
    @MainActor
    public static var mainWindowProvider: (() -> NSWindow?)?

    @MainActor
    public static var mainWindow: NSWindow? {
        mainWindowProvider?()
    }

    @MainActor
    public static var isEcoModeProvider: (() -> Bool)?

    @MainActor
    public static var isEcoModeEnabled: Bool {
        isEcoModeProvider?() ?? false
    }

    @MainActor
    public static var suppressReopenHandler: ((TimeInterval) -> Void)?

    @MainActor
    public static func suppressReopen(for seconds: TimeInterval) {
        suppressReopenHandler?(seconds)
    }

    @MainActor
    public static var notifyHandler: ((String, Bool) -> Void)?

    @MainActor
    public static func notify(_ message: String, isError: Bool = false) {
        notifyHandler?(message, isError)
    }

    @MainActor
    public static var closeMenuBarPanelHandler: (() -> Void)?
    @MainActor
    public static var suspendFinderToolbarHandler: (() -> Void)?
    @MainActor
    public static var resumeFinderToolbarHandler: (() -> Void)?
    @MainActor
    public static var syncFinderToolbarHandler: (() -> Void)?

    public static var appVersionDisplay: String {
        if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty {
            return "v\(version)"
        }
        return "v1.4.8"
    }
}

/// Shared media/subtitle timestamp formatter (`MM:SS` or `H:MM:SS`).
public enum TimestampFormatter {
    public static func format(_ time: TimeInterval) -> String {
        let total = max(0, Int(time.rounded(.down)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

public enum AppDataGuard {
    public static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil
}

public extension JSONEncoder {
    static var notes: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

public extension JSONDecoder {
    static var notes: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
