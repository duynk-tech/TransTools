# Research: Tối ưu dịch realtime Anh – Việt

Phase 0 của [plan.md](plan.md). Mỗi mục: quyết định, lý do, phương án đã cân nhắc. Các số đo
"trên máy" lấy ngày 2026-12-07 trên máy phát triển (macOS 27, Apple Silicon) bằng script thăm
dò tạm, không phải kiểm thử sản phẩm.

## R1. Kiến trúc hai luồng

**Decision**: Tách đường xử lý hiện có của `MeetingModel` (một `AudioCapture`, một
`LiveSpeech`, trạng thái đối chiếu và hàng đợi dịch đặt thẳng trong model) thành
`MeetingStreamPipeline` — một instance cho mỗi luồng. `MeetingStreamCoordinator` giữ danh sách
câu chung, gán nhãn luồng, sắp theo `start` tuyệt đối của phiên, chạy chính sách loại trùng
(R2) và đo độ trễ (R6). `MeetingModel` chỉ còn giữ trạng thái giao diện và gọi coordinator.

**Rationale**: Mọi trạng thái đối chiếu hiện tại (`speechRotationTail`, `speechContinuation`,
`currentID`, `translatedOriginal`, …) là theo một luồng; nhân đôi chúng trong `App.swift` sẽ
khó test và dễ lẫn. Tách kiểu thuần cho phép test bằng dữ liệu giả không cần audio
(Constitution III) và giữ một luồng hoạt động như hiện tại khi luồng micro tắt.

**Alternatives considered**:
- Trộn hai nguồn audio vào một recognizer: không phân biệt được người nói, và một recognizer
  chỉ nhận một locale → không dịch được hai chiều.
- Hai `MeetingModel` riêng: nhân đôi lưu phiên/khôi phục/phụ đề, không trộn được thứ tự.

## R2. Micro thu lại tiếng loa (echo)

**Decision**: Ba lớp, theo thứ tự:
1. Bật voice processing (AEC) trên input node của `AVAudioEngine` cho luồng micro khi luồng
   hệ thống cũng đang chạy.
2. `EchoSuppressionPolicy` (kiểu thuần): bỏ một câu micro khi trong khoảng thời gian của nó,
   luồng hệ thống có hoạt động giọng nói chồng ≥ 70% thời lượng **và** mức năng lượng micro
   không vượt mức nền ước lượng từ echo quá một ngưỡng (mặc định 6 dB). Ngoài ra, nếu bản
   nhận diện micro (vi-VN) có tỷ lệ từ tiếng Việt có dấu thấp bất thường trong khi luồng hệ
   thống đang nói, câu bị đánh dấu "nghi echo" và ẩn khỏi phụ đề nhưng vẫn giữ trong bản ghi
   với cờ để người dùng xem lại.
3. Gợi ý "Dùng tai nghe để kết quả tốt nhất" khi bật cả hai luồng mà thiết bị ra là loa.

**Rationale**: AEC của hệ thống không bảo đảm khử âm của ứng dụng khác (Zoom/Meet) trên mọi
cấu hình, nên cần lớp quyết định ở mức câu có thể test bằng dữ liệu tổng hợp. So khớp văn bản
giữa hai luồng không dùng được vì hai luồng khác ngôn ngữ (echo tiếng Anh bị recognizer vi-VN
nhận thành chữ vô nghĩa, không giống câu tiếng Anh).

**Alternatives considered**: Chỉ yêu cầu tai nghe (không đạt edge case trong spec); so khớp
văn bản đa ngôn ngữ (không tin cậy); tách nguồn bằng mô hình ML (nặng, ngoài phạm vi).

**Rủi ro còn mở**: Ngưỡng 70%/6 dB cần hiệu chỉnh bằng bộ audio kiểm thử (SC-010); khi người
dùng và đối tác nói cùng lúc thật, chính sách có thể bỏ nhầm câu micro — vì vậy câu bị bỏ
được giữ trong bản ghi với cờ thay vì xóa.

## R3. Bộ nhận diện giọng nói cho từng luồng

**Decision**:
- Luồng hệ thống (tiếng Anh): `SFSpeechRecognizer` on-device như hiện tại; `SpeechAnalyzer`
  vẫn là lựa chọn thử nghiệm sẵn có, bật được khi macOS và locale hỗ trợ.
