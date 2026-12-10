import SharedCore
import AppKit
import SwiftUI

/// One run of the checker on one selection (data-model CheckSession). Lives only while the
/// popover is open; the checked text is never written anywhere (FR-024).
@MainActor
final class WritingCheckSession: ObservableObject, Identifiable {
    enum State: Equatable { case capturing, checkingOnDevice, checkingAI, ready, applied, dismissed }

    struct Notice: Equatable {
        enum Action: Equatable { case openAISettings, stop }
        var text: String
        var action: Action?
    }

    struct Progress: Equatable { var done: Int; var total: Int }

    /// "Sửa lỗi" (suggestion cards), "Viết lại" (tone and rewrite, User Story 3) or "Dịch".
    enum Tab: Equatable, CaseIterable { case fix, rewrite, translate, reply }

    struct Translation: Equatable {
        var text: String
        var phonetic: String
        var source: AppLanguage
        var target: AppLanguage
    }

    enum TranslationState: Equatable {
        case idle
        case loading(AppLanguage)
        case ready(Translation)
        case failed(AppLanguage, String)
    }

    enum RewriteState: Equatable {
        case idle
        case loading(RewriteTarget)
        case ready(RewriteResult)
        case failed(RewriteTarget, String)
    }

    let id = UUID()
    let selection: CapturedSelection
    @Published var set: SuggestionSet
    @Published var state: State = .capturing
    /// "Trên máy · …" or "Trực tuyến · …" (FR-015).
    @Published var modeLabel: String?
    @Published var isOnline = false
    @Published var tone: String?
    @Published var progress = Progress(done: 0, total: 0)
    @Published var notice: Notice?
    @Published var focusedID: Suggestion.ID?
    @Published var hoveredID: Suggestion.ID?
    @Published var anchor: TextAnchor
    @Published var tab: Tab = .fix
    @Published var rewrite: RewriteState = .idle
    /// Rewrite shown as a diff against the original, or as the clean new text.
    @Published var showsRewriteDiff = true
    /// Why the AI cannot be used, when it cannot (FR-017 lock state).
    @Published var aiLock: String?
    /// The routed connection is Apple Intelligence (guided generation).
    var onDevice = false
    /// The AI layer has answered for this text (or the routed AI is the on-device model,
    /// which already ran); otherwise "Kiểm tra sâu hơn" is offered (FR-016).
    @Published var deeperCheckDone = false
    @Published var translation: TranslationState = .idle
    /// "Trả lời": what the user wants to say, in any language, and the drafted reply.
    @Published var replyIntent = ""
    @Published var replyTone: ReplyTone = .friendly
    @Published var reply: WritingReplyState = .idle
    /// The checks start only when the "Sửa lỗi" or "Viết lại" tab is shown, so a translation
    /// of read-only text sends nothing to the checkers.
    var checkStarted = false
    /// "Thay vào văn bản" can put text back here (false for read-only text such as a web page).
    let canReplace: Bool

    init(selection: CapturedSelection) {
        self.selection = selection
        self.anchor = selection.anchor
        self.set = SuggestionSet(text: selection.text)
        self.canReplace = TextAnchorLocator.canReplace(selection)
    }

    /// Short text (a word or phrase) gets a phonetic and "Lưu từ".
    var isShortText: Bool {
        selection.text.split(whereSeparator: \.isWhitespace).count <= 4
    }

    var isChecking: Bool { state == .capturing || state == .checkingOnDevice || state == .checkingAI }
    var hasNoMistakes: Bool { state == .ready && set.suggestions.isEmpty }
    var canCheckDeeper: Bool { !deeperCheckDone && state == .ready }
    var highlightedID: Suggestion.ID? { hoveredID ?? focusedID }
}

/// Runs Option + G: captures the selection, checks it, shows the popover and applies fixes
/// (spec User Story 1).
@MainActor
final class WritingAssistantCoordinator {
    static let shared = WritingAssistantCoordinator()

