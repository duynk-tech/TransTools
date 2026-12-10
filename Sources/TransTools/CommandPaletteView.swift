import SharedCore
import AppKit
import Foundation
import SwiftUI

// MARK: - Command Palette Model & Matcher

enum CommandPaletteCategory: String, CaseIterable, Sendable {
    case navigation = "Điều hướng"
    case translation = "Dịch & AI"
    case utilities = "Tiện ích"
    case studio = "Media Studio"
    case system = "Hệ thống"
    case history = "Lịch sử dịch"
}

struct CommandPaletteAction: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let category: CommandPaletteCategory
    let icon: String
    let shortcut: String?
    let keywords: [String]
}

enum CommandPaletteMatcher {
    static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func score(query: String, action: CommandPaletteAction) -> Int? {
        let needle = normalize(query)
        guard !needle.isEmpty else { return 100 }

        let title = normalize(action.title)
        if title == needle { return 1000 }
        if title.hasPrefix(needle) { return 850 }
        if title.contains(needle) { return 700 }

        let tokens = needle.split(whereSeparator: \.isWhitespace).map(String.init)
        let haystack = normalize(([action.title, action.subtitle, action.category.rawValue] + action.keywords).joined(separator: " "))
        if tokens.count > 1, tokens.allSatisfy({ haystack.contains($0) }) {
            return 620
        }
        if haystack.contains(needle) {
            return 520
        }

        // Subsequence match on folded title or keywords (e.g. "cnd" / "ocr").
        if isSubsequence(needle, of: title) {
            return 300
        }
        for keyword in action.keywords where isSubsequence(needle, of: normalize(keyword)) {
            return 220
        }
        return nil
    }

    static func filter(actions: [CommandPaletteAction], query: String) -> [CommandPaletteAction] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return actions }

        return actions.compactMap { action -> (CommandPaletteAction, Int)? in
            guard let matchScore = score(query: trimmed, action: action) else { return nil }
            return (action, matchScore)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.title < rhs.0.title
        }
        .map(\.0)
    }

    private static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var needleIdx = needle.startIndex
        for ch in haystack where ch == needle[needleIdx] {
            needleIdx = needle.index(after: needleIdx)
            if needleIdx == needle.endIndex {
                return true
            }
        }
        return false
    }
}

// MARK: - Controller & Action Catalog

@MainActor
final class CommandPaletteController: ObservableObject {
    static let shared = CommandPaletteController()
    @Published var isPresented: Bool = false

    private init() {}

    func toggle() {
        CommandPalettePanel.shared.toggle()
    }

    func open() {
        CommandPalettePanel.shared.show()
    }

    func close() {
        CommandPalettePanel.shared.hide()
    }