- Luồng micro (tiếng Việt): `SFSpeechRecognizer` vi-VN với `requiresOnDeviceRecognition`.
- Khi locale không hỗ trợ on-device, recognizer dùng máy chủ Apple: giao diện phải hiện nhãn
  "Nhận diện · trực tuyến (Apple)" và người dùng phải đồng ý trước lần đầu.

**Rationale**: Thăm dò trên máy: `SFSpeechRecognizer` en-US và vi-VN đều
`supportsOnDeviceRecognition = true`; `SpeechTranscriber.supportedLocales` có 9 locale tiếng
Anh nhưng **không có tiếng Việt**. Vì vậy không thể chuyển hẳn sang `SpeechAnalyzer` cho cả hai
luồng. Code hiện tại tự đặt `requiresOnDeviceRecognition = false` khi không hỗ trợ mà không
báo — vi phạm Constitution I, cần sửa.

**Alternatives considered**: Mô hình nhận diện local bên ngoài (Whisper/ONNX): tốn tài nguyên,
ngoài phạm vi đợt này; có thể là spec riêng nếu chất lượng tiếng Việt của Apple không đạt SC-003.

## R4. Dịch cho từng luồng

**Decision**: Mỗi luồng giữ một phiên dịch Apple (`TranslationSession`) riêng cho cặp của nó
(en→vi, vi→en), được làm nóng khi bắt đầu phiên như cơ chế hiện có. Nhà cung cấp AI/trực tuyến
vẫn dùng được nhưng chỉ khi người dùng chọn cho luồng đó. Trên macOS 14 (không có Apple
Translation), cuộc họp yêu cầu người dùng chọn nhà cung cấp, không tự chọn.

**Rationale**: Session tái sử dụng đã giảm độ trễ câu đầu từ ~1,8 s xuống ~0,37 s (đo
2026-10-03, en→vi). Trạng thái cài bộ vi→en chưa xác minh trong đợt này (thăm dò
`LanguageAvailability` ngoài app bundle bị treo) → kiểm tra trong app ở bước chuẩn bị phiên và
hướng dẫn cài nếu thiếu (edge case "bộ ngôn ngữ chưa cài").

**Alternatives considered**: Một session dùng chung đổi cặp liên tục: tạo lại session tốn
thời gian và làm mất lợi ích làm nóng.

## R5. Giảm nhảy chữ và trễ hiển thị (P1)

**Decision**: Giữ `SpeechTextReconciler` và `LiveTranslationPacing` hiện có, không viết lại.
Thay đổi: (a) đo trước khi chỉnh — thêm mốc thời gian (R6) và chạy bộ audio chuẩn để lấy p50/
p95 hiện tại; (b) khóa câu đã chốt bằng `sourceRevision` sau khi bản dịch hiển thị (FR-003);
(c) giới hạn một câu hiển thị ≤ 3 dòng bằng chia ở ranh giới tự nhiên — mở rộng
`CaptionSegmenter` hiện có, ngưỡng theo số ký tự hiển thị thay vì số từ; (d) dịch sớm (FR-006)
dùng `publishPartialTranslation` hiện có, đặt sau một tùy chọn rõ ràng.

**Rationale**: Các lỗi nhảy chữ đã biết đã được sửa trong đợt 2026-10 (11 test hồi quy); chưa
có số đo đầu-cuối nên chỉnh ngưỡng mù sẽ không chứng minh được SC-001–SC-003.

**Alternatives considered**: Viết lại bộ chia câu bằng mô hình ngôn ngữ: chậm và khó test.

## R6. Đo độ trễ từng câu

**Decision**: `CaptionLatencyTracker` ghi cho mỗi câu: `speechStartAt`, `firstPartialShownAt`,
`speechEndAt` (thời điểm từ cuối theo timed words), `finalizedAt`, `translationShownAt`. Tính
p50/p95 trong phiên để hiện cảnh báo trễ (FR-016) và ghi vào recognition trace (đã có, opt-in)
để `evaluate-meeting-stream.py` báo cáo. Chỉ lưu mốc thời gian, không lưu audio.

**Rationale**: SC-001/SC-002/SC-005 đều đo theo câu; recognition trace hiện có là nơi tự nhiên
để xuất dữ liệu cho script đánh giá.

## R7. Thuật ngữ

