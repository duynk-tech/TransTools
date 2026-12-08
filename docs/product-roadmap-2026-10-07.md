# Trans Tools — hướng phát triển sản phẩm

Ngày rà: 07/10/2026. Phạm vi: cấu trúc dự án, các luồng cuộc họp/dịch/giọng đọc/học/hội thoại, lưu dữ liệu, mô hình và bộ kiểm thử Windows. Đây là rà định hướng dựa trên mã và tài liệu hiện có, không phải chứng nhận đã kiểm thử mọi màn hình hoặc mọi nền tảng. Số đo hiệu năng trong tài liệu cũ không đại diện bản hiện tại.

## Định vị

Trợ lý giúp người dùng hiểu cuộc họp, lưu điều quan trọng và luyện ngoại ngữ từ tình huống họ vừa gặp. Chu trình: nghe → hiểu → lưu → luyện → dùng lại. Mint và mascot tạo bản sắc; chất lượng lời nhận diện và dữ liệu được giữ an toàn tạo niềm tin.

## Những nền tảng đã có

- Thu âm, nhận diện, dịch, phụ đề nổi và Sổ tay; sửa đổi hypothesis và replay sau rotation có kiểm thử riêng.
- Hội thoại có chủ đề, câu mở đầu, gợi ý, độ trễ gửi và mini chat.
- TTS chung theo ngôn ngữ, Supertonic/VieNeu native, giọng mẫu cá nhân và quản lý mô hình từ danh mục.
- Học thích ứng theo câu, ôn từ và nhập cặp câu từ Sổ tay. Chưa đánh giá đầy đủ nhiệm vụ giao tiếp hoặc mọi đáp án hợp lệ.
- Lưu Sổ tay nguyên tử và backup. Metadata CaptionRecord chưa lưu cặp ngôn ngữ, nguồn dịch và revision; cần migration tương thích bản cũ.
- Windows có nhiều phần đã triển khai và contract tests; dịch offline và kiểm chứng thiết bị Windows 10/11 vẫn là điều kiện phát hành.
- App.swift hiện khoảng 9.700 dòng, Services.swift khoảng 2.000 dòng. Cần tách theo vòng đời tính năng để giảm phạm vi lỗi khi chỉnh UI/stream.

## Ưu tiên

| Mức | Cập nhật | Giá trị và điều kiện hoàn tất |
|---|---|---|
| P0 | Stream có ID/revision và lưu tăng dần | Tách bản nháp, lời đã chốt và bản dịch; kết quả muộn chỉ cập nhật đúng revision. Khôi phục đến checkpoint khi app đóng bất thường; không nhầm nội dung sang phiên mới. |
| P0 | Bộ audio kiểm chứng chung | Audio có transcript chuẩn, nhiều ngôn ngữ/giọng nhỏ/khoảng nghỉ; đo lỗi từ, câu bị mất/lặp, độ trễ p50/p95, hàng đợi, CPU/RAM. Chạy lại cùng bộ audio trước phát hành. |
| P0 | Phụ đề phục vụ cuộc họp | Một câu đang nói và 1–2 câu trước; tách trạng thái dừng theo dõi/đóng băng hiển thị khỏi dừng thu. Nút trở về trực tiếp; nhớ vị trí theo màn hình; kiểm tra DPI, sleep/resume. |
| P0 | Nền tảng và bản phát hành | Ma trận tính năng thực tế Mac/Windows; test cài/update/rollback, âm thanh, hotkey, cache và họp dài trên Windows thật. Build thành công không thay thế kiểm thử thiết bị. |
| P1 | Sổ thuật ngữ cá nhân | Tên riêng, từ nghề nghiệp và cách dịch mong muốn dùng chung. Không sửa lời gốc; mỗi thay đổi nhận diện/dịch được lưu riêng. |
| P1 | Sổ tay có nguồn đối chiếu | Tìm kiếm mọi phiên; AI tóm tắt/công việc liên kết ID câu gốc. Nhấn để xem bằng chứng, sửa và xác nhận trước xuất. |
| P1 | Học từ công việc thật | Người dùng chọn câu được phép dùng, tạo bài nghe/nói/viết 5–10 phút; chấp nhận đáp án đúng khác câu mẫu; ghi điểm yếu và lịch ôn. Nội dung AI phải kiểm tra chất lượng. |
| P1 | Trò chuyện theo nhiệm vụ | Ví dụ cập nhật tiến độ/phỏng vấn; sau buổi đưa tối đa ba điểm cần cải thiện và bài luyện tiếp. Đánh giá hoàn thành nhiệm vụ thay vì chỉ số lượt chat. |
| P1 | Thiết lập lần đầu | Chọn mục tiêu/ngôn ngữ, kiểm tra nguồn âm, quyền và đọc thử; đề xuất đúng model với dung lượng rõ ràng, chỉ tải sau lựa chọn của người dùng. |
| P2 | Quản lý tài nguyên/chi phí | Hiển thị model đang dùng, RAM/đĩa và lịch dọn cache. Ước tính token/chi phí có nhãn rõ; chỉ gọi quota/số dư khi provider có API phù hợp, không suy diễn từ API key. |
| P2 | Giọng cá nhân tốt hơn | Tiếp tục kiểm tra bản thu và câu đọc mới. Chỉ quảng bá khả năng sao giọng được đo thực tế; không gọi vector giọng mẫu là mô hình đã huấn luyện riêng. |

## Trình tự triển khai

1. Chốt bộ audio baseline và telemetry cục bộ; bổ sung metadata/migration/checkpoint rồi kiểm chứng stream và HUD.
2. Tách MeetingPipeline, CaptionStore, TranslationQueue khỏi View; UI dùng chung màu, chiều cao, trạng thái hover/focus/disabled. Chuyển từng phần, giữ test qua mỗi bước.
3. Làm thuật ngữ và Sổ tay có nguồn đối chiếu; nối bài học/hội thoại theo mục tiêu. Dữ liệu gửi AI phải có phạm vi rõ và do người dùng chọn.
4. Kiểm chứng Windows thật, đóng khoảng thiếu offline rồi mới công bố mức hỗ trợ tương ứng.

## Cách đánh giá

Không đặt mục tiêu “100% chính xác”. Chốt mục tiêu định lượng sau baseline: giảm lỗi nhận diện và độ trễ, không mất/lặp dữ liệu do app, hoàn thành bài luyện có ích, khôi phục dữ liệu và kiểm thử phiên dài. Theo dõi cả năng lượng và chất lượng đầu ra; không giảm CPU bằng cách bỏ lời nói.

Không ưu tiên thêm backend chưa có kiểm thử, huấn luyện CUDA trên máy không phù hợp, thêm hoạt cảnh liên tục hoặc tách người nói (đã bỏ theo yêu cầu).

## Tham khảo định hướng

- Microsoft Teams có live captions/transcription: https://support.microsoft.com/en-us/teams/meetings/use-live-captions-in-microsoft-teams-meetings . Lợi thế đề xuất của Trans Tools là liên kết nội dung thực tế với học tập, không chỉ có phụ đề.
- Duolingo mô tả cá nhân hóa bài theo khả năng/người học: https://blog.duolingo.com/learning-how-to-help-you-learn-introducing-birdbrain/ . Áp dụng nguyên tắc chọn bài theo tiến bộ; không khẳng định Trans Tools đã có hệ thống tương đương.
