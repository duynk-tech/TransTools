import SwiftUI
import SharedCore

extension SuggestionKind {
    /// Underline and accent colour (contracts/ui-entry-points.md).
    var color: Color {
        switch self {
        case .spelling, .grammar, .punctuation: return Color(red: 0.89, green: 0.33, blue: 0.27)
        case .wordChoice: return Color(red: 0.20, green: 0.47, blue: 0.93)
        case .clarity: return Color(red: 0.58, green: 0.32, blue: 0.82)
        }
    }

    var symbol: String {
        switch self {
        case .spelling: return "textformat.abc"
        case .grammar: return "checkmark.seal.fill"
        case .punctuation: return "ellipsis.curlybraces"
        case .wordChoice: return "character.book.closed.fill"
        case .clarity: return "sparkles"
        }
    }
}

/// The popover's content (contracts/ui-entry-points.md "Popover layout"), styled as a card
/// per suggestion: the focused one shows the fix inside its sentence with Nhận / Bỏ qua, the
/// rest wait in a compact list below.
struct WritingPopoverView: View {
    @ObservedObject var session: WritingCheckSession
    let coordinator: WritingAssistantCoordinator
    static let width: CGFloat = 520
    static let maxHeight: CGFloat = 520

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            tabBar
            if session.tab != .translate, session.tab != .reply, session.modeLabel != nil || session.tone != nil { chips }
            switch session.tab {
            case .fix:
                if let notice = session.notice { noticeRow(notice) }
                if !session.anchor.drawsOnOriginal && !session.set.suggestions.isEmpty { preview }
                content
                if session.set.acceptedCount > 0 || session.set.pendingCount > 1 { footer }
            case .rewrite:
                rewriteContent
            case .translate:
                translateContent
            case .reply:
                replyContent
            }
        }
        .padding(.bottom, 4)
        .frame(width: Self.width)
        .animation(TransToolsMotion.snappy, value: session.set)
        .animation(TransToolsMotion.snappy, value: session.focusedID)
        .animation(TransToolsMotion.snappy, value: session.tab)
        .animation(TransToolsMotion.snappy, value: session.rewrite)
        .animation(TransToolsMotion.snappy, value: session.translation)
        .animation(TransToolsMotion.snappy, value: session.reply)
    }

    static let translateBlue = Color(red: 0.16, green: 0.45, blue: 0.86)

    private var headerIcon: WritingIcon.Kind {
        switch session.tab {
        case .fix: return .fix
        case .rewrite: return .rewrite
        case .translate: return .translate
        case .reply: return .reply
        }
    }

    private var headerTitle: String {
        switch session.tab {
        case .fix: return "Sửa ngữ pháp và chính tả"
        case .rewrite: return "Viết lại và giọng văn"
        case .translate: return "Dịch nhanh"
        case .reply: return "Soạn trả lời"
        }
    }

    private var focused: Suggestion? {
        session.set.pending.first { $0.id == session.focusedID } ?? session.set.pending.first
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            WritingIcon(kind: headerIcon, size: 26)
                .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: session.tab)
            Text(headerTitle)
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 6)
            if session.tab == .fix, session.set.pendingCount > 1, let focused,
               let index = session.set.pending.firstIndex(where: { $0.id == focused.id }) {
                navigator(index: index, total: session.set.pendingCount)
            }
            Button { coordinator.dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Đóng (Esc)")
            .accessibilityLabel("Đóng")
        }
        .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 8)
    }

    // MARK: Tabs

    private var tabBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                tabButton("Sửa lỗi", tab: .fix, count: session.set.pendingCount)
                tabButton("Viết lại", tab: .rewrite, count: 0)
                tabButton("Dịch", tab: .translate, count: 0)
                tabButton("Trả lời", tab: .reply, count: 0)
                Spacer()
            }
            .padding(.horizontal, 16)
            Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1)
        }
        .padding(.bottom, 10)
    }

    private func tabButton(_ title: String, tab: WritingCheckSession.Tab, count: Int) -> some View {
        let selected = session.tab == tab
        return Button { coordinator.selectTab(tab) } label: {
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color(red: 0.89, green: 0.33, blue: 0.27)))
                    }
                }
                Capsule()
                    .fill(selected ? TransToolsTheme.accent : .clear)
                    .frame(height: 2.5)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tab == .fix ? "Sửa lỗi (⌘1)" : tab == .rewrite ? "Viết lại theo giọng văn (⌘2)"
              : tab == .translate ? "Dịch đoạn đang chọn (⌘3)" : "Soạn câu trả lời cho tin nhắn này (⌘4)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Where the check runs (FR-015) and how the text sounds.
    private var chips: some View {
        HStack(spacing: 6) {
            if let mode = session.modeLabel {
                chip(mode, symbol: session.isOnline ? "cloud.fill" : "lock.fill",
                     tint: session.isOnline ? TransToolsTheme.accentSecondary : TransToolsTheme.accent)
                    .help(session.isOnline ? "Đoạn văn được gửi tới kết nối AI bạn đã chọn để kiểm tra." : "Kiểm tra ngay trên máy, không gửi đi đâu.")
            }
            if let tone = session.tone, session.tab == .fix {
                chip("Giọng \(tone.lowercased())", symbol: "theatermasks.fill", tint: Color(red: 0.58, green: 0.32, blue: 0.82))
                    .help("Giọng văn của cả đoạn")
            }
            Spacer(minLength: 0)
            if session.tab == .fix {
                if session.isChecking && !session.set.suggestions.isEmpty {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text(session.state == .checkingAI ? "AI đang xem…" : "Đang xem thêm…")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                } else if session.canCheckDeeper {
                    Button { coordinator.checkDeeper() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles").font(.system(size: 9, weight: .bold))
                            Text("Kiểm tra sâu hơn")
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(TransToolsTheme.accent)
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(Capsule().strokeBorder(TransToolsTheme.accent.opacity(0.45), lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Hỏi kết nối AI để tìm thêm lỗi, không cần bôi đen lại")
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private func chip(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(tint)
        .padding(.horizontal, 8).padding(.vertical, 3.5)
        .background(Capsule().fill(tint.opacity(0.12)))
    }

    private func navigator(index: Int, total: Int) -> some View {
        HStack(spacing: 2) {
            Button { coordinator.moveFocus(by: -1) } label: { Image(systemName: "chevron.left").frame(width: 18, height: 20) }
                .disabled(index == 0)
                .help("Gợi ý trước (↑)")
            Text("\(index + 1)/\(total)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .frame(minWidth: 26)
            Button { coordinator.moveFocus(by: 1) } label: { Image(systemName: "chevron.right").frame(width: 18, height: 20) }
                .disabled(index == total - 1)
                .help("Gợi ý sau (↓)")
        }
        .buttonStyle(.plain)
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }

    private func noticeRow(_ notice: WritingCheckSession.Notice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: notice.action == .stop ? "hourglass" : "exclamationmark.triangle.fill")
                .foregroundStyle(notice.action == .stop ? Color.secondary : Color.orange)
            Text(notice.text).font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            switch notice.action {
            case .openAISettings:
                Button("Mở Kết nối AI") { coordinator.openAISettings() }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
            case .stop:
                Button("Dừng") { coordinator.stop() }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
            case nil:
                EmptyView()
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: TransToolsRadius.small)
            .fill(notice.action == .stop ? Color.primary.opacity(0.04) : Color.orange.opacity(0.10)))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    // MARK: Preview (when the app gives no text positions, FR-009)

    private var preview: some View {
        Text(previewText)
            .font(.system(size: 12))
            .lineSpacing(2)
            .lineLimit(3)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        .background(RoundedRectangle(cornerRadius: TransToolsRadius.small).fill(Color.primary.opacity(0.04)))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var previewText: AttributedString {
        var text = AttributedString(session.set.text)
        for suggestion in session.set.pending {
            guard let range = Range(suggestion.range, in: session.set.text),
                  let lower = AttributedString.Index(range.lowerBound, within: text),
                  let upper = AttributedString.Index(range.upperBound, within: text) else { continue }
            text[lower..<upper].underlineStyle = Text.LineStyle(pattern: .solid, color: suggestion.kind.color)
            if suggestion.id == session.highlightedID {
                text[lower..<upper].backgroundColor = suggestion.kind.color.opacity(0.25)
            }
        }
        return text
    }

    // MARK: Cards

    @ViewBuilder private var content: some View {
        if session.isChecking && session.set.suggestions.isEmpty {
            CheckingPlaceholder()
                .padding(.horizontal, 12).padding(.bottom, 10)
        } else if session.hasNoMistakes {
            statusCard(title: "Không thấy lỗi", detail: "Đoạn văn đã ổn, bạn có thể gửi đi.")
        } else if let focused {
            VStack(spacing: 8) {
                focusCard(focused)
                let others = session.set.pending.filter { $0.id != focused.id }
                if !others.isEmpty { otherList(others) }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        } else if !session.set.suggestions.isEmpty {
            statusCard(title: "Đã xem hết gợi ý",
                       detail: session.set.acceptedCount > 0
                           ? "Bấm \"Thay vào văn bản\" để dùng bản đã sửa."
                           : "Bạn đã bỏ qua mọi gợi ý.")
        }
    }

    private func statusCard(title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(TransToolsTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(cardBackground(highlighted: false))
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    /// The focused suggestion, shown inside its sentence: ~~original~~ **replacement**.
    private func focusCard(_ suggestion: Suggestion) -> some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(suggestion.kind.color)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 5) {
                    Image(systemName: suggestion.kind.symbol).font(.system(size: 10, weight: .semibold))
                    Text(suggestion.kind.title).font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(suggestion.kind.color)
                .help("Nguồn: \(suggestion.source.label)")

                Text(contextText(for: suggestion))
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)

                if !suggestion.explanation.isEmpty {
                    Text(suggestion.explanation)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                let repeats = WritingMistakeLog.shared.count(for: suggestion)
                if repeats > 0 {
                    Label("Bạn đã sửa lỗi này \(repeats) lần", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange)
                        .help("Lặp lại \(WritingMistakeLog.notebookThreshold) lần thì lỗi được thêm vào Sổ tay để ôn.")
                }

                HStack(spacing: 4) {
                    Button("Nhận") { coordinator.accept(suggestion.id) }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.regular.height))
                        .help("Nhận gợi ý (Return)")
                    Button { coordinator.ignore(suggestion.id) } label: {
                        Text("Bỏ qua")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: TransToolsControlSize.regular.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Bỏ qua (Delete)")
                }
                .padding(.top, 1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(highlighted: true))
        .onHover { inside in
            if inside { session.hoveredID = suggestion.id } else if session.hoveredID == suggestion.id { session.hoveredID = nil }
        }
        .transition(.opacity.combined(with: .move(edge: .trailing)))
        .id(suggestion.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(suggestion.kind.title): \(suggestion.original) thành \(suggestion.replacement.isEmpty ? "bỏ" : suggestion.replacement)")
    }

    /// The sentence around the suggestion with the fix shown in place, trimmed to about
    /// 70 characters on each side of it.
    private func contextText(for suggestion: Suggestion) -> AttributedString {
        let ns = session.set.text as NSString
        let sentence = WritingTextSplitter.sentenceRanges(in: session.set.text)
            .first { NSLocationInRange(suggestion.range.location, $0) } ?? suggestion.range
        let room = 70
        var lower = sentence.location
        var upper = max(NSMaxRange(sentence), NSMaxRange(suggestion.range))
        var leading = false, trailing = false
        if suggestion.range.location - lower > room { lower = suggestion.range.location - room; leading = true }
        if upper - NSMaxRange(suggestion.range) > room { upper = NSMaxRange(suggestion.range) + room; trailing = true }
        let before = ns.substring(with: NSRange(location: lower, length: suggestion.range.location - lower))
            .trimmingCharacters(in: .newlines)
        let after = ns.substring(with: NSRange(location: NSMaxRange(suggestion.range), length: upper - NSMaxRange(suggestion.range)))
            .trimmingCharacters(in: .whitespacesAndNewlines.subtracting(.whitespaces))

        var text = AttributedString((leading ? "…" : "") + before)
        text.foregroundColor = .primary.opacity(0.85)

        var original = AttributedString(suggestion.original)
        original.strikethroughStyle = Text.LineStyle(pattern: .solid, color: suggestion.kind.color)
        original.foregroundColor = .secondary
        text += original

        if !suggestion.replacement.isEmpty {
            var replacement = AttributedString(" " + suggestion.replacement + " ")
            replacement.foregroundColor = TransToolsTheme.accent
            replacement.backgroundColor = TransToolsTheme.accent.opacity(0.14)
            replacement.font = .system(size: 14, weight: .semibold)
            text += AttributedString(" ") + replacement
        }

        var rest = AttributedString(after + (trailing ? "…" : ""))
        rest.foregroundColor = .primary.opacity(0.85)
        text += rest
        return text
    }

    @ViewBuilder private func otherList(_ others: [Suggestion]) -> some View {
        if others.count <= 4 {
            otherRows(others)
                .background(RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous).fill(Color.primary.opacity(0.035)))
        } else {
            ScrollView { otherRows(others) }
                .frame(maxHeight: 132)
                .background(RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous).fill(Color.primary.opacity(0.035)))
        }
    }

    private func otherRows(_ others: [Suggestion]) -> some View {
            VStack(spacing: 2) {
                ForEach(others) { suggestion in
                    OtherSuggestionRow(suggestion: suggestion, highlighted: suggestion.id == session.hoveredID) {
                        coordinator.focus(suggestion.id)
                    }
                    .onHover { inside in
                        if inside { session.hoveredID = suggestion.id } else if session.hoveredID == suggestion.id { session.hoveredID = nil }
                    }
                }
            }
            .padding(4)
    }

    private func cardBackground(highlighted: Bool) -> some View {
        RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous)
            .fill(TransToolsTheme.cardSurface.opacity(highlighted ? 0.96 : 0.75))
            .overlay(
                RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
            .shadow(color: .black.opacity(highlighted ? 0.08 : 0), radius: 6, y: 2)
    }

    // MARK: Rewrite (User Story 3)

    static let tonePurple = Color(red: 0.58, green: 0.32, blue: 0.82)

    @ViewBuilder private var rewriteContent: some View {
        Group {
            if let lock = session.aiLock {
                lockCard(lock)
            } else {
                switch session.rewrite {
                case .idle:
                    VStack(alignment: .leading, spacing: 10) {
                        toneCard
                        targetGrid
                    }
                case .loading(let target):
                    RewritePlaceholder(target: target)
                case .ready(let result):
                    VStack(alignment: .leading, spacing: 8) {
                        rewriteCard(result)
                        otherTargets(than: result.target)
                    }
                case .failed(let target, let message):
                    failedCard(target: target, message: message)
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    /// The tone of the whole text (FR-017).
    private var toneCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(LinearGradient(colors: [Self.tonePurple.opacity(0.55), Self.tonePurple], startPoint: .top, endPoint: .bottom))
                        .frame(width: 10, height: 10)
                    Text("Giọng văn hiện tại").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Text(session.tone ?? (session.isChecking ? "Đang nhận diện…" : "Chưa rõ"))
                    .font(.system(size: 17, weight: .semibold))
            }
            Spacer()
            Image(systemName: "theatermasks.fill")
                .font(.system(size: 17))
                .foregroundStyle(Self.tonePurple)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Self.tonePurple.opacity(0.12)))
        }
        .padding(12)
        .background(cardBackground(highlighted: true))
    }

    private var targetGrid: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Viết lại theo kiểu").font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                .padding(.leading, 2)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(RewriteTarget.styles) { target in
                    Button { coordinator.rewrite(target) } label: {
                        HStack(spacing: 9) {
                            Image(systemName: target.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Self.tonePurple)
                                .frame(width: 28, height: 28)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Self.tonePurple.opacity(0.12)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(target.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.primary)
                                Text(target.detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(cardBackground(highlighted: false))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Viết lại: \(target.detail.lowercased()) (phím \((RewriteTarget.styles.firstIndex(of: target) ?? 0) + 1))")
                }
            }
        }
    }

    private func rewriteCard(_ result: RewriteResult) -> some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5).fill(Self.tonePurple).frame(width: 3)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: result.target.symbol).font(.system(size: 10, weight: .semibold))
                    Text(result.target.title).font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                    diffToggle
                }
                .foregroundStyle(Self.tonePurple)

                if result.diff.allSatisfy({ $0.kind == .same }) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.square.fill").font(.system(size: 16)).foregroundStyle(TransToolsTheme.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Đoạn văn đã ổn").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(TransToolsTheme.accent)
                            Text("Muốn bản khác, hãy chọn một kiểu viết lại bên dưới.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                    }
                }

                let body = Text(session.showsRewriteDiff ? diffText(result.diff) : AttributedString(result.text))
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if result.text.count > 600 {
                    ScrollView { body.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 220)
                } else {
                    body
                }

                HStack(spacing: 4) {
                    Button("Dùng bản này") { coordinator.useRewrite() }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.regular.height))
                        .help("Thay đoạn đang chọn bằng bản này (Return)")
                    Button { coordinator.backFromRewrite() } label: {
                        Text("Quay lại")
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: TransToolsControlSize.regular.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Chọn kiểu khác (Esc)")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(highlighted: true))
    }

    /// "Thay đổi" shows the diff against the original, "Bản mới" the clean rewrite.
    private var diffToggle: some View {
        HStack(spacing: 0) {
            ForEach([true, false], id: \.self) { diff in
                let selected = session.showsRewriteDiff == diff
                Button { session.showsRewriteDiff = diff } label: {
                    Text(diff ? "Thay đổi" : "Bản mới")
                        .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(selected ? TransToolsTheme.cardSurface : .clear)
                            .shadow(color: .black.opacity(selected ? 0.08 : 0), radius: 1.5, y: 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    private func diffText(_ diff: [DiffToken]) -> AttributedString {
        var text = AttributedString()
        for (index, token) in diff.enumerated() {
            if index > 0 { text += AttributedString(" ") }
            var piece = AttributedString(token.text)
            switch token.kind {
            case .same:
                piece.foregroundColor = .primary.opacity(0.85)
            case .removed:
                piece.foregroundColor = .secondary
                piece.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Color(red: 0.89, green: 0.33, blue: 0.27))
            case .inserted:
                piece.foregroundColor = Self.tonePurple
                piece.backgroundColor = Self.tonePurple.opacity(0.12)
                piece.font = .system(size: 13.5, weight: .semibold)
            }
            text += piece
        }
        return text
    }

    private func otherTargets(than current: RewriteTarget) -> some View {
        HStack(spacing: 6) {
            Text("Thử kiểu khác").font(.system(size: 11)).foregroundStyle(.secondary)
            ForEach(RewriteTarget.styles.filter { $0 != current }) { target in
                Button { coordinator.rewrite(target) } label: {
                    Text(target.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Self.tonePurple)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(Self.tonePurple.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 2)
    }

    /// Without a ready AI connection the rewrite part says so (spec US3 scenario 3).
    private func lockCard(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").foregroundStyle(Self.tonePurple)
                Text("Cần kết nối AI để viết lại").font(.system(size: 13, weight: .semibold))
            }
            Text(reason).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Mở Kết nối AI") { coordinator.openAISettings() }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                .padding(.top, 2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(highlighted: true))
    }

    private func failedCard(target: RewriteTarget, message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                Button("Thử lại") { coordinator.rewrite(target) }
                    .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                Button("Quay lại") { coordinator.backFromRewrite() }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(highlighted: true))
    }

    // MARK: Translate

    @ViewBuilder private var translateContent: some View {
        Group {
            switch session.translation {
            case .idle, .loading:
                TranslatePlaceholder(target: { if case .loading(let t) = session.translation { return t }; return nil }())
            case .ready(let result):
                translationCard(result)
            case .failed(let target, let message):
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(message).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Thử lại") { coordinator.translate(to: target) }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(cardBackground(highlighted: true))
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 10)
    }

    private func translationCard(_ result: WritingCheckSession.Translation) -> some View {
        let original = session.selection.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5).fill(Self.translateBlue).frame(width: 3)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(result.source.displayName)
                    Image(systemName: "arrow.right").font(.system(size: 9, weight: .bold))
                    Menu {
                        ForEach(AppLanguage.allCases.filter { $0 != result.source && $0 != .englishIndia }) { language in
                            Button(language.displayName) { coordinator.translate(to: language) }
                        }
                    } label: {
                        Text(result.target.displayName)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Dịch sang ngôn ngữ khác")
                    Spacer()
                    if result.source == .english {
                        iconButton("speaker.wave.2.fill", help: "Đọc câu gốc") { VocabularyManager.shared.speak(original) }
                    }
                    if result.target == .english {
                        iconButton("speaker.wave.2.fill", help: "Đọc bản dịch") { VocabularyManager.shared.speak(result.text) }
                    }
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Self.translateBlue)

                if session.isShortText {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(original).font(.system(size: 15, weight: .semibold)).textSelection(.enabled)
                        if !result.phonetic.isEmpty {
                            Text(result.phonetic).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
                        }
                    }
                }

                let body = Text(result.text)
                    .font(.system(size: session.isShortText ? 14.5 : 13.5, weight: session.isShortText ? .medium : .regular))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if result.text.count > 600 {
                    ScrollView { body.frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 240)
                } else {
                    body
                }

                if !session.isShortText {
                    Text(original)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .textSelection(.enabled)
                }

                HStack(spacing: 6) {
                    if session.canReplace {
                        Button("Thay vào văn bản") { coordinator.useTranslation() }
                            .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.regular.height))
                            .help("Thay đoạn đang chọn bằng bản dịch (Return)")
                    }
                    Button("Sao chép") { coordinator.copyTranslation() }
                        .buttonStyle(TransToolsActionButtonStyle(prominent: !session.canReplace, height: TransToolsControlSize.regular.height))
                        .help(session.canReplace ? "Chép bản dịch" : "Chép bản dịch (Return)")
                    if session.isShortText {
                        SaveWordButton(word: original) { coordinator.toggleSaveWord() }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground(highlighted: true))
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 24, height: 22)
                .background(Circle().fill(Self.translateBlue.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if session.set.pendingCount > 1 {
                Button("Nhận tất cả (\(session.set.pendingCount))") { coordinator.acceptAll() }
                    .buttonStyle(TransToolsActionButtonStyle(height: TransToolsControlSize.compact.height))
                    .help("Nhận mọi gợi ý (⌘A)")
            }
            Spacer()
            if session.set.acceptedCount > 0 {
                Text("Đã nhận \(session.set.acceptedCount)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Button("Thay vào văn bản") { coordinator.applyToText() }
                .buttonStyle(TransToolsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                .disabled(session.set.acceptedCount == 0)
                .help("Đưa bản đã sửa về ứng dụng (⌘Return)")
        }
        .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 10)
    }
}

/// One waiting suggestion: dot, ~~original~~ → replacement. Clicking it brings it to the card.
private struct OtherSuggestionRow: View {
    let suggestion: Suggestion
    let highlighted: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Circle().fill(suggestion.kind.color).frame(width: 6, height: 6)
                Text(suggestion.original)
                    .strikethrough(true, color: suggestion.kind.color.opacity(0.7))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                Text(suggestion.replacement.isEmpty ? "(bỏ)" : suggestion.replacement)
                    .fontWeight(.semibold)
                    .foregroundStyle(TransToolsTheme.accent)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(suggestion.kind.title).font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            .font(.system(size: 12.5))
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(highlighted ? 0.06 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Xem gợi ý này")
    }
}

/// Grey bars while the first answer is on its way.
private struct CheckingPlaceholder: View {
    @State private var dim = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5).fill(TransToolsTheme.accent.opacity(0.5)).frame(width: 3)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Đang kiểm tra…").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(TransToolsTheme.accent)
                }
                bar(width: 300)
                bar(width: 220)
                bar(width: 90).padding(.top, 3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous).fill(TransToolsTheme.cardSurface.opacity(0.75)))
        .opacity(dim ? 0.55 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
        }
    }

    private func bar(width: CGFloat) -> some View {
        Capsule().fill(Color.primary.opacity(0.1)).frame(width: width, height: 9)
    }
}

/// "Lưu từ" / "Đã lưu", following the vocabulary list.
private struct SaveWordButton: View {
    let word: String
    let action: () -> Void
    @ObservedObject private var vocabulary = VocabularyManager.shared

    var body: some View {
        let saved = vocabulary.items.contains { $0.word.lowercased() == word.lowercased() }
        Button(action: action) {
            Label(saved ? "Đã lưu" : "Lưu từ", systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 8)
                .frame(height: TransToolsControlSize.regular.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(saved ? WritingPopoverView.translateBlue : .secondary)
        .help(saved ? "Bỏ khỏi sổ từ vựng" : "Lưu vào sổ từ vựng")
    }
}

/// Placeholder bars while a translation is on its way.
private struct TranslatePlaceholder: View {
    let target: AppLanguage?
    @State private var dim = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5).fill(WritingPopoverView.translateBlue.opacity(0.5)).frame(width: 3)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(target.map { "Đang dịch sang \($0.displayName.lowercased())…" } ?? "Đang dịch…")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WritingPopoverView.translateBlue)
                }
                ForEach([300, 250, 160], id: \.self) { width in
                    Capsule().fill(Color.primary.opacity(0.1)).frame(width: CGFloat(width), height: 9)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous).fill(TransToolsTheme.cardSurface.opacity(0.75)))
        .opacity(dim ? 0.55 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

/// Placeholder bars while a rewrite is on its way.
private struct RewritePlaceholder: View {
    let target: RewriteTarget
    @State private var dim = false

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            RoundedRectangle(cornerRadius: 1.5).fill(WritingPopoverView.tonePurple.opacity(0.5)).frame(width: 3)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Đang viết lại · \(target.title)…")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(WritingPopoverView.tonePurple)
                }
                ForEach([300, 250, 280, 120], id: \.self) { width in
                    Capsule().fill(Color.primary.opacity(0.1)).frame(width: CGFloat(width), height: 9)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: TransToolsRadius.medium, style: .continuous).fill(TransToolsTheme.cardSurface.opacity(0.75)))
        .opacity(dim ? 0.55 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

// MARK: - Reply

private extension WritingPopoverView {
    static let replyPink = Color(red: 0.78, green: 0.29, blue: 0.68)

    var replyContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The message being answered.
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(Self.replyPink.opacity(0.5)).frame(width: 3)
                Text(session.selection.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)

            TextField("Ý bạn muốn trả lời (tiếng Việt cũng được), ví dụ: đồng ý, thứ Sáu gửi bản cuối",
                      text: $session.replyIntent, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(2...4)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
                .onSubmit { coordinator.composeReply() }

            HStack(spacing: 6) {
                ForEach(ReplyTone.allCases) { tone in
                    let selected = session.replyTone == tone
                    Button { session.replyTone = tone } label: {
                        Text(tone.title)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.75))
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(Capsule().fill(selected ? Self.replyPink : Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer()
                Button { coordinator.composeReply() } label: {
                    Label(replyButtonTitle, systemImage: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(Capsule().fill(Self.replyPink))
                }
                .buttonStyle(.plain)
                .disabled(session.reply == .loading)
                .help("Soạn câu trả lời (⌘Return)")
            }

            switch session.reply {
            case .idle:
                EmptyView()
            case .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Đang soạn…").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            case .failed(let message):
                Text(message).font(.system(size: 12)).foregroundStyle(.orange)
            case .ready(let draft):
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.text)
                        .font(.system(size: 13.5))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    if !draft.meaning.isEmpty, draft.meaning != draft.text {
                        Text(draft.meaning)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        Button { coordinator.copyReply() } label: {
                            Label("Sao chép", systemImage: "doc.on.doc")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12).frame(height: 26)
                                .background(Capsule().fill(TransToolsTheme.accent))
                        }
                        .buttonStyle(.plain)
                        .help("Sao chép câu trả lời (⌘Return)")
                        Button { VocabularyManager.shared.speak(draft.text) } label: {
                            Image(systemName: "speaker.wave.2.fill").font(.system(size: 12))
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .accessibilityLabel("Đọc to")
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Self.replyPink.opacity(0.07)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    var replyButtonTitle: String {
        if case .ready = session.reply { return "Soạn lại" }
        return "Soạn trả lời"
    }
}
