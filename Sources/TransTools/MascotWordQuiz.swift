import AppKit
import SharedCore
import SwiftUI

/// Picks and paces the words the mascot asks about. Pure, so it can be tested.
enum MascotWordQuizRules {
    static let enabledKey = "MascotWordQuizEnabled"
    static let minutesKey = "MascotWordQuizMinutes"
    static let lastShownKey = "MascotWordQuizLastShown"
    static let streakKey = "MascotWordQuizStreak"
    static let streakDayKey = "MascotWordQuizStreakDay"
    static let defaultMinutes = 30
    static let intervals = [15, 30, 60, 120]

    /// The word to ask: the longest-overdue due word first, then the unmastered word reviewed
    /// least recently; nil when there is nothing left to practise.
    static func pick(from items: [VocabularyItem], now: Date = Date()) -> VocabularyItem? {
        let candidates = items.filter { !$0.isMastered && !$0.word.trimmingCharacters(in: .whitespaces).isEmpty }
        let due = candidates.filter { ($0.dueAt ?? .distantPast) <= now }
        if let first = due.min(by: { ($0.dueAt ?? .distantPast) < ($1.dueAt ?? .distantPast) }) { return first }
        return candidates.min(by: { ($0.lastReviewedAt ?? .distantPast) < ($1.lastReviewedAt ?? .distantPast) })
    }

    /// Whether enough time has passed since the last question.
    static func isTime(lastShown: Date?, minutes: Int, now: Date = Date()) -> Bool {
        guard let lastShown else { return true }
        return now.timeIntervalSince(lastShown) >= Double(max(minutes, 5)) * 60
    }

    /// Days in a row with at least one answer: the same day keeps it, the next day adds one,
    /// a gap starts again at one.
    static func nextStreak(current: Int, lastDay: Date?, now: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let lastDay else { return 1 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastDay),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0: return max(current, 1)
        case 1: return current + 1
        default: return 1
        }
    }
}

/// Every so often, while the mascot is idle on screen, a small card above its head asks one
/// word from the notebook: reveal the meaning, then say how well it was remembered. Answers
/// go into the notebook's spaced repetition and keep a daily streak.
@MainActor
final class MascotWordQuizController: ObservableObject {
    static let shared = MascotWordQuizController()

    @Published private(set) var item: VocabularyItem?
    @Published var revealed = false
    @Published private(set) var streak = UserDefaults.standard.integer(forKey: MascotWordQuizRules.streakKey)

    private weak var model: MeetingModel?
    private var panel: NSPanel?
    private var timer: Timer?
    private var autoHide: DispatchWorkItem?
    private var interacted = false

