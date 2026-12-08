# Hướng dẫn Build và Phát hành Trans Tools cho Windows (.exe)

Trans Tools phiên bản Windows được xây dựng dựa trên nền tảng **.NET 9 + WPF (Windows Presentation Foundation)** và **Direct WASAPI Audio Loopback**, triển khai riêng cho Windows. Bản này chưa tương đương đầy đủ với bản Mac; xem [báo cáo kiểm tra](code-review-2026-10-05.md) trước khi phát hành.

---

## 1. Kiến trúc hệ thống phiên bản Windows

- **Giao diện người dùng (UI):** WPF, nền sáng và bảng màu mint thống nhất với bản macOS; cần kiểm tra bố cục trên màn hình Windows thực tế.
- **Thu âm thanh cuộc họp (System Loopback):** Sử dụng `NAudio.Wasapi` để bắt luồng âm thanh trực tiếp từ loa/tai nghe máy tính (từ Zoom, Google Meet, YouTube, Teams...).
- **Nhận diện giọng nói (STT):** Sử dụng `Whisper.net` chạy trực tiếp mô hình GGML Whisper đa ngôn ngữ ngoại tuyến trên CPU; gói hiện tại không kèm runtime GPU.
- **Giọng đọc (TTS):**
  - Supertonic 3 và VieNeu v3 Turbo (tiếng Việt) chạy ONNX native; tải mô hình khi cần, không cài Python.
  - Microsoft Edge TTS thông qua giao thức WebSocket (giọng Hoài My, Nam Minh, Jenny, Guy...).
  - Windows Media Speech Synthesizer tích hợp sẵn trong hệ điều hành.
- **Dịch thuật & Trò chuyện:** Google Translate (nhanh, miễn phí) + Bộ gọi API LLM (OpenAI, Gemini, Claude, DeepSeek; model ID nhập trong Cài đặt).
- **Cửa sổ nổi (Floating Windows):**
  - **Phụ đề nổi:** Cửa sổ không viền, nền mờ, luôn nổi trên cùng (`TopMost`), hỗ trợ kéo thả tự do.
  - **Mascot Chip Chip:** Thú cưng nổi trên màn hình với nền trong suốt, bong bóng thoại tương tác.
- **Sổ tay:** Lưu trữ cục bộ dạng JSON tại `%APPDATA%\TransTools\`, xuất biên bản cuộc họp ra file Word (`.docx`) chuẩn Microsoft OpenXML và file phụ đề (`.srt`).

---

## 2. Cách Build tự động bằng GitHub Actions (Không cần máy Windows)

Vì bạn đang làm việc trên máy Mac, hệ thống đã được thiết lập sẵn workflow **GitHub Actions** (`.github/workflows/build-windows.yml`) để tự động biên dịch trên máy ảo Windows của GitHub.

### Cách 1: Chạy thủ công trên GitHub (1-Click)
1. Đẩy code lên GitHub:
   ```bash
   git add .
   git commit -m "feat: Add full-featured Windows version (.NET 9 WPF)"
   git push origin main
   ```
2. Mở repository trên trình duyệt GitHub ➔ Chọn tab **Actions**.
3. Ở menu bên trái, chọn workflow **Build TransTools Windows (.exe)**.
4. Bấm **Run workflow** ➔ Chọn nhánh `main` ➔ Bấm **Run workflow**.
5. Sau khoảng 2-3 phút, GitHub Actions sẽ hoàn thành và bạn có thể tải về ngay tại mục **Artifacts**:
   - `TransTools.exe` (Bản chạy ngay Portable - Single File)
   - `TransTools-Setup.exe` (Bộ cài đặt Windows tự động tạo Desktop Shortcut)
   - `TransTools-Windows-Portable.zip`

### Cách 2: Tự động đính kèm khi phát hành Release tag
Khi bạn tạo tag mới (ví dụ `v1.4.0`):
```bash
git tag v1.4.0
git push origin v1.4.0
```
Workflow sẽ tự động build và upload file `TransTools-Setup.exe` trực tiếp vào trang **GitHub Releases** của bạn.

---

## 3. Cách Build thủ công trên máy tính Windows

Nếu bạn mở project trên một máy chạy hệ điều hành Windows:

### Yêu cầu:
- Windows 10 (bản 19041 trở lên) hoặc Windows 11.
- [.NET 9.0 SDK](https://dotnet.microsoft.com/download/dotnet/9.0).
- (Tùy chọn) [Inno Setup 6](https://jrsoftware.org/isinfo.php) nếu muốn đóng gói file Setup.

### Các bước thực hiện:
1. Mở PowerShell trong thư mục gốc của project:
   ```powershell
   cd windows/scripts
   ./build-windows.ps1
   ```
2. File chạy sẽ được tạo tại `windows/build/TransTools.exe`.
3. Để tạo bộ cài đặt:
   - Mở Inno Setup ➔ Chọn file `windows/installer/installer.iss` ➔ Bấm **Compile** (hoặc chạy lệnh `iscc windows/installer/installer.iss`).
   - File bộ cài `TransTools-Setup.exe` sẽ xuất hiện trong thư mục `windows/build/`.

## Kiểm tra tương đương macOS

Trò chuyện có thu micro tối đa 60 giây, nhận diện local rồi cho kiểm tra trước khi gửi. Cuộc họp và luyện nói không thu chồng nhau. Chip Chip có nhắc nghỉ theo chu kỳ; phần cập nhật tải bộ cài Windows qua manifest HTTPS, kiểm tra kích thước và SHA-256 trước khi mở bộ cài.

Build native phonemizer cần Rust trên máy build/CI, không cần Rust hoặc Python trên máy người dùng. Xem `scripts/build-native-phonemizer.ps1`. Không dùng ZIP preview cũ để đánh giá phần VieNeu mới.

Build thành công không thay thế kiểm thử Windows 10/11. Dịch local trên Windows và hoạt cảnh mascot đầy đủ vẫn là các hạng mục cần hoàn thiện; xem [bảng đối chiếu](windows-parity-status.md).

### Chưa có trên Windows (spec 001, 07/12/2026)

Các thay đổi của [cuộc họp hai luồng Anh – Việt](realtime-en-vi-meeting.md) hiện chỉ có trên macOS:

- **Hai luồng:** mỗi buổi họp trên Windows chỉ thu một nguồn, âm thanh hệ thống hoặc micro; chưa dịch song song hai chiều, chưa có nhãn người nói hay lọc tiếng vọng từ loa.
- **Thuật ngữ:** Windows chưa có bảng thuật ngữ cuộc họp; dịch AI chỉ nhận chỉ dẫn chung "giữ đúng thuật ngữ chuyên ngành".
- **Quy chuẩn giao diện:** màu trạng thái, cỡ chữ, 5 cỡ phụ đề, độ mờ nền và ẩn khỏi chia sẻ màn hình trong [bộ quy chuẩn](design/ui-guidelines.md) chưa áp dụng cho WPF.

Bản ghi hai luồng từ Mac có trường `streamRole`/`echoSuspected` tùy chọn; chưa kiểm Sổ tay Windows đọc các bản ghi này.
