# Gợi ý trả lời đúng trọng tâm, tiết kiệm lượt AI

## Hiện trạng đã kiểm tra
`finalizeCurrentCaption` gọi gợi ý cho mỗi câu hoàn tất. Mỗi lần gửi 10 đoạn gần nhất, gồm cả lời gốc và bản dịch, rồi gửi lại câu cuối. Hủy Task không đảm bảo nhà cung cấp chưa tính token. Câu cuối chưa chắc là câu hỏi cần trả lời.

## Thiết kế đề xuất
1. Mặc định bấm “Gợi ý trả lời” khi cần; nhận diện, lưu và dịch vẫn tiếp tục độc lập. Tự động là tùy chọn.
2. Giữ cửa sổ thảo luận trong bộ nhớ: tối đa 90 giây, 12 đoạn và 3.000 ký tự lời gốc; giữ nguyên bản ghi đầy đủ trong Sổ tay. Các giới hạn cùng áp dụng, ưu tiên đoạn mới nhất. Không gửi bản dịch trùng nghĩa.
3. Tách trọng tâm khỏi ngữ cảnh: câu hỏi/yêu cầu gần nhất, 2–3 lượt liên quan và tùy chọn người dùng “Tôi muốn trả lời về…”. Nếu không rõ câu hỏi, ưu tiên gợi ý làm rõ; không tự nhận đã làm việc hay hứa thời hạn.
4. Tự động chỉ chạy sau khi lời đã ổn định và ngừng nói 2 giây; tối thiểu 20 giây giữa hai lượt, tối đa 3 lượt/phút. Tích lũy lời mới thay vì gọi theo từng câu. Đây là giá trị khởi điểm cần đo thực tế.
5. Chỉ một yêu cầu đang chạy. Khi có lời mới, đánh dấu cần làm mới; không liên tục hủy rồi gọi lại. Kết quả phải khớp phiên họp, cấu hình AI và trọng tâm hiện tại trước khi hiển thị.
6. Cache theo nội dung cửa sổ, trọng tâm, chuyên ngành và model. Không gọi lại khi dữ liệu không đổi. Hiện “Dựa trên thảo luận lúc…” và nút Làm mới để người dùng nhận biết kết quả cũ.
7. Một lượt trả tối đa 3 câu ngắn: trả lời, đề xuất bước tiếp theo, hỏi làm rõ. Giới hạn đầu ra ở transport; không gọi thêm AI để tóm tắt mỗi câu. Giai đoạn đầu chưa cần bộ tóm tắt nền.
8. Theo dõi số lượt, thời gian chờ và usage do API trả về; nếu không có usage thì chỉ ghi ước lượng rõ ràng. Không lưu nội dung hội thoại trong log hiệu năng. Không suy diễn quota tài khoản từ API key.

## Thứ tự triển khai
- Đợt 1: cửa sổ ngữ cảnh, trọng tâm, nút chủ động, cache và bảo vệ kết quả cũ.
- Đợt 2: chế độ tự động có debounce/cooldown, giới hạn lượt và thống kê usage.
- Đợt 3: đánh giá audio thực với chuyển chủ đề, nói chậm, câu hỏi nối tiếp, lỗi mạng và đổi phiên.

## Tiêu chí nghiệm thu
Không gọi ở mỗi câu; không có hai lượt đồng thời; không hiện kết quả từ phiên trước; không tự tạo thông tin cá nhân hoặc cam kết. Kiểm tra câu trả lời đúng câu hỏi gần nhất, dữ kiện cần thiết vẫn có trong cửa sổ và số lượt/token giảm so với hiện trạng trên cùng audio. Không dùng phần trăm giảm giả định khi chưa đo.

Tài liệu này là kế hoạch; cơ chế gợi ý cuộc họp chưa được thay đổi trong đợt sửa checklist và Option + D.
