# Học theo tiến bộ

Màn hình Hôm nay ưu tiên câu đến lượt ôn và câu có tỷ lệ làm đúng thấp. Mỗi câu có ID ổn định theo ngôn ngữ, mục tiêu và nội dung; kết quả được lưu trên thiết bị qua các lần mở ứng dụng.

Ba mức bài tập: hiểu câu, nghe và chọn nghĩa, nhớ và viết lại câu mẫu. Làm đúng trong ít nhất ba ngày khác nhau và đạt tỷ lệ đúng 80% mới tăng mức thử thách. Làm sai giảm một mức; dùng gợi ý được tính là cần ôn thêm. Lịch ôn hiện dùng khoảng cách 1, 2 hoặc 7 ngày. Đây là mức của từng câu, không phải chứng nhận trình độ ngôn ngữ.

Ngân hàng có sẵn còn nhỏ và chủ yếu thuộc bối cảnh công việc. Khi đã cấu hình AI, nút Tạo bài theo mục tiêu yêu cầu câu mới theo ngôn ngữ, trình độ và mục tiêu đã chọn. Không gửi bản thu hoặc nội dung Sổ tay. Nội dung do AI tạo có thể sai; hiện kiểm tra cấu trúc và độ dài, chưa có bộ thẩm định ngôn ngữ độc lập. Giới hạn 500 câu lưu.

Giọng đọc sử dụng cấu hình TTS chung của ứng dụng. Bài viết lại chỉ so với câu mẫu, không đánh giá mọi cách diễn đạt đúng. Chưa chấm phát âm, chưa tự sinh bài từ Sổ tay và chưa đánh giá nhiệm vụ hội thoại. Ôn từ vựng hiện có vẫn sử dụng lịch ôn riêng của từ vựng.

Dữ liệu: Application Support/TransTools/Models/Learning/adaptive-v1.json. Ghi nguyên tử; nếu không đọc được dữ liệu cũ, không ghi đè. Chưa có giao diện xuất/xóa riêng cho dữ liệu học thích ứng.

Kiểm thử: ba bài kiểm tra ID ổn định, cách ly ngôn ngữ và tăng/giảm độ khó; kiểm tra việc luyện nhiều lần cùng ngày không tăng mức.

## Áp dụng vào tình huống thật

Từ Hôm nay có thể mở hội thoại theo mục tiêu: công việc, đời sống hoặc phỏng vấn. Nếu chưa có hội thoại, ứng dụng chọn ngôn ngữ và chủ đề tương ứng. Nếu đã có hội thoại, giữ nguyên nội dung/cấu hình. Người dùng chủ động bấm Bắt đầu; đóng cửa sổ sẽ dừng thu âm và lưu theo cơ chế hội thoại hiện có. Chưa tự chấm mức hoàn thành mục tiêu.

Chọn câu từ Sổ tay cho phép xem trước một bản ghi và xác nhận tiếng gốc/bản dịch. Tối đa 20 cặp câu ngắn mỗi lần, loại câu rỗng, quá dài hoặc thiếu bản dịch; khử trùng theo ID. Câu được thêm vào ngân hàng thích ứng trên thiết bị, bản ghi gốc giữ nguyên, không gửi lên AI. Ngôn ngữ bản ghi chưa có metadata tin cậy nên người dùng phải xác nhận. Đây là nhập câu có sẵn, chưa sinh bài mới bằng AI từ bản ghi.

## Trợ lý chủ động mở lời

Khi bắt đầu hội thoại mới chưa có lượt nói, AI tạo lời chào ngắn và một câu hỏi theo ngôn ngữ, trình độ, chủ đề/prompt đã chọn. Không tạo lượt nói giả của người học, không chấm lỗi trước khi người học nói. Câu mở đầu đi qua cùng cơ chế hiển thị, dịch, TTS và lưu hội thoại. Lắng nghe chỉ bắt đầu sau khi TTS kết thúc. Hội thoại đã có nội dung được tiếp tục trực tiếp, không thêm lời mở đầu. Hủy phiên ngăn kết quả AI muộn được thêm vào phiên đã kết thúc.

Tên xưng hô: ô Tên của bạn trong Chủ đề & Tên của bạn gợi ý từ tên hiển thị tài khoản trên máy (không dùng tên đăng nhập). Có thể sửa hoặc để trống; lưu tùy chọn trên thiết bị, giới hạn 60 ký tự và bỏ ký tự điều khiển. Tên được gửi như dữ liệu để AI xưng hô trong lời mở đầu, không gửi cấu hình hay thông tin tài khoản. Các lượt sau chỉ dùng ngữ cảnh hội thoại.

## Mini chat

Đóng cửa sổ chính khi hội thoại đang chạy sẽ mở bảng Trò chuyện nhỏ nổi phía trên các cửa sổ khác. Bảng hiển thị sáu lượt gần nhất và bản dịch, bản nháp đang nhận diện, trạng thái, Gửi/Nói tiếp/Kết thúc. Không tạo phiên AI, micro hay TTS thứ hai; quan sát cùng ConversationController. Mở đầy đủ hoặc đưa cửa sổ chính lên sẽ ẩn bảng nhỏ. Đóng bảng nhỏ không kết thúc hội thoại; giao diện ghi rõ cần bấm Kết thúc để dừng micro. Không tự mở bảng nếu chưa có hội thoại đang chạy.
