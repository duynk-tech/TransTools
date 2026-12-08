import SwiftUI
import UIKit

struct ConversationScreen: View {
    @Environment(ConversationStore.self) private var store
    @State private var showPacks = false
    @State private var confirmClear = false
    @State private var copiedToast = false

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .top) {
            VoiceTheme.background.ignoresSafeArea()
            AmbientEffectLayer(effect: store.ambientEffect)
            VStack(spacing: 0) {
                header
                // Facing the guest while listening: the panel takes the picker's place.
                if !(store.facingGuest && store.isListening) {
                    LanguagePicker(selection: $store.guestLanguage, disabled: store.isListening)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                }
                if let missing = store.packs.missingDescription(for: store.mode) {
                    MissingPackBanner(message: missing) { showPacks = true }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                }
                if store.facingGuest {
                    GuestFacingPanel()
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
                ConversationList()
                ControlDock()
            }
            if copiedToast {
                Text("Đã sao chép")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let notice = store.notice {
                Label(notice, systemImage: "info.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(VoiceTheme.ink)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.top, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { store.show(notice: "") }
            }
        }
        .animation(.snappy, value: store.notice)
        .animation(.snappy, value: store.facingGuest)
        .animation(.snappy, value: showsEmptyState)
        .animation(.snappy, value: store.mascot)
        .animation(.easeInOut(duration: 0.6), value: store.ambientEffect)
        .sensoryFeedback(.impact(weight: .light), trigger: store.liveLineCount)
        .task { await store.onAppear() }
        .sheet(isPresented: $showPacks, onDismiss: { store.prewarm() }) {
            LanguagePacksScreen()
                .environment(store)
        }
        .alert("Chưa dùng được", isPresented: Binding(get: { store.alertMessage != nil },
                                                      set: { if !$0 { store.alertMessage = nil } })) {
            if store.alertMessage?.contains("gói") == true {
                Button("Mở Gói ngôn ngữ") { showPacks = true }
            }
            Button("Đóng", role: .cancel) {}
        } message: {
            Text(store.alertMessage ?? "")
        }
        .confirmationDialog("Xoá toàn bộ cuộc trò chuyện?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Xoá lịch sử", role: .destructive) { store.clearHistory() }
        }
    }

    private var header: some View {
        @Bindable var store = store
        return HStack(alignment: .center, spacing: 12) {
            OfflineChip(pair: store.guestSide.pair, twoWay: store.twoWay, ready: store.packs.isReady(store.mode))
            Spacer()
            // The empty screen shows the mascot big, so the header keeps the packs button then.
            if let mascot = store.mascot, !showsEmptyState {
                ConversationMascot(species: mascot, size: 56)
                    .padding(.vertical, -6)
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
            } else {
                Button { showPacks = true } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(VoiceTheme.card, in: Circle())
                }
                .accessibilityLabel("Gói ngôn ngữ")
            }
            Menu {
                Button { copy(store.transcript) } label: { Label("Sao chép cả cuộc trò chuyện", systemImage: "doc.on.doc") }
                    .disabled(store.history.isEmpty)
                Button { showPacks = true } label: { Label("Gói ngôn ngữ", systemImage: "arrow.down.circle") }
                Toggle(isOn: $store.facingGuest) {
                    Label("Màn hình cho khách (lật ngược)", systemImage: "rectangle.portrait.on.rectangle.portrait.angled")
                }
                MascotPicker()
                    .pickerStyle(.menu)
                Picker(selection: $store.ambientEffect) {
                    ForEach(AmbientEffect.allCases) { effect in
                        Label(effect.title, systemImage: effect.icon).tag(effect)
                    }
                } label: {
                    Label("Hiệu ứng", systemImage: "snowflake")
                }
                .pickerStyle(.menu)
                Divider()
                Button(role: .destructive) { confirmClear = true } label: { Label("Xoá lịch sử", systemImage: "trash") }
                    .disabled(store.history.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(VoiceTheme.card, in: Circle())
            }
            .accessibilityLabel("Thêm")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var showsEmptyState: Bool { store.history.isEmpty && store.livePipelines.isEmpty }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        withAnimation(.spring(response: 0.3)) { copiedToast = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            withAnimation { copiedToast = false }
        }
    }
}

private struct OfflineChip: View {
    let pair: LanguagePair
    var twoWay = false
    let ready: Bool
    var body: some View {
        HStack(spacing: 6) {
            Text("\(pair.source.flag) \(pair.source.shortName) \(twoWay ? "⇄" : "→") \(pair.target.flag) \(pair.target.shortName)")
                .foregroundStyle(VoiceTheme.ink)
            if !ready {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(VoiceTheme.warning)
                    .accessibilityLabel("Cần tải gói")
            }
        }
        .font(.system(.subheadline, design: .rounded, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(VoiceTheme.card, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// What the other person speaks: one segmented control, Vietnamese is implied.
struct LanguagePicker: View {
    @Binding var selection: ConversationLanguage
    var disabled: Bool
    @Namespace private var pill

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(ConversationLanguage.guestLanguages) { language in
                    let selected = language == selection
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = language }
                    } label: {
                        Text("\(language.flag)  \(language.shortName)")
                            .font(.system(.headline, design: .rounded, weight: selected ? .bold : .semibold))
                            .foregroundStyle(selected ? VoiceTheme.accent : VoiceTheme.secondaryInk)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background {
                                if selected {
                                    Capsule()
                                        .fill(VoiceTheme.card)
                                        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                                        .matchedGeometryEffect(id: "pill", in: pill)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(language.displayName)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(VoiceTheme.mint, in: Capsule())
        }
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }
}

private struct MissingPackBanner: View {
    let message: String
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(VoiceTheme.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text(message)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(VoiceTheme.ink)
                        .multilineTextAlignment(.leading)
                    Text("Chạm để tải (cần mạng một lần)")
                        .font(.footnote)
                        .foregroundStyle(VoiceTheme.secondaryInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(VoiceTheme.secondaryInk)
            }
            .padding(14)
            .background(VoiceTheme.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Upside-down panel for the person across the table (phone lying between you): what
/// they said while they speak, and my words in their language.
private struct GuestFacingPanel: View {
    @Environment(ConversationStore.self) private var store

    var body: some View {
        let language = store.guestFacingLanguage
        let line = store.guestFacingLine
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(language.flag)
                Text(line == nil ? language.facingPrompt : (line!.mine ? language.facingTranslation : language.facingYouSaid))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(VoiceTheme.accent)
                Spacer()
                if line?.live == true {
                    Circle().fill(VoiceTheme.live).frame(width: 8, height: 8)
                }
            }
            Text(line?.text ?? "…")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(line?.live == true && line?.mine == false ? VoiceTheme.secondaryInk : VoiceTheme.ink)
                .minimumScaleFactor(0.45)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(.easeOut(duration: 0.15), value: line?.text)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(VoiceTheme.mint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .rotationEffect(.degrees(180))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Màn hình cho khách")
    }
}

/// History plus the live turn(s), newest at the bottom.
private struct ConversationList: View {
    @Environment(ConversationStore.self) private var store

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if store.history.isEmpty && store.livePipelines.isEmpty {
                        EmptyConversation(language: store.guestLanguage, twoWay: store.twoWay, mascot: store.mascot)
                            .padding(.top, 36)
                    }
                    ForEach(store.history) { turn in
                        TurnCard(turn: turn)
                    }
                    ForEach(store.livePipelines, id: \.self) { pipeline in
                        LiveTurnCard(pipeline: pipeline)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: scrollKey) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    /// Changes whenever new text appears.
    private var scrollKey: String {
        let live = store.livePipelines.map { "\($0.segments.count)|\($0.partialOriginal.count)|\($0.partialTranslation.count)|\($0.segments.compactMap(\.translation).count)" }
        return "\(store.history.count)#" + live.joined(separator: ",")
    }
}

extension LiveTranslationPipeline: Hashable {
    nonisolated static func == (lhs: LiveTranslationPipeline, rhs: LiveTranslationPipeline) -> Bool { lhs === rhs }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

private struct EmptyConversation: View {
    let language: ConversationLanguage
    var twoWay = false
    var mascot: MascotSpecies?
    var body: some View {
        VStack(spacing: 14) {
            if let mascot {
                ZStack(alignment: .bottom) {
                    Ellipse().fill(VoiceTheme.mint).frame(width: 150, height: 34).offset(y: 10)
                    ConversationMascot(species: mascot, size: 150)
                }
                .padding(.bottom, 4)
            } else {
                ZStack {
                    Circle().fill(VoiceTheme.mint).frame(width: 96, height: 96)
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(VoiceTheme.accent)
                }
            }
            Text(twoWay ? "Sẵn sàng trò chuyện \(language.shortName) ⇄ Việt" : "Sẵn sàng nghe \(language.inSentence)")
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(VoiceTheme.ink)
            Text(twoWay ? "Chạm micro một lần rồi thoải mái trò chuyện" : "Chạm micro rồi mời người đối diện nói")
                .font(.body)
                .foregroundStyle(VoiceTheme.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A finished turn: Vietnamese large, the original underneath.
struct TurnCard: View {
    @Environment(ConversationStore.self) private var store
    let turn: ConversationTurn

    var body: some View {
        let mine = turn.side.speaker == .me
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(SpeakerTag.text(turn.side))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(mine ? VoiceTheme.accent : VoiceTheme.secondaryInk)
                Text(turn.date, format: .dateTime.hour().minute())
                    .font(.footnote)
                    .foregroundStyle(VoiceTheme.secondaryInk.opacity(0.8))
                Spacer()
                Button { store.replay(turn) } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(VoiceTheme.mint, in: Circle())
                }
                .accessibilityLabel("Đọc lại bản dịch")
                .disabled(turn.translation.isEmpty)
            }
            Text(turn.translation.isEmpty ? "Không dịch được câu này" : turn.translation)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .foregroundStyle(turn.translation.isEmpty ? VoiceTheme.warning : VoiceTheme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text(turn.original)
                .font(.body)
                .foregroundStyle(VoiceTheme.secondaryInk)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceCard(tinted: mine)
        .padding(mine ? .leading : .trailing, 28)
        .contextMenu {
            Button { UIPasteboard.general.string = turn.translation } label: { Label("Sao chép bản dịch", systemImage: "doc.on.doc") }
            Button { UIPasteboard.general.string = turn.original } label: { Label("Sao chép câu gốc", systemImage: "text.quote") }
            Button { UIPasteboard.general.string = "\(turn.translation)\n\(turn.original)" } label: { Label("Sao chép cả hai", systemImage: "doc.on.clipboard") }
            Button { store.replay(turn) } label: { Label("Đọc lại", systemImage: "speaker.wave.2") }
            Divider()
            Button(role: .destructive) { store.delete(turn) } label: { Label("Xoá", systemImage: "trash") }
        }
    }
}

/// "👤 Khách · 🇯🇵 Nhật → Việt" / "🙋 Bạn · Việt → 🇯🇵 Nhật".
enum SpeakerTag {
    static func text(_ side: ConversationSide) -> String {
        side.speaker == .guest
            ? "👤 Khách · \(side.pair.source.flag) \(side.pair.source.shortName) → Việt"
            : "🙋 Bạn · Việt → \(side.pair.target.flag) \(side.pair.target.shortName)"
    }
}

/// The session being heard: committed lines (grouped by who spoke) plus the live partial.
struct LiveTurnCard: View {
    let pipeline: LiveTranslationPipeline
    @State private var pulse = false

    private struct Run: Identifiable {
        let id: UUID
        let side: ConversationSide
        var segments: [TranslatedSegment]
    }

    private var runs: [Run] {
        var result: [Run] = []
        for segment in pipeline.segments {
            if let last = result.last, last.side.speaker == segment.speaker {
                result[result.count - 1].segments.append(segment)
            } else {
                result.append(Run(id: segment.id, side: pipeline.side(for: segment.speaker), segments: [segment]))
            }
        }
        return result
    }

    var body: some View {
        let twoWay = pipeline.mode.sides.count > 1
        let listening = pipeline.phase == .listening
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(listening ? VoiceTheme.live : VoiceTheme.accent)
                    .frame(width: 9, height: 9)
                    .opacity(pulse ? 0.35 : 1)
                Text(listening ? (twoWay ? "Đang nghe cả hai bên…" : "Đang nghe \(pipeline.mode.guestLanguage.inSentence)…")
                               : "Đang hoàn tất bản dịch…")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(listening ? VoiceTheme.live : VoiceTheme.accent)
                Spacer()
            }
            ForEach(runs) { run in
                block(side: run.side,
                      translation: ConversationTurn.join(run.segments.compactMap(\.translation), language: run.side.pair.target),
                      original: ConversationTurn.join(run.segments.map(\.original), language: run.side.pair.source),
                      showTag: twoWay)
            }
            if !pipeline.partialOriginal.isEmpty {
                block(side: pipeline.side(for: pipeline.partialSpeaker),
                      translation: pipeline.partialTranslation, original: pipeline.partialOriginal,
                      showTag: twoWay, live: true)
            } else if pipeline.segments.isEmpty {
                Text("Mời nói…")
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .foregroundStyle(VoiceTheme.secondaryInk.opacity(0.6))
            }
            if let error = pipeline.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(VoiceTheme.warning)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .voiceCard(highlighted: true)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    @ViewBuilder
    private func block(side: ConversationSide, translation: String, original: String,
                       showTag: Bool, live: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if showTag {
                Text(SpeakerTag.text(side))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(side.speaker == .me ? VoiceTheme.accent : VoiceTheme.secondaryInk)
            }
            Text(translation.isEmpty ? "…" : translation)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .foregroundStyle(live ? VoiceTheme.accent : (translation.isEmpty ? VoiceTheme.secondaryInk.opacity(0.6) : VoiceTheme.ink))
                .fixedSize(horizontal: false, vertical: true)
            Text(original)
                .font(.body)
                .italic(live)
                .foregroundStyle(VoiceTheme.secondaryInk.opacity(live ? 0.75 : 1))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(showTag && side.speaker == .me ? 10 : 0)
        .background(showTag && side.speaker == .me ? VoiceTheme.mint.opacity(0.6) : .clear,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The big mic button between two small switches: two-way mode and read-aloud.
private struct ControlDock: View {
    @Environment(ConversationStore.self) private var store

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                DockToggle(isOn: $store.twoWay, title: "Hai chiều", onIcon: "arrow.left.arrow.right", offIcon: "arrow.right",
                           hint: "Tự nhận ai đang nói: khách hay bạn")
                    .disabled(store.isListening)
                    .opacity(store.isListening ? 0.5 : 1)
                Spacer()
                MicButton(isListening: store.isListening, level: store.microphone.level,
                          onStart: { Task { await store.startListening() } },
                          onStop: { Task { await store.stopListening() } })
                Spacer()
                DockToggle(isOn: $store.speakAloud, title: "Đọc to", onIcon: "speaker.wave.2.fill", offIcon: "speaker.slash.fill",
                           hint: "Đọc to bản dịch")
            }
            .padding(.horizontal, 8)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background(
            VoiceTheme.background
                .shadow(color: .black.opacity(0.06), radius: 12, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

/// A round on/off button with a caption under it.
private struct DockToggle: View {
    @Binding var isOn: Bool
    let title: String
    let onIcon: String
    let offIcon: String
    let hint: String

    var body: some View {
        Button {
            withAnimation(.snappy) { isOn.toggle() }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: isOn ? onIcon : offIcon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isOn ? .white : VoiceTheme.secondaryInk)
                    .frame(width: 56, height: 56)
                    .background(isOn ? AnyShapeStyle(VoiceTheme.micGradient) : AnyShapeStyle(VoiceTheme.card), in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(isOn ? 0 : 0.08)))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isOn ? VoiceTheme.accent : VoiceTheme.secondaryInk)
            }
            .frame(width: 76)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "Bật" : "Tắt")
        .accessibilityHint(hint)
    }
}

/// Tap to start/stop, or hold to talk and release to stop. Starts on touch-down so the
/// first word is not lost.
struct MicButton: View {
    let isListening: Bool
    let level: Double
    let onStart: () -> Void
    let onStop: () -> Void

    @State private var pressStart: Date?
    @State private var wasListeningAtPress = false

    var body: some View {
        ZStack {
            Circle()
                .fill((isListening ? VoiceTheme.live : VoiceTheme.accent).opacity(0.16))
                .frame(width: 128, height: 128)
                .scaleEffect(isListening ? 1 + level * 0.28 : 0.92)
                .animation(.easeOut(duration: 0.12), value: level)
            Circle()
                .fill(isListening ? VoiceTheme.liveGradient : VoiceTheme.micGradient)
                .frame(width: 96, height: 96)
                .shadow(color: (isListening ? VoiceTheme.live : VoiceTheme.accent).opacity(0.35), radius: 14, y: 6)
            Image(systemName: isListening ? "stop.fill" : "mic.fill")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 132, height: 132)
        .contentShape(Circle())
        .scaleEffect(pressStart != nil ? 0.95 : 1)
        .animation(.spring(response: 0.25), value: pressStart != nil)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard pressStart == nil else { return }
                    pressStart = Date()
                    wasListeningAtPress = isListening
                    if !isListening {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onStart()
                    }
                }
                .onEnded { _ in
                    let held = Date().timeIntervalSince(pressStart ?? Date()) > 0.45
                    pressStart = nil
                    if wasListeningAtPress || held {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onStop()
                    }
                }
        )
        .accessibilityElement()
        .accessibilityLabel(isListening ? "Dừng nghe" : "Bắt đầu nghe")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isListening ? onStop() : onStart() }
    }
}
