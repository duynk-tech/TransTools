import SharedCore
import SwiftUI
import AppKit

enum SettingsSection: Int, CaseIterable, Identifiable {
    /// Order in the settings sidebar.
    static let sidebarOrder: [SettingsSection] = [.translation, .aiModels, .modelStore, .chipchip, .speech, .permissions, .system, .storage, .backup]

    case translation = 0
    case aiModels = 1
    case chipchip = 2
    case speech = 3
    case permissions = 4
    case system = 5
    case storage = 6
    case personalVoice = 7
    case modelStore = 8
    case backup = 9

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .translation: return "Dịch & Phụ đề"
        case .aiModels: return "AI & Kết nối"
        case .chipchip: return "\(MascotIdentity.name) & Sức khỏe"
        case .speech: return "Giọng đọc & Phát âm"
        case .modelStore: return "Mô hình AI"
        case .backup: return "Sao lưu & iCloud"
        case .personalVoice: return "Giọng của tôi"
        case .permissions: return "Quyền & Phím tắt"
        case .storage: return "Lưu trữ & Dữ liệu"
        case .system: return "Hệ thống & Cập nhật"
        }
    }

    var subtitle: String {
        switch self {
        case .translation: return "Chuyên ngành, công cụ dịch, nhận dạng giọng nói & thuật ngữ"
        case .aiModels: return "Apple Intelligence, API key nhà cung cấp & máy chủ AI riêng"
        case .chipchip: return "Trợ lý nổi, nhân vật & nhắc nhở giải lao Pomodoro"
        case .speech: return "Giọng tự nhiên Offline, giọng AI trực tuyến & phát âm"
        case .modelStore: return "Cài đặt, giọng đọc và dung lượng mô hình Offline"
        case .backup: return "Tự sao lưu mã hoá lên iCloud Drive và khôi phục"
        case .personalVoice: return "Bản thu gốc & hồ sơ giọng theo mô hình"
        case .permissions: return "Trạng thái cấp quyền & danh sách phím tắt"
        case .storage: return "Mô hình đã cài, học liệu offline & cache"
        case .system: return "Tự khởi động cùng Mac & kiểm tra phiên bản mới"
        }
    }

    /// One filled SF Symbol per section, drawn white on `badgeColor`.
    var icon: String {
        switch self {
        case .translation: return "captions.bubble.fill"
        case .aiModels: return "sparkles"
        case .chipchip: return "face.smiling.inverse"
        case .speech: return "waveform"
        case .modelStore: return "cpu.fill"
        case .backup: return "icloud.fill"
        case .personalVoice: return "person.wave.2.fill"
        case .permissions: return "hand.raised.fill"
        case .storage: return "internaldrive.fill"
        case .system: return "gearshape.fill"
        }
    }

    /// Badge colour in the sidebar; each neighbour differs so the list scans at a glance.
    var badgeColor: Color {
        switch self {
        case .translation: return Color(red: 0.13, green: 0.56, blue: 0.48)
        case .aiModels: return .purple
        case .modelStore: return .indigo
        case .chipchip: return .orange
        case .speech: return .pink
        case .permissions: return .blue
        case .system: return .gray
        case .storage: return Color(red: 0.20, green: 0.56, blue: 0.74)
        case .backup: return Color(red: 0.27, green: 0.62, blue: 0.96)
        case .personalVoice: return .orange
        }
    }
}

// MARK: - Main Settings Dashboard View (Full Page Workspace)

