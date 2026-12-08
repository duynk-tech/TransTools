# Kiểm tra Trợ lý cuộc họp — 13/10/2026

## Bằng chứng hiện có

- Bản mới đã build, xác minh chữ ký, so sánh binary và cài trong `/Applications/Trans Tools.app`.
- Thanh Gợi ý trong phụ đề đã bỏ nút mở cửa sổ riêng; xác minh trên bản cài.
- Soạn nhanh Developer với AI thật giữ thuật ngữ deploy, staging, PR và ý gốc.
- Phiên audio riêng QuickTime có bốn đoạn phụ đề. Gợi ý tự động trả về hai lần trong 2,2 và 2,7 giây, chuyển trọng tâm từ test/release sang đo hiệu năng dashboard. Hai ngôn ngữ đều hiển thị.
- Một câu hỏi trong lần thử vẫn giả định query chậm. Prompt sau đó đã được sửa để giữ giả thuyết ở dạng chưa xác nhận; cần thử lại thay đổi này.
- Bộ kiểm thử cuối: 85 trường hợp, 78 đạt, 7 bỏ qua, không lỗi. Các trường hợp bỏ qua cần fixture/mô hình TTS hoặc tải mạng riêng, không phải kiểm thử Gợi ý.
- 16 kiểm thử Gợi ý bao phủ giới hạn JSON, ngữ cảnh mới nhất, nhịp gọi, chặn yêu cầu chồng nhau, completion cũ, backoff, timeout, hủy mạng và lỗi hạn mức.
- Độ trễ đánh thức Main Actor trong thử mạng chậm giả lập: tối đa 2 ms. Số này không phải phép đo FPS hay CPU trong cuộc họp thật.

## Hành vi đã triển khai

Gợi ý và Soạn nhanh dùng chung cổng yêu cầu; chỉ một yêu cầu hoạt động. Đổi tab, ẩn panel, đổi phiên/cấu hình sẽ hủy yêu cầu không còn phù hợp. Bản ghi không đổi không tự gọi AI lại. Nhịp thử lại tăng khi lỗi; lỗi quyền dừng tự gọi cho tới khi cấu hình đổi hoặc người dùng thử thủ công. Kết quả hiện thời điểm ngữ cảnh và thời gian xử lý bằng đồng hồ đơn điệu, không dùng timer hiển thị liên tục.

Thu theo ứng dụng thất bại sẽ báo lỗi, không âm thầm mở rộng sang thu toàn hệ thống. Không thể kết luận đây là nguyên nhân duy nhất của lần thử thu sai nguồn; lần thử sau đã xác minh nguồn QuickTime trên giao diện trước khi bắt đầu.

## Còn cần xác minh

Lần thử trên bản cài sau sửa mã phiên: phát lại audio mẫu từ đầu, gợi ý tự động trả về trong 2,4 giây. Tóm tắt xác định database là nguyên nhân nghi ngờ, chưa xác nhận; câu hỏi và câu trả lời dùng cách điều tra có điều kiện. Sau khi có kết quả, ẩn panel, dừng phiên, bắt đầu phiên mới với audio đã kết thúc và mở lại panel: kết quả cũ không còn, hiển thị “Chưa có nội dung cuộc họp”. Phiên thử đã dừng và nguồn được khôi phục về Âm thanh hệ thống.

Đo chỉ đọc trên bản cài đang thu cuộc họp, cột Gợi ý ẩn: sáu mẫu cách nhau 2 giây cho CPU 39,8 / 90,3 / 72,4 / 77,0 / 100,3 / 67,1%, RSS 136,9–147,1 MB. Đây là số CPU của toàn tiến trình (100% tương ứng khoảng một lõi), không phải chi phí riêng của Gợi ý. Chưa có phép đo bật/tắt cùng audio, nên không dùng số này để kết luận AI gây tải hoặc đã tối ưu CPU. Dữ liệu thô tại `/private/tmp/trans-tools-assistant-live-cpu.json` không chứa bản ghi hay khóa API.

1. Kiểm tra prompt và xóa kết quả khi đổi phiên đã đạt với mẫu trên; tiếp tục đánh giá trên những chủ đề khác ở mục 3.
2. Trong phiên dài có phụ đề liên tục: đo độ mượt khi cuộn/nhập trong lúc AI phản hồi, chuyển tab và ẩn/mở panel; kiểm tra không có gợi ý cũ đè kết quả mới.
3. Đánh giá thêm nhiều chủ đề. Hai lần phản hồi thực chưa chứng minh tốc độ cho mọi mạng hoặc nhà cung cấp AI.

Audio thử: `/private/tmp/trans-tools-assistant-trial/developer-meeting.aiff`; văn bản đối chiếu cùng thư mục. Không dùng nội dung cuộc họp thật làm dữ liệu thử khi chưa có xác nhận của người dùng.