**Decision**: Nâng `meetingGlossary` (chuỗi `term = translation` mỗi dòng, lưu
`UserDefaults`) thành danh sách `GlossaryEntry` có cấu trúc, lưu JSON trong `UserDefaults` dưới
khóa mới; lần đầu đọc thì chuyển đổi từ chuỗi cũ và giữ chuỗi cũ không xóa. Áp dụng ở ba chỗ:
(1) đưa các cụm nguồn vào `contextualStrings` của recognizer luồng tương ứng (tăng khả năng
nhận đúng tên riêng); (2) trước khi dịch Apple, thay cụm khớp bằng token giữ chỗ rồi khôi phục
thành cách viết mong muốn sau khi dịch; (3) với nhà cung cấp AI, đưa vào prompt như hiện có
(`AITranslator.glossaryRules`).

**Rationale**: Hệ thống thuật ngữ đã tồn tại nhưng chỉ có tác dụng với AI; Apple Translate
không nhận glossary nên cần bảo vệ bằng token. Giữ chuỗi cũ đáp ứng Constitution IV.

**Alternatives considered**: Sửa hậu kỳ bản dịch bằng tìm-thay: không biết bản dịch của thuật
ngữ nằm đâu trong câu đích.

## R8. Tài nguyên khi chạy hai luồng và phiên dài

**Decision**: Hàng đợi dịch mỗi luồng giữ `maxConcurrent = 3` như hiện tại nhưng tổng hai luồng
tối đa 4 việc dịch đồng thời; danh sách phụ đề chỉ render cửa sổ câu gần nhất (lazy), bản ghi
đầy đủ nằm trong model; vòng xoay recognition request 2 s giữ theo từng luồng. Đo CPU/RSS bằng
`scripts/measure-macos-cpu.py` cho: một luồng (mốc), hai luồng, phiên 2 giờ.

**Rationale**: Constitution II yêu cầu số đo trước/sau; mốc một luồng hiện có (33,75% một lõi,
RSS 145–154 MB, 2026-10-07) nhưng không cùng điều kiện nên phải đo lại mốc.

## R9. Bộ quy chuẩn giao diện chung

**Decision**: Mở rộng `SharedCore/Theme.swift`: thêm `TransToolsTypography` (thang cỡ chữ dựa
trên text style của hệ thống để theo Dynamic Type/cỡ chữ hệ thống), màu trạng thái ngữ nghĩa
(đang nghe, tạm dừng, trên máy, trực tuyến, cảnh báo, lỗi) và màu nhãn hai luồng, cùng hàm
`ContrastChecker` tính tỷ lệ tương phản WCAG để test. Giữ spacing 4/8/12/16/24 và control
28/32/36 pt theo đợt rà 2026-11-02. Viết `docs/design/ui-guidelines.md` mô tả token, trạng thái
điều khiển và cách viết nhãn tiếng Việt.

**Rationale**: Đã có token spacing/radius/màu nhưng thiếu kiểu chữ và màu trạng thái; đặt trong
`SharedCore` để bảng thanh menu, panel công cụ và mascot dùng chung (Constitution V). Test contrast tự động
đáp ứng SC-007 mà không cần soi tay.

**Alternatives considered**: Tài liệu Figma/ngoài repo: không kiểm bằng test được.

## R10. Ẩn phụ đề khỏi chia sẻ màn hình

**Decision**: Đặt `NSWindow.sharingType = .none` cho cửa sổ phụ đề nổi khi bật tùy chọn (FR-021),
và kiểm thực tế với Zoom, Google Meet (Chrome), Microsoft Teams, cùng công cụ chụp màn hình hệ
thống. Nếu một ứng dụng vẫn ghi được cửa sổ, giao diện ghi rõ giới hạn đó cạnh tùy chọn.

**Rationale**: Đây là cơ chế duy nhất của AppKit; hành vi với các ứng dụng dùng
ScreenCaptureKit trên macOS mới cần xác minh thực tế nên không hứa tuyệt đối trong giao diện.

## R11. Phạm vi Windows

**Decision**: Không thay đổi bản Windows. Ghi khoảng chênh (hai luồng, thuật ngữ có cấu trúc,
quy chuẩn giao diện) vào `docs/windows-build-guide.md` khi hoàn thành. Trường mới trong bản ghi
phiên là tùy chọn nên không ảnh hưởng định dạng dùng chung.

## R12. Ứng dụng thanh menu, không còn cửa sổ chính