    static func buildActions(
        isEcoMode: Bool,
        isOverlayVisible: Bool,
        isMascotVisible: Bool
    ) -> [CommandPaletteAction] {
        [
            CommandPaletteAction(
                id: "ocr.screen",
                title: "Chụp & Dịch màn hình (OCR)",
                subtitle: "Quét vùng màn hình có chữ giữ bố cục và dịch nhanh",
                category: .translation,
                icon: "text.viewfinder",
                shortcut: "⌥S",
                keywords: ["ocr", "chup man hinh", "capture", "screen translate"]
            ),
            CommandPaletteAction(
                id: "hotkey.selection",
                title: "Dịch nhanh đoạn văn bản đang chọn",
                subtitle: "Nhận diện ngôn ngữ tự động và giải thích nghĩa + phát âm",
                category: .translation,
                icon: "sparkles.rectangle.stack",
                shortcut: "⌥D",
                keywords: ["dich nhanh", "option d", "selection", "dictionary"]
            ),
            CommandPaletteAction(
                id: "hotkey.grammar",
                title: "Sửa ngữ pháp & Làm mượt câu tiếng Anh",
                subtitle: "Bản sửa trọn đoạn hiện ngay tại chữ đang chọn",
                category: .translation,
                icon: "wand.and.stars",
                shortcut: "⌥F",
                keywords: ["grammar", "sua ngu phap", "polish", "viet lai"]
            ),
            CommandPaletteAction(
                id: "hotkey.writing",
                title: "Kiểm tra bài viết (Option + G)",
                subtitle: "Gạch chân lỗi tiếng Anh và gợi ý từng chỗ sửa",
                category: .translation,
                icon: "text.badge.checkmark",
                shortcut: "⌥G",
                keywords: ["grammar", "grammarly", "kiem tra", "chinh ta", "ngu phap", "spelling", "writing"]
            ),
            CommandPaletteAction(
                id: "hotkey.viToEn",
                title: "Dịch nhanh Việt → Anh",
                subtitle: "Chuyển ngữ tự nhiên từ văn bản đang bôi đen",
                category: .translation,
                icon: "arrow.left.arrow.right.circle",
                shortcut: "⌥E",
                keywords: ["viet anh", "vi to en", "english"]
            ),
            CommandPaletteAction(
                id: "system.ecoMode",
                title: isEcoMode ? "Tắt Chế độ Tiết kiệm (Eco Mode)" : "Bật Chế độ Tiết kiệm (Eco Mode)",
                subtitle: "Giảm tối đa timer nền, dừng hoạt cảnh rảnh & giải phóng tab Media nặng",
                category: .system,
                icon: isEcoMode ? "leaf.fill" : "leaf",
                shortcut: nil,
                keywords: ["eco", "tiet kiem", "pin", "cpu", "ram", "idle", "nhe may"]
            ),
            CommandPaletteAction(
                id: "tab.meeting",
                title: "Mở Cuộc họp & Phụ đề Live",
                subtitle: "Ghi chép, dịch trực tiếp hai chiều và tổng hợp biên bản",
                category: .navigation,
                icon: "waveform",
                shortcut: nil,
                keywords: ["cuoc hop", "meeting", "live caption", "subtitle"]
            ),
            CommandPaletteAction(
                id: "tab.learning",
                title: "Mở Học ngôn ngữ & Luyện phát âm Shadowing",
                subtitle: "Chấm phát âm On-Device (Âm vị, Nhịp, Trọng âm) & Flashcard SRS",
                category: .navigation,
                icon: "graduationcap.fill",
                shortcut: nil,
                keywords: ["hoc ngon ngu", "phat am", "shadowing", "ipa", "flashcard", "srs"]
            ),
            CommandPaletteAction(
                id: "tab.quickTranslate",
                title: "Mở Dịch nhanh & Từ điển",
                subtitle: "Dịch đoạn dài, tra cứu collocations & ví dụ ngữ cảnh AI",
                category: .navigation,
                icon: "character.book.closed",
                shortcut: nil,
                keywords: ["dich nhanh", "tu dien", "dictionary", "translate"]
            ),
            CommandPaletteAction(
                id: "tab.notebook",
                title: "Mở Sổ tay cuộc họp",
                subtitle: "Xem lại transcript, tóm tắt & danh sách việc cần làm",
                category: .navigation,
                icon: "book.pages",
                shortcut: nil,
                keywords: ["so tay", "notebook", "history", "bien ban"]
            ),
            CommandPaletteAction(
                id: "tab.textReader",
                title: "Mở Đọc văn bản (TTS)",
                subtitle: "Đọc tự nhiên ngoại tuyến & song ngữ",
                category: .navigation,
                icon: "speaker.wave.3.fill",
                shortcut: nil,
                keywords: ["doc van ban", "tts", "voice", "vieneu"]
            ),
            CommandPaletteAction(
                id: "tab.conversation",
                title: "Mở Trò chuyện AI song ngữ",
                subtitle: "Hội thoại giọng nói tương tác theo chủ đề",
                category: .navigation,
                icon: "bubble.left.and.bubble.right.fill",
                shortcut: nil,
                keywords: ["tro chuyen", "conversation", "chat", "ai"]
            ),
            CommandPaletteAction(
                id: "tab.settingsAI",
                title: "Mở Cài đặt Kết nối AI (AIRouter)",
                subtitle: "Quản lý API key, Ollama/LM Studio và điều phối tác vụ AI",
                category: .system,
                icon: "cpu",
                shortcut: nil,
                keywords: ["ai", "router", "api key", "gemini", "openai", "claude", "ollama", "cai dat"]
            ),
            CommandPaletteAction(
                id: "tab.settingsPermissions",
                title: "Kiểm tra Quyền hệ thống & Phím tắt",
                subtitle: "Micro, Ghi màn hình, Accessibility cho bôi đen & dán",
                category: .system,
                icon: "checkmark.shield",
                shortcut: nil,
                keywords: ["quyen", "permissions", "accessibility", "phim tat", "hotkey"]
            ),
            CommandPaletteAction(
                id: "util.overlay",
                title: isOverlayVisible ? "Ẩn Phụ đề nổi" : "Hiện Phụ đề nổi",
                subtitle: "Thanh phụ đề nổi gọn gàng trên màn hình",
                category: .utilities,
                icon: "captions.bubble",
                shortcut: nil,
                keywords: ["phu de noi", "overlay", "subtitle"]
            ),
            CommandPaletteAction(
                id: "util.mascot",
                title: isMascotVisible ? "Ẩn Trợ lý nổi" : "Hiện Trợ lý nổi",
                subtitle: "Bật hoặc tắt linh vật nổi trên Desktop",
                category: .utilities,
                icon: "sparkles.tv",
                shortcut: nil,
                keywords: ["mascot", "chip chip", "tro ly noi"]
            ),
            CommandPaletteAction(
                id: "util.assistBoard",
                title: "Mở Bảng trợ giúp cuộc họp",
                subtitle: "Xem câu hỏi gợi ý & điểm chính trực tiếp",
                category: .utilities,
                icon: "list.bullet.rectangle",
                shortcut: "⌘⇧J",
                keywords: ["meeting assist", "tro giup cuoc hop"]
            )
        ]
    }

