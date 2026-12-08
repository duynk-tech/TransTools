# Quickstart: Kiểm chứng dịch realtime Anh – Việt hai luồng

Hướng dẫn chạy và kiểm chứng feature đầu-cuối. Chi tiết hành vi xem
[contracts/](contracts/) và [data-model.md](data-model.md); không lặp lại ở đây.

## 0. Chuẩn bị

- macOS 15+ trên Apple Silicon (để có Apple Translate local); macOS 14 chỉ kiểm phần không cần
  dịch Apple.
- Đã cài bộ dịch Apple en↔vi (Cài đặt hệ thống → Chung → Ngôn ngữ & Vùng → Ngôn ngữ dịch).
- Quyền: Micro, Nhận dạng giọng nói, Ghi màn hình & Âm thanh hệ thống cho bản build thử.
- Bộ audio kiểm thử chuẩn (giả định trong spec): thư mục ngoài repo gồm các file tiếng Anh và
  tiếng Việt có transcript tham chiếu, nhiều giọng, có khoảng nghỉ và tạp âm. Không đưa ghi âm
  cá nhân vào repo.

## 1. Kiểm tra tự động (chạy trước mọi kiểm tra thủ công)

```bash
swift build
```

```bash
swift test --filter "MeetingStreamCoordinatorTests|EchoSuppressionPolicyTests|CaptionLatencyTrackerTests|MeetingGlossaryTests|MeetingCheckpointTests|DesignSystemTests|CaptionPresentationPolicyTests|PanelDestinationTests"
```

```bash
zsh scripts/test-meeting-stream.sh
```

Kỳ vọng: tất cả đạt. Các test phải bao phủ:

| Test | Chứng minh |
|---|---|
| Coordinator trộn hai luồng | Thứ tự theo `start`, nhãn luồng đúng, câu `locked` không bị ghi đè (FR-003, FR-009a) |
| Echo policy | Câu micro chồng ≥ 70% với hoạt động loa và năng lượng thấp → `suppress`; không có hoạt động loa → `keep` (FR-009b) |
| Latency tracker | p50/p95 đúng trên dữ liệu mẫu; không giữ văn bản |
| Glossary | Chuyển đổi chuỗi cũ; bảo vệ token khi dịch; token mất → dùng bản dịch thường |
| Checkpoint/Sổ tay | Bản ghi cũ đọc được; bản ghi hai luồng khôi phục đủ `streamRole` (FR-025) |
| Design system | Mọi cặp chữ/nền của Cuộc họp và phụ đề nổi ≥ 4.5:1 ở sáng/tối, nền ≥ 40%; chữ trên lớp phủ kính mờ ≥ 4.5:1 với nền trắng và đen phía sau (SC-007, FR-017b) |
| Panel destination | Mọi chỉ số tab cũ ánh xạ đúng đích; không đích nào mở cửa sổ chính (FR-022a) |

## 2. Build và chạy app

```bash
zsh scripts/build-trans-tools.sh
```

```bash
open "build.noindex/Trans Tools.app"
```

## 3. Kịch bản thủ công