**Decision**: Bỏ `WindowGroup { MainDashboardView }`. Scene duy nhất là `Settings { … }` của
SwiftUI (cửa sổ Cài đặt, ⌘,), chứa danh sách mục bên trái và `SettingsDashboardView` (chuyển từ
cột cài đặt hiện có). App luôn ở chính sách kích hoạt `.accessory` (không có biểu tượng Dock
thường trực); chỉ chuyển tạm sang `.regular` khi cửa sổ Cài đặt đang mở, như `AppActivation`
đang làm với cửa sổ chính. Mở Cài đặt bằng `openSettings` (macOS 14+) rồi kích hoạt app.

**Thay đổi khi làm (Phase 5b)**: `openSettings` chỉ gọi được từ một view SwiftUI đang hiện, còn
đường mở Cài đặt từ AppKit (`showSettingsWindow:`) bị chặn trên macOS 14. Vì vậy cửa sổ Cài đặt là
một `NSWindow` do `SettingsWindowController` (`Shell/SettingsWindowView.swift`) tạo, mở qua
`PanelRouter.open(.settings)`. Scene `Settings` của SwiftUI vẫn còn, chỉ để mang `.commands`
(menu và phím ⌘,); SwiftUI trình bày scene này lúc khởi động vì app không có cửa sổ chính khác,
nên view giữ chỗ tự đóng cửa sổ của nó ngay và chỉ chuyển sang cửa sổ Cài đặt thật khi được mở
sau lúc khởi động. `ToolKind` là bí danh của `MascotMiniTool` có sẵn.

Mọi lời gọi `showMainWindow()` / `selectedDashboardTab = n` (khoảng 64 chỗ trong 12 file) đi qua
một kiểu thuần `PanelDestination` (`meeting`, `tool(ToolKind)`, `settings(section)`) và
`PanelRouter.open(_:)`. Bảng ánh xạ chỉ số tab cũ → đích mới có test, để không sót chỗ gọi:
0 → bảng Cuộc họp, 1 → Sổ tay, 2 → Dịch nhanh, 3 → Học ngôn ngữ, 4 → Cài đặt, 5 → Trò chuyện,
6 → Đọc văn bản.

Những thứ đang gắn vào cửa sổ chính phải chuyển chỗ:

| Hiện ở cửa sổ chính | Chuyển sang |
|---|---|
| Thông báo lỗi lưu dữ liệu (`storageError`) | Cảnh báo trong bảng thanh menu, tự mở bảng |
| Giới thiệu, cập nhật (sheet) | Mục trong cửa sổ Cài đặt |
| Bảng lệnh ⌘K | Panel nổi riêng, mở từ thanh menu và ⌘K khi panel đang focus |
| `.enableAppleTranslationSession`, làm nóng bộ dịch | Host luôn sống (R18) |
| Đóng app khi chưa lưu được Sổ tay: "giữ cửa sổ để thấy lỗi" | Mở bảng thanh menu và hiện lỗi ở đó |
| Menu "Cuộc họp" trên thanh menu hệ thống | Menu chuột phải của biểu tượng thanh menu (R17) |

**Rationale**: Người dùng chọn bỏ cửa sổ chính, giữ Cài đặt (Clarifications Q1). Settings
scene là cách chuẩn của macOS và tự có ⌘,. Một bộ định tuyến thuần thay cho 64 chỗ gọi rải rác
là trừu tượng mới duy nhất, cần để không còn đường nào mở cửa sổ đã bỏ (Constitution V).

**Alternatives considered**: Giữ cửa sổ chính ẩn làm "chế độ đầy đủ": người dùng đã từ chối.
Cài đặt dạng panel: danh sách dài (thuật ngữ, mô hình) bị chật.

## R13. Bảng Cuộc họp trên thanh menu

**Decision**: Mở rộng `TransToolsMenuBarPanel` (NSPanel neo dưới biểu tượng, đã có) thành bảng
Cuộc họp rộng 420 pt, cao theo nội dung tới tối đa 70% `visibleFrame` của màn hình chứa biểu
tượng. Thứ tự từ trên xuống:

1. Đầu bảng: trạng thái (sẵn sàng / đang chạy + thời lượng), cặp ngôn ngữ, nhà cung cấp và nhãn
   Trên máy/Trực tuyến, nút ghim bảng.
2. Hai luồng (`MeetingStreamSetupView` hiện có, dạng gọn) và nút Bắt đầu/Dừng là hành động
   chính duy nhất (dùng `primaryActionFill`/`stopActionFill`).
