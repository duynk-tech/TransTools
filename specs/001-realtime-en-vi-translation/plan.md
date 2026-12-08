# Implementation Plan: Tối ưu dịch realtime Anh – Việt và giao diện chuẩn chuyên nghiệp

**Branch**: `001-realtime-en-vi-translation` (tên thư mục spec; đang ở `main`, chưa tạo nhánh git)
| **Date**: 2026-12-07 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/001-realtime-en-vi-translation/spec.md`

## Summary

Nâng tính năng Cuộc họp của TransTools từ một luồng âm thanh, một chiều dịch thành **hai luồng
song song** trong một phiên: âm thanh hệ thống (đối tác, Anh → Việt) và micro (tôi, Việt →
Anh). Mỗi luồng có bộ nhận diện, bộ đối chiếu văn bản và hàng đợi dịch riêng; một bộ điều phối
trộn câu theo thời gian, loại câu trùng do micro thu lại tiếng loa, và đo độ trễ từng câu.
Đồng thời giảm độ trễ và nhảy chữ ở P1 bằng đo đạc thật (p50/p95) thay vì ước lượng, nâng
danh sách thuật ngữ hiện có thành danh sách có cấu trúc, và lập bộ quy chuẩn giao diện chung
(cỡ chữ, màu trạng thái, kích thước điều khiển, tương phản) mà màn hình Cuộc họp và phụ đề
nổi áp dụng trước. Hướng kỹ thuật chi tiết ở [research.md](research.md).

**Cập nhật sau /speckit-clarify (2026-12-07, lần 2)**: app bỏ cửa sổ chính và trở thành ứng dụng
thanh menu. Cuộc họp chạy trong bảng mở từ biểu tượng thanh menu; Dịch nhanh, Sổ tay, Học ngôn
ngữ, Trò chuyện AI và Đọc văn bản là panel nổi (gọn hoặc mở rộng) mở từ thanh menu hoặc vòng
công cụ của mascot; chỉ còn cửa sổ Cài đặt (⌘,). Mọi panel dùng nền kính mờ của hệ thống với lớp
phủ bảo đảm tương phản và màu nhấn mint tiết chế. Shell cửa sổ chính kiểu macOS làm ở đợt trước
bị thay thế; các view con của nó (luồng, cảnh báo, dòng câu, nút Bắt đầu) được tái dùng trong
bảng thanh menu. Quyết định ở research R12–R18; hợp đồng giao diện ở
[contracts/shell-ui.md](contracts/shell-ui.md).

## Technical Context

**Language/Version**: Swift (Package `swift-tools-version: 5.9`, build bằng toolchain Swift
6.4 hiện có), SwiftUI + AppKit cho giao diện.

**Primary Dependencies**: Apple Speech (`SFSpeechRecognizer`, `SpeechAnalyzer` khi có), Apple
Translation (macOS 15+), ScreenCaptureKit (âm thanh hệ thống/ứng dụng), AVAudioEngine (micro),
`SharedCore` (Theme, components), ONNX Runtime (không đổi, không dùng thêm trong feature này).
Không thêm dependency bên ngoài.

**Storage**: File JSON trong Application Support/TransTools (`meeting_sessions.json`,
`meeting-in-progress.json` + `.backup` + `.journal`); `UserDefaults` cho tùy chọn hiển thị
và danh sách thuật ngữ. Mọi trường mới là tùy chọn để Sổ tay cũ vẫn đọc được.

**Testing**: XCTest trong `Tests/LocalTTSTests` (target test chính của TransTools); các bộ
kiểm tra độc lập `Tests/*/main.swift` chạy qua `scripts/test-*.sh`; Python
`scripts/evaluate-meeting-stream.py` + `Tests/test_meeting_stream_metrics.py` cho WER/CER và
(thêm mới) độ trễ p50/p95.

**Target Platform**: macOS 14+ (`LSMinimumSystemVersion` 14.0), ưu tiên Apple Silicon. Dịch
Apple local cần macOS 15+; `SpeechAnalyzer` chỉ dùng khi hệ điều hành và locale hỗ trợ.

**Project Type**: Ứng dụng desktop macOS (executable target `TransTools` trong Swift package
nhiều sản phẩm).

**Performance Goals**: Theo spec — bản dịch hiện ≤ 1,5 s (p50) / ≤ 3 s (p95) sau khi câu kết
thúc; lời gốc tạm thời ≤ 1 s; phiên 2 giờ không chậm quá 10% và bộ nhớ không tăng quá 15%
sau 30 phút đầu. Hai luồng chạy song song không được làm CPU trung bình vượt ~2× mốc một
luồng đã đo (33,75% một lõi, 2026-10-07). Bảng thanh menu mở trong ≤ 300 ms kể cả ở phiên 3 giờ
(chỉ dựng tối đa 200 câu gần nhất); khi không panel nào mở, CPU nghỉ không cao hơn bản có cửa
sổ chính ẩn; chi phí kính mờ được đo khi bảng mở và đóng (R15).

**Constraints**: Local-first (không tự chuyển sang dịch vụ trực tuyến); không lưu audio;
không làm hỏng định dạng Sổ tay/khôi phục hiện có; phụ đề nổi luôn trong vùng nhìn thấy của
màn hình đang dùng; tương phản chữ ≥ 4.5:1, kể cả chữ trên kính mờ với hình nền trắng hoặc đen
phía sau; không đăng ký phím toàn cục trùng phím phổ biến của app khác (⌘⇧T); app không có
biểu tượng Dock thường trực.

**Scale/Scope**: 1 phiên tối đa 2 luồng, phiên dài 2–3 giờ (~1.500–3.000 câu). Giao diện: bảng
thanh menu (Cuộc họp), 1 panel công cụ dùng chung cho 5 công cụ (gọn/mở rộng), vòng công cụ
mascot, phụ đề nổi, bảng lệnh, cửa sổ Cài đặt; khoảng 64 chỗ gọi cửa sổ chính trong 12 file
chuyển sang bộ định tuyến panel. Bản Windows ngoài phạm vi.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Nguyên tắc | Kiểm tra trước Phase 0 | Sau Phase 1 |
|---|---|---|
| I. Privacy & Local-First | Mặc định nhận diện và dịch trên máy; FR-013 cấm tự chuyển sang trực tuyến; nhận diện qua máy chủ Apple (khi locale không hỗ trợ on-device) được coi là **trực tuyến** và phải hiện nhãn. Không lưu audio. Thuật ngữ lưu cục bộ. | PASS — [research.md](research.md) R3, R4; nhãn nhà cung cấp trong [contracts/meeting-ui.md](contracts/meeting-ui.md) |
| II. Native, Resource-Bounded | Giữ macOS 14; dịch Apple sau kiểm tra `#available(macOS 15)`; hai luồng có giới hạn hàng đợi, hàng đợi hiển thị tối đa 3 câu; bắt buộc đo CPU/bộ nhớ trước/sau. | PASS — R1, R8; quickstart bước đo tài nguyên |
| III. Verified Behavior | Logic mới (điều phối luồng, loại trùng, thuật ngữ, độ trễ, contrast) đặt trong kiểu thuần, có test; báo cáo xác minh ghi rõ phần chưa kiểm. | PASS — danh sách test trong [quickstart.md](quickstart.md) |
| IV. Graceful Degradation & Data Safety | Lỗi một luồng (thiếu quyền, mất mạng) không dừng luồng còn lại; trường mới của `CaptionRecord` là tùy chọn; thuật ngữ cũ dạng văn bản được chuyển đổi không mất dữ liệu. | PASS — [data-model.md](data-model.md), [contracts/session-record.md](contracts/session-record.md) |
| V. Shared Core & Platform Parity | Token giao diện mới (kiểu chữ, màu trạng thái, contrast) đặt trong `SharedCore/Theme.swift`; spec ghi rõ chỉ macOS; khoảng chênh Windows ghi vào `docs/`. Không thêm target hay dependency mới. | PASS — R9, R10 |
| II (lần 2: shell thanh menu) | Kính mờ tốn GPU khi panel hiện → đo trước/sau; bản ghi trong bảng giới hạn 200 dòng; panel công cụ bỏ view khi đóng; host phiên dịch là panel 1 view, không vòng vẽ. | PASS — R13, R14, R15, R18; quickstart §4 |
| IV (lần 2) | Lỗi lưu Sổ tay khi thoát trước đây hiện trong cửa sổ chính → nay mở bảng thanh menu và hiện ở đó; không mất đường báo lỗi nào khi bỏ cửa sổ. | PASS — R12 bảng chuyển chỗ |
| V (lần 2) | Trừu tượng mới: `PanelDestination`/`PanelRouter` (thay 64 chỗ gọi rải rác, có test ánh xạ), `ToolPanelController` (tổng quát controller mini tool sẵn có), `GlassPanelBackground` (dùng chung 4 loại panel, đặt trong `SharedCore`). Không thêm target hay dependency. | PASS — R12, R14, R15 |

Không có vi phạm cần giải trình; bảng Complexity Tracking bỏ trống.

## Project Structure

### Documentation (this feature)

```text
specs/001-realtime-en-vi-translation/
├── plan.md              # File này
├── research.md          # Phase 0
├── data-model.md        # Phase 1
├── quickstart.md        # Phase 1
├── contracts/
│   ├── meeting-ui.md         # Bảng Cuộc họp, phụ đề nổi, trợ năng, thông báo lỗi
│   ├── shell-ui.md           # Thanh menu, panel công cụ, mascot, Cài đặt, phím tắt, kính mờ
│   ├── stream-pipeline.md    # Hợp đồng giữa luồng, bộ điều phối và trình hiển thị
│   ├── session-record.md     # Trường mới trong bản ghi phiên/khôi phục (tương thích ngược)
│   └── glossary.md           # Định dạng thuật ngữ và chuyển đổi từ văn bản cũ
├── checklists/requirements.md
└── tasks.md             # Phase 2 (/speckit-tasks; cần tạo lại cho shell thanh menu)
```

### Source Code (repository root)

```text
Sources/TransTools/
├── App.swift                         # MeetingModel: điều phối nhiều luồng; bỏ MainDashboardView/WindowGroup → Settings scene; MenuBarManager: bảng Cuộc họp, ghim, menu chuột phải
├── Shell/                            # MỚI (lần 2) — vỏ ứng dụng thanh menu
│   ├── PanelDestination.swift        #   Kiểu thuần: đích mở + ánh xạ chỉ số tab cũ; PanelRouter
│   ├── MenuBarMeetingPanelView.swift #   Thay TransToolsMenuBarPopoverView: bảng Cuộc họp + dải công cụ
│   ├── ToolPanelController.swift     #   Tổng quát MascotMiniToolsController: gọn/mở rộng, nhớ khung
│   ├── SettingsWindowView.swift      #   Nội dung Settings scene: danh sách mục + SettingsDashboardView
│   └── TranslationHostPanel.swift    #   Host luôn sống cho .translationTask (R18)
├── MascotFeatureWheel.swift          # Bỏ mục cửa sổ chính; thêm Bảng cuộc họp, Cài đặt, chấm trạng thái
├── MascotMiniTools.swift             # View mini giữ nguyên; controller chuyển sang Shell/ToolPanelController
├── CommandPaletteView.swift          # Chạy trong panel nổi riêng
├── Vocabulary.swift                  # GlobalHotkeyManager: thêm ⌥M mở bảng thanh menu
├── Capture.swift                     # AudioCapture: dùng 2 instance (hệ thống + micro); bật voice processing cho micro
├── Services.swift                    # LiveSpeech (1 instance/luồng), AITranslator, AppleNativeTranslator
├── SpeechTextReconciler.swift        # Giữ nguyên, dùng cho từng luồng
├── CaptionPresentationPolicy.swift   # Mở rộng: trộn hai luồng theo thời gian
├── LiveTranslationPacing.swift       # Giữ, chỉnh ngưỡng theo số đo
├── MeetingRecords.swift              # CaptionRecord/MeetingSession: thêm trường tùy chọn
├── MeetingCheckpointStore.swift      # Ghi trường mới vào journal
├── MeetingRecognitionTrace.swift     # Thêm mốc thời gian độ trễ
├── FloatingSubtitleView.swift        # Phụ đề nổi theo quy chuẩn mới, nhãn luồng, chỉ báo trạng thái
├── Meeting/                          # MỚI — logic thuần, có test
│   ├── MeetingStream.swift           #   Cấu hình + trạng thái một luồng
│   ├── MeetingStreamPipeline.swift   #   Capture → nhận diện → đối chiếu → hàng đợi dịch cho 1 luồng
│   ├── MeetingStreamCoordinator.swift#   Trộn câu, gán nhãn, loại trùng, đo độ trễ
│   ├── EchoSuppressionPolicy.swift   #   Quy tắc loại câu micro trùng tiếng loa
│   ├── CaptionLatencyTracker.swift   #   Mốc thời gian và p50/p95 trong phiên
│   └── MeetingGlossary.swift         #   Thuật ngữ có cấu trúc + bảo vệ khi dịch
└── SettingsDashboardView.swift       # Màn hình thuật ngữ (thay TextEditor)

Sources/SharedCore/
├── Theme.swift                       # Thêm TransToolsTypography, màu trạng thái, ContrastChecker; lần 2: glassTint
└── GlassPanelBackground.swift        # MỚI (lần 2): NSVisualEffectView .popover + lớp phủ tương phản

Tests/LocalTTSTests/
├── MeetingStreamCoordinatorTests.swift   # MỚI
├── EchoSuppressionPolicyTests.swift      # MỚI
├── CaptionLatencyTrackerTests.swift      # MỚI
├── MeetingGlossaryTests.swift            # MỚI
├── MeetingCheckpointTests.swift          # Mở rộng: trường luồng, tương thích ngược
├── DesignSystemTests.swift               # Mở rộng: contrast 4.5:1, thang cỡ chữ; lần 2: chữ trên kính mờ, nền trắng/đen xấu nhất
└── PanelDestinationTests.swift           # MỚI (lần 2): ánh xạ tab cũ → đích, không còn đích cửa sổ chính

scripts/
├── evaluate-meeting-stream.py        # Thêm báo cáo độ trễ p50/p95 và độ chính xác gán luồng
└── test-meeting-stream.sh            # Chạy kịch bản hai luồng

docs/
├── design/ui-guidelines.md           # Bộ quy chuẩn giao diện chung (FR-017a); lần 2: §3 viết lại cho shell thanh menu và kính mờ
└── validation/realtime-en-vi-YYYY-MM-DD.md  # Báo cáo xác minh khi hoàn thành
```

**Structure Decision**: Giữ cấu trúc Swift package hiện có. Logic mới của Cuộc họp tách ra
thư mục `Sources/TransTools/Meeting/` gồm các kiểu thuần (không phụ thuộc SwiftUI) để test
được và để thu nhỏ `MeetingModel` trong `App.swift` (10.699 dòng). Vỏ ứng dụng thanh menu đặt
trong `Sources/TransTools/Shell/`; `MainDashboardView` và các view chỉ dùng cho cửa sổ chính bị
xóa sau khi mọi chỗ gọi đã chuyển sang `PanelRouter`. Token giao diện và nền kính mờ dùng chung
đặt trong `SharedCore`. Không tạo target mới.

## Complexity Tracking

Không có vi phạm Constitution cần giải trình.
