# Truy vết lỗi lặp lời thoại trên macOS

Nhật ký kiểm thử mặc định tắt. Chỉ bật khi thử audio tổng hợp; không dùng cho cuộc họp riêng. Nhật ký chứa văn bản nhận dạng và lưu trên máy, không gửi qua mạng.

Cách dùng qua giao diện (bản có menu kiểm thử): khi cuộc họp chưa bắt đầu, chọn **Cuộc họp → Bật nhật ký kiểm thử nhận dạng…**, đọc thông báo rồi bấm **Bật để kiểm thử**. Chọn QuickTime và chạy audio mẫu. Có thể tắt ghi bất kỳ lúc nào, sau đó chọn **Xem file nhật ký kiểm thử** để mở vị trí file trong Finder. File mỗi lượt dùng UUID riêng trong `~/Library/Application Support/TransTools/Diagnostics`; chế độ bật không lưu qua lần mở app. Chưa kiểm tra trực tiếp menu trên bản cài tại thời điểm thêm hướng dẫn này.

Sau khi build và thoát app đang chạy, chạy binary từ Terminal với biến môi trường `TRANS_TOOLS_RECOGNITION_TRACE` trỏ tới đường dẫn tuyệt đối của file JSONL. Ví dụ trong checkout hiện tại:

```sh
TRANS_TOOLS_RECOGNITION_TRACE='/Users/duynguyen/projects/MacTools/build.noindex/macos-validation/recognition.jsonl' '/Applications/Trans Tools.app/Contents/MacOS/TransTools'
```

Chọn QuickTime làm nguồn thu, phát `build.noindex/macos-validation/meeting-five-sections.aiff` từ đầu và dừng phiên khi hết audio. Sau thử, thoát app và mở bình thường để tắt ghi. Dùng file mới cho mỗi lượt; recorder không xóa nội dung cũ.

Mỗi dòng gồm `sequence` và `event`: giai đoạn before/after, mã phiên nhận dạng, ID câu hiện tại, văn bản raw, tiền tố đã chốt, đuôi phát lại, số câu và nội dung câu hiện tại. Giới hạn mỗi trường văn bản 16.000 ký tự tại nơi thu, file tối đa 10 MB, hàng đợi tối đa 32 sự kiện; số thứ tự có khoảng trống cho biết đã bỏ sự kiện do quá tải. File mới dùng quyền 0600. Không chờ ghi đĩa trong luồng UI.

Event có thời gian tính từ đầu phiên và tối đa 512 từ kèm thời gian audio; mỗi từ giới hạn 128 ký tự. Dùng `python3 scripts/analyze-recognition-trace.py FILE` để tổng hợp các lần số câu tăng nhiều hoặc tiền tố bị xóa. Báo cáo không in lời nói. Ba kiểm thử Python xác minh phát hiện reset, không ghép sự kiện thiếu và không trộn nhiều lượt chạy vào cùng file.

Chạy đúng bản đã cài trong Applications. Bản ở thư mục build có thể bị macOS xem là ứng dụng chưa được cấp quyền thu âm thanh hệ thống; không dùng nó để kết luận nhận dạng hỏng.

Khi số câu tăng đột ngột và committed từ có giá trị thành rỗng, đối chiếu raw trước/sau để tái hiện bằng kiểm thử thuần Swift. Không xóa các câu trùng chỉ dựa trên nội dung vì người nói có thể lặp lại thật.

Hai kiểm thử hiện xác minh thứ tự ghi, quyền file và không sửa file khi vượt giới hạn dung lượng. Chưa chứng minh bản này đã khắc phục lỗi lặp; đây là công cụ lấy bằng chứng.
