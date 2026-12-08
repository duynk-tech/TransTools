import SwiftUI
import Translation

/// "Gói ngôn ngữ": download speech and translation packs ahead of time for offline use.
struct LanguagePacksScreen: View {
    @Environment(ConversationStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var packs = store.packs
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Dùng được khi không có mạng", systemImage: "airplane")
                            .font(.headline)
                            .foregroundStyle(VoiceTheme.accent)
                        Text("Mỗi ngôn ngữ cần 2 gói: nhận dạng giọng nói và dịch sang tiếng Việt. Tải một lần khi có Wi-Fi, sau đó dùng được cả ở chế độ máy bay.")
                            .font(.subheadline)
                            .foregroundStyle(VoiceTheme.secondaryInk)
                    }
                    .padding(.vertical, 4)
                    Button {
                        Task { await packs.downloadEverything() }
                    } label: {
                        Label(allReady ? "Đã tải đủ mọi gói" : "Tải tất cả gói còn thiếu",
                              systemImage: allReady ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                            .font(.body.weight(.semibold))
                    }
                    .disabled(allReady)
                }

                ForEach(packs.sides, id: \.self) { side in
                    Section {
                        PackRow(title: "Nhận dạng giọng nói",
                                detail: "Nghe \(side.pair.source.inSentence) trên máy",
                                icon: "waveform",
                                state: packs.speechState(side.pair.source)) {
                            Task { await packs.downloadSpeech(side.pair.source) }
                        }
                        PackRow(title: "Dịch \(side.pair.label)",
                                detail: "Gói dịch của Apple",
                                icon: "character.bubble",
                                state: packs.translationState(side.pair)) {
                            packs.downloadTranslation(side.pair)
                        }
                    } header: {
                        Text("\(side.pair.source.flag)  \(side.pair.source.displayName)")
                            .font(.subheadline.weight(.bold))
                    }
                }

                Section {
                    PackRow(title: "Nhận dạng giọng nói",
                            detail: "Nghe bạn nói tiếng Việt (chế độ hai chiều)",
                            icon: "waveform",
                            state: packs.speechState(.vietnamese)) {
                        Task { await packs.downloadSpeech(.vietnamese) }
                    }
                    ForEach(packs.mySides, id: \.self) { side in
                        PackRow(title: "Dịch \(side.pair.label)", detail: "Gói dịch của Apple", icon: "character.bubble",
                                state: packs.translationState(side.pair)) {
                            packs.downloadTranslation(side.pair)
                        }
                    }
                } header: {
                    Text("🇻🇳  Bạn nói tiếng Việt (hai chiều)")
                        .font(.subheadline.weight(.bold))
                }

                Section {
                    PackRow(title: "Giọng đọc tiếng Việt", detail: packs.voiceLabel, icon: "speaker.wave.2",
                            state: packs.voice, action: nil)
                } header: {
                    Text("🔈  Đọc to bản dịch")
                        .font(.subheadline.weight(.bold))
                } footer: {
                    Text("Muốn giọng tự nhiên hơn: Cài đặt › Trợ năng › Nội dung được đọc › Giọng nói › Tiếng Việt (và Anh/Nhật/Trung cho chế độ hai chiều), tải giọng “Nâng cao”. Gói dịch đã tải xem/xoá trong Cài đặt › Ứng dụng › Dịch thuật.")
                }
            }
            .navigationTitle("Gói ngôn ngữ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .refreshable { await packs.refreshAll() }
            .task { await packs.refreshAll() }
            .translationTask(packs.translationRequest) { session in
                await packs.prepare(session)
            }
        }
    }

    private var allReady: Bool {
        store.packs.allSides.allSatisfy { store.packs.isReady($0) }
    }
}

private struct PackRow: View {
    let title: String
    let detail: String
    let icon: String
    let state: PackState
    let action: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(VoiceTheme.accent)
                .frame(width: 36, height: 36)
                .background(VoiceTheme.mint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(state == .ready || state == .checking ? (detail.isEmpty ? state.label : detail) : state.label)
                    .font(.footnote)
                    .foregroundStyle(statusColor)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityValue(state.label)
    }

    @ViewBuilder private var trailing: some View {
        switch state {
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(VoiceTheme.accent)
                .accessibilityLabel("Sẵn sàng")
        case .checking:
            ProgressView()
        case .downloading(let fraction):
            if fraction > 0 {
                ProgressView(value: fraction).frame(width: 64)
            } else {
                ProgressView()
            }
        case .notDownloaded, .failed:
            if let action {
                Button("Tải", action: action)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .tint(VoiceTheme.accent)
            }
        case .unsupported:
            Image(systemName: "xmark.circle")
                .font(.title2)
                .foregroundStyle(VoiceTheme.secondaryInk)
        }
    }

    private var statusColor: Color {
        switch state {
        case .ready: return VoiceTheme.secondaryInk
        case .failed, .notDownloaded: return VoiceTheme.warning
        default: return VoiceTheme.secondaryInk
        }
    }
}
