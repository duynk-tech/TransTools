# Kiểm chứng dịch realtime Anh – Việt hai luồng · 07/12/2026

Theo `specs/001-realtime-en-vi-translation/quickstart.md`. Chỉ macOS (Apple Silicon). Lần này
chỉ chạy phần tự động và build; **chưa** chạy kịch bản thủ công hay đo trên audio thật.

## 1. Kiểm tra tự động

| Bước | Kết quả |
|---|---|
| `swift build` | Đạt |
| 7 nhóm test của quickstart (coordinator, echo, latency, glossary, checkpoint, design system, caption presentation) | 64 test, đạt |
| Toàn bộ `LocalTTSTests` | 319 test, 14 bỏ qua, 1 lỗi: `SystemIdleImpactTests.testTabsToRetainShrinksToActiveInEcoMode` (test chưa commit, không thuộc feature này) |
| `scripts/test-speech-text.sh` | Đạt |
| `scripts/test-meeting-stream.sh` | Dừng ở "draft waits briefly before translation": do thay đổi chưa commit trong `LiveTranslationPacing.swift`, không thuộc feature này |
| Python `test_meeting_stream_metrics.py` | Đạt |

## 2. Build app

`scripts/build-trans-tools.sh` (bản release) đạt; `codesign --verify` đạt với
`build.noindex/Trans Tools.app`. Chưa mở app để chạy thử trong lần này.

## 3. Kịch bản thủ công

Chưa chạy kịch bản nào trong 11 kịch bản (luồng Đối tác, luồng Tôi có/không tai nghe, thiếu
quyền micro, mất mạng, cài đặt phụ đề, ghim, ẩn khỏi chia sẻ màn hình trên Zoom/Meet/Teams,
thuật ngữ, VoiceOver và bàn phím, khôi phục sau `kill -9`).

Những phần chỉ kiểm chứng được khi chạy thật:

- Voice processing của micro có tương thích định dạng với bộ nhận diện trên mọi thiết bị không.
- Ngưỡng lọc tiếng vọng (chồng 70%, chênh 6 dB) trên loa và phòng thật.
- Kiểm tra bộ ngôn ngữ Apple cho chiều Việt → Anh.
- Bố cục thẻ luồng, thanh trạng thái, phụ đề nổi và bảng thuật ngữ trên màn hình.
- Điều hướng Tab/Shift-Tab có focus hiển thị (T056).
- Ẩn phụ đề khi chia sẻ màn hình theo từng ứng dụng họp.
- Apple Translate giữ nguyên từ giả của thuật ngữ thường xuyên đến đâu.

## 4. Đo

Chưa đo: SC-001 (độ trễ p50/p95), SC-003 (WER so với v1.4.6), SC-005 (phiên dài, bộ nhớ),
CPU hai luồng, SC-008 (thuật ngữ), SC-010 (gán luồng). Cần bộ audio theo
[realtime-en-vi-audio-set.md](realtime-en-vi-audio-set.md). SC-004 và SC-006 cần người đánh giá
song ngữ và 5 người dùng thử.

## Chưa kiểm

Windows, nhiều màn hình, phiên nhiều giờ, cuộc họp thật.
