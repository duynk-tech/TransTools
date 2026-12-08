# US3 lần 2 (Phase 5b): app thanh menu, panel công cụ, kính mờ — kết quả kiểm tra

Ngày: 2026-12-07. Bản cài: `/Applications/Trans Tools.app` dựng bằng `zsh scripts/build-trans-tools.sh`,
chữ ký kiểm bằng `codesign --verify --deep --strict`.

## Tự động

| Kiểm tra | Kết quả |
|---|---|
| `PanelDestinationTests`, `ToolPanelStateTests` (T071, T073) | 12/12 đạt |
| `ContrastTests` gồm `testGlassTextOverWorstCaseWallpaper` (T072) | 7/7 đạt |
| Toàn bộ `swift test` | LocalTTSTests 331 (14 bỏ qua) và MacToolsTests 223 (5 bỏ qua): mỗi bộ 1 lỗi có từ trước Phase 5b (`SystemIdleImpactTests.testTabsToRetainShrinksToActiveInEcoMode`, `VideoSubtitleTests.testSRTFollowsTrimCutsAndSpeed`) |

## Cửa sổ lúc chạy (danh sách cửa sổ của tiến trình, `CGWindowListCopyWindowInfo`)

| Tình huống | Kết quả |
|---|---|
| Mở app (hàng 12) | Chỉ mascot (190 × 186) và host dịch ẩn (2 × 2, alpha 0.01). Kiểu app `UIElement`, không có biểu tượng Dock. Lỗi tìm thấy và đã sửa: scene `Settings` của SwiftUI tự hiện lúc khởi động và mở luôn cửa sổ Cài đặt. |
| Mở lại app khi đang chạy | Bảng Cuộc họp 420 pt mở ngay dưới thanh menu, không có cửa sổ khác |
| `--mascot-preview` | Cửa sổ xem bộ chuyển động 980 × 640 |

## Ảnh chụp panel (`TRANS_TOOLS_SNAPSHOT_DIR`)

App tự mở bảng Cuộc họp và từng công cụ (gọn, mở rộng, tối thiểu 720 × 560) rồi ghi PNG. Nội
dung vẽ trên nền trắng vì vật liệu kính không vẽ được ngoài màn hình.

- Bảng Cuộc họp: đầu bảng có ô màu Cuộc họp, các công tắc và Ghim, Cài đặt, Thoát; hàng luồng không
  lặp lại nguồn/cặp ngôn ngữ; 5 ô màu công cụ với nhãn đầy đủ; huy hiệu số hiện đủ ("68").
- T078, cỡ 720 × 560: Dịch nhanh, Sổ tay, Đọc văn bản, Trò chuyện dùng được, không vỡ bố cục.
  Học ngôn ngữ làm tràn hàng tab: đã sửa (đủ chỗ thì hiện thêm "phút/ngày", thiếu chỗ thì tab cuộn
  ngang). Ở cỡ này nút "Cuộc họp & Hội thoại" của Sổ tay xuống hai dòng nhưng vẫn đọc được.

## Đo

| Đo | Kết quả |
|---|---|
| Chi phí kính mờ (quickstart §4 bước 4), lấy mẫu 60 s mỗi trạng thái | CPU app 0.98% khi bảng đóng, 1.10% khi bảng mở. WindowServer 24.0% rồi 20.8%, chênh lệch nằm trong nhiễu của các app khác. |
| Thời gian mở bảng với 3.000 câu (mục tiêu ≤ 300 ms) | **Chưa đo**: cần nạp 3.000 câu vào một cuộc họp |

## Chưa kiểm (cần người thao tác)

Các hàng quickstart §3 sau đây cần bấm chuột hoặc phím thật, chưa chạy: 13 (bắt đầu, đóng bảng,
mở lại, ghim), 14 (mở công cụ từ vòng mascot), 15 (ẩn mascot rồi mở mọi mục; về mã thì mọi mục
của vòng đều có trong bảng hoặc menu chuột phải, đã thêm "Dịch nội dung clipboard"), 16 (hình nền
trắng/đen, "Giảm độ trong suốt"), 17 (Dịch nhanh với Apple Translate khi chưa mở panel nào), 18
(⌘⇧T trong trình duyệt, ⌥M), cùng phím ⌘⇧ khi panel đang focus và VoiceOver đọc tên panel.

## Độ trễ dịch (2026-12-07, sau phản hồi "dịch chậm")

- Dịch Apple trong app: 20–50 ms mỗi câu khi phiên đã ấm, 280–375 ms cho câu đầu sau khi mở app
  (`TRANS_TOOLS_TRANSLATION_PROBE`). Bộ dịch không phải nguyên nhân.
- Cuộc họp 20:22 (22 câu): từ lúc hết lời đến lúc hiện bản dịch p50 1,37 s, p90 2,57 s. Trong
  đó chờ chốt câu p50 1,29 s, còn dịch sau khi chốt p50 0,10 s. Nguyên nhân: khi "Dịch sớm"
  tắt (mặc định), câu chỉ được dịch sau khi chốt, mà câu đã có dấu kết thúc vẫn chờ 1,2 s mới chốt.
