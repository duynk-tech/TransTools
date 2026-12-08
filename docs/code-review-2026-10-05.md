# Rà soát mã nguồn ngày 05/10/2026

Phạm vi: mã Mac, dịch vụ cập nhật/website, toàn bộ lớp dịch vụ, view model, XAML và pipeline build Windows tại commit dbcde3d. Các sửa đổi nằm trong working tree, chưa phát hành.

## Kết quả xác minh

- CI cũ: release v1.4.2 và Windows main đều thành công. Đây là kết quả trước các sửa đổi trong báo cáo.
- Build Mac tại máy: thành công.
- Windows: cross-build Release thành công, 0 warning/0 error; publish win-x64 self-contained thành công. Chưa chạy WPF, WASAPI, OCR, DPAPI hoặc installer trên Windows thật.
- Kiểm thử Mac: 20 tách câu, 6 nhịp dịch, 8 manifest, 28 TTS/storage (5 integration skipped, 0 failure), kiểm tra asset phát âm và vòng đời cửa sổ thành công.
- Node: 3 kiểm thử release thành công, gồm asset Windows thiếu hoặc nằm ở đường dẫn dự phòng.
- Windows audio contract: 9 kiểm tra WAV PCM 16 kHz mono, thời lượng và chọn giọng thành công.
- EXE publish giảm từ khoảng 400 MiB xuống 112 MiB khi bỏ AllRuntimes, dùng CPU + NoAVX. Kích thước này không bao gồm mô hình Whisper tải riêng.

## Các vấn đề đã sửa

- Khởi tạo MainWindow/LearningView có handler chạy trước khi field/control sẵn sàng.
- ComboBox truyền object thay vì mã ngôn ngữ/chủ đề: thêm SelectedValuePath.
- Trò chuyện trả lời cố định: gọi API thật với lịch sử tối đa 20 tin nhắn.
- Dịch/grammar/summary sử dụng chung key + model ID đã lưu; grammar và summary có prompt riêng, không đi qua prompt dịch.
- Luồng STT nhận PCM thô: đóng WAV đúng định dạng; thứ tự caption theo timeline, offset liên tục; cập nhật UI qua Dispatcher; hủy phiên chặn kết quả cũ.
- Buffer giới hạn 30 giây; từ chối ghép hai nguồn bằng cách nối byte. Khi quá tải dừng thu; không giả định đây là bộ trộn audio.
- Tải Whisper vào .partial trước khi đổi tên; dispose processor trước factory.
- Edge TTS ghép các WebSocket frame trước khi phân tích, timeout 45 giây, bỏ Z timestamp lặp; giọng theo ngôn ngữ.
- Không giả trả văn bản gốc thành bản dịch khi mạng lỗi.
- Từ vựng lưu JSON atomic; bỏ thống kê mẫu 7 ngày/12 từ. Không dùng TTS đọc IPA/pinyin như nguồn phát âm chuẩn.
- Sổ tay ghi atomic, khóa ghi; báo dữ liệu JSON lỗi thay vì âm thầm coi là sổ trống.
- Dispose bitmap OCR.
- Script PowerShell kiểm tra exit code và xóa output cũ. Installer theo tài khoản, giới hạn kiến trúc, đóng gói cả file phụ; portable chứa runtime phụ.
- Publish Vercel: sửa find với Promise truthy khiến asset Windows không tồn tại vẫn bị chọn.

## Những việc cần hoàn thiện trước khi coi Windows ngang bản Mac

1. Meeting còn xử lý khối khoảng 2,5 giây, resampler tạo mỗi callback, dịch cùng vòng STT; chưa có VAD/overlap/context như Mac. Stop hủy phần audio chưa xử lý. Cần pipeline độc lập capture/STT/translation và drain cuối phiên, test cuộc họp nhiều giờ.
2. Chưa nối lưu phiên họp vào UI; conversation chưa quản lý lưu/xóa/tiếp tục. Notebook hiện đọc dữ liệu nhưng meeting không có nút lưu.
3. Model AI mới nhập ID thủ công, chưa tải danh sách từ nhà cung cấp hoặc chọn provider ưu tiên trên UI; chọn provider có key + model theo OpenAI/Gemini/Claude/DeepSeek.
4. Windows chưa có Supertonic/VieNeu native, export audio, bộ dữ liệu phát âm chuẩn đầy đủ, bảng học tương đương Mac. Alphabet hiện là tập mẫu chưa đầy đủ; nút phát âm báo thiếu bản ghi, không phát âm tổng hợp.
5. OCR đang chụp vùng giữa màn hình cố định, chưa chọn vùng và chưa xử lý multi-monitor/DPI đầy đủ.
6. Settings quét dữ liệu đồng bộ; chưa có inventory/gỡ model chi tiết như Mac. Cache size hiện là tổng dữ liệu; dọn chỉ temp.
7. Edge endpoint cần kiểm thử mạng thực tế, không có cam kết dịch vụ; chưa có stop/playback arbitration giữa tính năng.
8. Installer Inno Setup, quyền thiết bị, DPAPI, audio endpoint changes và WPF layout cần smoke-test trên Windows 10/11 thật.

Không thay thế bộ cài công khai trong đợt review này. Không khẳng định chất lượng nhận diện/phát âm tuyệt đối từ kiểm thử kỹ thuật.