3. Cảnh báo (`MeetingWarningBar` hiện có) khi cần.
4. Bản ghi trực tiếp cuộn được (dòng `CaptionCardView` hiện có), tự cuộn theo câu mới trừ khi
   người dùng cuộn lên.
5. Chân bảng: Xuất, Lưu vào Sổ tay, Xóa bảng ghi.
6. Dải công cụ: 5 công cụ (R14), Phụ đề nổi, Chip Chip, Eco, Cài đặt, Thoát.

Bảng tự đóng khi bấm ra ngoài; **ghim** tắt việc tự đóng để đặt cạnh Zoom/Meet. Cuộc họp vẫn
chạy khi bảng đóng (FR-022b). Bản ghi trong bảng chỉ dựng khi bảng hiện, và giới hạn số dòng
hiển thị (ví dụ 200 câu gần nhất, phần còn lại trong Sổ tay) để bảng mở nhanh ở phiên 3 giờ.

**Rationale**: Clarifications Q2. Tái dùng các view đã làm ở đợt trước (luồng, cảnh báo, dòng
câu) thay vì viết lại. Giới hạn dòng theo Constitution II.

**Alternatives considered**: `NSPopover` của hệ thống: không ghim được, mũi tên chiếm chỗ.
Panel cuộc họp tách riêng: thêm một cửa sổ nữa, người dùng chọn bảng thanh menu.

## R14. Công cụ dạng panel nổi

**Decision**: Tổng quát `MascotMiniToolsController` thành `ToolPanelController` với một panel
nổi dùng chung, hai cỡ:

- **Gọn** (mặc định, 440 × 320–720 như hiện tại): view mini đang có (`MiniNotebook`,
  `MiniReader`, `MiniVocabularyReview`, …).
- **Mở rộng**: nút "Mở rộng" (thay cho `openFull` mở cửa sổ chính) đổi panel sang view đầy đủ
  hiện có (`QuickTranslateView`, Sổ tay, `LearningStudioView`, `AIConversationView`,
  `TextReaderView`), đổi được cỡ, nhớ khung theo từng công cụ.

Mở từ thanh menu: panel đặt cạnh bảng thanh menu (trái hoặc phải, không đè bảng; dưới biểu tượng
khi bảng đã đóng); mở từ vòng mascot: đặt cạnh mascot như hiện
tại. Đóng panel thì bỏ view đang host để giải phóng bộ nhớ (Constitution II). Mục "Tùy chọn
nhanh" của mini tool giữ nguyên, có nút mở cửa sổ Cài đặt.

**Rationale**: Clarifications Q3: giữ mọi tính năng của các tab cũ, chỉ đổi nơi mở. Tái dùng
view đầy đủ tránh viết lại 5 công cụ; panel gọn giữ cách dùng nhanh hiện có.

**Risks to verify**: Các view đầy đủ được viết cho cửa sổ lớn (khoảng 1.000 pt) và có thể dùng
`NavigationSplitView`, sheet hoặc toolbar. Mỗi view cần kiểm ở cỡ mở rộng tối thiểu
(720 × 560); view nào vỡ thì dùng bố cục một cột trong panel.

**Alternatives considered**: Mỗi công cụ một cửa sổ riêng: nhiều cửa sổ, trái với hướng
"không cửa sổ". Chỉ giữ view mini: mất tính năng (biên bản, xuất, học đầy đủ).

## R15. Phong cách kính mờ

**Decision**: Một `GlassPanelBackground` dùng chung cho bảng thanh menu, panel công cụ, vòng
mascot và bảng lệnh: `NSVisualEffectView` vật liệu `.popover`, `blendingMode = .behindWindow`,
`state = .active`; panel `isOpaque = false`, nền trong suốt, góc 14 pt, viền mảnh
`separator` và bóng hệ thống. Theo sáng/tối hệ thống, và tự về nền đặc khi bật "Giảm độ trong
suốt" trong Trợ năng (hệ thống tự làm).

Chữ không đặt thẳng lên vật liệu: thêm lớp phủ `TransToolsSurface.glassTint` (trắng trong
sáng, gần đen trong tối) với độ đục tối thiểu đủ để chữ phụ đạt 4.5:1 trong trường hợp xấu nhất
(hình nền trắng tuyệt đối hoặc đen tuyệt đối phía sau). Test tính tương phản trên màu tổng hợp
của lớp phủ với cả hai nền xấu nhất. Màu nhấn mint chỉ dùng cho trạng thái và một hành động
chính mỗi panel. Phụ đề nổi giữ thiết lập độ mờ 40–100% riêng; dưới 100% dùng cùng vật liệu
cộng lớp phủ tối và viền chữ như hiện có.