| # | Thao tác | Kết quả mong đợi | Tiêu chí |
|---|---|---|---|
| 1 | Chỉ bật luồng Đối tác, phát audio tiếng Anh chuẩn qua loa/âm thanh hệ thống | Lời gốc hiện ≤ 1 s; bản dịch tiếng Việt hiện dưới mỗi câu; câu cũ không đổi | US1, SC-001, SC-002 |
| 2 | Bật thêm luồng Tôi (đeo tai nghe), đọc vài câu tiếng Việt xen kẽ audio tiếng Anh | Câu "Tôi" có bản dịch tiếng Anh; thứ tự đúng thời gian; nhãn chữ + màu | US2, FR-008, FR-009a |
| 3 | Lặp bước 2 nhưng dùng loa, không tai nghe | Gợi ý tai nghe hiện; không có câu trùng giữa hai luồng | FR-009b, SC-010 |
| 4 | Thu hồi quyền micro rồi bắt đầu | Thẻ "Tôi" báo thiếu quyền + nút mở Cài đặt; luồng Đối tác vẫn chạy | Edge case, FR-012 |
| 5 | Chọn nhà cung cấp AI cho luồng Đối tác, ngắt mạng | Thông báo có hành động; lời gốc tiếp tục; không tự chuyển nhà cung cấp | FR-012, FR-013 |
| 6 | Trên phụ đề nổi: đổi cỡ chữ 5 mức, độ mờ, chế độ, vị trí; khởi động lại app | Áp dụng ngay và giữ lại | FR-015 |
| 7 | Ghim, chờ 3 câu mới, bấm "Về trực tiếp" | Nội dung ghim đứng yên, thu vẫn chạy; trở về câu mới nhất | FR-019 |
| 8 | Bật "Ẩn khỏi chia sẻ màn hình", chia sẻ màn hình trong Zoom, Meet và Teams | Người xem không thấy phụ đề; ghi lại ứng dụng nào không tuân thủ | FR-021, R10 |
| 9 | Thêm thuật ngữ "sprint review" (giữ nguyên), phát câu chứa cụm này | Bản dịch giữ "sprint review" | US4, SC-008 |
| 10 | Dùng VoiceOver và chỉ bàn phím: bắt đầu, bật/tắt micro, ghim, sao chép một câu | Thao tác được hết, nhãn đọc đúng | FR-018, FR-020, FR-022 |
| 11 | Đang chạy hai luồng, buộc thoát app (`kill -9`) rồi mở lại | Phiên được khôi phục đủ câu và nhãn luồng vào Sổ tay | FR-025 |
| 12 | Mở app | Không có cửa sổ nào, không có biểu tượng Dock; chỉ biểu tượng thanh menu (và mascot) | FR-022a |
| 13 | Bấm biểu tượng thanh menu, bắt đầu cuộc họp, đóng bảng, mở lại | Cuộc họp vẫn chạy; bản ghi tiếp tục; ghim bảng thì bấm ra ngoài không đóng | FR-022b, US3 kịch bản 1 |
| 14 | Mở lần lượt 5 công cụ từ thanh menu rồi từ vòng mascot; bấm Mở rộng từng cái | Panel gọn rồi mở rộng có đủ tính năng tab cũ (xuất Sổ tay, biên bản, học đầy đủ…); khung mở rộng được nhớ | FR-022c |
| 15 | Ẩn mascot; thử mở lại mọi mục từng có trên vòng | Mục nào cũng mở được từ bảng thanh menu hoặc menu chuột phải | FR-022d |
| 16 | Đổi hình nền sang trắng tinh rồi đen tinh, bật/tắt giao diện tối và "Giảm độ trong suốt" | Chữ trong bảng và panel đọc rõ; giảm trong suốt thì nền đặc | FR-017b, SC-007 |
| 17 | Mở app khi chưa mở panel nào, dùng Dịch nhanh với Apple Translate | Dịch được ngay (host phiên dịch luôn sống) | R18 |
| 18 | Bấm ⌘⇧T trong trình duyệt khi Trans Tools đang chạy | Trình duyệt mở lại tab, Trans Tools không phản ứng; ⌥M mở bảng thanh menu | R17 |

## 4. Đo độ trễ, độ chính xác và tài nguyên

1. Bật "Nhật ký kiểm thử nhận dạng" trong menu, chạy bộ audio chuẩn, lưu phiên.
2. Tính WER/CER, độ trễ p50/p95 và độ chính xác gán luồng:

```bash
python3 scripts/evaluate-meeting-stream.py NOTEBOOK_JSON REFERENCE_TXT --session-id TEST_SESSION_UUID
```

3. Đo CPU/RSS cho ba cấu hình (một luồng mốc, hai luồng, phiên dài):

```bash
python3 scripts/measure-macos-cpu.py two-streams 1200 output/two-streams-cpu.json
```

4. Đo kính mờ: CPU của app và WindowServer trong 60 giây khi bảng thanh menu mở (có bản ghi
   chạy) và 60 giây khi mọi panel đóng; so với bản có cửa sổ chính ẩn (R15, Constitution II).

Kỳ vọng: SC-001 (p50 ≤ 1,5 s, p95 ≤ 3 s), SC-003 (WER giảm ≥ 20% so với v1.4.6 trên cùng bộ
audio), SC-005 (giờ cuối chậm hơn giờ đầu ≤ 10%, bộ nhớ tăng ≤ 15% sau 30 phút), CPU hai luồng
≤ ~2× mốc một luồng.

SC-004 (chất lượng dịch) và SC-006 (người dùng thử) cần người đánh giá song ngữ và 5 người dùng
thử; không tự động hóa.

## 5. Ghi kết quả

Viết `docs/validation/realtime-en-vi-YYYY-MM-DD.md`: số đo, ứng dụng họp đã thử, phần **chưa**
kiểm (ví dụ nhiều màn hình, Windows). Không ghi nội dung hội thoại cá nhân.