    private(set) var session: WritingCheckSession?
    private var task: Task<Void, Never>?
    private var rewriteTask: Task<Void, Never>?
    private var translateTask: Task<Void, Never>?
    private var replyTask: Task<Void, Never>?
    private let controller = WritingPopoverController()

    private init() {}

    // MARK: Entry

    enum Entry: Equatable {
        /// Option + G: the suggestion cards.
        case check
        /// Option + F: "Viết lại" with a fixed, smoother version, while the cards fill in.
        case polish
        /// Option + D / T (`nil` picks the language) and Option + E (English): "Dịch".
        case translate(AppLanguage?)
        /// The selection button: the checks for English in a field you type in, else "Dịch".
        case auto

        var hint: String {
            switch self {
            case .auto: return "Hãy bôi đen một từ hoặc đoạn văn để kiểm tra hoặc dịch."
            case .check: return "Hãy bôi đen đoạn văn rồi bấm Option + G để kiểm tra."
            case .polish: return "Hãy bôi đen đoạn văn rồi bấm Option + F để sửa và làm mượt."
            case .translate(.some(.english)): return "Hãy bôi đen câu tiếng Việt rồi bấm Option + E để dịch sang tiếng Anh."
            case .translate: return "Hãy bôi đen một từ hoặc đoạn văn rồi bấm Option + D để dịch."
            }
        }
    }

    func trigger(polish: Bool = false) async { await trigger(polish ? .polish : .check) }

