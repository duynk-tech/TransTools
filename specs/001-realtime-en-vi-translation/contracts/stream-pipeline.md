# Contract: Luồng, bộ điều phối và trình hiển thị

Hợp đồng nội bộ giữa `MeetingStreamPipeline` (một luồng), `MeetingStreamCoordinator` và
`MeetingModel`/giao diện. Mục đích: test được bằng dữ liệu giả, không cần audio thật.
Tên kiểu là đề xuất; chữ ký cụ thể quyết định khi triển khai.

## MeetingStreamPipeline → Coordinator (sự kiện)

Mỗi pipeline phát sự kiện tuần tự, trên main actor, kèm `role` và `generation` của phiên:

| Sự kiện | Dữ liệu | Bảo đảm |
|---|---|---|
| `stateChanged` | MeetingStreamState | Theo sơ đồ trạng thái trong [data-model.md](../data-model.md) |
| `partial` | captionID, text, timedWords, speechStartAt | captionID ổn định cho tới khi câu được chốt |
| `finalized` | captionID, text, start, end, timedWords | Gửi đúng một lần cho mỗi captionID |
| `translation` | captionID, sourceRevision, text, provider, isPartial | Chỉ gửi khi `sourceRevision` khớp lời gốc hiện tại |
| `audioActivity` | khoảng thời gian, mức năng lượng (dB) | Tối đa 10 lần/giây; dùng cho chính sách echo |
| `error` | lý do, có phục hồi được không, hành động gợi ý | Không dừng pipeline khác |

Sự kiện của phiên cũ (generation khác) bị bỏ qua.

## Coordinator → Giao diện (trạng thái công bố)

| Thuộc tính | Ý nghĩa |
|---|---|
| `captions` | Danh sách Caption của cả hai luồng, sắp theo `start` (hòa: `partner` trước) |
| `liveCaptionIDs` | Câu đang nói của từng luồng |
| `streamStates` | MeetingStreamState theo role |
| `latencySummary` | p50/p95 `translationDelay` theo role, cửa sổ 10 câu gần nhất và toàn phiên |

## Quy tắc của Coordinator

1. **Khóa câu**: khi bản dịch cuối của một câu `finalized` được hiển thị, câu chuyển `locked`;
   sự kiện `partial`/`finalized` sau đó cho cùng captionID bị từ chối (FR-003).
2. **Hàng đợi hiển thị**: phụ đề dùng `CaptionPresentationPolicy` với tối đa 3 câu chờ, tính
   trên danh sách đã trộn hai luồng (FR-004).
3. **Echo**: khi câu `me` được chốt, gọi `EchoSuppressionPolicy.evaluate(meCaption,
   partnerActivity, meActivity)` → `keep` hoặc `suppress(reason)`; `suppress` đặt
   `echoSuspected = true` (FR-009b).
4. **Thuật ngữ**: áp dụng `MeetingGlossary` theo `appliesTo` trước khi gửi dịch và khi hiển thị
   lời gốc (FR-024).
5. **Lưu khôi phục**: mọi thay đổi `captions` đi qua checkpoint hiện có (nhịp 2 s) với trường
   mới trong [session-record.md](session-record.md) (FR-025).

## EchoSuppressionPolicy (kiểu thuần)

- Đầu vào: khoảng `[start, end]` của câu `me`, chuỗi `audioActivity` của hai luồng, văn bản câu.
- Đầu ra: `keep` | `suppress(reason: overlapDominated | lowVietnameseConfidence)`.
- Tham số có giá trị mặc định (chồng ≥ 70%, chênh ≤ 6 dB) và được ghi vào trace để hiệu chỉnh.
- Không có hoạt động của luồng `partner` trong khoảng câu → luôn `keep`.

## CaptionLatencyTracker (kiểu thuần)

- Nhận mốc từ sự kiện pipeline và thời điểm giao diện hiển thị.
- Cung cấp p50/p95 theo role và theo cửa sổ; không giữ nội dung văn bản.
