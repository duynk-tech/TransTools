import AppKit
import UniformTypeIdentifiers

/// User-selectable default folder preferences for media import.
public enum StudioDefaultFolder: String, CaseIterable, Identifiable {
    case pictures = "pictures"
    case downloads = "downloads"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pictures: return "Thư viện Ảnh (Pictures)"
        case .downloads: return "Thư mục Tải về (Downloads)"
        }
    }

    public var shortTitle: String {
        switch self {
        case .pictures: return "Ảnh (Photos)"
        case .downloads: return "Tải về (Downloads)"
        }
    }

    public var icon: String {
        switch self {
        case .pictures: return "photo.on.rectangle"
        case .downloads: return "arrow.down.circle"
        }
    }

    public var url: URL {
        switch self {
        case .pictures:
            return FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory() + "/Pictures")
        case .downloads:
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")
        }
    }
}

/// Central file dialog helper that guarantees open panels NEVER open into `/private`, `/var`, `/tmp`,
/// or internal cache directories, strictly defaulting to the user's Photos (`~/Pictures`) or Downloads (`~/Downloads`).
public enum StudioFilePicker {
    private static let lastDirectoryKey = "TransTools_StudioLastMediaDirectory"
    private static let defaultFolderKey = "TransTools_StudioDefaultFolderPreference"

    /// User's preferred default folder (Pictures or Downloads)
    public static var preferredDefaultFolder: StudioDefaultFolder {
        get {
            if let raw = UserDefaults.standard.string(forKey: defaultFolderKey),
               let folder = StudioDefaultFolder(rawValue: raw) {
                return folder
            }
            // Auto default: If Downloads directory exists and has files, default to Downloads; otherwise Pictures
            let downloads = StudioDefaultFolder.downloads.url
            if let contents = try? FileManager.default.contentsOfDirectory(atPath: downloads.path), !contents.isEmpty {
                return .downloads
            }
            return .pictures
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: defaultFolderKey)
        }
    }

    /// Resolves the safe starting directory for file dialogs; guarantees it NEVER lands in /private or temp caches.
    public static func safeStartingDirectory(preferred: StudioDefaultFolder? = nil) -> URL {
        if let preferred { return preferred.url }

        // Check if last used directory is valid and NOT private/temp
        if let savedPath = UserDefaults.standard.string(forKey: lastDirectoryKey) {
            let clean = savedPath.replacingOccurrences(of: "file://", with: "")
            if isSafeUserDirectory(clean) {
                return URL(fileURLWithPath: clean)
            }
        }

        return preferredDefaultFolder.url
    }

    /// Checks that a directory is an actual user-facing location, NOT /private, /var, /tmp, or internal app caches
    public static func isSafeUserDirectory(_ path: String) -> Bool {
        let lowered = path.lowercased()
        if lowered.hasPrefix("/private") || lowered.hasPrefix("/var") || lowered.hasPrefix("/tmp") {
            return false
        }
        if lowered.contains("/library/caches") || lowered.contains("/appdata") || lowered.contains(".system_generated") {
            return false
        }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Remembers the user's selected directory for next time if it's safe
    public static func rememberDirectory(from urls: [URL]) {
        guard let first = urls.first else { return }
        let dir = first.hasDirectoryPath ? first : first.deletingLastPathComponent()
        if isSafeUserDirectory(dir.path) {
            UserDefaults.standard.set(dir.path, forKey: lastDirectoryKey)
        }
    }

    /// Configures an NSOpenPanel with clean, safe defaults so it NEVER opens in /private.
    public static func configure(
        _ panel: NSOpenPanel,
        allowedTypes: [UTType]? = nil,
        allowsMultiple: Bool = true,
        message: String? = nil,
        prompt: String = "Chọn",
        preferredFolder: StudioDefaultFolder? = nil
    ) {
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.resolvesAliases = true
        panel.treatsFilePackagesAsDirectories = false
        panel.prompt = prompt
        if let allowedTypes { panel.allowedContentTypes = allowedTypes }
        if let message { panel.message = message }

        let startDir = safeStartingDirectory(preferred: preferredFolder)
        panel.directoryURL = startDir
        // Guarantee the panel never opens into /private or temp caches
        if !isSafeUserDirectory(panel.directoryURL?.path ?? "") {
            panel.directoryURL = preferredDefaultFolder.url
        }
    }
}