    func connect(_ model: MeetingModel) {
        guard self.model == nil else { return }
        self.model = model
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private var defaults: UserDefaults { .standard }
    var isEnabled: Bool { defaults.object(forKey: MascotWordQuizRules.enabledKey) as? Bool ?? true }

    private func tick() {
        guard isEnabled, panel?.isVisible != true, let model else { return }
        let minutes = defaults.object(forKey: MascotWordQuizRules.minutesKey) as? Int ?? MascotWordQuizRules.defaultMinutes
        let last = defaults.object(forKey: MascotWordQuizRules.lastShownKey) as? Date
        // Only when the mascot is idle: never over a meeting, its menu, subtitles or a bubble.
        guard MascotWordQuizRules.isTime(lastShown: last, minutes: minutes),
              model.isFloatingMascotVisible, model.mascotWindow?.isVisible == true,
              !model.running, !model.busy, !model.isMascotQuickMenuPresented, !model.isBubbleVisible,
              !model.mascotQuickSubtitle.isVisible else { return }
        show(automatic: true)
    }

    /// Asks a word now (from the right-click menu), or tells the user the notebook is empty.
    func show(automatic: Bool = false) {
        guard let model else { return }
        guard let next = MascotWordQuizRules.pick(from: VocabularyManager.shared.items) else {
            if !automatic { AppHostBridge.notify("Sổ tay chưa có từ nào cần ôn.", isError: false) }
            return
        }
        defaults.set(Date(), forKey: MascotWordQuizRules.lastShownKey)
        item = next
        revealed = false
        interacted = false
        if !automatic { model.showFloatingMascot() }
        presentPanel()
        scheduleAutoHide(after: automatic ? 25 : 60)
    }

    func reveal() {
        interacted = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { revealed = true }
        if let word = item?.word { VocabularyManager.shared.speak(word) }
    }

    func speak() {
        interacted = true
        if let word = item?.word { VocabularyManager.shared.speak(word) }
    }

    func answer(_ grade: VocabularyManager.SRSGrade) {
        guard let item else { return }
        VocabularyManager.shared.review(itemId: item.id, grade: grade)
        let lastDay = defaults.object(forKey: MascotWordQuizRules.streakDayKey) as? Date
        streak = MascotWordQuizRules.nextStreak(current: streak, lastDay: lastDay)
        defaults.set(streak, forKey: MascotWordQuizRules.streakKey)
        defaults.set(Date(), forKey: MascotWordQuizRules.streakDayKey)
        PanelAnnouncer.announce(grade == .again ? "Sẽ hỏi lại sớm" : "Đã ghi nhớ")
        hide()
    }

    func turnOff() {
        defaults.set(false, forKey: MascotWordQuizRules.enabledKey)
        hide()
    }

    func hide() {
        autoHide?.cancel(); autoHide = nil
        if let panel { panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
    }

    private func scheduleAutoHide(after seconds: Double) {
        autoHide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.interacted else { return }
            self.hide()
        }
        autoHide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func presentPanel() {
        guard let model, let mascot = model.mascotWindow else { return }
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 150),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.title = "Ôn từ cùng \(MascotIdentity.name)"
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isOpaque = false; window.backgroundColor = .clear
            window.hasShadow = true; window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: MascotWordQuizCard(quiz: self))
            panel = window
        }
        guard let panel else { return }
        if panel.parent !== mascot {
            panel.parent?.removeChildWindow(panel)
            mascot.addChildWindow(panel, ordered: .above)
        }
        let size = CGSize(width: 300, height: 156)
        let screen = mascot.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? mascot.frame
        let head = model.mascotHeadBounds
        let headX = mascot.frame.minX + (head?.midX ?? mascot.frame.width / 2)
        let headTop = head.map { mascot.frame.maxY - $0.minY } ?? (mascot.frame.minY + 120)
        var frame = CGRect(x: headX - size.width / 2, y: headTop + 6, width: size.width, height: size.height)
        if frame.maxY > screen.maxY - 8 {
            let feet = head.map { mascot.frame.maxY - $0.maxY } ?? mascot.frame.minY
            frame.origin.y = feet - size.height - 6
        }
        frame.origin.x = min(max(frame.minX, screen.minX + 8), screen.maxX - size.width - 8)
        frame.origin.y = min(max(frame.minY, screen.minY + 8), screen.maxY - size.height - 8)
        panel.setFrame(frame, display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }
        PanelAnnouncer.announce("\(MascotIdentity.name) hỏi: \(item?.word ?? "")")
    }
}

private struct MascotWordQuizCard: View {
    @ObservedObject var quiz: MascotWordQuizController
    private var ink: Color { TransToolsSurface.glassText.color }
    private var secondary: Color { TransToolsSurface.glassSecondaryText.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(LinearGradient(colors: [.orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)))
                Text("\(MascotIdentity.name) hỏi nhanh").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(secondary)
                if quiz.streak > 0 {
                    Text("🔥 \(quiz.streak) ngày")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6).frame(height: 18)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                        .foregroundStyle(.orange)
                        .help("Số ngày liên tiếp bạn ôn từ")
                }
                Spacer()
                Menu {
                    Button("Tắt nhắc ôn từ") { quiz.turnOff() }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 20, height: 20)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(secondary)
                Button { quiz.hide() } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 20, height: 20)
                        .background(Circle().fill(ink.opacity(0.07)))
                }
                .buttonStyle(.plain).foregroundStyle(secondary)
                .accessibilityLabel("Đóng")
            }
            if let item = quiz.item {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.word).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if !item.phonetic.isEmpty {
                        Text(item.phonetic).font(.system(size: 12)).foregroundStyle(secondary).lineLimit(1)
                    }
                    Button { quiz.speak() } label: { Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)) }
                        .buttonStyle(.plain).foregroundStyle(TransToolsTheme.accent)
                        .accessibilityLabel("Nghe phát âm")
                    Spacer(minLength: 0)
                }
                if quiz.revealed {
                    Text(item.meaning).font(.system(size: 13)).foregroundStyle(ink).lineLimit(2)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    HStack(spacing: 6) {
                        gradeButton("Quên", .again, .red)
                        gradeButton("Khó", .hard, .orange)
                        gradeButton("Nhớ", .good, TransToolsTheme.accent)
                    }
                } else {
                    Text("Bạn còn nhớ nghĩa của từ này không?").font(.system(size: 12)).foregroundStyle(secondary)
                    Button { quiz.reveal() } label: {
                        Text("Xem nghĩa").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 28)
                            .background(Capsule().fill(TransToolsTheme.accent))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(12)
        .frame(width: 300, height: 156, alignment: .top)
        .background { GlassPanelBackground(cornerRadius: 16) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ôn từ cùng \(MascotIdentity.name)")
    }

    private func gradeButton(_ title: String, _ grade: VocabularyManager.SRSGrade, _ tint: Color) -> some View {
        Button { quiz.answer(grade) } label: {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(Capsule().fill(tint.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}