- Sửa: câu đã kết thúc (". ? !", từ 2 từ) của luồng Đối tác được dịch ngay khi ngừng thay đổi
  theo nhịp đã chọn, không chờ chốt; khi chốt mà văn bản không đổi thì khóa câu và dùng lại bản
  dịch. Luồng Tôi vẫn chờ chốt vì kiểm tra tiếng vọng chạy lúc chốt. Test:
  `CompleteSentenceTranslationTests`.
- Sửa thêm: phiên Apple của panel host luôn sống không còn bị thay bởi phiên lạnh mỗi khi một
  panel mở rồi đóng. Yêu cầu dịch luôn đi vào phiên cũ nhất (đã ấm).
- "Dịch sớm" bật mặc định (FR-006 sửa ngày 2026-12-07): câu chưa có dấu kết thúc (ví dụ
  "I'm happy") không còn chờ chốt. Bản cài cũ được bật lại một lần
  (`SubtitleDisplayPreferences.applyEarlyTranslationDefault`).
- Chưa đo lại trên một cuộc họp thật sau khi sửa.

## Kính Liquid Glass kiểu macOS 27 (2026-12-07)

- `GlassPanelBackground` vẽ `NSGlassEffectView` trên macOS 26 trở lên; lớp phủ giữ nguyên độ đục nên
  bảo đảm tương phản không đổi. Chữ đậm hơn: chữ chính ≥ 7:1, chữ phụ và chữ mờ ≥ 4.5:1 trên nền
  xấu nhất (`ContrastTests`, 9/9 đạt). "Tăng độ tương phản" và "Giảm độ trong suốt" được hỗ trợ
  (`testGlassTintFollowsAccessibilitySettings`).
- Chữ phụ trước đây đo được 148,150,150 trong ảnh chụp (SwiftUI `.secondary` là chữ chính giảm độ
  đục, không theo mã màu), nghĩa là `testGlassTextOverWorstCaseWallpaper` không kiểm màu thật đang
  vẽ. Đã thay bằng `.glassSecondary` / `.glassTertiary` trong mọi view của TransTools; đo lại được
  63,68,74.
- Bỏ dải nền đặc sau hàng tab của Học, thay đường kẻ đậm bằng `PanelHairline`.
- Thêm: nút Sao chép bản ghi song ngữ ở chân bảng Cuộc họp (dùng được khi đang họp,
  `TranscriptCopyTests`), menu chuột phải chép bản dịch / câu gốc trên Phụ đề nhanh.
- Chưa kiểm bằng mắt: ảnh chụp panel vẽ ngoài màn hình nên không có lớp kính; cần xem panel thật
  trên hình nền sáng và tối.

## Đọc vào tai nghe theo từng câu (2026-12-07, phản hồi "dịch nhanh, đọc chậm")

- Nguyên nhân: bản dịch hiện sớm nhưng giọng đọc chỉ bắt đầu khi câu được chốt (chờ thêm khoảng
  1,2 s sau khi người nói ngừng); một đoạn nói dài chỉ được đọc khi đã nói xong cả đoạn. Với chế
  độ "Ưu tiên câu mới" (mặc định), mỗi câu mới cắt ngang câu đang đọc; khi đọc chậm hơn lời nói,
  hàng đợi bỏ câu cũ.
- Sửa: `LiveSpeechPlanner` đưa từng câu dịch đã trọn vào hàng đọc ngay khi bản dịch hiện (cả bản
  dịch sớm của câu đang nói), không đọc lại câu đã đọc khi câu được chốt hay nói tiếp.
  `TTSService.enqueueLiveSentences` không cắt câu đang đọc; câu đang chờ được đọc nhanh hơn 8% mỗi
  câu tồn (tối đa 24%); quá giới hạn (1 câu chờ với "Ưu tiên câu mới", 4 với "Đọc tuần tự") thì
  bỏ câu chờ cũ nhất. Đọc lời gốc vẫn chờ chốt câu như trước. Test: `LiveSpeechPlannerTests`.
- Tạo trước câu kế tiếp: giọng Offline (VieNeu, Supertonic, Qwen) tạo âm thanh đi trước phần đang
  phát một chút; khi câu đang đọc đã tạo xong mà còn đang phát, câu kế tiếp trong hàng bắt đầu tạo
  ngay và âm thanh của nó xếp nối sau (`TTSEngineRouter.synthesizeAndPlay(continuing:)`), nên giữa
  hai câu không còn khoảng chờ tạo giọng. Chỉ áp dụng khi hai câu cùng một giọng Offline
  (`SentenceChainingTests`); Edge và giọng hệ thống giữ cách cũ.
- Chưa đo trên cuộc họp thật (không phát âm thanh thử trên máy người dùng).