    func perform(actionID: String, model: MeetingModel) {
        close()
        if actionID.hasPrefix("history."),
           let id = UUID(uuidString: String(actionID.dropFirst("history.".count))),
           let item = TranslationHistory.shared.items.first(where: { $0.id == id }) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.translation, forType: .string)
            PanelAnnouncer.announce("Đã chép bản dịch")
            AppHostBridge.notify("Đã chép: \(item.translation.prefix(40))", isError: false)
            return
        }
        switch actionID {
        case "ocr.screen":
            ScreenOCRService.shared.triggerScreenOCRTranslation()
        case "hotkey.selection":
            Task { await GlobalHotkeyManager.shared.triggerSelectionTranslation() }
        case "hotkey.grammar":
            Task { await WritingAssistantCoordinator.shared.trigger(polish: true) }
        case "hotkey.writing":
            Task { await WritingAssistantCoordinator.shared.trigger() }
        case "hotkey.viToEn":
            Task { await GlobalHotkeyManager.shared.triggerVietnameseToEnglish() }
        case "system.ecoMode":
            model.toggleEcoMode()
        case "tab.meeting":
            PanelRouter.open(.meeting)
        case "tab.notebook":
            PanelRouter.open(.tool(.notebook, expanded: true))
        case "tab.quickTranslate":
            PanelRouter.open(.tool(.translation, expanded: true))
        case "tab.learning":
            PanelRouter.open(.tool(.learning, expanded: true))
        case "tab.settingsAI":
            PanelRouter.open(.settings(section: SettingsSection.aiModels.rawValue))
        case "tab.settingsPermissions":
            PanelRouter.open(.settings(section: SettingsSection.permissions.rawValue))
        case "tab.conversation":
            PanelRouter.open(.tool(.conversation, expanded: true))
        case "tab.textReader":
            PanelRouter.open(.tool(.reader, expanded: true))
        case "util.overlay":
            model.toggleOverlay()
        case "util.mascot":
            model.toggleFloatingMascot()
        case "util.assistBoard":
            model.showMeetingAssistBoard()
        default:
            break
        }
    }
}

// MARK: - Command Palette UI

struct CommandPaletteView: View {
    @ObservedObject var model: MeetingModel
    @ObservedObject var controller: CommandPaletteController
    @ObservedObject private var history = TranslationHistory.shared

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    private var allActions: [CommandPaletteAction] {
        CommandPaletteController.buildActions(
            isEcoMode: model.isEcoModeEnabled,
            isOverlayVisible: model.isOverlayVisible,
            isMascotVisible: model.isFloatingMascotVisible
        )
    }

    private var filteredActions: [CommandPaletteAction] {
        CommandPaletteMatcher.filter(actions: allActions, query: query) + historyActions
    }

