# Phụ đề và nhập nhanh — 20/10/2026

## Thay đổi

- Ô nhập dưới phụ đề: Dịch / Soạn câu / Hỏi cuộc họp; nháp riêng trong bộ nhớ.
- Lịch sử giới hạn 20 lượt, không tự ghi vào bản ghi; lưu ghi chú là thao tác chủ động.
- Enter và Command–Enter gửi, Shift–Enter xuống dòng; không chặn Return trong marked-text composition.
- Dịch dùng AITranslator với cấu hình hiện tại; Apple không được tự chuyển sang dịch mạng trong ô này.
- Soạn và hỏi dùng cấu hình Co-Pilot; chụp ngữ cảnh có giới hạn tại lúc gửi.
- Request ID, configuration snapshot và shared gate ngăn phản hồi cũ đè yêu cầu mới; nhập nhanh hủy gợi ý đang chạy.
- Cột Gợi ý bỏ composer trùng; gợi ý có nút đưa xuống kết quả, không thay nháp.
- Menu ngôn ngữ/hiển thị và nút mở/ẩn ô nhập; bố cục cột phải khi đủ rộng, chuyển vùng nội dung khi hẹp.
- Đóng dashboard ẩn ngay, giữ chạy nền. Tạm biệt vẫn chỉ ẩn mascot.

## Đã xác minh

- Swift test: 105 tests, 7 skipped, 0 failures; gồm giới hạn lịch sử, reset phiên giữ nháp, gợi ý không thay nháp và gate cũ không giải phóng gate mới.
- Kiểm tra trực tiếp: gõ câu kỹ thuật, Enter gửi, nhận bản dịch đúng ngữ cảnh PR; giữ bản nháp sau gửi.
- Đóng dashboard không còn hộp thoại, phụ đề tiếp tục hiển thị.
- Phát audio tổng hợp QuickTime 4 phút 7 giây, chỉ thu nguồn QuickTime; phụ đề có cập nhật khi thao tác input và chuyển Xem lại.
- Đo tiến trình 310 mẫu/giây: trung bình số %CPU do ps báo 56.18%, đỉnh 101.4%. Có compiler chạy đồng thời, có đoạn HUD ẩn và audio kết thúc trước khi lấy hết mẫu. Không phải phép A/B; không kết luận cải thiện CPU.

## Giới hạn cần xác minh tiếp

- Soạn qua API gặp Gemini HTTP 429 (quota). Đã giữ nháp, dừng tự gợi ý trong phiên thử và rút gọn thông báo lỗi. Chưa xác nhận đầu ra thành công cho Soạn/Hỏi bằng API thật.
- Bản thử vẫn có lỗi ASR lặp và chia mảnh từ trước; không thay thuật toán ASR trong đợt UI này.
- Công cụ CUA mất điều khiển app sau khi dashboard chuyển accessory và HUD bị ẩn (menu AX cũ, ảnh không khả dụng). ps xác nhận tiến trình còn chạy, không có báo cáo crash. Sau nhiều cách mở lại không thành công, chỉ tiến trình thử 26346 được kết thúc bằng SIGTERM. Không kết luận đã kiểm thử trọn luồng ẩn/mở khi thu.
- Chưa hoàn thành 5 phút audio liên tục với toàn bộ thao tác, phép CPU trước/sau, bộ gõ IME thực tế, mọi kích thước màn hình và các tình huống mạng/Offline.
- Không cài đè Applications, không phát hành, không đẩy source hoặc tài liệu lên remote.

## Tiếp tục kiểm tra

- Xác nhận trực tiếp ẩn/mở riêng ô nhập vẫn giữ nguyên nháp tiếng Việt.
- Kiểm tra Shift–Enter xuống dòng thành công; nhập qua paste giữ đầy đủ dấu. Chưa coi đây là xác minh IME vật lý.
- Sửa hiển thị Dịch: tiếng gốc là input, bản dịch là output; không đảo hai phần khi chọn chế độ hiển thị.
- Đổi Trả lời/Đặt câu hỏi trong khi đang xử lý sẽ hủy yêu cầu cũ.
- Hàng tùy chọn nhập nhanh cuộn ngang khi thiếu chiều rộng, không đẩy nút ra khỏi khung.
- Bộ kiểm tra tiếp tục: 105 tests, 7 skipped, 0 failures.
