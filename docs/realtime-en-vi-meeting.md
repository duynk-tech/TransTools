# Cuộc họp hai luồng Anh – Việt

Ngày: 07/12/2026. Tiếp nối [Dịch cuộc họp Local](local-meeting-translation.md) và
[Lưu khôi phục và phụ đề giữ ngữ cảnh](meeting-reliability-2026-10-07.md). Đặc tả, kế hoạch và
danh sách việc: `specs/001-realtime-en-vi-translation/`. Bản này chỉ chạy trên macOS.

## Những gì vẫn giữ từ hai tài liệu trước

- Chọn Apple Translate thì không gọi Google hay AI khi Apple lỗi; lỗi được báo trên luồng đó.
  Làm nóng mô hình và tái sử dụng phiên dịch vẫn như cũ, nay áp dụng cho cả hai chiều.
- Checkpoint, backup và nhật ký 2 giây, khôi phục sau khi đóng bất thường, ghim phụ đề và
  "Về trực tiếp" giữ nguyên cách hoạt động. Bản ghi có thêm trường tùy chọn `streamRole` và
  `echoSuspected`; bản ghi cũ đọc như trước.
- `scripts/evaluate-meeting-stream.py` vẫn là công cụ đo, có thêm độ trễ p50/p95 và độ chính
  xác gán luồng (`--reference-me`).

## Thay đổi

**Luồng xử lý.** Mỗi nguồn âm thanh chạy trong một `MeetingStreamPipeline` riêng
(`Sources/TransTools/Meeting/`): nhận diện, tách câu, hàng đợi dịch và đo độ trễ. `MeetingModel`
chỉ trộn câu của các luồng theo thời gian bắt đầu và giữ trạng thái giao diện. Câu đã có bản
dịch thì khóa, không bị ghi đè khi bộ nhận diện sửa lại.

**Hai luồng.** Luồng **Đối tác** (âm thanh hệ thống hoặc ứng dụng, Anh → Việt) và luồng **Tôi**
(micro, Việt → Anh). Luồng Tôi tắt mặc định, bật ở thẻ luồng hoặc ⌘⇧M. Micro dùng voice
processing của macOS. Câu micro trùng thời gian với tiếng loa mà năng lượng thấp hơn, hoặc ít từ
tiếng Việt, bị coi là tiếng vọng: không dịch, không đọc, ẩn khỏi phụ đề, vẫn lưu trong Sổ tay và
có thể hiện lại sau buổi họp. Khi luồng Tôi chạy, app không tự đọc bản dịch để tránh vòng phản hồi.
Một luồng lỗi không dừng luồng kia.

**Dịch sớm.** "Dịch sớm câu đang nói" tắt mặc định: chỉ dịch câu đã kết thúc, nên bản dịch không
đổi sau khi hiện. Bật lên thì bản dịch đến sớm hơn nhưng có thể thay đổi.

**Giao diện.** Trước khi bắt đầu có hai thẻ luồng với kiểm tra sẵn sàng (quyền, bộ ngôn ngữ,
nhận diện trên máy) và nút xử lý. Trong buổi họp có thanh trạng thái theo luồng và cảnh báo khi độ
trễ trung vị vượt 3 giây. Màu, cỡ chữ và cách viết nhãn theo
[bộ quy chuẩn giao diện](design/ui-guidelines.md).

**Phụ đề nổi.** 5 cỡ chữ, độ mờ nền 40–100% (dưới 100% chữ có viền để giữ tương phản), 0–2 câu
ngữ cảnh, nhãn luồng, ẩn khỏi chia sẻ màn hình. Cài đặt cũ được chuyển một lần khi mở app.

**Thuật ngữ.** Bảng thuật ngữ có cột cụm từ, cách hiển thị (giữ nguyên hoặc dịch thành), luồng áp
dụng và bật/tắt. Thuật ngữ được gửi làm gợi ý nhận diện, chuẩn hóa cách viết khi câu kết thúc, và
được giữ khi dịch bằng Apple (thay bằng từ giả rồi đặt lại; nếu Apple làm mất từ giả thì dịch lại
không dùng thuật ngữ). AI vẫn nhận thuật ngữ dạng văn bản như trước. Văn bản thuật ngữ cũ được
chuyển một lần và vẫn được ghi song song.

**Nhận diện trực tuyến.** Nếu một ngôn ngữ không nhận diện được trên máy, luồng đó dừng và hỏi
trước khi dùng máy chủ Apple; lựa chọn lưu theo ngôn ngữ.

## Kiểm chứng

Kiểm thử đơn vị bao phủ: trộn và khóa câu, chính sách tiếng vọng, đo độ trễ, cài đặt phụ đề,
tương phản màu, kiểm tra sẵn sàng, thuật ngữ, xuất phụ đề có nhãn người nói. Chưa chạy cuộc họp
thật với hai luồng; kết quả kiểm chứng ghi trong `docs/validation/realtime-en-vi-*.md`.