**Rationale**: Clarifications Q4. Vật liệu hệ thống cho cảm giác macOS hiện đại; lớp phủ cố
định là cách duy nhất chứng minh được tương phản bằng test vì vật liệu phụ thuộc hình nền.

**Cost**: Làm mờ phía sau cửa sổ tốn GPU của WindowServer khi panel hiện. Đo CPU/GPU trước và
sau với bảng thanh menu mở 60 giây và đóng (Constitution II); vật liệu chỉ hoạt động khi panel
hiện.

**Alternatives considered**: Nền tối đặc với màu neon: bỏ giao diện sáng. Gradient pastel:
khó giữ 4.5:1.

## R16. Vai trò của mascot

**Decision**: Mascot bật mặc định, ẩn/hiện từ dải công cụ của bảng thanh menu và từ menu chuột
phải. Vòng công cụ (`MascotFeatureWheel`): bỏ mục `mainWindow`, thêm "Bảng cuộc họp" (mở bảng
thanh menu) và "Cài đặt"; giữ Phụ đề, OCR, Dịch clipboard, 5 công cụ, Tắt. Khi cuộc họp chạy,
mục Cuộc họp và mascot có chấm trạng thái (màu trạng thái "đang nghe" của bộ quy chuẩn). Mọi
mục trên vòng đều có trong bảng thanh menu, nên ẩn mascot không mất tính năng.

**Rationale**: Clarifications Q5: thanh menu là lối vào chính, mascot là lối tắt.

## R17. Phím tắt khi không có menu ứng dụng

**Decision**: App ở chế độ `.accessory` không hiện menu "Cuộc họp" trên thanh menu hệ thống,
nên:

- ⌘⇧R, ⌘⇧T, ⌘⇧M, ⌘⇧L, ⌘K hoạt động khi một panel của Trans Tools đang focus, và hiện kèm phím
  trong menu chuột phải của biểu tượng thanh menu và trong tooltip.
- **Không** đăng ký chúng thành phím toàn cục: ⌘⇧T là "mở lại tab đã đóng" của trình duyệt.
- Thêm một phím toàn cục ⌥M "Mở bảng Cuộc họp", bật/tắt trong Cài đặt như các phím Option
  hiện có (⌥D/T/F/E/S), dùng cùng cơ chế `RegisterEventHotKey`. Bản đầu của quyết định này ghi
  ⌥T; khi làm thì ⌥T đã được đăng ký cho một phím Option có sẵn nên đổi sang ⌥M.

**Rationale**: Giữ FR-022 (phím có sẵn và hiện trong menu) mà không chiếm phím của app khác.

## R18. Host phiên dịch Apple khi không có cửa sổ chính

**Decision**: `.translationTask` của Apple cần một SwiftUI view đang hiện. Hiện tại nó gắn vào
cửa sổ chính và các view phụ đề. Tạo một panel host nhỏ luôn sống từ lúc mở app (không kích
hoạt, trong suốt, bỏ qua chuột, không hiện trong chia sẻ màn hình), chứa `AppleTranslationContainer`
và bước làm nóng hai chiều. Bước đầu của triển khai là thử nghiệm: xác nhận session vẫn được
cấp khi host trong suốt và không có cửa sổ nào khác mở; nếu không được, host trong bảng thanh
menu và phụ đề nổi như hiện tại cộng với làm nóng khi bắt đầu cuộc họp.

**Rationale**: Bỏ cửa sổ chính mà không thay host sẽ làm Dịch nhanh và làm nóng mô hình mất
phiên dịch Apple ngay khi mở app.

## Tổng hợp

Không còn mục NEEDS CLARIFICATION trong Technical Context. Các điểm cần xác minh khi triển khai
(không chặn kế hoạch): trạng thái cài bộ dịch vi→en (R4), ngưỡng loại echo (R2), hành vi
`sharingType` với từng ứng dụng họp (R10), view đầy đủ ở cỡ panel (R14), chi phí GPU của kính
mờ (R15), host phiên dịch Apple trong suốt (R18).
