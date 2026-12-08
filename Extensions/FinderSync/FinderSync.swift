import Cocoa
import FinderSync

/// Finder right-click menu "MacTools ▸". The extension is sandboxed, so every action is
/// handed to the main app through `mactools://finder?action=…&path=…` and run there.
@objc(MacToolsFinderSync)
final class MacToolsFinderSync: FIFinderSync {
    private static let templates: [(ext: String, title: String)] = [
        ("txt", "Văn bản (.txt)"), ("md", "Markdown (.md)"), ("docx", "Tài liệu Word (.docx)"),
        ("xlsx", "Bảng tính Excel (.xlsx)"), ("pptx", "Bản trình chiếu (.pptx)"), ("csv", "CSV (.csv)"),
        ("json", "JSON (.json)"), ("html", "HTML (.html)"), ("py", "Python (.py)"), ("sh", "Shell (.sh)")
    ]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "bmp", "webp", "dng", "cr2", "cr3", "nef", "arw", "raf"]

    override init() {
        super.init()
        // Every folder, so the menu is there wherever the user right-clicks.
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        let root = NSMenuItem(title: "MacTools", action: nil, keyEquivalent: "")
        root.image = NSImage(systemSymbolName: "wrench.and.screwdriver", accessibilityDescription: nil)
        let sub = NSMenu(title: "MacTools")

        let selected = FIFinderSyncController.default().selectedItemURLs() ?? []
        let filesSelected = menuKind == .contextualMenuForItems && !selected.isEmpty

        sub.addItem(item("Mở Terminal tại đây", "terminal", #selector(openTerminal(_:))))
        let newFile = NSMenuItem(title: "Tạo file mới", action: nil, keyEquivalent: "")
        newFile.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        let templates = NSMenu(title: "Tạo file mới")
        for (index, template) in Self.templates.enumerated() {
            let entry = NSMenuItem(title: template.title, action: #selector(createFile(_:)), keyEquivalent: "")
            entry.tag = index
            templates.addItem(entry)
        }
        newFile.submenu = templates
        sub.addItem(newFile)
        sub.addItem(item("Copy đường dẫn", "doc.on.clipboard", #selector(copyPath(_:))))
        sub.addItem(.separator())
        sub.addItem(item("Phân tích dung lượng…", "chart.pie", #selector(analyzeSpace(_:))))
        sub.addItem(item("Tìm file trùng lặp…", "square.on.square", #selector(findDuplicates(_:))))
        if filesSelected {
            sub.addItem(.separator())
            sub.addItem(item("Đổi tên hàng loạt…", "character.cursor.ibeam", #selector(batchRename(_:))))
            sub.addItem(item("Thêm vào Khay thả", "tray.and.arrow.down", #selector(addToTray(_:))))
            if selected.contains(where: { Self.imageExtensions.contains($0.pathExtension.lowercased()) }) {
                sub.addItem(item("Chỉnh ảnh trong MacTools", "camera.filters", #selector(editImages(_:))))
            }
        }
        root.submenu = sub
        menu.addItem(root)
        return menu
    }

    private func item(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    // MARK: Actions

    /// The folder right-clicked (or holding the selection), else the window's folder.
    private var folder: URL? {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), selected.count == 1,
           (try? selected[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return selected[0]
        }
        return controller.targetedURL()
    }

    private var items: [URL] {
        let selected = FIFinderSyncController.default().selectedItemURLs() ?? []
        return selected.isEmpty ? [folder].compactMap { $0 } : selected
    }

    @objc func openTerminal(_ sender: AnyObject?) { send("terminal", [folder].compactMap { $0 }) }
    @objc func copyPath(_ sender: AnyObject?) { send("copyPath", items) }
    @objc func analyzeSpace(_ sender: AnyObject?) { send("analyze", [folder].compactMap { $0 }) }
    @objc func findDuplicates(_ sender: AnyObject?) { send("duplicates", [folder].compactMap { $0 }) }
    @objc func batchRename(_ sender: AnyObject?) { send("rename", items) }
    @objc func addToTray(_ sender: AnyObject?) { send("tray", items) }
    @objc func editImages(_ sender: AnyObject?) {
        send("editImage", items.filter { Self.imageExtensions.contains($0.pathExtension.lowercased()) })
    }
    @objc func createFile(_ sender: NSMenuItem) {
        let index = sender.tag
        guard Self.templates.indices.contains(index) else { return }
        send("newFile", [folder].compactMap { $0 }, extra: [URLQueryItem(name: "type", value: Self.templates[index].ext)])
    }

    private func send(_ action: String, _ urls: [URL], extra: [URLQueryItem] = []) {
        guard !urls.isEmpty else { return }
        var components = URLComponents()
        components.scheme = "mactools"
        components.host = "finder"
        components.queryItems = [URLQueryItem(name: "action", value: action)] + extra + urls.map { URLQueryItem(name: "path", value: $0.path) }
        if let url = components.url { NSWorkspace.shared.open(url) }
    }
}