    /// Opens the popover at the selection, on the tab the shortcut asks for.
    func trigger(_ entry: Entry) async {
        dismiss()
        // Run from the command palette or a menu, Trans Tools is in front: hand focus back to
        // the app the user was writing in before reading its selection.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.deactivate()
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            bubble(entry.hint, app: "")
            return
        }
        let appName = app.localizedName ?? ""
        if case .translate = entry {} else { OnDeviceWritingChecker.prewarm() }
        switch await TextAnchorLocator.capture(in: app) {
        case .failure(.noPermission):
            bubble("Hãy cấp quyền Trợ năng (Accessibility) cho Trans Tools trong Cài đặt Hệ thống để đọc vùng văn bản đang chọn.",
                   title: "Cần quyền Trợ năng", app: appName)
            MeetingModel.shared?.requestAccessibilityPermission()
        case .failure(.secureField):
            bubble("Đây là ô mật khẩu, Trans Tools không đọc nội dung.", app: appName)
        case .failure(.noSelection):
            bubble(entry.hint, app: appName)
        case .success(let selection):
            var entry = entry
            if entry == .auto {
                let editable = selection.fromAccessibility && TextAnchorLocator.canReplace(selection)
                entry = editable && !WritingTextSplitter.isVietnamese(selection.text) ? .check : .translate(nil)
            }
            start(WritingCheckSession(selection: selection), entry: entry)
        }
    }

    private func start(_ session: WritingCheckSession, entry: Entry) {
        self.session = session
        let route = aiRoute()
        session.onDevice = route.onDevice
        session.aiLock = route.lock
        switch entry {
        case .check, .auto: session.tab = .fix
        case .polish: session.tab = .rewrite
        case .translate: session.tab = .translate
        }
        controller.show(session, coordinator: self)
        switch entry {
        case .check, .auto: startChecking(session)
        case .polish: startChecking(session); rewrite(.polish)
        case .translate(let target): translate(to: target)
        }
    }

    private func startChecking(_ session: WritingCheckSession) {
        guard !session.checkStarted else { return }
        session.checkStarted = true
        OnDeviceWritingChecker.prewarm()
        task = Task { [weak self] in await self?.run(session) }
    }

    // MARK: Checking

    /// Spelling first (shown at once), then Apple Intelligence grammar when the Mac has it,
    /// then the AI connection when one is ready and "Writing_UseAI" is on (research R1, R2).
    /// Later layers never replace an earlier overlapping suggestion (`SuggestionSet.merge`).
    private func run(_ session: WritingCheckSession) async {
        session.state = .checkingOnDevice
        session.modeLabel = "Trên máy"
        add(SpellingChecker.check(session.set.text), to: session)

        let route = aiRoute()
        session.onDevice = route.onDevice
        session.aiLock = route.lock

        if AppleOnDeviceModel.isAvailable {
            session.modeLabel = "Trên máy · Apple Intelligence"
            do {
                guard try await checkChunks(session, { chunk in
                    guard let reply = try await OnDeviceWritingChecker.check(chunk.text) else { return (nil, []) }
                    return (reply.tone, AIWritingChecker.suggestions(from: reply.issues, chunk: chunk,
                                                                     source: .onDeviceModel, dictionary: []))
                }) else { return }
            } catch {
                // The on-device model can refuse some text; spelling results still stand.
                guard !Task.isCancelled, self.session === session else { return }
            }
            if route.onDevice { session.deeperCheckDone = true }
        }

        if let ref = route.ref, !route.onDevice, Self.useAI {
            guard await runAI(session, ref: ref) else { return }
        } else if let lock = route.lock {
            session.notice = .init(text: "Đang kiểm tra trên máy. Kết nối AI để kiểm tra sâu hơn và viết lại. \(lock)",
                                   action: .openAISettings)
        }
        finish(session)
    }

    /// "Writing_UseAI" (data-model.md Settings), default on.
    static var useAI: Bool { UserDefaults.standard.object(forKey: "Writing_UseAI") as? Bool ?? true }

    private struct AIRoute {
        var ref: AIModelRef?
        var onDevice = false
        var lock: String?
    }

    private func aiRoute() -> AIRoute {
        switch AIRouter.availability(for: .quick) {
        case .ready(let ref, _):
            return AIRoute(ref: ref, onDevice: AIConnections.connection(ref.connectionID)?.format == .appleOnDevice)
        case .locked(let reason):
            return AIRoute(lock: reason)
        }
    }

    /// The deeper check through the AI connection. False when cancelled.
    private func runAI(_ session: WritingCheckSession, ref: AIModelRef) async -> Bool {
        let connection = AIConnections.connection(ref.connectionID)
        let online = !(connection?.isLocal ?? false)
        let name = (connection?.name ?? ref.connectionID).replacingOccurrences(of: " (trên máy)", with: "")
        session.state = .checkingAI
        session.isOnline = online
        session.modeLabel = (online ? "Trực tuyến · " : "Trên máy · ") + name
        do {
            guard try await checkChunks(session, { chunk in
                try await AIWritingChecker.check(chunk, dictionary: [], onDevice: false)
            }) else { return false }
            session.deeperCheckDone = true
        } catch {
            guard !Task.isCancelled, self.session === session else { return false }
            // On-device results stay; the notice says how to fix the connection (US2 scenario 2).
            session.isOnline = false
            session.modeLabel = AppleOnDeviceModel.isAvailable ? "Trên máy · Apple Intelligence" : "Trên máy"
            session.notice = .init(text: "Lỗi kết nối AI: \(error.localizedDescription)", action: .openAISettings)
        }
        return true
    }

    /// Runs one layer over the text in chunks, adding results as each chunk returns, with a
    /// progress notice and "Dừng" for long text (research R8). False when cancelled.
    private func checkChunks(_ session: WritingCheckSession,
                             _ check: (WritingTextChunk) async throws -> (tone: String?, suggestions: [Suggestion])) async throws -> Bool {
        let chunks = WritingTextSplitter.chunks(session.set.text)
        session.progress = .init(done: 0, total: chunks.count)
        if chunks.count > 1 { session.notice = .init(text: "Đang kiểm tra phần 1/\(chunks.count)…", action: .stop) }
        defer { if session.notice?.action == .stop { session.notice = nil } }
        for (index, chunk) in chunks.enumerated() {
            guard !Task.isCancelled, self.session === session else { return false }
            let result = try await check(chunk)
            guard !Task.isCancelled, self.session === session else { return false }
            if session.tone == nil { session.tone = result.tone }
            add(result.suggestions, to: session)
            session.progress.done = index + 1
            if index + 1 < chunks.count {
                session.notice = .init(text: "Đang kiểm tra phần \(index + 2)/\(chunks.count)…", action: .stop)
            }
        }
        return true
    }

    /// "Kiểm tra sâu hơn": runs only the AI layer again on the same text (US2 scenario 3).
    func checkDeeper() {
        guard let session, !session.isChecking else { return }
        task?.cancel()
        session.notice = nil
        task = Task { [weak self, weak session] in
            guard let self, let session else { return }
            let route = self.aiRoute()
            session.onDevice = route.onDevice
            session.aiLock = route.lock
            guard let ref = route.ref else {
                session.notice = .init(text: route.lock ?? "Chưa có kết nối AI.", action: .openAISettings)
                self.finish(session)
                return
            }
            if route.onDevice {
                // The routed AI is the on-device model, which already checked this text.
                session.deeperCheckDone = true
                self.finish(session)
                return
            }
            guard await self.runAI(session, ref: ref) else { return }
            self.finish(session)
        }
    }

    private func add(_ suggestions: [Suggestion], to session: WritingCheckSession) {
        session.set.merge(suggestions)
        var anchor = session.anchor
        TextAnchorLocator.locate(session.set.suggestions, in: &anchor)
        session.anchor = anchor
        // The focused card may have been replaced by a better fix from a later layer.
        if session.focusedID == nil || !session.set.pending.contains(where: { $0.id == session.focusedID }) {
            session.focusedID = session.set.pending.first?.id
        }
    }

    private func finish(_ session: WritingCheckSession) {
        guard self.session === session else { return }
        session.state = .ready
        if session.hasNoMistakes, session.notice == nil {
            Task { [weak self, weak session] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, let session, self.session === session, session.hasNoMistakes, session.notice == nil,
                      session.tab == .fix, !self.controller.isPointerInside else { return }
                self.dismiss()
            }
        }
    }

    // MARK: Actions from the popover

    func stop() {
        task?.cancel()
        guard let session else { return }
        session.notice = nil
        finish(session)
    }

    func accept(_ id: Suggestion.ID) {
        guard let session else { return }
        let accepted = session.set.pending.filter { $0.id == id }
        session.set.accept(id)
        rememberMistakes(accepted)
        moveFocus(after: id, in: session)
    }

    func ignore(_ id: Suggestion.ID) {
        guard let session else { return }
        session.set.ignore(id)
        moveFocus(after: id, in: session)
    }

    func acceptAll() {
        let accepted = session?.set.pending ?? []
        session?.set.acceptAll()
        session?.focusedID = nil
        rememberMistakes(accepted)
    }

    /// Counts the fixes; a mistake made often enough goes into the notebook for review.
    private func rememberMistakes(_ accepted: [Suggestion]) {
        for entry in WritingMistakeLog.shared.record(accepted) {
            let vietnamese = entry.replacement.unicodeScalars.contains { $0.value > 0x7F }
            VocabularyManager.shared.add(word: entry.replacement, meaning: entry.notebookMeaning,
                                         sourceApp: "Lỗi hay gặp", language: vietnamese ? "vi" : "en")
            AppHostBridge.notify("Đã thêm “\(entry.replacement)” vào Sổ tay: bạn đã sửa lỗi này \(entry.count) lần.", isError: false)
        }
    }

    func focus(_ id: Suggestion.ID?) { session?.focusedID = id }

    /// ↑ / ↓ between pending cards.
    func moveFocus(by step: Int) {
        guard let session else { return }
        let pending = session.set.pending
        guard !pending.isEmpty else { return }
        let index = pending.firstIndex { $0.id == session.focusedID } ?? (step > 0 ? -1 : pending.count)
        session.focusedID = pending[min(max(index + step, 0), pending.count - 1)].id
    }

    private func moveFocus(after id: Suggestion.ID, in session: WritingCheckSession) {
        guard session.focusedID == id || session.focusedID == nil else { return }
        let all = session.set.suggestions
        let start = all.firstIndex { $0.id == id } ?? 0
        let next = all[start...].first { $0.status == .pending } ?? all.first { $0.status == .pending }
        session.focusedID = next?.id
    }

    // MARK: Rewrite (User Story 3)

    func selectTab(_ tab: WritingCheckSession.Tab) {
        guard let session else { return }
        session.tab = tab
        switch tab {
        case .fix, .rewrite: startChecking(session)
        case .translate: if session.translation == .idle { translate() }
        case .reply: break
        }
    }

    /// Tab cycles Sửa lỗi → Viết lại → Dịch.
    func toggleTab() {
        guard let session else { return }
        let all = WritingCheckSession.Tab.allCases
        selectTab(all[((all.firstIndex(of: session.tab) ?? 0) + 1) % all.count])
    }

    // MARK: Translate

    /// Translates the selection; `target` nil picks it from the text and the app language.
    func translate(to target: AppLanguage? = nil) {
        guard let session else { return }
        translateTask?.cancel()
        session.tab = .translate
        let text = session.selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let preferred = MeetingModel.shared?.targetLanguage ?? .vietnamese
        let detected = GlobalHotkeyManager.detectSourceAndTarget(for: text, preferredTarget: preferred)
        let source = detected.source
        let target = target ?? detected.target
        let domain = MeetingModel.shared?.domainSpecialty ?? .daily
        let short = session.isShortText
        session.translation = .loading(target)
        translateTask = Task { [weak self, weak session] in
            async let phonetic: String = (source == .english && short) ? VocabularyManager.fetchPhonetic(for: text) : ""
            do {
                let translated = try await Self.translateText(text, from: source, to: target, domain: domain)
                let phoneticText = await phonetic
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                session.translation = .ready(.init(text: translated, phonetic: phoneticText, source: source, target: target))
                TranslationHistory.shared.record(source: text, translation: translated, from: source, to: target, origin: .selection)
                let manager = GlobalHotkeyManager.shared
                manager.lastCapturedWord = text
                manager.lastCapturedMeaning = translated
                manager.lastSourceApp = session.selection.app.localizedName ?? ""
                if source == .english, short,
                   UserDefaults.standard.object(forKey: "VocabularyAutoPronounce") as? Bool ?? true {
                    VocabularyManager.shared.speak(text)
                }
            } catch {
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                session.translation = .failed(target, "Không thể dịch. Kiểm tra mạng hoặc kết nối AI rồi thử lại.")
            }
        }
    }

    /// The routed AI when one is ready, else the free translator.
    private static func translateText(_ text: String, from source: AppLanguage, to target: AppLanguage,
                                      domain: DomainSpecialty) async throws -> String {
        if AIRouter.isAnyModelReady,
           let routed = try? await AITranslator.translateWithRouter(text, from: source, to: target, domain: domain, task: .quick),
           !routed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return routed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let free = try await AITranslator.translate(text, from: source, to: target, domain: domain, provider: .free, model: "", key: "")
        let clean = free.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw URLError(.cannotParseResponse) }
        return clean
    }

    /// "Thay vào văn bản" on the translation.
    func useTranslation() {
        guard let session, session.canReplace, case .ready(let result) = session.translation else { return }
        putBack(result.text, in: session)
    }

    // MARK: Reply

    /// Drafts a reply to the selected message in its own language from the user's intent.
    func composeReply() {
        guard let session else { return }
        let message = session.selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AIRouter.isAnyModelReady else {
            session.reply = .failed("Cần bật Apple Intelligence hoặc kết nối AI trong Cài đặt → AI & Kết nối.")
            return
        }
        let preferred = MeetingModel.shared?.targetLanguage ?? .vietnamese
        let language = GlobalHotkeyManager.detectSourceAndTarget(for: message, preferredTarget: preferred).source
        let prompt = WritingReply.prompt(message: message, intent: session.replyIntent, tone: session.replyTone,
                                         language: language)
        replyTask?.cancel()
        session.reply = .loading
        replyTask = Task { [weak self, weak session] in
            do {
                let raw = try await AITranslator.executePrompt(prompt, task: .quick, system: WritingReply.system,
                                                               temperature: 0.5, maxTokens: 1_024, timeout: 30)
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                if let draft = WritingReply.parse(raw) {
                    session.reply = .ready(draft)
                } else {
                    session.reply = .failed("AI trả lời không đúng dạng. Bấm Soạn lại để thử lại.")
                }
            } catch {
                guard !Task.isCancelled, let session else { return }
                session.reply = .failed("Chưa soạn được: \(error.localizedDescription)")
            }
        }
    }

    func copyReply() {
        guard let session, case .ready(let draft) = session.reply else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(draft.text, forType: .string)
        PanelAnnouncer.announce("Đã chép câu trả lời")
    }

    func copyTranslation() {
        guard let session, case .ready(let result) = session.translation else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.text, forType: .string)
    }

    /// "Lưu từ" / "Đã lưu": the word and its meaning in the vocabulary list.
    func toggleSaveWord() {
        guard let session, case .ready(let result) = session.translation else { return }
        let word = session.selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let vocabulary = VocabularyManager.shared
        if let item = vocabulary.items.first(where: { $0.word.lowercased() == word.lowercased() }) {
            vocabulary.remove(id: item.id)
        } else {
            vocabulary.add(word: word, meaning: result.text, phonetic: result.phonetic,
                           sourceApp: session.selection.app.localizedName ?? "")
        }
    }

    /// Rewrites the text, with the fixes accepted so far, in the chosen style (FR-018).
    func rewrite(_ target: RewriteTarget) {
        guard let session, session.aiLock == nil else { return }
        rewriteTask?.cancel()
        session.tab = .rewrite
        session.showsRewriteDiff = true
        session.rewrite = .loading(target)
        let input = session.set.result
        let onDevice = session.onDevice
        rewriteTask = Task { [weak self, weak session] in
            do {
                let result = try await AIWritingChecker.rewrite(input, target: target, onDevice: onDevice)
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                session.rewrite = .ready(result)
            } catch {
                guard !Task.isCancelled, let self, let session, self.session === session else { return }
                session.rewrite = .failed(target, error.localizedDescription)
            }
        }
    }

    /// "Quay lại": back to the style picker.
    func backFromRewrite() {
        rewriteTask?.cancel()
        rewriteTask = nil
        session?.rewrite = .idle
    }

    /// "Dùng bản này": puts the rewrite in place of the selection (T014 paste-back).
    func useRewrite() {
        guard let session, case .ready(let result) = session.rewrite else { return }
        putBack(result.text, in: session)
    }

    func openAISettings() {
        dismiss()
        PanelRouter.open(.settings(section: 1))
    }

    /// "Thay vào văn bản": puts the corrected text back, or copies it with a notice (research R6).
    func applyToText() {
        guard let session, session.set.acceptedCount > 0 else { dismiss(); return }
        putBack(session.set.result, in: session)
    }

    private func putBack(_ corrected: String, in session: WritingCheckSession) {
        let original = session.set.text
        task?.cancel()
        rewriteTask?.cancel()
        translateTask?.cancel()
        session.state = .applied
        controller.close()
        switch TextAnchorLocator.replace(original, with: corrected, selection: session.selection) {
        case .replaced, .pasted:
            self.session = nil
        case .copiedBecauseChanged:
            bubble("Văn bản đã thay đổi, bản sửa đã được chép vào bộ nhớ tạm.", app: session.selection.app.localizedName ?? "")
            self.session = nil
        case .copiedBecauseReadOnly:
            bubble("Không dán được vào đây, bản sửa đã được chép vào bộ nhớ tạm.", app: session.selection.app.localizedName ?? "")
            self.session = nil
        }
    }

    /// Closes the popover and underlines and forgets the session (FR-011).
    func dismiss() {
        task?.cancel()
        task = nil
        rewriteTask?.cancel()
        rewriteTask = nil
        translateTask?.cancel()
        translateTask = nil
        replyTask?.cancel()
        replyTask = nil
        session?.state = .dismissed
        session = nil
        controller.close()
    }

    private func bubble(_ message: String, title: String = "Kiểm tra bài viết", app: String) {
        MeetingModel.shared?.showSpeechBubble(word: title, meaning: message, context: "", sourceApp: app, mode: "grammar")
    }
}
