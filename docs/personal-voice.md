# Giọng của tôi

Trong **Cài đặt → Mô hình AI → Giọng của tôi**, mở **Thu giọng mới**. AI đã cấu hình tạo đoạn mẫu 18–24 từ; khi chưa có AI hoặc yêu cầu lỗi, dùng mẫu có sẵn. AI chỉ nhận yêu cầu tạo văn bản, không nhận bản thu.

Màn hình đếm ngược 3 giây, tô chữ dẫn nhịp khoảng 8 giây; không đồng bộ với nhận diện giọng. Độ đậm và kích thước chữ cố định để tránh đổi dòng. Có thể tắt dẫn nhịp. Thu 3–8 giây, nghe lại, kiểm tra lời đọc rồi **Lưu bản thu**. Không cần cài mô hình để lưu và quản lý bản thu.

Thư viện có tìm theo tên, thời lượng, dung lượng, nghe bản gốc, đổi tên, mở thư mục và xóa. Dưới từng bản thu là các mô hình tương thích. Hiện VieNeu-TTS v3 Turbo được tích hợp/kiểm thử; Qwen CustomVoice và Supertonic không xuất hiện như mô hình tạo giọng từ mẫu. Thêm backend mới cần tích hợp pipeline và kiểm thử, không chỉ thêm tên repo.

Cài VieNeu trong Mô hình AI (hoặc Giọng đọc & Phát âm → Nâng cao), rồi chọn **Tạo hồ sơ giọng**. ONNX speaker encoder trích xuất vector 192 chiều, VieNeu native dùng để đọc câu mới. Chưa trích xuất reference acoustic codes, chưa sao chép đầy đủ phong cách và chưa fine-tuning. Bản thu gốc có thể dùng lại, vector đã xử lý không được dùng chéo giữa các backend.

Dữ liệu Local:
- `Application Support/TransTools/PersonalVoices/<UUID>/reference.wav`: bản thu gốc.
- `profile.json`: tên, ngày tạo, thời lượng, đoạn văn mẫu (bản cũ có thể thiếu đoạn văn).
- `Models/vieneu/voice.json`: hồ sơ cho VieNeu.
- `Runtime/speaker_encoder.onnx`: bộ trích xuất dùng chung 28,3 MB, chỉ tải khi tạo hồ sơ lần đầu, xác minh SHA-256 và revision cố định.

Giữ tương thích hồ sơ cũ tại `<UUID>/voice.json`, ưu tiên đường dẫn mới nếu có. Không cần chuyển/xóa bản thu cũ. Các giọng chỉ lưu bản thu và chưa có hồ sơ không xuất hiện trong picker TTS. Mỗi lần trích xuất giải phóng ONNX session; không huấn luyện nền hay tạo hồ sơ trong cuộc họp/trò chuyện.

**Gỡ hồ sơ** chuyển dữ liệu mô hình vào Thùng rác, giữ bản thu. **Xóa bản thu** chuyển cả thư mục bản thu và các hồ sơ vào Thùng rác. Giọng đang chọn trở về preset khi bị gỡ. Quản lý dữ liệu không phụ thuộc việc mô hình còn cài hay không. Lưu trữ & Dữ liệu có thể dọn cả nhóm, gồm bộ trích xuất dùng chung. Không tự làm trống Thùng rác.

Kiểm tra độ dài/RMS/clipping; kiểm tra lời đọc chỉ nhận diện on-device khi khả dụng. Nhận diện có thể sai; tiếng ồn và độ giống giọng cần nghe xác nhận.

## Kiểm thử

`swift test --filter PersonalVoiceTests` kiểm tra fbank với fixture Kaldi và đầu vào không hợp lệ. Fixture synthetic gồm 3 giây, 16 kHz, hai sine 220/731 Hz điều biên; Kaldi dither=0, 80 mel bins, Povey, snip edges, mean normalization.

Kiểm thử tích hợp bật `TRANSTOOLS_TEST_PERSONAL_VOICE=1`: cần dữ liệu tạm `/tmp/trans-tools-reference-voice.f32`, encoder `/tmp/trans-tools-speaker_encoder.onnx`, golden `/tmp/trans-tools-reference-embedding.f32` và VieNeu đã cài. Golden cần ONNX Runtime **1.24.2**, cùng phiên bản app; 1.19.2 cho vector khác. Kiểm tra cosine >0.999 và tổng hợp câu mới bằng profile tạm, xóa sau test.

Nguồn: https://docs.vieneu.io/docs/sdk/voice-cloning/ và https://github.com/pnnbao97/VieNeu-TTS (speaker/audio_utils.py, speaker/onnx_extractor.py, prepare_reference(use_ref_codes=False)). Encoder: pnnbao-ump/VieNeu-TTS-v3-Turbo, revision 61b85e3d937fbbacb387714180e8182823512523.