struct SettingsDashboardView: View {
    @ObservedObject var model: MeetingModel
    @AppStorage(SnowfallOverlay.settingKey) private var snowfallEnabled = false
    @AppStorage(MascotWordQuizRules.enabledKey) private var wordQuizEnabled = true
    @AppStorage(MascotWordQuizRules.minutesKey) private var wordQuizMinutes = MascotWordQuizRules.defaultMinutes
    @AppStorage(MascotMenuStyle.defaultsKey) private var mascotMenuStyle = MascotMenuStyle.ring.rawValue
    private var activeSection: SettingsSection { SettingsSection(rawValue: model.activeSettingsSection) ?? .translation }
    @State private var hotkeyRevision = 0
    @State private var routerRevision = 0
    @State private var speechEngineRevision = 0
    private var speechAnalyzerSupported: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
                switch activeSection {
                case .translation:
                    translationSettingsSection
                case .aiModels:
                    aiModelsSettingsSection
                case .chipchip:
                    chipchipSettingsSection
                case .speech:
                    speechSettingsSection
                case .modelStore:
                    ModelStoreView()
                case .personalVoice:
                    PersonalVoiceSettingsView()
                case .permissions:
                    permissionsSettingsSection
                case .storage:
                    StorageSettingsView(model: model)
                case .backup:
                    BackupSettingsView()
                case .system:
                    systemSettingsSection
                }
            }
            .frame(maxWidth: SettingsMetrics.contentMaxWidth, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SettingsPalette.page)
        .onAppear {
            if model.selectedSettingsSection > 0, let target = SettingsSection(rawValue: model.selectedSettingsSection) {
                model.activeSettingsSection = target.rawValue
                model.selectedSettingsSection = 0
            }
            model.checkAllPermissions()
        }
        .onChange(of: model.selectedSettingsSection) { _, newSec in
            if newSec > 0, let target = SettingsSection(rawValue: newSec) {
                model.activeSettingsSection = target.rawValue
                model.selectedSettingsSection = 0
            }
        }
    }

    // MARK: - Section 1: Translation & Subtitles
    private var translationSettingsSection: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Chuyên ngành & Ngữ cảnh",
                          footer: "Chọn chuyên ngành để AI hiểu thuật ngữ và cách diễn đạt phù hợp với công việc của bạn.") {
                SettingsRow("Chuyên ngành",
                            subtitle: model.domainSpecialty == .developer
                                ? "Giữ nguyên PR, commit, deploy, refactor, bug, staging…"
                                : "Phong cách trang trọng, lịch sự cho đối tác và cuộc họp kinh doanh.") {
                    TransToolsPickerMenu(title: "Chuyên ngành", selection: $model.domainSpecialty,
                                         current: model.domainSpecialty.title, icon: model.domainSpecialty.icon, size: .compact) {
                        ForEach(DomainSpecialty.allCases) { domain in
                            Label(domain.title, systemImage: domain.icon).tag(domain)
                        }
                    }
                }
            }

            SettingsGroup("Nhịp dịch cuộc họp",
                          footer: "Tiếng gốc hiện ngay. Bản dịch chờ câu ngắt khoảng 0,08 / 0,12 / 0,45 giây; cụm rất ngắn chờ 0,12 / 0,18 / 0,45 giây để giữ đủ ngữ cảnh. Khi nói liên tục, app bắt đầu dịch sau tối đa 0,25 / 0,45 / 1 giây; chưa gồm thời gian Apple Translate xử lý.") {
                SettingsToggleRow("Dịch sớm câu đang nói",
                                  subtitle: "Bật: bản dịch tạm hiện ngay khi câu còn đang nói và được thay bằng bản dịch cuối khi câu chốt. Tắt: chỉ dịch câu đã chốt, chữ dịch không nhảy.",
                                  isOn: $model.earlyTranslation)
                SettingsDivider()
                SettingsRow("Độ trễ bản dịch") {
                    Picker("Độ trễ bản dịch", selection: $model.liveTranslationPacing) {
                        ForEach(LiveTranslationPacing.allCases) { mode in Text(mode.title).tag(mode) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 300)
                }
            }

            SettingsGroup("Bộ máy dịch thuật chính") {
                SettingsChoiceRow(
                    title: "Translate · Trên thiết bị",
                    subtitle: "Dịch trên thiết bị. Dùng Offline sau khi tải cặp ngôn ngữ được hỗ trợ.",
                    icon: "apple.logo", iconColor: .gray,
                    isSelected: model.provider == .apple
                ) {
                    model.setProvider(.apple)
                }
                SettingsDivider.afterIcon
                SettingsChoiceRow(
                    title: "Google Dịch (Miễn phí)",
                    subtitle: "Nhanh chóng, ổn định, hỗ trợ dịch tự động đa ngôn ngữ.",
                    icon: "bolt.fill", iconColor: .blue,
                    isSelected: model.provider == .free
                ) {
                    model.setProvider(.free)
                }
                SettingsDivider.afterIcon
                SettingsChoiceRow(
                    title: "AI Ngữ cảnh (AIRouter · \(AIRouter.activeDescription(for: .quick)))",
                    subtitle: "Áp dụng prompt chuyên ngành, thuật ngữ & song song streaming từ model đã chọn trong mục AI & Kết nối.",
                    icon: "sparkles", iconColor: .purple,
                    isSelected: model.provider != .apple && model.provider != .free
                ) {
                    if let ref = AIRouter.availability(for: .quick).model {
                        if let legacy = AIProvider(rawValue: ref.connectionID) {
                            model.setProvider(legacy)
                        } else {
                            model.setProvider(.onDevice)
                        }
                    } else {
                        model.activeSettingsSection = SettingsSection.aiModels.rawValue
                    }
                }
            }

            SettingsGroup("Engine nhận dạng giọng nói") {
                SettingsToggleRow(
                    "Dùng engine mới của Apple (SpeechAnalyzer · thử nghiệm)",
                    subtitle: speechAnalyzerSupported
                        ? "Chạy trên máy, không giới hạn 1 phút mỗi phiên, chính xác hơn với hội thoại dài. Lần đầu bật, model của ngôn ngữ nguồn được tải ngầm; cuộc họp tiếp theo sẽ dùng engine mới. Gặp lỗi sẽ tự quay về engine cũ."
                        : "Cần macOS 26 trở lên.",
                    isOn: Binding(
                        get: { UserDefaults.standard.bool(forKey: LiveSpeech.analyzerPreferenceKey) },
                        set: { enabled in
                            UserDefaults.standard.set(enabled, forKey: LiveSpeech.analyzerPreferenceKey)
                            speechEngineRevision += 1
                            if enabled, #available(macOS 26.0, *) {
                                SpeechAnalyzerBackend.prepareInBackground(model.sourceLanguage.speechLocale)
                            }
                        }
                    )
                )
                .disabled(!speechAnalyzerSupported)
                .id(speechEngineRevision)
            }

            // Meeting glossary (FR-023, contracts/glossary.md)
            SettingsGroup("Bảng thuật ngữ cuộc họp") {
                GlossaryEditorView(model: model)
                    .padding(SettingsMetrics.rowInset)
            }
        }
    }

    // MARK: - Section 2: AI Models & Keys
    private var aiModelsSettingsSection: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Định tuyến AI hiện tại (AIRouter)",
                          footer: "Mọi API key đều được mã hóa AES-GCM bằng CryptoKit và lưu an toàn ngay trên máy của bạn.") {
                ForEach(Array(AITask.allCases.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { SettingsDivider() }
                    SettingsRow(task.title) {
                        Text(AIRouter.activeDescription(for: task))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .id(routerRevision)
            .onReceive(NotificationCenter.default.publisher(for: AIRouter.changed)) { _ in
                routerRevision += 1
            }

            if let error = CredentialStore.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(.orange)
            }

            AIConnectionsSettingsView()
        }
    }

    // MARK: - Section 3: Chip Chip & Ergonomics
    private var chipchipSettingsSection: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Trợ lý ảo \(MascotIdentity.name)") {
                SettingsRow("Tên trợ lý",
                            subtitle: "Hiển thị trong trợ lý, trò chuyện và bảng học. Để trống để dùng \(MascotIdentity.defaultName).") {
                    HStack(spacing: 6) {
                        TextField(MascotIdentity.defaultName, text: Binding(
                            get: { MascotIdentity.shared.customName },
                            set: { MascotIdentity.shared.customName = $0 }
                        ))
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.regular)
                        .frame(width: 200)
                        .help("Tối đa 24 ký tự. Để trống để dùng tên \(MascotIdentity.defaultName).")
                        Button { MascotIdentity.shared.customName = "" } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 12, weight: .medium))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .transToolsButtonCursor()
                        .accessibilityLabel("Đặt lại tên trợ lý")
                        .help("Đặt lại tên trợ lý thành \(MascotIdentity.defaultName)")
                    }
                }
                SettingsDivider()
                SettingsToggleRow("Bật Trợ lý \(MascotIdentity.name) nổi trên màn hình",
                                  subtitle: "\(MascotIdentity.name) sẽ đồng hành trên desktop, và nhắc nhở cuộc họp.",
                                  isOn: Binding(get: { model.isFloatingMascotVisible },
                                                set: { _ in model.toggleFloatingMascot() }))
                SettingsDivider()
                SettingsToggleRow("Tuyết rơi trên màn hình",
                                  subtitle: "Chỉ để trang trí: không chặn chuột, không lọt vào ảnh chụp OCR. Tự tắt khi bật Giảm chuyển động.",
                                  isOn: Binding(get: { snowfallEnabled }, set: { on in
                                      snowfallEnabled = on
                                      SnowfallOverlay.shared.isEnabled = on
                                  }))
            }

            SettingsGroup("Nhân vật") {
                VStack(alignment: .leading, spacing: 0) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 10)], spacing: 10) {
                        ForEach(MascotSpecies.allCases) { mascotSpeciesCard($0) }
                    }
                    .padding(12)
                    if MascotSpecies.drawn(model.mascotStyle) == nil {
                        SettingsDivider()
                        SettingsRow("Tạo hình Chip Chip") {
                            Picker("Tạo hình Chip Chip", selection: Binding(
                                get: { model.mascotStyle == "pixel" ? "pixel" : "sprite" },
                                set: { model.mascotStyle = $0 }
                            )) {
                                Label("Minh họa hoạt hình", systemImage: "photo").tag("sprite")
                                Label("Pixel Art", systemImage: "square.grid.3x3").tag("pixel")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 280)
                        }
                    }
                }
            }

            SettingsGroup("Menu khi bấm \(MascotIdentity.name)", footer: "Kiểu menu hiện ra khi bấm vào \(MascotIdentity.name) trên màn hình.") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 10)], spacing: 10) {
                    ForEach(MascotMenuStyle.allCases) { style in
                        SettingsMascotCard(title: style.title, tagline: style.detail,
                                           isSelected: (MascotMenuStyle(rawValue: mascotMenuStyle) ?? .ring) == style,
                                           action: { mascotMenuStyle = style.rawValue }) {
                            Image(systemName: style.symbol)
                                .font(.system(size: 30, weight: .medium))
                                .foregroundStyle(TransToolsTheme.accent)
                                .frame(width: 72, height: 72)
                        }
                    }
                }
                .padding(12)
            }

            SettingsGroup("Ôn từ cùng \(MascotIdentity.name)",
                          footer: "Lúc rảnh, \(MascotIdentity.name) hỏi một từ trong Sổ tay ngay trên đầu. Không hỏi khi đang họp hay đang mở menu.") {
                SettingsRow("Hỏi nhanh từ trong Sổ tay",
                            subtitle: "Câu trả lời được tính vào lịch ôn tập và chuỗi ngày học.",
                            icon: "graduationcap.fill", iconColor: .orange) {
                    TransToolsPickerMenu(title: "Ôn từ", selection: Binding(
                                            get: { wordQuizEnabled ? wordQuizMinutes : 0 },
                                            set: { minutes in
                                                wordQuizEnabled = minutes > 0
                                                if minutes > 0 { wordQuizMinutes = minutes }
                                            }),
                                         current: wordQuizEnabled ? "Mỗi \(wordQuizMinutes) phút" : "Tắt",
                                         size: .compact) {
                        ForEach(MascotWordQuizRules.intervals, id: \.self) { Text("Mỗi \($0) phút").tag($0) }
                        Text("Tắt").tag(0)
                    }
                }
            }

            SettingsGroup("Trợ lý sức khỏe công thái học (Pomodoro)",
                          footer: "Khi tới giờ, \(MascotIdentity.name) sẽ nhẹ nhàng chuyển sang hoạt cảnh uống trà và hiển thị lời nhắc: chớp mắt, uống nước ấm và thả lỏng vai.") {
                SettingsRow("Chu kỳ nhắc giải lao",
                            subtitle: "Bảo vệ mắt và cột sống trong những buổi họp dài (chỉ khi đang dịch cuộc họp).",
                            icon: "cup.and.saucer.fill", iconColor: .teal) {
                    TransToolsPickerMenu(title: "Nhắc nghỉ ngơi", selection: $model.healthReminderMinutes,
                                         current: model.healthReminderMinutes == 0 ? "Tắt" : "Mỗi \(model.healthReminderMinutes) phút",
                                         size: .compact) {
                        Text("Mỗi 30 phút").tag(30)
                        Text("Mỗi 45 phút (Khuyên dùng)").tag(45)
                        Text("Mỗi 60 phút").tag(60)
                        Text("Tắt tính năng này").tag(0)
                    }
                }
            }
        }
    }

    // MARK: - Section 4: Speech & TTS Settings
    private var speechSettingsSection: some View {
        SpeechSettingsView(manageVoices: { model.activeSettingsSection = SettingsSection.modelStore.rawValue })
            .padding(18)
            .settingsGroupBox()
    }

    // MARK: - Section 5: Permissions & Global Hotkeys
    private var permissionsSettingsSection: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Quyền bảo mật hệ thống") {
                permissionRow(
                    title: "Ghi màn hình & Âm thanh hệ thống",
                    subtitle: "Bắt âm thanh từ Zoom, Teams, Google Meet, YouTube",
                    icon: "rectangle.dashed.badge.record", color: .red,
                    isGranted: model.hasScreenCapturePermission,
                    onRequest: { model.requestScreenCapturePermission() }
                )
                SettingsDivider.afterIcon
                permissionRow(
                    title: "Microphone",
                    subtitle: "Thu âm giọng nói của bạn để phiên dịch song ngữ",
                    icon: "mic.fill", color: .orange,
                    isGranted: model.hasMicrophonePermission,
                    onRequest: { model.requestMicrophonePermission() }
                )
                SettingsDivider.afterIcon
                permissionRow(
                    title: "Nhận diện giọng nói (Speech Recognition)",
                    subtitle: "Chuyển đổi âm thanh cuộc họp thành văn bản phụ đề",
                    icon: "waveform", color: .pink,
                    isGranted: model.hasSpeechRecognitionPermission,
                    onRequest: { model.requestSpeechRecognitionPermission() }
                )
                SettingsDivider.afterIcon
                permissionRow(
                    title: "Trợ năng (Accessibility)",
                    subtitle: "Kích hoạt các phím tắt dịch bôi đen và sửa ngữ pháp",
                    icon: "accessibility", color: .blue,
                    isGranted: model.hasAccessibilityPermission,
                    onRequest: { model.requestAccessibilityPermission() }
                )
            }

            SettingsGroup("Phím tắt toàn cục",
                          footer: "Khi dùng phím tắt, Trans Tools tự sao chép đoạn bôi đen rồi trả lại nội dung Clipboard gốc.") {
                if !model.hasAccessibilityPermission {
                    SettingsRow("Cần cấp quyền Trợ năng (Accessibility)",
                                subtitle: "Để tự sao chép đoạn bôi đen và dán thay thế.",
                                icon: "exclamationmark.triangle.fill", iconColor: .orange) {
                        Button("Cấp quyền…") { model.requestAccessibilityPermission() }
                            .buttonStyle(SettingsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                    }
                    SettingsDivider()
                }
                Group {
                    hotkeyToggleRow(key: "Option + D / T", desc: "Dịch đoạn bôi đen, hiện ngay tại chữ đang chọn (tự nhận diện ngôn ngữ)", kind: .translate)
                    SettingsDivider()
                    hotkeyToggleRow(key: "Option + F", desc: "Sửa lỗi và làm mượt cả đoạn, hiện ngay tại chữ đang chọn", kind: .grammar)
                    SettingsDivider()
                    hotkeyToggleRow(key: "Option + G", desc: "Kiểm tra bài viết: gạch chân lỗi và gợi ý từng chỗ sửa", kind: .writing)
                    SettingsDivider()
                    selectionButtonRow
                    SettingsDivider()
                    hotkeyToggleRow(key: "Option + E", desc: "Dịch tiếng Việt sang tiếng Anh ngay tại chữ đang chọn, thay vào được", kind: .viToEn)
                    SettingsDivider()
                    hotkeyToggleRow(key: "Option + S", desc: "Chụp chọn vùng màn hình OCR và dịch tức thì", kind: .ocr)
                    SettingsDivider()
                    hotkeyToggleRow(key: "Option + M", desc: "Mở bảng Cuộc họp dưới biểu tượng thanh menu", kind: .openPanel)
                }
                .id(hotkeyRevision)
            }
        }
    }

    // MARK: - Section 6: System & Updates
    private var systemSettingsSection: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
            SettingsGroup("Phiên bản & Cập nhật") {
                SettingsUpdateTabView()
                    .padding(SettingsMetrics.rowInset)
            }

            SettingsGroup("Khởi động & Trải nghiệm") {
                SettingsToggleRow("Tự động mở Trans Tools khi khởi động máy Mac",
                                  subtitle: "Giúp phím tắt dịch nhanh và Trợ lý \(MascotIdentity.name) luôn sẵn sàng phục vụ bạn.",
                                  icon: "power", iconColor: .gray,
                                  isOn: Binding(get: { model.isLaunchAtLoginEnabled },
                                                set: { model.setLaunchAtLogin(enabled: $0) }))
                SettingsDivider.afterIcon
                SettingsToggleRow("Chế độ Tiết kiệm hệ thống (Eco Mode)",
                                  subtitle: "Giảm tần suất làm mới hình ảnh và tự động giải phóng các tab Media không dùng để tiết kiệm pin, CPU & RAM.",
                                  icon: "leaf.fill", iconColor: .green,
                                  isOn: $model.isEcoModeEnabled)
            }
        }
    }

    /// One character choice with a live preview; only the chosen one animates.
    private func mascotSpeciesCard(_ species: MascotSpecies) -> some View {
        let selected = MascotSpecies.drawn(model.mascotStyle) == species
            || (species == .chipChip && MascotSpecies.drawn(model.mascotStyle) == nil)
        return SettingsMascotCard(title: species.title, tagline: species.tagline, isSelected: selected,
                                  action: { model.mascotStyle = species.rawValue }) {
            if species.isDrawn {
                CritterMascotView(species: species, size: 72, time: selected ? nil : 0)
            } else {
                // Chip Chip as it looks today: the current Trans Tools app icon.
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 68, height: 68)
            }
        }
    }

    // MARK: - Helper Views & Components

    private func permissionRow(title: String, subtitle: String, icon: String, color: Color,
                               isGranted: Bool, onRequest: @escaping () -> Void) -> some View {
        SettingsRow(title, subtitle: subtitle, icon: icon, iconColor: color) {
            Group {
                if isGranted {
                    SettingsStatusLabel(title: "Đã cấp quyền")
                } else {
                    Button("Cấp quyền…") { onRequest() }
                        .buttonStyle(SettingsActionButtonStyle(prominent: true, height: TransToolsControlSize.compact.height))
                }
            }
            .frame(width: SettingsMetrics.trailingColumn, alignment: .trailing)
        }
    }

    /// The round button beside selected text that opens the writing check (like Grammarly).
    private var selectionButtonRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "text.badge.checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(TransToolsTheme.accent))
                .frame(width: 84, alignment: .leading)
            Text("Hiện nút Trans Tools cạnh chữ bôi đen: sửa lỗi khi đang gõ tiếng Anh, dịch với chữ còn lại")
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Nút Trans Tools khi bôi đen", isOn: Binding(
                get: { WritingSelectionButton.isEnabled },
                set: { newValue in
                    UserDefaults.standard.set(newValue, forKey: WritingSelectionButton.enabledKey)
                    WritingSelectionButton.shared.refresh()
                    hotkeyRevision += 1
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .frame(minHeight: SettingsMetrics.rowMinHeight)
    }

    private func hotkeyToggleRow(key: String, desc: String, kind: GlobalHotkeyKind) -> some View {
        HStack(spacing: 12) {
            SettingsKeyCaps(shortcut: key)
                .frame(width: 84, alignment: .leading)
            Text(desc)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Toggle(desc, isOn: Binding(
                get: { GlobalHotkeyManager.isHotkeyEnabled(kind) },
                set: { newValue in
                    GlobalHotkeyManager.setHotkeyEnabled(newValue, for: kind)
                    hotkeyRevision += 1
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.horizontal, SettingsMetrics.rowInset)
        .padding(.vertical, SettingsMetrics.rowVertical)
        .frame(minHeight: SettingsMetrics.rowMinHeight)
    }
}

// SettingsActionButtonStyle is defined in SharedCore/Theme.swift

/// A full-width settings row with a consistently aligned trailing switch.
struct TrailingSettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
