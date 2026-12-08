# Sổ tay: giao diện đọc và tra cứu

- Hai mục Cuộc họp & Hội thoại và Từ vựng dùng chung hệ màu mint/teal, nền sáng thích ứng giao diện hệ thống.
- Danh sách buổi sắp xếp mới nhất, nhóm Hôm nay/Hôm qua/Trước đó; lọc Tất cả/Cuộc họp/Trò chuyện và tìm nội dung.
- Trạng thái chọn dùng mint. Viền hover không đổi kích thước, font hay vị trí các nút.
- Bố cục hai cột có thể kéo chỉnh; dưới 960pt chuyển sang danh sách/chi tiết với nút quay lại.
- Header chi tiết cố định khi cuộn. Tiếp tục trò chuyện dành cho hội thoại; Việc cần làm dành cho cuộc họp.
- Menu Xuất chứa Word, TXT và SRT. SRT dùng chế độ đọc đang chọn: song ngữ, tiếng gốc hoặc bản dịch; khi thiếu bản dịch vẫn giữ tiếng gốc.
- Bản ghi có cỡ chữ 12–22pt, chọn nội dung hiển thị, tìm câu và xác nhận sao chép. Bản dịch dùng teal thích ứng sáng/tối.
- Ghi chú giữ luồng tự lưu hiện có; các lỗi lưu/xóa hiển thị tại danh sách. Expand/collapse và chuyển tab tôn trọng Reduce Motion.
- Từ vựng giữ đầy đủ ví dụ, dùng cùng kiểu nút 40pt và viền hover mint; nút xóa đỏ.
- Có hoàn tác lần xóa gần nhất cho buổi và từ vựng trong phiên app hiện tại. Hoàn tác không còn sau khi đóng app; không thay thế bản sao lưu.
- Màn hình trống dùng mascot tĩnh, không thêm timer hoặc animation vòng lặp.

Kiểm tra: build bản ứng dụng; tương thích notebook/hội thoại cũ; kiểm tra SRT song ngữ và fallback; rà trực tiếp danh sách, bộ lọc, bản dịch và bản ghi 274 đoạn. Giao diện từ vựng trống được kiểm tra trực tiếp. Dark mode và bố cục hẹp dùng thành phần thích ứng; chưa đo riêng trên Windows.
