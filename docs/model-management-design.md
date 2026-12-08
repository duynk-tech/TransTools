# Quản lý mô hình Trans Tools

## Mục tiêu
Một trung tâm quản lý mô hình cho Dịch, Nhận diện, Giọng đọc và Giọng cá nhân. Tách danh mục có thể cập nhật khỏi bộ xử lý được tích hợp trong ứng dụng. Đây là thiết kế triển khai, chưa phải tính năng đã hoạt động.

## Giao diện
- Danh mục: bộ lọc tính năng, ngôn ngữ, tương thích thiết bị. Hiện tên chính xác, nguồn, giấy phép, phiên bản, dung lượng tải, runtime và trạng thái kiểm thử.
- Đã cài: dung lượng thực, đang được tính năng nào dùng, gán theo ngôn ngữ, nghe thử, kiểm tra tệp, gỡ qua Thùng rác.
- Bộ xử lý: runtime có sẵn hoặc tải bổ sung, phiên bản và các mô hình phụ thuộc. Không đếm lại dung lượng runtime trên từng mô hình.
- Tải xuống: tiến độ byte, hủy, thử lại, tiếp tục nếu máy chủ hỗ trợ; kiểm tra checksum trước khi kích hoạt.
- Cache và nhật ký: tách khỏi mô hình; không chứa nội dung giọng đọc trong nhật ký cài.

## Mô hình dữ liệu
ModelDescriptor: id, displayName, task, family, adapterVersion, runtimeId, languages, source(repoId + commit revision), license, files(path + bytes + SHA256), minimumAppVersion, platformConstraints, capabilities.
RuntimeDescriptor: id, version, platform, bundled, dependencies, installedPath.
InstalledModel: modelId, revision, verifiedFiles, installedAt, validationStatus.
FeatureBinding: feature + language -> installedModelId + voiceId, explicit fallback.

ONNX là runtime dùng chung, nhưng Supertonic và VieNeu cần adapter/tokenizer/phonemizer khác nhau. Chỉ có cùng phần mở rộng .onnx không đủ chứng minh tương thích.

## Tài nguyên hệ thống
Translate Local hiện dùng Translation framework. Gói ngôn ngữ được hệ điều hành quản lý, phải kiểm tra LanguageAvailability và chuẩn bị cặp ngôn ngữ bằng API hệ thống. Không tự nhận quyền thống kê/xóa gói hệ thống khi không có API hỗ trợ. Google Dịch và Cloud AI là dịch trực tuyến, không hiển thị như mô hình đã cài.

## Danh mục động từ Hugging Face
Bản đầu chỉ nhận descriptor thuộc adapter đã hỗ trợ. Người dùng nhập repo hoặc manifest; app đọc metadata, pin commit, kiểm tra cấu trúc, tensor signature, tokenizer, ngôn ngữ và giấy phép. Không chạy mã Python hoặc remote code từ repo. Mô hình không tương thích được giải thích rõ, không cho kích hoạt chỉ vì tải xong.
Danh mục đi kèm luôn có sẵn offline; bản cập nhật phải kiểm tra schema/version và nguồn tin cậy. Model metadata trên Hub không đủ để tự suy ra adapter.

## Cài đặt và bộ nhớ
Tải vào staging riêng, kiểm tra đường dẫn không thoát thư mục, số byte/checksum, kiểm tra cấu hình và chạy thử. Chỉ cập nhật installed record khi hoàn tất. Giữ bản đang dùng nếu cập nhật lỗi. Bộ xử lý chung cài một lần theo runtimeId/version/platform. Gỡ model không gỡ runtime còn phụ thuộc; bộ xử lý có sẵn trong app không có nút gỡ riêng.
Một hàng đợi tổng hợp âm thanh; giải phóng model cũ trước khi nạp model khác; cache RAM giới hạn, giải phóng khi rảnh và khi hệ thống báo thiếu bộ nhớ. Không hash hoặc quét toàn bộ tệp trong View body. Chặn gỡ khi model có tác vụ đang dùng.

## Các bước triển khai
1. Chuẩn hóa registry/descriptor và kiểm thử tương thích; bọc installer hiện có qua adapter.
2. Trung tâm quản lý thay các danh sách trùng; giữ nguyên các đường dẫn và lựa chọn cũ bằng migration.
3. Descriptor tùy chỉnh cho các họ đã hỗ trợ; tải có kiểm chứng từ Hub.
4. Thêm adapter cho họ dịch/nhận diện/TTS mới, kiểm thử riêng từng nền tảng trước khi đưa vào danh mục.

## Điều kiện nghiệm thu
Cài cùng runtime không tạo bản sao; gỡ một model không làm hỏng model khác. Hủy/tải lỗi không báo đã cài. Repo sai họ, checksum sai, path traversal bị từ chối. Chuyển ngôn ngữ chọn đúng model; thiếu model báo fallback rõ. Cập nhật giữ bản cũ tới khi bản mới đọc thử đạt. Thử trực tiếp trên Windows là bước riêng, chưa thể xác nhận trên máy hiện tại.