    /// Past translations matching the query (the newest few while it is empty); choosing one
    /// copies its translation.
    private var historyActions: [CommandPaletteAction] {
        let query = self.query.trimmingCharacters(in: .whitespaces)
        let matches = TranslationHistory.search(history.items, query: query, limit: query.isEmpty ? 4 : 8)
        return matches.map { item in
            CommandPaletteAction(
                id: "history.\(item.id.uuidString)",
                title: item.translation.replacingOccurrences(of: "\n", with: " "),
                subtitle: "\(item.origin.title) · \(item.source.replacingOccurrences(of: "\n", with: " "))",
                category: .history,
                icon: item.origin.symbol,
                shortcut: nil,
                keywords: [])
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            Divider()
            resultList
            Divider()
            footerHintBar
        }
        .frame(width: 580, height: 420)
        .glassPanelStyle(cornerRadius: 14)
        .onAppear {
            query = ""
            selectedIndex = 0
            DispatchQueue.main.async { isSearchFocused = true }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.upArrow) {
            guard !filteredActions.isEmpty else { return .ignored }
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !filteredActions.isEmpty else { return .ignored }
            selectedIndex = min(filteredActions.count - 1, selectedIndex + 1)
            return .handled
        }
        .onKeyPress(.escape) {
            controller.close()
            return .handled
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(TransToolsTheme.accent)

            TextField("Tìm nhanh tính năng, tab, phím tắt hoặc lệnh AI...", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($isSearchFocused)
                .onSubmit {
                    executeSelected()
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.glassSecondary)
                }
                .buttonStyle(.plain)
            }

            Button("Esc") {
                controller.close()
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(.glassSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var resultList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if filteredActions.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 24))
                                .foregroundStyle(.glassSecondary)
                            Text("Không tìm thấy lệnh phù hợp với “\(query)”")
                                .font(.system(size: 13))
                                .foregroundStyle(.glassSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                    } else {
                        ForEach(Array(filteredActions.enumerated()), id: \.element.id) { index, action in
                            actionRow(action, isSelected: index == selectedIndex)
                                .id(action.id)
                                .onTapGesture {
                                    controller.perform(actionID: action.id, model: model)
                                }
                        }
                    }
                }
                .padding(8)
            }
            .onChange(of: selectedIndex) { _, newIndex in
                guard filteredActions.indices.contains(newIndex) else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(filteredActions[newIndex].id, anchor: .center)
                }
            }
        }
    }

    private func actionRow(_ action: CommandPaletteAction, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? TransToolsTheme.accent.opacity(0.20) : Color(nsColor: .controlBackgroundColor))
                    .frame(width: 32, height: 32)
                Image(systemName: action.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isSelected ? TransToolsTheme.accent : .primary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(action.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(action.category.rawValue)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                        .foregroundStyle(.glassSecondary)
                }
                Text(action.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.glassSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let shortcut = action.shortcut {
                Text(shortcut)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )
                    .foregroundStyle(.glassSecondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? TransToolsTheme.accent.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isSelected ? TransToolsTheme.accent.opacity(0.32) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }

    private var footerHintBar: some View {
        HStack(spacing: 14) {
            Label("↑↓ Di chuyển", systemImage: "arrow.up.arrow.down")
            Label("⏎ Thực hiện", systemImage: "return")
            Label("Esc Đóng", systemImage: "escape")
            Spacer()
            Text("Gõ không dấu vẫn tìm được · ⌘K")
                .foregroundStyle(.glassSecondary)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(.glassSecondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.75))
    }

    private func executeSelected() {
        guard filteredActions.indices.contains(selectedIndex) else { return }
        controller.perform(actionID: filteredActions[selectedIndex].id, model: model)
    }
}


// MARK: - Floating panel (research R12: the palette no longer lives in a main window)

final class CommandPaletteWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { CommandPalettePanel.shared.hide() }
    override func resignKey() {
        super.resignKey()
        CommandPalettePanel.shared.hide()
    }
}

@MainActor
final class CommandPalettePanel {
    static let shared = CommandPalettePanel()
    private var panel: CommandPaletteWindow?

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? hide() : show() }

    func show() {
        guard let model = MeetingModel.shared else { return }
        MenuBarManager.shared.closePanel()
        let panel = CommandPaletteWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 420),
                                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setAccessibilityLabel("Bảng lệnh")
        panel.contentView = NSHostingView(rootView: CommandPaletteView(model: model, controller: CommandPaletteController.shared))
        if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: visible.midX - 290, y: visible.maxY - 420 - visible.height * 0.18))
        }
        self.panel = panel
        CommandPaletteController.shared.isPresented = true
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        PanelAnnouncer.announce("Bảng lệnh")
    }

    func hide() {
        guard let panel else { return }
        self.panel = nil
        CommandPaletteController.shared.isPresented = false
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
