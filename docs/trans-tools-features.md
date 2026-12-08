# Trans Tools — Tài liệu tính năng

Ngày rà soát: **05/11/2026** · Phiên bản trong mã nguồn: **1.4.6** · Nền tảng chính: **macOS**

Tài liệu này mô tả mọi tính năng người dùng thấy được trong Trans Tools: dùng để làm gì, mở ở đâu, thao tác chính, cần gì để dùng và giới hạn đã biết. Nội dung đối chiếu trực tiếp với mã nguồn hiện tại, không dựa vào README hay tài liệu cũ.

## Mục lục

1. [Về tài liệu này](#ve-tai-lieu)
2. [Bắt đầu](#bat-dau)
   - [Trans Tools làm được gì](#gioi-thieu)
   - [Yêu cầu hệ thống](#yeu-cau-he-thong)
   - [Cài đặt và mở lần đầu](#cai-dat)
   - [Quyền cần cấp](#quyen)
   - [Các cách mở tính năng](#loi-vao)
   - [Cửa sổ chính](#cua-so-chinh)
3. [Ngôn ngữ và giao tiếp](#ngon-ngu)
   - [Cuộc họp trực tiếp](#cuoc-hop)
   - [Phụ đề nổi: mini và đầy đủ](#phu-de)
   - [Trợ giúp cuộc họp](#tro-giup-cuoc-hop)
   - [Biên bản, ghi chú và việc cần làm](#bien-ban)
   - [Dịch nhanh](#dich-nhanh)
   - [Dịch ở mọi ứng dụng bằng phím tắt](#dich-moi-noi)
   - [Chụp & Dịch (OCR)](#ocr)
   - [Đọc văn bản](#doc-van-ban)
   - [Sổ tay](#so-tay)
   - [Từ vựng, Flashcard và Siêu từ điển](#tu-vung)
   - [Học ngôn ngữ](#hoc-ngon-ngu)
   - [Trò chuyện AI](#tro-chuyen)
4. [Chip Chip và công cụ nổi](#chip-chip-cong-cu-noi)
   - [Chip Chip](#chip-chip)
   - [Vòng tính năng](#vong-tinh-nang)
   - [Mini tool cạnh Chip Chip](#mini-tool)
   - [Vị trí popup](#vi-tri-popup)
   - [Ghi chú cạnh màn hình](#ghi-chu-canh-man-hinh)
   - [Finder nổi](#finder-noi)
   - [Khay gom file](#khay-gom-file)
   - [Bảng nhanh trên menu bar](#bang-menu-bar)
5. [Ảnh và video](#anh-video)
   - [Thư viện Ảnh](#thu-vien-anh)
   - [Chụp màn hình](#chup-man-hinh)
   - [Chỉnh sửa và chú thích ảnh](#chinh-sua-anh)
   - [Quay màn hình](#quay-man-hinh)
   - [Biên tập video](#bien-tap-video)
   - [Tạo Reel](#tao-reel)
   - [Kho nhạc](#kho-nhac)
6. [Tiện ích Mac](#tien-ich-mac)
   - [Thanh Finder và thao tác thư mục](#thanh-finder)
   - [Đổi tên hàng loạt](#doi-ten)
   - [Nén & giải nén](#nen-giai-nen)
   - [Dung lượng thư mục và file trùng lặp](#dung-luong)
   - [Xử lý ảnh](#xu-ly-anh)
   - [Công cụ PDF](#cong-cu-pdf)
   - [Video & Audio](#video-audio)
   - [Điều khiển nhanh](#dieu-khien-nhanh)
   - [Hoạt động](#hoat-dong)
   - [Menu chuột phải trong Finder và macOS Services](#finder-services)
7. [Cấu hình và dữ liệu](#cau-hinh)
   - [Các loại AI và nơi xử lý](#cac-loai-ai)
   - [Dịch & Phụ đề](#cai-dat-dich)
   - [AI & Kết nối](#ai-ket-noi)
   - [Apple Intelligence](#apple-intelligence)
   - [Mô hình Offline](#mo-hinh-offline)
   - [Giọng đọc & Phát âm](#giong-doc)
   - [Giọng của tôi](#giong-cua-toi)
   - [Chip Chip & Sức khỏe](#cai-dat-chip-chip)
   - [Lưu trữ & Dữ liệu](#luu-tru)
   - [Sao lưu & iCloud](#sao-luu)
   - [Hệ thống & Cập nhật](#cap-nhat)
   - [Quyền riêng tư và dữ liệu gửi ra ngoài](#quyen-rieng-tu)
8. [Bảng tổng hợp yêu cầu](#bang-yeu-cau)
9. [Phím tắt](#phim-tat)
10. [Chưa có trong bản này](#chua-co)
11. [Windows](#windows)

---

<a id="ve-tai-lieu"></a>
## 1. Về tài liệu này

- Tài liệu dựa trên mã nguồn ngày 05/11/2026, phiên bản ghi trong app là 1.4.6.
- Mã nguồn hiện tại có nhiều phần chưa phát hành, gồm Ảnh, Quay màn hình, Biên tập video, Tạo Reel, Tiện ích Mac, AI & Kết nối và Sao lưu. Bản cài đặt bạn đang dùng có thể chưa có đủ các phần này.
- Tên nút và mục được ghi đúng như trong app, in **đậm**.
- Mỗi tính năng được trình bày theo thứ tự: **Dùng để** → **Mở ở** → **Thao tác chính** → **Điều kiện** → **Giới hạn**.
- Mục [Chưa có trong bản này](#chua-co) liệt kê những phần có dấu vết trong mã nhưng chưa dùng được. Tài liệu không mô tả chúng như tính năng hoàn chỉnh.

---

<a id="bat-dau"></a>
## 2. Bắt đầu

<a id="gioi-thieu"></a>
### Trans Tools làm được gì

Trans Tools là ứng dụng cho Mac, gồm năm nhóm việc chính:

| Nhóm | Ví dụ |
|---|---|
| Ngôn ngữ và giao tiếp | Phụ đề và dịch cuộc họp trực tiếp, dịch nhanh, dịch chữ trên màn hình, đọc văn bản, sổ tay, học ngôn ngữ, trò chuyện với AI |
| Trợ lý nổi | Chip Chip, phụ đề nổi, ghi chú cạnh màn hình, Finder nổi, khay gom file |
| Ảnh và video | Thư viện ảnh chụp, chỉnh và chú thích ảnh, quay màn hình, biên tập video, tạo Reel |
| Tiện ích Mac | Đổi tên hàng loạt, nén và giải nén, dọn dung lượng, xử lý ảnh, PDF, video, điều khiển nhanh |
| Dữ liệu và cấu hình | AI trực tuyến hoặc trên máy, mô hình Offline, giọng đọc, sao lưu mã hoá |

<a id="yeu-cau-he-thong"></a>
### Yêu cầu hệ thống

| Thành phần | Yêu cầu |
|---|---|
| App | macOS 14 trở lên |
| Dịch trên máy (Translate của Apple) | macOS 15 trở lên, đã tải gói ngôn ngữ trong macOS |
| Engine nhận dạng giọng nói mới (SpeechAnalyzer) | macOS 26 trở lên |
| Apple Intelligence | macOS 26 trở lên, máy hỗ trợ, đã bật Apple Intelligence và đã tải xong mô hình |
| AI xem ảnh trong Chỉnh thông minh, gợi ý xoá vật thể, xem bảng ảnh khi dựng Reel | macOS 27 trở lên và Apple Intelligence có khả năng xem ảnh |
| Qwen3-TTS (giọng Offline) | Chỉ chip Apple Silicon; trống khoảng 2 GB cho mô hình, thêm chỗ cho Python và thư viện (xem [Mô hình Offline](#mo-hinh-offline)) |
| Bộ chip | Bản phát hành được build trên Mac Apple Silicon. Chưa có bản cho Mac Intel đã kiểm chứng |

<a id="cai-dat"></a>
### Cài đặt và mở lần đầu

**Cài đặt**

1. Tải file **TransTools.dmg** từ trang phát hành.
2. Mở file DMG, kéo **Trans Tools** vào thư mục Applications.
3. Nếu đang dùng bản cũ, thoát app trước khi thay.

File ZIP trên trang phát hành dùng cho cập nhật tự động. File `.sha256` dùng để kiểm tra file tải về có nguyên vẹn không.

Bản build hiện ký ad hoc, chưa được Apple công chứng (notarize). macOS có thể chặn lần mở đầu tiên. Khi đó, bấm chuột phải vào app và chọn **Mở**, hoặc cho phép trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật.

**Lần mở đầu tiên**

- Lần đầu sau khi cài, app mở cửa sổ chính và hiện Chip Chip.
- Những lần mở sau, app chạy nền: chỉ có biểu tượng trên menu bar và Chip Chip. Không có biểu tượng trên Dock cho tới khi bạn mở cửa sổ chính.
- Khi app đang chạy nền, mở app thêm một lần nữa (Launchpad, Finder, Spotlight) thì cửa sổ chính hiện ra. Cũng có thể mở cửa sổ chính bằng **Mở Trans Tools** trên vòng Chip Chip hoặc **Mở App** trên bảng menu bar.

<a id="quyen"></a>
### Quyền cần cấp

App chỉ xin quyền khi tính năng cần. Trang **Cài đặt hệ thống › Quyền & Phím tắt** cho xem trạng thái và có nút **Cấp quyền** để mở đúng chỗ trong Cài đặt hệ thống của macOS.

| Quyền macOS | Cần cho |
|---|---|
| Ghi màn hình & Âm thanh hệ thống | Thu âm thanh cuộc họp từ Zoom, Teams, Meet, trình duyệt; chụp và dịch chữ trên màn hình; chụp ảnh màn hình; quay màn hình. Sau khi bật, có thể cần khởi động lại app (app hiện nút **Khởi động lại App để áp dụng**) |
| Microphone | Nguồn micro trong cuộc họp, Trò chuyện AI, thu lời thuyết minh khi quay màn hình, thu Giọng của tôi |
| Nhận diện giọng nói (Speech Recognition) | Phụ đề cuộc họp, Trò chuyện AI, phụ đề video, kiểm tra bản thu Giọng của tôi |
| Siri & Đọc chính tả (Dictation) | Một số ngôn ngữ nhận dạng; app hiện nút **Mở Cài đặt Bàn phím** khi cần |
| Trợ năng (Accessibility) | Phím tắt dịch chữ bôi đen và sửa ngữ pháp (app giả lập ⌘C để lấy chữ), nút **Thay thế vào Chat**, chia nhanh cửa sổ |
| Tự động hoá (Apple Events) với Finder và System Events | Lấy thư mục và file đang chọn trong Finder, Finder nổi, tạo file mới, sao chép đường dẫn, bật/tắt Chế độ tối |
| Nhắc nhở (Reminders) | Thêm việc cần làm từ biên bản cuộc họp vào ứng dụng Nhắc nhở |
| Tiện ích mở rộng Finder | Menu chuột phải **Trans Tools ▸** trong Finder. Bật ở Cài đặt hệ thống › Tiện ích mở rộng › Finder (mục **Menu chuột phải trong Finder** trong app) |

<a id="loi-vao"></a>
### Các cách mở tính năng

| Lối vào | Cách dùng |
|---|---|
| Cửa sổ chính | Thanh điều hướng bên trái, xem [Cửa sổ chính](#cua-so-chinh) |
| Biểu tượng trên menu bar | Bấm trái để mở [bảng nhanh](#bang-menu-bar). Bấm phải (hoặc Control + bấm) để mở menu đầy đủ |
| Chip Chip | Bấm vào Chip Chip để mở [vòng tính năng](#vong-tinh-nang). Bấm phải để mở menu của Chip Chip |
| Phím tắt toàn cục | ⌥D, ⌥T, ⌥E, ⌥F, ⌥S dùng được ở mọi ứng dụng, xem [Phím tắt](#phim-tat) |
| Finder | Menu chuột phải **Trans Tools ▸**, macOS Services và Finder nổi, xem [mục này](#finder-services) |

**Menu khi bấm phải biểu tượng menu bar** gồm:

- Trạng thái app, và nguồn âm thanh khi đang dịch.
- **Mở bảng điều khiển chính** / **Ẩn bảng điều khiển chính**.
- **Bắt đầu phiên dịch** / **Tạm dừng phiên dịch**.
- **Chụp & Dịch màn hình (OCR) · Option + S**.
- **Phụ đề nổi (HUD)** và **Chế độ: …** (Song ngữ, Chỉ tiếng gốc, Chỉ bản dịch).
- **Trợ lý Chip Chip**, kèm **Đưa Chip Chip về góc màn hình** khi Chip Chip đang hiện.
- **Sổ tay cuộc họp (N phiên)**.
- **Tiện ích Mac & Finder ▸**: mở bảng Tiện ích Mac, Finder nổi, khay gom file nổi, chống ngủ máy, tạo file mới, sao chép đường dẫn, mở Terminal tại Finder, chia cửa sổ trái/phải/toàn màn hình.
- **Cài đặt & Cấu hình AI...**, **Giọng đọc & Phát âm (TTS)...**, **Kiểm tra bản cập nhật mới...**, **Giới thiệu TransTools...**.
- Ba câu dịch gần nhất. Bấm vào một câu để sao chép.
- **Thoát Trans Tools**.

Biểu tượng menu bar đổi hình khi đang dịch cuộc họp.

<a id="cua-so-chinh"></a>
### Cửa sổ chính

**Thanh điều hướng** chia ba nhóm, cộng mục Cài đặt ở dưới cùng:

| Nhóm | Mục |
|---|---|
| PHIÊN DỊCH & GIỌNG NÓI | **Cuộc họp trực tiếp** (nhãn LIVE khi đang dịch), **Dịch nhanh & OCR**, **Đọc văn bản** |
| GHI CHÉP & HỌC TẬP | **Sổ tay cuộc họp** (số phiên), **Học ngôn ngữ** (số từ đến hạn ôn), **Trò chuyện AI** |
| STUDIO & TIỆN ÍCH | **Quay màn hình** (nhãn REC khi đang quay), **Biên tập video**, **Tạo Reel**, **Ảnh**, **Tiện ích Mac** (số file trong khay) |
| Dưới cùng | **Cài đặt hệ thống** |

- Thanh điều hướng mặc định thu gọn thành biểu tượng. Nút có hình thanh bên dùng để mở rộng hoặc thu gọn.
- Khi vào **Tiện ích Mac** hoặc **Cài đặt hệ thống**, thanh điều hướng đổi thành danh sách công cụ hoặc mục cài đặt, có dòng **Quay lại** ở trên.
- Bấm đúp vùng tiêu đề để phóng cửa sổ vừa màn hình hoặc trả lại cỡ cũ (cũng có trong menu **Cửa sổ › Thu phóng vừa màn hình**, ⌃⌘F).
- Đóng cửa sổ chỉ ẩn cửa sổ. App vẫn chạy nền với menu bar, Chip Chip, phụ đề và phím tắt.
- Thoát khi đang dịch cuộc họp: app lưu cuộc họp vào Sổ tay trước khi thoát. Thoát khi đang quay màn hình: app hỏi **Tiếp tục quay** hay **Lưu và thoát**.

**Thanh tiêu đề** có các nút:

- **Chụp & Dịch**: tạm ẩn app để bạn chọn vùng màn hình cần dịch chữ.
- Nút hẹn giờ: **Chọn vùng ngay** hoặc **Chờ 3 / 5 / 10 giây** trước khi chọn vùng, để kịp chuyển sang cửa sổ cần chụp.
- **Chip Chip**: bật/tắt Chip Chip.
- **Phụ đề**: bật/tắt phụ đề gọn trên Chip Chip. Bấm phải để chọn **Mở phụ đề đầy đủ**, **Phụ đề đầy đủ phía trên** hoặc **phía dưới**.
- Nút giao diện: chọn nền **Thiên nhiên theo giờ**, **Buổi sáng**, **Buổi trưa**, **Buổi chiều**, **Buổi tối**, **Mint đơn giản**, hoặc **Chọn ảnh từ máy…** làm ảnh nền (có **Dùng ảnh đã chọn**, **Gỡ ảnh nền**).
- Ở trang Tiện ích Mac có thêm **Finder nổi**, **Tất cả ghi chú**, **Khay thả**.
- Ở trang Quay màn hình và Biên tập video có thêm **Mở cửa sổ rời** để tách Video Studio ra cửa sổ riêng.
- Trình chỉnh ảnh và video ẩn thanh tiêu đề để có thêm chỗ cho nội dung.

**Menu của app** (chỉ có khi cửa sổ chính đang mở và app đang ở phía trước):

| Menu | Mục |
|---|---|
| Trans Tools | **Giới thiệu Trans Tools** |
| Cuộc họp | **Mở trợ lý trong phụ đề** (⇧⌘U), **Mở bảng trợ giúp cuộc họp** (⇧⌘J), **Bật nhật ký kiểm thử nhận dạng…**, **Xem file nhật ký kiểm thử** |
| Dịch & chỉnh câu | Dịch chữ bôi đen, Chụp & Dịch màn hình, Sửa ngữ pháp, Dịch VI → EN |
| Tiện ích Mac | Bảng menu bar, Tất cả ghi chú, Finder nổi, mở bảng Tiện ích Mac, mở Video Studio, khay thả nổi, chống ngủ máy, tạo file mới / sao chép đường dẫn / mở Terminal tại Finder, chia cửa sổ |
| Cửa sổ | **Thu phóng vừa màn hình** |

Nhật ký kiểm thử nhận dạng ghi file chẩn đoán lỗi nhận dạng giọng nói. Chỉ bật khi cần gửi lỗi cho người phát triển.

---

<a id="ngon-ngu"></a>
## 3. Ngôn ngữ và giao tiếp

Ngôn ngữ có trong app: Tiếng Anh, Tiếng Anh (Ấn Độ), Tiếng Việt, Tiếng Trung, Tiếng Nhật, Tiếng Hàn, Tiếng Pháp, Tiếng Đức, Tiếng Ý. Khả năng nhận dạng và dịch trên máy của từng ngôn ngữ còn tuỳ macOS.

<a id="cuoc-hop"></a>
### Cuộc họp trực tiếp

**Dùng để:** nghe âm thanh cuộc họp, hiện tiếng gốc thành chữ và dịch theo từng đoạn.

**Mở ở:** **Cuộc họp trực tiếp** trên thanh điều hướng; nút **Cuộc họp** trên vòng Chip Chip; **Bắt đầu phiên dịch** trong menu bar; **Bắt đầu dịch** trong menu chuột phải của Chip Chip.

**Thao tác chính:**

1. Chọn nguồn âm thanh trước khi bắt đầu:
   - **Âm thanh hệ thống (Toàn bộ app)**: thu mọi âm thanh đang phát.
   - **Ứng dụng cụ thể**: chỉ thu âm thanh của một app (Teams, Zoom, trình duyệt…). Bấm **Tải lại danh sách ứng dụng** nếu không thấy app.
   - **Microphone (Kiểm tra giọng nói)**: nằm trong nhóm **Thử nghiệm**, dùng để thử nhận dạng giọng của bạn.
2. Chọn ngôn ngữ nguồn (giọng nói) và ngôn ngữ đích (bản dịch), hoặc chọn nhanh trong **Cặp ngôn ngữ thông dụng**. Nút ⇄ đổi chiều.
3. Chọn chế độ hiển thị: **Song ngữ (Gốc + Dịch)**, **Chỉ tiếng gốc (CC)** (không dịch) hoặc **Chỉ bản dịch**.
4. Bấm **Bắt đầu**. Đèn tín hiệu báo **Đang thu tín hiệu** hoặc **Chờ âm thanh...**. Bấm **Dừng phiên** để kết thúc.

Trong lúc chạy:

- Mỗi dòng có nút **Đọc** (nghe tiếng gốc), **Dịch** (nghe bản dịch) và nút sao chép.
- Menu tai nghe (**Tai nghe & Đọc trực tiếp (TTS)**) đọc bản dịch hoặc tiếng gốc vào tai nghe. Có chọn nội dung đọc, phong cách giọng, giọng, tốc độ và **Dừng đọc ngay lập tức**.
- Đổi ngôn ngữ nguồn khi đang chạy thì app khởi động lại phần nhận dạng.
- Phụ đề vẫn chạy khi bạn đóng cửa sổ chính.

Sau cuộc họp:

- Khi kết thúc, toàn bộ nội dung song ngữ tự lưu vào [Sổ tay](#so-tay). Nút **Lưu Sổ tay** lưu ngay lúc đang họp. Nếu còn đoạn chưa dịch xong, app giữ nguyên lời gốc và báo số đoạn còn thiếu.
- Nếu có AI (AI có key, hoặc Apple Intelligence khi chưa có key), app tự tạo **Tóm tắt cuộc họp** sau khi dừng và thêm vào ghi chú của bản ghi. Với AI trực tuyến, toàn bộ lời gốc kèm mốc thời gian được gửi tới nhà cung cấp đó.
- **Xuất Word** (biên bản và bảng hội thoại song ngữ, .docx), **Xuất TXT**, **Xuất SRT**.
- **Xóa bảng ghi** xoá bảng phụ đề đang hiện.

**Nhận dạng giọng nói:**

- Mặc định dùng nhận dạng giọng nói của macOS. Ngôn ngữ nào macOS hỗ trợ nhận dạng trên máy thì chạy trên máy. Ngôn ngữ không hỗ trợ trên máy thì âm thanh được gửi tới máy chủ của Apple để nhận dạng.
- Trên macOS 26 trở lên, có thể bật **Dùng engine mới của Apple (SpeechAnalyzer · thử nghiệm)** trong [Dịch & Phụ đề](#cai-dat-dich). Engine này chạy trên máy và không giới hạn 1 phút mỗi lượt. Lần đầu bật, macOS tải mô hình ngôn ngữ nguồn ở chế độ nền; cuộc họp sau mới dùng engine mới. Gặp lỗi thì app tự quay về engine cũ.

**Dịch theo đoạn:** dùng **Bộ máy dịch thuật chính** trong [Dịch & Phụ đề](#cai-dat-dich):

| Bộ máy | Cách hoạt động trong cuộc họp |
|---|---|
| **Translate · Trên thiết bị** (mặc định) | Translate của Apple, chạy trên máy. Cần macOS 15 và gói ngôn ngữ đã tải. Thiếu gói thì app báo "Cần tải gói ngôn ngữ ngoại tuyến trước khi dịch." và không tự gửi lên mạng |
| **Google Dịch (Miễn phí)** | Gửi từng câu tới Google Dịch qua Internet |
| **Cloud AI** (Gemini, OpenAI, Claude, DeepSeek) | Cần API key. Bản dịch hiện dần theo từng chữ. App gửi câu cần dịch, vài câu trước đó (để giữ cách xưng hô và thuật ngữ) và bảng thuật ngữ tới nhà cung cấp. Chọn AI mà chưa có key thì app dùng Google Dịch |

**Điều kiện:** quyền Ghi màn hình & Âm thanh hệ thống (nguồn hệ thống hoặc ứng dụng), Microphone (nguồn micro), Nhận diện giọng nói.

**Giới hạn:**

- Mỗi lần chỉ thu một nguồn. Không trộn micro với âm thanh hệ thống.
- Không đổi nguồn âm thanh khi phiên đang chạy.
- App không tách người nói.
- Chất lượng nhận dạng tuỳ ngôn ngữ, giọng nói và âm thanh.

**Độ an toàn dữ liệu:** trong lúc họp, app lưu bản khôi phục thường xuyên. Nếu app bị đóng đột ngột, lần mở sau app đưa cuộc họp dở vào Sổ tay và báo "Đã khôi phục cuộc họp trước vào Sổ tay".

<a id="phu-de"></a>
### Phụ đề nổi: mini và đầy đủ

**Dùng để:** xem phụ đề cuộc họp nổi trên mọi cửa sổ, kể cả khi cửa sổ chính đã đóng.

**Mở ở:** nút **Phụ đề** trên thanh tiêu đề (bấm: phụ đề gọn; bấm phải: phụ đề đầy đủ phía trên hoặc phía dưới); **Phụ đề nổi (HUD)** trong menu bar; nút phụ đề trên bảng menu bar; nút **Phụ đề** trên vòng Chip Chip; **Bật phụ đề nổi** trong menu chuột phải của Chip Chip.

**Phụ đề nhanh (mini):** thanh nhỏ gắn với Chip Chip. Có nút mở phụ đề đầy đủ và nút ẩn trong phiên này. Bật/tắt bằng **Phụ đề nhanh trên mascot** trong menu chuột phải của Chip Chip (mặc định bật).

**Phụ đề đầy đủ:** dải phụ đề rộng ở trên hoặc dưới màn hình. Nút cài đặt có:

- **Nhịp độ hiển thị**: **Thong thả (Khuyên dùng)**, **Cân bằng (Mặc định)**, **Nhanh (Bám sát)**.
- **Ngôn ngữ**: tiếng gốc, bản dịch, cách hiển thị (Song ngữ / Tiếng gốc / Bản dịch).
- **Bố cục & Hiển thị**: **Mascot trong phụ đề**, **Hiện câu tiếp theo**, **Hiện câu trước để giữ ngữ cảnh**, **Hiện tiếng gốc**, **Nền trắng như mini tool**, **Đặt phía trên màn hình**, **Đặt phía dưới màn hình**.
- **Cỡ chữ phụ đề**.

Nút **Gợi ý** mở trợ lý cuộc họp ngay trong phụ đề (xem phần dưới).

<a id="tro-giup-cuoc-hop"></a>
### Trợ giúp cuộc họp

**Dùng để:** đọc tóm tắt, nhận gợi ý trả lời, soạn câu bằng ngôn ngữ cuộc họp và hỏi về nội dung đã nói.

**Mở ở:** menu **Cuộc họp › Mở bảng trợ giúp cuộc họp** (⇧⌘J, cửa sổ riêng "Trợ giúp cuộc họp"); **Mở trợ lý trong phụ đề** (⇧⌘U) hoặc nút **Gợi ý** trên phụ đề đầy đủ.

**Thao tác chính:** cửa sổ có ba tab.

| Tab | Làm gì | AI dùng |
|---|---|---|
| **Gợi ý trả lời** | **Tóm tắt gần đây** và gợi ý câu trả lời; **Tự động** cập nhật theo **Thời gian tự cập nhật** hoặc bấm **Cập nhật**. Ô **Soạn nhanh**: nhập ý bằng tiếng Việt (tối đa 500 ký tự, ⌘↩ để soạn), app viết câu trả lời hoặc câu hỏi bằng ngôn ngữ cuộc họp kèm nghĩa | AI trợ lý cuộc họp: mặc định Google Gemini, cần API key. Không dùng Apple Intelligence |
| **Tóm tắt trực tiếp** | Tóm tắt nội dung tới thời điểm hiện tại; **Tự cập nhật mỗi 2 phút** hoặc **Cập nhật** | Model "Tóm tắt & biên bản" trong [AI & Kết nối](#ai-ket-noi): AI có key, nếu không thì Apple Intelligence |
| **Hỏi đáp** | Ô **Hỏi về cuộc họp…**; câu trả lời dựa trên lời nói thật, có thể kèm mốc thời gian [mm:ss] | Model "Agent" nếu có (cần key hoặc Ollama / LM Studio); nếu không, model "Tóm tắt & biên bản" |

**Nhập nhanh trên phụ đề:** ô nhập có ba chế độ **Dịch**, **Soạn câu**, **Hỏi cuộc họp**; chọn **Từ** / **Sang**, chuyên ngành, **Lịch sử nhập nhanh**, **Sao chép câu**, **Sao chép song ngữ**, nghe kết quả, **Lưu kết quả vào ghi chú**. Chế độ Dịch dùng bộ máy dịch đang chọn. Soạn câu và Hỏi cuộc họp dùng AI trợ lý cuộc họp (cần key).

**Điều kiện:** đang có nội dung cuộc họp; AI tương ứng như bảng trên.

**Giới hạn:**

- App không tự gửi gợi ý cho người khác. Bạn tự sao chép và gửi.
- Khi cập nhật gợi ý, app gửi tối đa 16 câu gần nhất (khoảng 10.000 ký tự) tới AI đã chọn.
- Bản hiện tại chưa có nút đổi nhà cung cấp cho AI trợ lý cuộc họp. App dùng key đã lưu của nhà cung cấp mặc định (Google Gemini).

<a id="bien-ban"></a>
### Biên bản, ghi chú và việc cần làm

**Dùng để:** biến bản ghi cuộc họp thành biên bản, ghi chú và danh sách việc cần làm.

**Mở ở:** chọn một cuộc họp trong [Sổ tay](#so-tay), dùng các nút **Biên bản**, **Ghi chú**, **Việc cần làm**.

**Thao tác chính:**

- **Biên bản**: chọn **Mẫu** **Họp nhóm**, **Phỏng vấn**, **Khách hàng** hoặc **Học tập**, rồi tạo bằng AI. **Xuất file**: Markdown (.md), PDF, Word (.docx), Phụ đề song ngữ (.srt). **Soạn email** mở bản nháp trong Mail; app không tự gửi, bạn tự thêm người nhận. **Tạo lời nhắc**: chọn từng việc, đặt **Hạn**, thêm vào ứng dụng Nhắc nhở.
- **Ghi chú**: tạo ghi chú bằng AI hoặc tự viết; **Xuất biên bản** gồm tóm tắt, quyết định, việc cần làm và toàn văn song ngữ.
- **Việc cần làm**: AI trích các đầu việc. Bạn sửa, **Thêm việc cần làm thủ công...**, **Phân tích lại**, rồi **Thêm Nhắc nhở**.

**Điều kiện:** AI có key, hoặc Apple Intelligence khi chưa có key. Thêm vào Nhắc nhở cần quyền Reminders.

**Giới hạn:** AI chỉ dựa trên lời nói và ghi chú của bản ghi đó. Hãy đọc lại trước khi gửi cho người khác.

<a id="dich-nhanh"></a>
### Dịch nhanh

**Dùng để:** dịch một đoạn văn bản, sửa ngữ pháp và xem nhiều cách diễn đạt.

**Mở ở:** **Dịch nhanh & OCR** trên thanh điều hướng; nút **Dịch nhanh** trên vòng Chip Chip (bản mini).

**Thao tác chính:**

- Chọn **Ngôn ngữ gốc** và **Ngôn ngữ đích**. Nút ⇄ đổi chiều và hoán đổi nội dung.
- Chọn **Chuyên ngành dịch thuật** (Công nghệ & Lập trình, Kinh doanh & Hội họp, Giao tiếp thường nhật, Tài chính & Đầu tư, Y tế & Đời sống).
- Nhập hoặc dán văn bản, bấm **Dịch ngay** (⌘↩). **Gợi ý mẫu** chèn câu mẫu và dịch ngay.
- **Sửa ngữ pháp** theo ngôn ngữ nguồn hoặc ngôn ngữ đích. **Dùng bản này** đưa câu đã sửa vào ô nhập.
- Khi dùng Cloud AI có key, app cho ba bản: bản chính, **Ngắn gọn (Chat/Slack)** và **Trang trọng (Email/Đối tác)** trong mục **GỢI Ý PHƯƠNG ÁN DIỄN ĐẠT KHÁC**.

**Điều kiện:** Translate (macOS 15, gói ngôn ngữ), Google Dịch (Internet) hoặc Cloud AI (key, Internet).

**Giới hạn:**

- Không có key AI, app báo đang dùng Google Free và chỉ có một bản dịch.
- Ở đây, nếu Translate lỗi hoặc trả lại nguyên văn, app tự chuyển sang Google Dịch qua Internet.
- **Sửa ngữ pháp** chỉ thật sự sửa khi có Cloud AI. Không có key, app dịch vòng qua Google (ví dụ Anh → Việt → Anh), nên kết quả chỉ là câu được diễn đạt lại.

<a id="dich-moi-noi"></a>
### Dịch ở mọi ứng dụng bằng phím tắt

**Dùng để:** bôi đen chữ trong bất kỳ app nào rồi dịch hoặc sửa ngay, kết quả hiện trong bong bóng của Chip Chip.

**Mở ở:** phím tắt toàn cục; menu **Tiện ích Chip Chip** trong menu chuột phải của Chip Chip; menu **Dịch & chỉnh câu** của app.

| Phím | Tác dụng |
|---|---|
| ⌥D hoặc ⌥T | Dịch chữ đang bôi đen. Chữ có dấu tiếng Việt thì dịch sang tiếng Anh, còn lại dịch sang tiếng Việt. Từ tiếng Anh một hai chữ có thêm phiên âm và tự đọc |
| ⌥E | Dịch chữ tiếng Việt đang bôi đen sang tiếng Anh theo chuyên ngành. Bong bóng có nút **Thay thế vào Chat** |
| ⌥F | Sửa ngữ pháp câu tiếng Anh đang bôi đen. Bong bóng có nút **Thay thế vào Chat** |
| ⌥S | Chụp vùng màn hình và dịch chữ, xem [Chụp & Dịch](#ocr) |

**Thay thế vào Chat** dán kết quả đè lên chữ đã chọn trong app trước đó.

**Điều kiện:** quyền Trợ năng. App lấy chữ bằng cách giả lập ⌘C, nên nội dung clipboard bị thay. ⌥D dùng AI có key nếu có, nếu không dùng bộ máy dịch đang chọn. ⌥E và ⌥F dùng bộ máy dịch đang chọn.

**Giới hạn:**

- Phím tắt cố định, chưa đổi được.
- Không có chữ được chọn thì bong bóng hiện hướng dẫn.
- ⌥F không có key AI thì chỉ dịch vòng qua Google như ở [Dịch nhanh](#dich-nhanh).
- Phiên âm lấy từ Free Dictionary API qua Internet.

<a id="ocr"></a>
### Chụp & Dịch (OCR)

**Dùng để:** nhận chữ trong một vùng màn hình (ảnh, video, PDF khoá chữ…) rồi dịch.

**Mở ở:** ⌥S; nút **Chụp & Dịch** trên thanh tiêu đề; **Chụp & Dịch màn hình (OCR)** trong menu bar; ô **Dịch chữ** trên bảng menu bar; menu Chip Chip; nút OCR trong trình chỉnh ảnh; **Đọc OCR** trên Finder nổi.

**Thao tác chính:**

1. App đếm ngược trước khi cho chọn vùng (mặc định 3 giây; đổi ở nút hẹn giờ thành 0, 3, 5 hoặc 10 giây) để bạn chuyển sang nội dung cần chụp. Bấm **Hủy** để dừng.
2. Chọn vùng:
   - **Vùng**: kéo để chọn; kéo cạnh để chỉnh; phím mũi tên dịch vùng 1 điểm ảnh (giữ Shift để dịch 10).
   - **Cửa sổ** hoặc **Màn hình**: bấm vào cửa sổ hoặc màn hình cần chọn.
   - Tab đổi chế độ, Return xác nhận, Esc hoặc bấm phải để huỷ.
3. Cửa sổ **Chụp & Dịch OCR** hiện chữ nhận được và bản dịch. Bản dịch tự sao chép vào clipboard. Có nút nghe, sao chép, đổi chiều ngôn ngữ, dịch lại, **Chụp vùng khác** và **Đóng** (Esc).

**Cách xử lý:**

- Nhận chữ bằng Apple Vision, chạy trên máy. Ưu tiên tiếng Việt, tiếng Anh và ngôn ngữ nguồn đang chọn; app tự đoán ngôn ngữ của chữ.
- Dịch theo thứ tự: Translate trên máy (macOS 15) → AI có key → Google Dịch.

**Điều kiện:** quyền Ghi màn hình.

**Giới hạn:** chữ quá nhỏ, mờ hoặc viết tay có thể nhận sai. Hãy đọc lại chữ trước khi dùng bản dịch.


<a id="doc-van-ban"></a>
### Đọc văn bản

**Dùng để:** đọc to một đoạn văn bản bằng giọng tự nhiên và lưu thành file âm thanh.

**Mở ở:** **Đọc văn bản** trên thanh điều hướng; nút **Đọc văn bản** trên vòng Chip Chip (bản mini, chỉ đọc nhanh).

**Thao tác chính:**

- Nhập hoặc **Dán** văn bản, tối đa 5.000 ký tự. App đếm ký tự và số từ.
- **Kho truyện**: lọc **Tất cả** / **Tiếng Việt** / **Tiếng Anh**, **Truyện gợi ý**, **Tìm trực tuyến** trên Wikisource; truyện dài được chia **Phần**, bấm **Dùng phần này** để đưa vào ô đọc. Truyện được tải từ Wikisource (tiếng Việt) hoặc Project Gutenberg (tiếng Anh), cần Internet; app luôn giữ tên và liên kết nguồn.
- **Giọng đọc**: chọn bộ giọng, giọng, tốc độ. **Nghỉ giữa câu** và **Nghỉ giữa đoạn** chỉ áp dụng khi nghe trong app.
- **Chuẩn hóa cách đọc bằng AI**: đọc đúng số, giờ, ngày tháng, đơn vị, ký hiệu và chữ viết tắt. Văn bản gốc không đổi.
- **Đọc** / **Đọc lại**, **Dừng**.
- **Xuất Audio**:

| Bộ giọng đang chọn | Xuất được |
|---|---|
| Giọng Offline (Supertonic, VieNeu) | **Lưu file WAV nguyên bản**. **Lưu file MP3 chất lượng cao** cần bộ mã hoá FFmpeg trên máy |
| Giọng AI trực tuyến (Edge) | MP3, cần Internet cho phần chưa có trong bộ nhớ đệm |
| Giọng cơ bản (của macOS) | Chưa lưu được audio |

Nút **Cài bộ mã hóa MP3 (FFmpeg)…** cài FFmpeg qua Homebrew. Máy chưa có Homebrew thì bạn cần cài Homebrew từ trang chính thức trước. FFmpeg chuyển MP3 ngay trên máy, không gửi văn bản hay âm thanh đi.

**Điều kiện:** giọng Offline cần tải mô hình (xem [Mô hình Offline](#mo-hinh-offline)). Kho truyện trực tuyến và giọng Edge cần Internet. Chuẩn hoá cách đọc cần AI có key hoặc Apple Intelligence.

**Giới hạn:**

- Khi bật chuẩn hoá bằng AI, nội dung được gửi tới AI đang dùng (nếu là AI trực tuyến).
- Giọng Edge gửi văn bản tới dịch vụ giọng nói của Microsoft.

<a id="so-tay"></a>
### Sổ tay

**Dùng để:** xem lại, tìm và xuất mọi cuộc họp và buổi trò chuyện đã lưu.

**Mở ở:** **Sổ tay cuộc họp** trên thanh điều hướng; **Sổ tay cuộc họp (N phiên)** trong menu bar.

**Thao tác chính:**

- Sổ tay có hai mục: **Cuộc họp & Hội thoại** và **Từ vựng & Flashcards**.
- Danh sách bản ghi tự lưu trên máy. Ô tìm **Tìm tiêu đề, ghi chú, lời thoại…** tìm được không dấu và nhiều từ (ví dụ "tien do du an").
- Trong một bản ghi:
  - Đổi tên cuộc họp, chọn **Ngôn ngữ bản ghi**, đổi cỡ chữ, **Tìm trong bản ghi…**.
  - **Nghe gốc**, **Nghe dịch** từng câu.
  - **Sao chép**: **Tiếng gốc**, **Bản dịch** hoặc **Song ngữ kèm thời gian**.
  - **Xuất**: **Word (.docx)**, **Văn bản (.txt)**, **Phụ đề (.srt)**.
  - **Việc cần làm**, **Biên bản**, **Ghi chú** (xem [Biên bản, ghi chú và việc cần làm](#bien-ban)).
  - **Tiếp tục chat** với buổi Trò chuyện đã lưu.
- **Hỏi Sổ tay**: hỏi đáp trên mọi cuộc họp, có giới hạn khoảng thời gian; câu trả lời có trích dẫn, bấm vào trích dẫn để mở đúng đoạn. Dùng model Agent nếu có, nếu không dùng model "Tóm tắt & biên bản".
- **Xóa tất cả**: xoá mọi cuộc họp và hội thoại (kể cả bản đang bị bộ lọc ẩn), không xoá từ vựng. Bấm **Hoàn tác** ngay sau khi xoá, trước khi đóng app hoặc xoá tiếp.

**Điều kiện:** Hỏi Sổ tay, biên bản và việc cần làm cần AI có key hoặc Apple Intelligence.

**Giới hạn:** Sổ tay lưu chữ (tiếng gốc, bản dịch, ghi chú). Bản hiện tại không có phát lại file âm thanh của cuộc họp.

<a id="tu-vung"></a>
### Từ vựng, Flashcard và Siêu từ điển

**Dùng để:** lưu từ gặp khi dịch hoặc họp, ôn bằng thẻ lật và tra nghĩa.

**Mở ở:** Sổ tay › **Từ vựng & Flashcards**; **Sổ từ vựng & Flashcards** trong menu Chip Chip; tab **Từ vựng của tôi** trong [Học ngôn ngữ](#hoc-ngon-ngu).

**Thao tác chính:**

- Danh sách từ đã lưu, nghe phát âm, xoá từ (có **Hoàn tác**).
- **Luyện Flashcard**: bấm vào thẻ để lật xem nghĩa; Esc để đóng.
- **Xuất CSV** danh sách từ.
- **Siêu từ điển**: **CHỌN TỪ ĐIỂN** Anh – Anh, Anh – Việt hoặc Việt – Anh; **Tra từ**, **Nghe phát âm**, **Lưu từ**, **TRA GẦN ĐÂY**.

**Nguồn nghĩa:** từ điển cài sẵn trong macOS (**Định nghĩa trên máy**), Free Dictionary API (nghĩa và ví dụ tiếng Anh), Google Dịch (nghĩa dịch).

**Điều kiện:** Free Dictionary API và Google Dịch cần Internet.

<a id="hoc-ngon-ngu"></a>
### Học ngôn ngữ

**Dùng để:** học tiếng Anh, Nhật, Trung hoặc Hàn mỗi ngày với từ vựng, câu nghe và tình huống giao tiếp.

**Mở ở:** **Học ngôn ngữ** trên thanh điều hướng. Số trên nhãn là số từ đến hạn ôn.

**Bắt đầu:** màn hình **Bắt đầu: Thiết lập mục tiêu học tập** hỏi ngôn ngữ, trình độ, mục tiêu chính và số phút mỗi ngày, rồi bấm **Lưu mục tiêu & Bắt đầu học**.

**Các mục:**

| Mục | Nội dung |
|---|---|
| **Hôm nay** | Vòng học hằng ngày: ôn từ đến hạn → nghe một câu → luyện một tình huống. **Nạp bộ từ khởi đầu**. **Nghe & Hiểu câu của ngày** với **Nghe chuẩn** và **Nghe chậm (0.7x)**. **Tình huống ứng dụng thực tế** |
| **Chữ & Viết** | Bảng chữ và luyện viết theo ngôn ngữ, xem bên dưới |
| **Từ vựng của tôi** | Lọc **Tất cả**, **Cần ôn**, **Đang học**, **Đã thuộc**; tìm từ; **Thêm từ mới** (từ, nghĩa, phiên âm, câu ngữ cảnh); **Ôn Flashcard (N)** |
| **Luyện giao tiếp** | Luyện theo nhiệm vụ theo khung CEFR: giới thiệu bản thân, phát biểu trong họp, viết email, trao đổi công việc; nghe mẫu và lưu câu vào sổ từ vựng |
| **Tiến bộ** | Tổng từ, cần ôn hôm nay, đang củng cố, đã nhớ vững; phân bổ theo khoảng ôn |
| **Mục tiêu** | Đổi mục tiêu và số phút mỗi ngày |

**Ôn tập cách quãng:** bấm vào thẻ hoặc phím Cách để lật, rồi tự chấm **Quên**, **Khó**, **Nhớ** hoặc **Dễ**. App tự tính lần ôn tiếp theo.

**Bài học theo tiến bộ:** câu có sẵn (chủ yếu về công việc), chọn nghĩa đúng, **Kiểm tra câu mẫu** (chỉ so với câu mẫu, không chấm mọi cách nói đúng khác). Có thể tạo bài mới bằng AI; AI chỉ nhận ngôn ngữ, trình độ, mục tiêu và thống kê luyện tập, không nhận bản thu hay nội dung Sổ tay. **Học từ Sổ tay** thêm tối đa 20 câu ngắn từ một bản ghi (tiếng gốc đúng ngôn ngữ đang học, đã có bản dịch tiếng Việt), không gửi lên AI.

**Chữ & Viết:**

- **Tiếng Anh**: bảng chữ cái A–Z, chọn phiên âm Mỹ (US) hoặc Anh (UK), phát lần lượt cả bảng, luyện viết (**Hiện mẫu**, **Hoàn tác**, **Viết lại**).
- **Tiếng Nhật**: **Hiragana (あ)** và **Katakana (ア)** theo **Nhóm âm**, **Phát tất cả**, Romaji, từ minh hoạ, **Luyện viết nét** với **Thứ tự nét**, **Mẫu**, **Mũi tên nền**. Sơ đồ nét tải từ NHK World, cần Internet.
- **Tiếng Trung**: Pinyin theo **Phân mục**, khẩu hình, ví dụ, **Tập viết chữ Hán**, **4 Thanh điệu chính & Khinh thanh**, **3 Quy tắc biến điệu quan trọng**, từ vựng cốt lõi.
- **Tiếng Hàn**: 14 phụ âm và 10 nguyên âm cơ bản.
- **Học cùng Chip Chip**: chọn **Cùng Chip Chip** để mở bảng học nổi cạnh Chip Chip (kéo để di chuyển, nghe mẫu, chữ trước / chữ tiếp, **Kết thúc**), hoặc **Tự học** trong cửa sổ chính.

**Phát âm chữ cơ bản:** app không dùng giọng máy làm chuẩn phát âm chữ cơ bản. App chỉ phát bản ghi offline nếu bạn đã có bản ghi hợp lệ trong thư mục dữ liệu của app; các bản ghi này không phát hành kèm app. Khi chưa có, app mở trang nguồn (Cambridge, British Council, NHK, zim.vn, King Sejong…) để nghe, cần Internet.

**Điều kiện:** vòng học hằng ngày dùng được không cần key AI. Tạo bài bằng AI cần AI có key hoặc Apple Intelligence.

**Giới hạn:** chưa có chấm điểm phát âm (xem [Chưa có trong bản này](#chua-co)).

<a id="tro-chuyen"></a>
### Trò chuyện AI

**Dùng để:** luyện nói theo lượt với AI theo chủ đề và vai trò bạn chọn, có bản dịch tiếng Việt và góp ý.

**Mở ở:** **Trò chuyện AI** trên thanh điều hướng; nút **Trò chuyện** trên vòng Chip Chip (bản mini); **Tiếp tục chat** trong Sổ tay; **Luyện hội thoại theo mục tiêu** trong Học ngôn ngữ.

**Thao tác chính:**

1. **Chọn ngôn ngữ trò chuyện** (có cả tiếng Việt).
2. **Chọn chủ đề tình huống hội thoại**: Giao tiếp hằng ngày, Công việc & Cuộc họp, Du lịch & Khám phá, Phỏng vấn, Công nghệ & Lập trình, Học tập, Chủ đề riêng.
3. **Vai trò**: nhập **Tên của bạn** (app gợi ý từ tên máy; tên này được gửi cho AI khi tạo lời chào) và **Prompt bổ sung** (tối đa 2.000 ký tự) để mô tả vai AI sẽ đóng.
4. Bấm bắt đầu. Chip Chip mở lời theo chủ đề.
5. Nói vào micro. Sau câu nói mới nhất, app chờ số giây ở ô **Chờ:** (1–30 giây, mặc định 2) rồi gửi. Bấm **Gửi** để gửi ngay. **Nói tiếp** để nói thêm.

Tuỳ chọn:

- **Ngắt lời bằng giọng** (mặc định tắt): bạn bắt đầu nói thì AI dừng đọc. Cần đeo tai nghe, nếu không giọng AI phát qua loa sẽ tự ngắt.
- **Dịch Việt** (mặc định bật): hiện bản dịch tiếng Việt dưới câu, bằng Translate trên máy. Không áp dụng khi trò chuyện bằng tiếng Việt.
- **Gợi ý AI** (mặc định tắt): hiện ba câu trả lời gợi ý kèm nghĩa ở cột phải; **Nghe mẫu**, **Gợi ý khác**.
- **Góp ý cho bạn**: nhận xét câu bạn vừa nói.
- **Mới**, **Lịch sử (N)** (tìm, **Mở lại**, xoá), **Lưu buổi trò chuyện** (lưu vào Sổ tay), **Kiểm tra AI**.
- Khi AI muốn sửa dữ liệu (thêm từ vựng, ghi chú), app hỏi **Đồng ý** hoặc **Bỏ qua** trước.
- Đóng cửa sổ chính khi đang trò chuyện thì một khung chat nhỏ hiện cạnh Chip Chip, có **Mở đầy đủ** và **Thu gọn Trò chuyện**.

**AI dùng cho Trò chuyện:** AI có key nếu đã cấu hình; nếu chưa có key thì dùng Apple Intelligence trên máy. Không có cả hai thì app báo cần thêm key.

**AI dùng cho Gợi ý AI:**

- Nếu Apple Intelligence dùng được, gợi ý luôn tạo bằng Apple Intelligence trên máy, kể cả khi bạn đã có key AI khác. Nếu lần tạo này lỗi, app báo "Chưa tải được gợi ý. Bấm Thử lại." và không tự chuyển sang AI khác.
- Nếu Apple Intelligence không dùng được, app dùng AI có key đã cấu hình. Khi đó, tối đa 6 lượt gần nhất (mỗi lượt tối đa 700 ký tự) và mô tả tình huống được gửi tới nhà cung cấp AI.
- Không có cả hai thì app hiện lý do không dùng được.

**Điều kiện:** quyền Microphone và Nhận diện giọng nói; AI có key hoặc Apple Intelligence; Translate (macOS 15, gói ngôn ngữ) cho **Dịch Việt**.

**Giới hạn:**

- Hội thoại theo lượt, không phải đàm thoại hai chiều cùng lúc.
- Không bật micro trò chuyện khi đang dịch cuộc họp.
- Xoá một buổi trò chuyện thì buổi đó cũng bị xoá khỏi Sổ tay và không hoàn tác được.
- Khi dùng AI trực tuyến, nội dung trò chuyện được gửi tới nhà cung cấp đó.

---

<a id="chip-chip-cong-cu-noi"></a>
## 4. Chip Chip và công cụ nổi

<a id="chip-chip"></a>
### Chip Chip

**Dùng để:** trợ lý nổi trên màn hình, lối vào nhanh cho các tính năng, nơi hiện bản dịch và lời nhắc.

**Mở ở:** Chip Chip tự hiện khi mở app. Bật/tắt bằng nút **Chip Chip** trên thanh tiêu đề, nút trên bảng menu bar, **Trợ lý Chip Chip** trong menu bar, hoặc trong [Chip Chip & Sức khỏe](#cai-dat-chip-chip).

**Thao tác chính:**

- Kéo để di chuyển Chip Chip tới bất kỳ đâu.
- Bấm vào Chip Chip để mở [vòng tính năng](#vong-tinh-nang).
- Bấm phải để mở menu:
  - Khi đang trò chuyện: **Dừng trò chuyện với AI**, **Mở cuộc trò chuyện**.
  - **Hoạt cảnh khi rảnh**: Ghi chép, Suy nghĩ, Tự động, Câu cá, Ngủ, Đi dạo, Bắt bướm, Hái hoa, Nghe nhạc, Nhâm nhi cà phê.
  - **Đi dạo dọc Dock Bar** (bật/tắt).
  - **Bắt đầu dịch** / **Tạm dừng dịch**, **Bật phụ đề nổi** / **Tắt phụ đề nổi**, **Mở Trans Tools**.
  - **Tiện ích Chip Chip ▸**: dịch chữ bôi đen (⌥D), chụp & dịch màn hình (⌥S), dịch VI → EN (⌥E), sửa ngữ pháp (⌥F), **Sổ từ vựng & Flashcards**, **Đưa Chip Chip về góc thuận tiện**.
  - **Giới thiệu Trans Tools**, **Phụ đề nhanh trên mascot** (bật/tắt), **Tạm biệt Chip Chip** (ẩn Chip Chip, app vẫn chạy nền).
- Bong bóng cạnh Chip Chip hiện kết quả ⌥D, ⌥E, ⌥F và lời nhắc giải lao.
- Khi rê chuột, Chip Chip cho biết đang làm gì: đi dạo, đang trò chuyện, đang ghi chép cuộc họp hoặc sẵn sàng.

**Giới hạn:** sau khi **Tạm biệt Chip Chip**, lần mở app sau Chip Chip vẫn hiện lại.

<a id="vong-tinh-nang"></a>
### Vòng tính năng

**Dùng để:** mở nhanh các việc hay dùng từ Chip Chip.

**Mở ở:** bấm vào Chip Chip (không kéo).

**Các nút:** rê chuột lên nút để xem tên và mô tả.

| Nút | Tác dụng |
|---|---|
| **Cuộc họp** / **Dừng cuộc họp** | Bắt đầu hoặc dừng dịch cuộc họp (có chấm sáng khi đang ghi) |
| **Phụ đề** | Bật/tắt phụ đề nổi |
| **Dịch nhanh** | Mở mini tool dịch, soạn câu hoặc hỏi cuộc họp |
| **Đọc văn bản** | Mở mini tool đọc nhanh |
| **Trò chuyện** | Mở mini tool trò chuyện |
| **Tạo Reel** | Mở cửa sổ chính ở trang Tạo Reel |
| **Ảnh** | Mở cửa sổ chính ở trang Ảnh |
| **Mở Trans Tools** | Mở cửa sổ chính |
| **Tạm biệt Chip Chip** | Ẩn Chip Chip, app chạy nền |

<a id="mini-tool"></a>
### Mini tool cạnh Chip Chip

**Dùng để:** làm việc nhanh trong một khung nhỏ cạnh Chip Chip, không cần mở cửa sổ chính.

**Mở ở:** ba nút **Dịch nhanh**, **Đọc văn bản**, **Trò chuyện** trên vòng tính năng. Khung Trò chuyện cũng tự hiện khi bạn đóng cửa sổ chính lúc đang trò chuyện.

**Thao tác chính:**

- **Dịch nhanh**: nhập câu để dịch, soạn lời trả lời hoặc hỏi cuộc họp (giống ô nhập nhanh trên phụ đề, xem [Trợ giúp cuộc họp](#tro-giup-cuoc-hop)).
- **Đọc văn bản**: dán văn bản, chọn **Ngôn ngữ**, **Đọc** / **Dừng**. Muốn chọn truyện và lưu audio thì mở bản đầy đủ.
- **Trò chuyện**: **Bật micro**, gõ câu để gửi, **Kết thúc**; khung chỉ hiện 12 lượt gần nhất.
- Nút **Mở đầy đủ** chuyển sang cửa sổ chính và giữ nội dung đang nhập. Nút **Thu gọn về mascot** đóng khung.

<a id="vi-tri-popup"></a>
### Vị trí popup

Popup, mini tool và bảng menu bar tự đặt cạnh nơi bạn mở chúng: cạnh Chip Chip, ngay dưới biểu tượng menu bar, hoặc cạnh cửa sổ Finder với Finder nổi. App luôn giữ popup trong vùng nhìn thấy của màn hình (cách mép 12 điểm ảnh) và tránh che các vật cản như Chip Chip hay thanh tiêu đề Finder. Bạn không cần chỉnh gì; app chưa có tuỳ chọn đặt vị trí popup thủ công.

<a id="ghi-chu-canh-man-hinh"></a>
### Ghi chú cạnh màn hình

**Dùng để:** giữ ghi chú và danh sách việc ở mép màn hình, mở ra khi cần mà không chiếm chỗ.

**Mở ở:** tự bật khi mở app (mặc định ở cạnh phải). Cài đặt ở **Tiện ích Mac › Tất cả ghi chú**: **Bật**, **Cạnh** (trái/phải), chọn **Màn hình**, **Độ trễ hover** **Nhanh** (0,10 giây) / **Chuẩn** (0,20 giây, mặc định) / **Chậm** (0,35 giây).

**Thao tác chính:**

- Mỗi ghi chú là một tab nhỏ ở mép màn hình (app gọi cụm tab này là Dock).
- Rê chuột vào tab và giữ yên để thẻ xem trước trượt ra. Cuộn hay lướt qua tab không mở thẻ.
- Bấm vào tab để mở hoặc đóng ghi chú. Bấm ra ngoài thì ghi chú thu lại, trừ khi bạn chọn **Ghim mở ghi chú này**. Esc đóng ghi chú.
- Nút **+** tạo ghi chú mới. Bảng menu bar có **Ghi chú mới trên Dock**.
- Mỗi ghi chú có tiêu đề, nội dung, **VIỆC CẦN LÀM** (danh sách việc có ô đánh dấu), màu, cỡ chữ.
- **Tách ghi chú thành cửa sổ nổi độc lập**; **Dock lại vào mép màn hình** để gắn lại.
- **Lịch sử ghi chú**: app lưu một phiên bản khi bạn ngừng gõ khoảng 30 giây. **Khôi phục bản này** đưa nội dung cũ trở lại (nội dung hiện tại được lưu thành một phiên bản trước).
- **Lưu trữ**: cất ghi chú khỏi Dock nhưng vẫn giữ. **Đưa lên Dock** để hiện lại.
- Xoá ghi chú: ghi chú vào thùng rác riêng của ghi chú, giữ 30 ngày, có **Khôi phục**.
- Cửa sổ **Tất cả ghi chú** (⇧⌘N khi app ở phía trước, hoặc từ bảng menu bar) để tìm, sửa, lưu trữ và quản lý mọi ghi chú.

**Lưu ở đâu:** trên máy, trong thư mục dữ liệu của app (`~/Library/Application Support/TransTools/Notes`). Ghi chú và lịch sử ghi chú luôn có trong [bản sao lưu](#sao-luu).

**Giới hạn:** ghi chú chỉ chứa chữ và danh sách việc; chưa chèn được ảnh.

<a id="finder-noi"></a>
### Finder nổi

**Dùng để:** thanh công cụ bám theo cửa sổ Finder, hiện nút phù hợp với file đang chọn.

**Mở ở:** **Finder nổi** trên thanh tiêu đề (trang Tiện ích Mac), bảng menu bar, menu bar › **Tiện ích Mac & Finder**, menu app **Tiện ích Mac › Finder nổi**.

**Các nút theo loại file đang chọn:**

| Đang chọn | Nút |
|---|---|
| Ảnh | **Nén ảnh**, **Đổi ảnh** (sang JPEG, PNG, HEIC), **Khung EXIF**, **Đọc OCR** |
| PDF | **Nén PDF**, **Gộp PDF**, **Xuất ảnh** |
| File nén | **Xem nội dung**, **Giải nén tại đây**, **Giải nén thư mục riêng** |
| Video | **Video Studio Pro**, **Tách MP3** |
| Mọi lúc | **VS Code**, **Terminal**, **Copy Path** (đường dẫn đầy đủ, đường dẫn Terminal có escape, file://, chỉ tên file), **Tạo file** (Word, Excel, PowerPoint, Markdown, Text, JSON, Python, Shell, Swift), **Gom thư mục**, **Nén file** (.ZIP hoặc .7z), **Quét đĩa**, **Khay thả** |
| Chụp | **Chụp tương tác & Chú thích**, **Đọc và dịch OCR từ ảnh chụp**, **Mở ảnh đang chọn để chú thích** |

Kéo thanh để di chuyển; có nút đóng.

**Điều kiện:** quyền Tự động hoá với Finder (app đọc thư mục và file đang chọn qua Finder).

<a id="khay-gom-file"></a>
### Khay gom file

**Dùng để:** gom tạm file từ nhiều thư mục vào một chỗ, rồi kéo sang app khác hoặc xử lý hàng loạt.

**Mở ở:** **Khay thả** trên thanh tiêu đề (trang Tiện ích Mac), ⇧⌘D (khi app ở phía trước), menu bar › **Khay gom file nổi**, Services **TransTools: Thêm vào Khay thả (Drop Tray)**, menu Finder **Trans Tools ▸ Thêm vào Khay thả**, nút **Khay thả** trên Finder nổi, công cụ **Khay gom file** trong Tiện ích Mac.

**Thao tác chính:**

- Kéo thả file hoặc thư mục vào khay.
- Mỗi mục: mở vị trí trong Finder, xoá khỏi khay, kéo ra app khác.
- **Copy Path**, **Nén ZIP** (chọn nơi lưu file nén), **Xóa hết**, nút mở đầy đủ trong Tiện ích Mac.
- Trang Tiện ích Mac › **Khay gom file** có thêm **Đổi tên hàng loạt**, **Xử lý ảnh**, **Ghép PDF**, **Gửi tới…** và **Xoá khay**.

**Giới hạn:** kéo file ra ngoài làm từng file một; chưa kéo được cả nhóm trong một lần. Xoá khỏi khay không xoá file thật.

<a id="bang-menu-bar"></a>
### Bảng nhanh trên menu bar

**Dùng để:** truy cập nhanh mà không mở cửa sổ chính.

**Mở ở:** bấm trái biểu tượng Trans Tools trên menu bar, hoặc ⇧⌘P khi app ở phía trước.

**Nội dung:**

- Hàng trên: **Tất cả ghi chú** (kèm số ghi chú), **Ghi chú mới trên Dock**, nhãn **Đang dịch** khi có cuộc họp, chọn cỡ bảng (**Kích thước Tiêu chuẩn (360 × 530)**, **Rộng rãi (390 × 555)**, **Lớn (430 × 600)**), bật/tắt phụ đề nổi, Chip Chip và Finder nổi.
- Dải chụp: **Chụp vùng**, **Chụp cửa sổ**, **Quay màn hình**, **Dịch chữ**; nút **⋯** có **Chụp toàn màn hình**, **Hẹn giờ khi chụp** (Không hẹn giờ, 3, 5, 10 giây) và **Mở Video Studio…**.
- Khối [Điều khiển nhanh](#dieu-khien-nhanh).
- Hàng dưới: **Mở App**, **Cài đặt**, **Thoát**.

---

<a id="anh-video"></a>
## 5. Ảnh và video

<a id="thu-vien-anh"></a>
### Thư viện Ảnh

**Dùng để:** giữ mọi ảnh chụp màn hình và ảnh nhập vào một chỗ, mở lại để sửa bất cứ lúc nào.

**Mở ở:** **Ảnh** trên thanh điều hướng; nút **Ảnh** trên vòng Chip Chip.

**Thao tác chính:**

- Mọi ảnh chụp trong app tự lưu vào thư viện.
- Nhập ảnh: nút chụp (vùng, cửa sổ hoặc toàn màn hình), **Chọn ảnh từ thư viện Ảnh của máy**, nhập từ Finder (JPG, PNG, HEIC, RAW…), kéo thả vào thư viện, hoặc menu Finder **Trans Tools ▸ Chỉnh ảnh trong Trans Tools**.
- Lọc **Nguồn**: **Mọi nguồn**, **Chụp màn hình**, **Ảnh nhập**.
- Chọn nhiều ảnh (⌘A), xuất nhiều ảnh một lần, chia sẻ, đánh dấu yêu thích ★.
- Menu một ảnh: **Mở để chỉnh sửa** (hoặc bấm đúp), **Sao chép ảnh**, **Lưu ra…**, **Lưu nhanh vào** thư mục đã chọn, **Chia sẻ…**, **Hiện trong Finder**, **Ghim lên màn hình** (ảnh nổi trên các cửa sổ), **Đổi tên…**, **Nhân bản**, **Sao chép chữ trong ảnh** (nhận chữ bằng Apple Vision), **Chuyển vào Thùng rác**, **Bỏ chỉnh màu**. Kéo ảnh thả sang app khác.
- Thùng rác của thư viện: **Khôi phục**, **Hoàn tác** (⌘Z), **Khôi phục tất cả**, **Xoá vĩnh viễn…**.

**Tuỳ chọn xuất và dọn:**

- **Định dạng xuất**: PNG (sắc nét, giữ nền trong suốt), JPG (nhẹ, hợp gửi chat), HEIC (nhẹ nhất), PDF (một trang đúng cỡ ảnh).
- **Chất lượng JPG / HEIC**: **Cao (95%)**, **Cân bằng (85%)**, **Nhẹ (70%)**.
- Thư mục lưu nhanh: **Chọn thư mục khác…**.
- **Gợi ý dọn ảnh cũ**: **Không bao giờ**, **Sau 30 ngày**, **Sau 90 ngày**. App luôn hỏi trước và không đụng ảnh ★. Có nút **Ảnh cũ hơn 30 ngày…** và **Ảnh cũ hơn 90 ngày…**.

**Lưu ở đâu:** trên máy, trong `~/Library/Application Support/TransTools/Screenshots`. Thư viện ảnh có trong bản sao lưu nếu bật **Kèm thư viện ảnh** (mặc định bật).

<a id="chup-man-hinh"></a>
### Chụp màn hình

**Dùng để:** chụp một vùng, một cửa sổ hoặc cả màn hình rồi chú thích ngay.

**Mở ở:** bảng menu bar (**Chụp vùng**, **Chụp cửa sổ**, **⋯ › Chụp toàn màn hình**); nút chụp trong Thư viện Ảnh; nút **Chụp** trên Finder nổi; **Chụp màn hình** trong công cụ Xử lý ảnh.

**Thao tác chính:**

- **Hẹn giờ khi chụp**: Không hẹn giờ, 3, 5 hoặc 10 giây.
- Bộ chọn vùng giống [Chụp & Dịch](#ocr): **Vùng** / **Cửa sổ** / **Màn hình**, Tab đổi chế độ, Return xác nhận, Esc huỷ.
- Ảnh vừa chụp mở trong trình chỉnh để chú thích và tự lưu vào Thư viện Ảnh.

**Điều kiện:** quyền Ghi màn hình.

**Giới hạn:** chưa có phím tắt toàn cục riêng cho chụp ảnh màn hình.

<a id="chinh-sua-anh"></a>
### Chỉnh sửa và chú thích ảnh

**Dùng để:** chú thích ảnh chụp màn hình và chỉnh ảnh chụp như một ứng dụng chỉnh ảnh.

**Mở ở:** **Mở để chỉnh sửa** hoặc bấm đúp một ảnh trong Thư viện Ảnh; ngay sau khi chụp.

**Các tab:** **Chú thích**, **Điều chỉnh**, **Vùng**, **Xoá phông**, **Xoá**, **Khung**; thêm công cụ cắt ảnh.

**Chú thích:**

- Công cụ: Mũi tên, Đường thẳng, Khung hộp, Hình tròn, Chèn chữ, Đánh số ①②③, Bút vẽ, Dạ quang, Làm mờ Mosaic, Làm mờ, Spotlight, Kính lúp.
- Mỗi chú thích là một đối tượng: chọn, di chuyển, đổi cỡ, đổi màu, nét, nền chữ; **KIỂU CHE** **Ô pixel** hoặc **Làm mờ**.
- Phím: ⌘C / ⌘V sao chép và dán, ⌘D nhân bản, ⌘A chọn hết, ⌘] / ⌘[ đưa lên / xuống, ⌫ xoá, ↩ sửa chữ, Esc bỏ chọn.
- Chú thích tự lưu vào ảnh trong thư viện; mở lại vẫn sửa được.

**Cắt ảnh:** **TỈ LỆ**, **XOAY & LẬT**.

**Điều chỉnh:**

- Histogram.
- **ÁNH SÁNG**: Phơi sáng, Tương phản, Vùng sáng, Vùng tối, Trắng, Đen.
- **MÀU**: Nhiệt độ, Tint, Vibrance, Bão hoà.
- **CHI TIẾT**: Clarity, Độ nét, Giảm nhiễu.
- **HIỆU ỨNG**: Vignette, Hạt phim.
- **ĐƯỜNG CONG**, **HSL THEO MÀU**.
- **Preset**: Tự nhiên, Trong trẻo, Điện ảnh, Ấm áp, và preset riêng (**Lưu thiết lập hiện tại thành preset…**).
- So sánh trước / sau.

**Chỉnh thông minh:** app phân tích ảnh (cảnh, khuôn mặt, bầu trời, vùng tối) và đề xuất vài bước chỉnh có tên, bật/tắt được từng bước, có **Mức độ**. Apple Vision chấm điểm ảnh trước và sau khi chỉnh (cao hơn là đẹp hơn, cần macOS 15). Ảnh chụp màn hình hoặc tài liệu chỉ chỉnh rất nhẹ. Trên macOS 27 trở lên, Apple Intelligence xem ảnh để lập kế hoạch chỉnh; trên bản macOS thấp hơn, app dùng phân tích của Apple Vision và quy tắc. Mọi bước chạy trên máy, không gửi ảnh đi.

**Vùng (chỉnh riêng một phần ảnh):** **Chủ thể**, **Nền**, **Người**, **Bầu trời**, **Khuôn mặt**, **Vùng tối cần sáng** (app tự nhận ra), **Cọ**, **Dải chuyển**, **Vùng tròn** (bạn tự vẽ). Có **Đảo vùng** và **Hiện vùng (lớp đỏ)**.

**Xoá phông:** tách chủ thể ngay trên máy, không gửi ảnh đi. Nền thay bằng **Trong suốt**, **Màu**, **Làm mờ** hoặc **Gradient**; **Bóng đổ dưới chủ thể**; **Tinh chỉnh bằng cọ**; **Chép chủ thể** (PNG trong suốt). Xuất PNG để giữ nền trong suốt.

**Xoá vật thể:**

- Cách chọn: **Vật thể** (bấm vào người hoặc đồ vật, vùng nhận ra hiện màu đỏ, ↩ để xoá), **Cọ vẽ** (tô lên dây điện, vết bẩn, chữ), **Khoanh** (vẽ vòng quanh vật).
- **GỢI Ý XOÁ**: app tìm người qua đường, đồ vật thừa, chữ; **Xoá hết** hoặc xoá từng gợi ý; **Bỏ tất cả** để trả ảnh như cũ.
- Mô hình LaMa (khoảng 200 MB) cho kết quả lấp nền tự nhiên: bấm **Tải LaMa (~200 MB)**, tải một lần từ Hugging Face, kiểm tra toàn vẹn rồi chạy trên máy. Chưa tải vẫn xoá được vết nhỏ bằng cách lấp nhanh.
- Trên macOS 27 trở lên, Apple Intelligence giúp chọn đúng vật gây rối mắt trong danh sách gợi ý.

**Khung:** **NỀN**, **TỈ LỆ KHUNG**, **KÍCH THƯỚC XUẤT** (đặt ảnh lên nền có khung, hợp để chia sẻ ảnh chụp màn hình).

**Thanh công cụ trên:**

- Đổi tên ảnh, **Hoàn tác** (⌘Z), **Làm lại** (⇧⌘Z).
- Thu phóng: **Vừa khung** (⌘0), 100% (⌘1), ⌘+ / ⌘−.
- Nhận diện chữ và dịch (OCR), **Ghim ảnh nổi trên màn hình**, **Đưa vào Reel**.
- **Sao chép** (⌘C), kéo ảnh đã chỉnh thả sang app khác.
- **Xuất**: **Lưu ra… (⌘S)**, **Lưu nhanh vào …** (⌘E), **Định dạng**, **Chia sẻ…**.
- Esc: lưu và quay về thư viện.

**Giới hạn:** Chỉnh thông minh dùng Apple Intelligence chỉ trên macOS 27 trở lên.


<a id="quay-man-hinh"></a>
### Quay màn hình

**Dùng để:** quay video demo một cửa sổ, một màn hình hoặc một vùng, kèm âm thanh máy, lời thuyết minh và con trỏ.

**Mở ở:** **Quay màn hình** trên thanh điều hướng; ô **Quay màn hình** trên bảng menu bar (chọn nguồn rồi quay ngay); menu app **Tiện ích Mac › Mở Video Studio (Quay & Biên tập Video)** (⇧⌘R); nút **Mở cửa sổ rời** để quay trong cửa sổ riêng.

**Thao tác chính:**

1. Chọn nguồn: **Cửa sổ (N)**, **Màn hình (N)** hoặc **Vùng** (kéo chọn vùng, **Chọn lại vùng…**). Nút làm mới quét lại danh sách cửa sổ và màn hình.
2. Bật **Âm thanh** (âm thanh máy) và **Mic** (lời thuyết minh) nếu cần.
3. Xem trước trực tiếp ở khung **TRỰC TIẾP (REALTIME)**.
4. Bấm **Bắt đầu quay**. App đếm ngược 3 giây (**Hủy đếm ngược** để dừng). Trong lúc quay, thanh điều hướng có nhãn REC.
5. Bấm **Dừng & Biên tập** (hoặc **Dừng (N s) & Sửa** trên khung quay nhỏ) để chuyển sang biên tập.

**Thông số:** video H.264 trong file MP4, 30 khung hình/giây. App ghi vị trí con trỏ và cú bấm chuột riêng để làm hiệu ứng zoom theo click khi biên tập.

**Lưu ở đâu:** mỗi bản quay là một dự án trong `~/Library/Application Support/TransTools/DemoProjects`. Bản quay bị gián đoạn vẫn được giữ và mở lại được.

**Điều kiện:** quyền Ghi màn hình; quyền Microphone nếu bật Mic.

**Giới hạn:** bản quay tối đa 30 khung hình/giây.

<a id="bien-tap-video"></a>
### Biên tập video

**Dùng để:** cắt, chỉnh khung, chỉnh màu, thêm chữ, phụ đề và nhạc cho video vừa quay hoặc video có sẵn.

**Mở ở:** **Biên tập video** trên thanh điều hướng; tự mở sau khi dừng quay; **Video Studio Pro** trên Finder nổi khi chọn video.

**Thư viện dự án:** **Thư viện Dự án Video** liệt kê các dự án (thời lượng, độ phân giải), có đổi tên, **Biên tập**, mở thư mục, chuyển vào Thùng rác. **Nhập video…** nhận file .mp4 hoặc .mov trên máy.

**Các tab biên tập:**

| Tab | Làm gì |
|---|---|
| **Cắt & Tốc độ** | Đánh dấu đoạn cần bỏ (phím C ở điểm đầu, C lần nữa ở điểm cuối), đặt điểm vào / ra (I / O), **Tốc độ phát khi xuất**, phóng to timeline |
| **Khung & Nền** | Cắt khung (phím R để bật khung kéo trên màn xem trước), nền gradient hoặc ảnh (.png, .jpg), **Lề phông nền (Padding)**, **Bo tròn góc Video**, **Độ đậm bóng đổ (Drop Shadow)**, **Viền sáng kính (Glass Border)** |
| **Màu & Bộ lọc** | Chỉnh màu, bộ lọc, **Đặt lại màu gốc** |
| **Âm thanh** | Âm lượng **Âm thanh hệ thống** và **Giọng nói Microphone**; nhạc nền từ [Kho nhạc](#kho-nhac) hoặc **Nhập từ máy** (MP3, M4A, WAV); **Âm lượng nhạc nền**; **Tự động lặp lại nếu nhạc ngắn hơn Video**; **Làm mượt âm lượng đầu & cuối (Fade In/Out)** |
| **Zoom & Chữ** | **Tự động Zoom mượt theo thao tác Click chuột**, **Hiệu ứng vòng sóng khi Click chuột** (chỉ với bản quay trong app), **Các mốc Phóng to** thêm tại đầu phát; chữ chú thích với **Kiểu nhãn** (Viên thuốc tối, Kính sáng, Xanh Ngọc, Tối giản) và **Vị trí hiển thị** (Dưới giữa, Trên giữa, Góc phải trên, Góc trái dưới) |
| **Phụ đề** | Chọn ngôn ngữ nói, nhận dạng lời thành phụ đề, **Dịch phụ đề**, sửa chữ và thời gian từng dòng (**Đầu**, **Cuối**, **Thêm dòng tại đây**, xoá dòng), **Dòng hiển thị** Gốc / Bản dịch / Song ngữ, **Ghi phụ đề vào video MP4**, **Xuất file SRT** (mốc thời gian theo video đã cắt và đổi tốc độ) |

**Phím khi biên tập** (không áp dụng khi đang gõ chữ):

| Phím | Tác dụng |
|---|---|
| Phím Cách | Phát / tạm dừng |
| J / K / L | Tua lùi / dừng / tua tới (bấm L nhiều lần để tua nhanh hơn) |
| ← / → | Lùi / tới 1 khung hình; giữ Shift để lùi / tới 1 giây |
| I / O | Đặt điểm vào / điểm ra |
| C | Đánh dấu và cắt bỏ đoạn |
| R | Bật/tắt khung cắt |
| ⌘Z / ⇧⌘Z | Hoàn tác / Làm lại |
| ⌘S | Lưu dự án |
| ⌘E | Xuất video |
| ⌥⌘I | Hiện / ẩn bảng thuộc tính |

**Xuất:** **Xuất video** ra MP4 (H.264, 30 khung hình/giây), tên file theo tên dự án, có **Hủy xuất**. Nút chụp lưu khung hình hiện tại thành ảnh PNG độ phân giải cao. **Đặt lại toàn bộ chỉnh sửa** hoàn tác được.

**Phụ đề tự động hoạt động thế nào:**

- Nhận dạng: trên macOS 26 trở lên dùng engine mới của Apple trên máy (nếu hỗ trợ ngôn ngữ); nếu không, dùng nhận dạng giọng nói của macOS theo từng đoạn khoảng 50 giây, chạy trên máy khi ngôn ngữ hỗ trợ, nếu không thì gửi âm thanh tới máy chủ Apple.
- Dịch: Translate trên máy nếu đã có gói ngôn ngữ; nếu không, dùng model "Dịch & trả lời nhanh" trong [AI & Kết nối](#ai-ket-noi) (AI có key hoặc Apple Intelligence).

**Điều kiện:** quyền Nhận diện giọng nói cho phụ đề tự động.

<a id="tao-reel"></a>
### Tạo Reel

**Dùng để:** ghép video, ảnh và nhạc thành video ngắn cho TikTok, Facebook Reels, Instagram Reels, YouTube Shorts.

**Mở ở:** **Tạo Reel** trên thanh điều hướng; nút **Tạo Reel** trên vòng Chip Chip; **Đưa vào Reel** trong trình chỉnh ảnh.

**Bắt đầu:**

- Tạo reel mới bằng cách chọn nhiều video, ảnh và một file nhạc. Nguồn: **Apple Photos** (chọn ảnh trong thư viện Ảnh), **Mở từ Tải về (Downloads)**, **Mở từ Thư mục Ảnh (Pictures)**, hoặc kéo thả vào trình chỉnh.
- Mỗi reel trong danh sách có **Đổi tên**, **Nhân bản**, **Chuyển vào Thùng rác…**. Xoá reel chỉ xoá dự án; video, ảnh và nhạc gốc vẫn ở nguyên chỗ.
- Reel tự lưu khi bạn chỉnh.

**Khung hình và thời lượng:**

| Khổ hình | Kích thước xuất |
|---|---|
| 9:16 · Dọc TikTok / Reels / Shorts | 1080 × 1920 |
| 16:9 · Ngang YouTube / Màn ảnh | 1920 × 1080 |
| 1:1 · Vuông Feed | 1080 × 1080 |
| 4:5 · Chân dung Instagram | 1080 × 1350 |

- **Tổng thời lượng**: **Tự động**, 15, 30, 60 hoặc 120 giây; app tự chia thời gian cho các ảnh.
- Nút hiện vùng bị nút của TikTok / Reels che, để đặt chữ và chủ thể cho an toàn.

**Timeline:**

- Phím Cách hoặc K phát / dừng; ← / → lùi / tới 1 khung; J / L lùi / tới 5 khung; ⌥← / ⌥→ nhảy tới điểm cắt trước / sau; S hoặc ⌘B tách clip tại đầu phát; M tắt / bật tiếng clip đang chọn; ⌫ xoá mục đang chọn; nhân bản; **Bắt dính** vào mép cảnh và đầu phát; ⌘Z / ⇧⌘Z.
- Clip: đoạn dùng, tốc độ, **Lấp đầy** / **Vừa khung**, **Tự nhận diện chủ thể** (khung dọc bám mặt người hoặc vật nổi bật), **Khóa cố định vị trí & chiều cao** cho kiểu Match-Cut (**Mắt 38%**, **Giữa 50%**, **Đồng bộ mọi ảnh**), **Tách chủ thể 2.5D Parallax**, **Khóa clip**, **Tắt tiếng clip**, **Tắt âm thanh gốc toàn bộ**.
- Chuyển cảnh: chọn từ clip thứ hai; **Phối tự động** (Smart Mix, Điện ảnh, Sôi động, Xu hướng); **Âm thanh chuyển cảnh (Whoosh / Shutter / Glitch SFX)**; **Áp chuyển cảnh này cho mọi clip**.
- Chữ và sticker: **Mẫu chữ TikTok & CapCut** (HOOK, TikTok, NHÃN, Phụ đề, NEON, 3D POP, Cinema, M I N I), **Nhãn Callout 1 chạm**, emoji, **Thêm Sticker ảnh (PNG)…**, **Dán Sticker từ Clipboard (⌘V)**, **Viền trắng nổi quanh Sticker (Die-cut)**, **Đặt chữ ẩn sau lưng chủ thể (Depth 3D)**. Kéo, xoay, phóng trực tiếp trên màn xem trước; bấm đúp để sửa chữ.
- Lớp: **Lớp phủ** (ảnh hoặc video đè lên cảnh chính, PIP), **Giọng đọc** (file thu âm riêng), **Thêm nhạc** (lớp nhạc phụ), **Ghép 2 ảnh**, **Ghép 3 ảnh**, **Tách nhóm**.
- Màu: bộ màu cho cả reel, **Quầng sáng phim Kodak (Halation)**, **Tắt hiệu ứng quang học**.

**Nhạc:** **Kho nhạc**, **Nhập từ máy**, gợi ý nhạc theo nhóm; chọn đoạn nhạc trên sóng âm (**Nghe đoạn**); **Lặp đoạn nhạc**, **Tắt tiếng nhạc**, **Khóa nhạc**, **Giảm nhạc khi có lời nói**, **Mờ vào và mờ ra**, **Đổi nhạc…**, **Bỏ nhạc**.

**Dựng thông minh:**

- **Mẫu dựng (20)**: Tiệc & Sum Họp Gia Đình, Tuổi Thơ & Bé Yêu, Sinh Nhật & Kỷ Niệm, Photo Dump, Bắt Nhịp · Sôi Động, Velocity · Nhún Beat, Chớp Glitch · Nhịp Bass, Phóng Vút · Liên Hoàn, Đêm Phố · Cyber Neon, Kể Chuyện · Vlog, Khám Phá · Du Lịch, Thiên Nhiên · Chữa Lành, Ẩm Thực & Cafe Chill, Điện Ảnh · Chiều Sâu, Tạp Chí · Editorial, Hoài Niệm · Retro VHS, Nắng Hoàng Hôn · Kodak, 1 Góc · Nhiều Cảnh, Đa Khung · Split Grid, Before / After · Biến Hình. App gợi ý mẫu hợp với bộ tư liệu.
- **Đạo diễn AI**: chọn phong cách **Tự động (AI chọn)**, **1 góc · Nhiều cảnh (Match-Cut)**, **Sôi động · Bắt nhịp**, **Điện ảnh · Chiều sâu**, **Kể chuyện · Vlog**, rồi **Dựng ngay**.
- **Dựng theo mục tiêu**: mô tả video bạn muốn (ví dụ "Vlog chuyến đi Đà Lạt, nhẹ nhàng…"), chọn **Phong cách**, **Thời lượng**, **Chuyển động**, các tuỳ chọn **Giữ tiếng gốc của video**, **Thêm chữ mở đầu và chú thích**, **Cho phép ghép các ảnh liên quan**, **Cho phép đổi thứ tự để kể chuyện**, rồi **Tạo bản nháp**. Màn **Xem thử bản dựng** cho biết tư liệu nào được dùng, bị bỏ và lý do từng cảnh. Timeline chỉ đổi khi bạn bấm **Áp dụng bản dựng**; có **Dựng lại** và **Bỏ bản nháp**.

Cách dựng thông minh xử lý:

- Luôn dùng Apple Vision trên máy để hiểu tư liệu: loại cảnh, khuôn mặt, người, vùng nổi bật, điểm thẩm mỹ, chữ trong ảnh; cùng với phân tích âm thanh (nhịp nhạc, giọng đọc) và quy tắc dựng.
- Có Apple Intelligence (macOS 26 trở lên): thêm tên reel, tóm tắt, câu Hook, chú thích tiếng Việt, thứ tự cảnh và gợi ý từng shot. Trên macOS 27 trở lên, Apple Intelligence xem cả bảng ảnh của tư liệu.
- Không có Apple Intelligence: app vẫn dựng bằng phân tích cảnh và âm thanh.
- Mọi bước chạy trên máy, không gửi tư liệu đi.

**Xem thử và đăng:**

- **Xem thử Render** (⇧⌘P): bản xem giống file xuất, **Full HD** hoặc **Nhanh**, **MÔ PHỎNG GIAO DIỆN** để kiểm tra chữ và chủ thể có bị nút Tim, Bình luận che không, **Phát lặp lại**, **Chọn khung này làm ảnh bìa**.
- **Xuất Video** (⌘E) mở màn **Xuất Video & Đăng Mạng Xã Hội**:
  - Chọn nền tảng: TikTok, Facebook Reels, Instagram Reels, YouTube Shorts.
  - **CAPTION** và **HASHTAG**; **Tạo tự động** gợi ý caption và hashtag theo chủ đề tên reel và nền tảng (theo quy tắc có sẵn, không dùng AI).
  - **KIỂM TRA CHUẨN**: thời lượng tối đa (TikTok 10 phút, Facebook Reels và Instagram Reels 90 giây, YouTube Shorts 60 giây), khổ hình (**Chuyển sang 9:16**), chữ trong vùng an toàn (**Tự căn chữ vào vùng an toàn**).
  - **Đăng lên** nền tảng: app sao chép caption, mở Finder tại file video và mở trang tải lên chính thức. App không tự đăng; bạn kéo file vào trang và dán caption.
  - **AirDrop / Chia sẻ…**, **Finder**, sao chép file để dán vào Messages, Zalo, Telegram…
- Tuỳ chọn xuất: **Khung hình/giây** 30 hoặc 60 fps; **Định dạng** **H.264 (tương thích nhất)** hoặc **HEVC (file nhỏ hơn)**; **Kèm nhạc nền** (tắt để dùng nhạc khác khi đăng; tiếng gốc của clip vẫn giữ); ảnh bìa `.cover.jpg` lưu cạnh video (khung tại đầu phát), có thể in **Tiêu đề in lên Ảnh bìa**. Hộp lưu mặc định mở thư mục Phim (Movies). **Hủy tác vụ** để dừng.

**Lưu ở đâu:** dự án reel trong `~/Library/Application Support/TransTools/Reels`; reel chỉ tham chiếu tư liệu gốc.

**Điều kiện:** quyền Nhận diện giọng nói nếu muốn lấy lời nói từ video khi dựng. Apple Intelligence chỉ là tuỳ chọn.

<a id="kho-nhac"></a>
### Kho nhạc

**Dùng để:** chọn nhạc nền miễn phí bản quyền cho Biên tập video và Tạo Reel.

**Mở ở:** nút **Kho nhạc** trong tab Âm thanh (Biên tập video) hoặc phần nhạc (Tạo Reel).

**Thao tác chính:**

- Kho có 3 bài giấy phép CC0 1.0: "Emotional Piano" (triangelx), "Ambiant Wait" (Komiku), "Upbeat Song" (Ruhinre). Mỗi bài có liên kết **Nguồn & giấy phép**.
- Bài được tải khi bạn chọn lần đầu (từ Wikimedia Commons hoặc OpenGameArt), kiểm tra toàn vẹn, sau đó dùng được offline.
- **Nhập từ máy**: thêm nhạc của bạn vào mục **Nhạc của tôi**.
- Tìm theo tên bài hoặc tác giả; **Thêm vào video**.

**Điều kiện:** Internet cho lần tải đầu mỗi bài CC0.

**Giới hạn:** bạn tự chịu trách nhiệm về bản quyền nhạc tự nhập.

---

<a id="tien-ich-mac"></a>
## 6. Tiện ích Mac

**Mở ở:** **Tiện ích Mac** trên thanh điều hướng (⇧⌘M khi app ở phía trước; **Mở bảng Tiện ích Mac (All-in-One)...** trong menu bar). Thanh điều hướng đổi thành danh sách công cụ theo nhóm:

| Nhóm | Công cụ |
|---|---|
| FILE | Đổi tên hàng loạt, Nén & giải nén, Khay gom file |
| Ổ ĐĨA | Dung lượng thư mục, File trùng lặp |
| ẢNH & PDF | Xử lý ảnh, Công cụ PDF |
| MEDIA | Video & Audio |
| HỆ THỐNG | Điều khiển nhanh, Tất cả ghi chú, Hoạt động |

Mọi công cụ xử lý trên máy bằng công cụ có sẵn của macOS. Riêng xuất MP3 cần FFmpeg nếu bạn đã cài.

<a id="thanh-finder"></a>
### Thanh Finder và thao tác thư mục

**Dùng để:** làm việc với thư mục đang mở trong Finder mà không rời app.

**Mở ở:** đầu các công cụ nhóm FILE.

**Thao tác chính:** **Chọn thư mục…**, **Đồng bộ từ Finder**, **Mở trong Finder**, **Lấy từ Finder** (thư mục và file đang chọn), **Tạo file** (chọn loại và tên; **Tạo ở Finder** hoặc **Tạo tại đây**), **Copy Path**. Nút **⋯** có **Gom file đã chọn vào thư mục mới…**, **Phân loại gọn '<thư mục>'** (chuyển file lẻ vào các thư mục theo loại), **Hoàn tác phân loại vừa rồi**, **Mở Terminal tại đây**, **Mở bằng VS Code**.

**Điều kiện:** quyền Tự động hoá với Finder.

**Giới hạn:** chỉ hoàn tác được lần phân loại hoặc gom thư mục gần nhất.

<a id="doi-ten"></a>
### Đổi tên hàng loạt

**Dùng để:** đổi tên nhiều file một lần, xem trước trước khi đổi.

**Mở ở:** công cụ **Đổi tên hàng loạt**; Services **TransTools: Đổi tên hàng loạt (Batch Rename)**; menu Finder **Trans Tools ▸ Đổi tên hàng loạt…**; khay gom file.

**Thao tác chính:**

- **CÁCH ĐỔI TÊN**:
  - **Theo mẫu ({name}_{###})**: `{name}` là tên gốc, `{###}` là số thứ tự, `{date}` là ngày hôm nay.
  - **Tìm & Thay thế**, có **Dùng Regex**.
  - **Thêm Tiền tố / Hậu tố**.
  - **Kiểu chữ & Bỏ dấu**: chỉ đổi kiểu chữ và làm sạch ký tự thừa.
- **ĐỊNH DẠNG**: đổi đuôi file, để trống thì giữ đuôi gốc. **Kiểu chữ**: **Giữ nguyên chữ hoa/thường**, **chữ thường (lowercase)**, **CHỮ IN HOA (UPPERCASE)**, **Chữ Hoa Đầu Từ (Title Case)**, **Bỏ dấu tiếng Việt (Khong dau)**, **Slug chuẩn web (khong-dau-gach-ngang)**.
- Bảng **TÊN HIỆN TẠI** → **TÊN MỚI** để xem trước. **Thêm file…**, **Xoá danh sách**, bỏ từng file khỏi danh sách.
- **Hoàn tác**: trả lại tên cũ cho lần đổi tên gần nhất.

**Giới hạn:** chỉ hoàn tác được lần đổi tên gần nhất.

<a id="nen-giai-nen"></a>
### Nén & giải nén

**Dùng để:** nén file đang chọn trong Finder, xem bên trong và giải nén file nén.

**Mở ở:** công cụ **Nén & giải nén**; Finder nổi (**Nén file**, **Xem nội dung**, **Giải nén tại đây**, **Giải nén thư mục riêng**); bảng menu bar và khay (**Nén ZIP**).

**Thao tác chính:**

- **NÉN FILE ĐANG CHỌN TRONG FINDER**: chọn **Định dạng** ZIP, 7-Zip (.7z), TAR.GZ, TAR.XZ hoặc TAR; **Bỏ file rác (.DS_Store, __MACOSX)**; bấm **Nén thành …**. File nén được tạo cạnh file gốc (tự thêm số nếu trùng tên); file gốc giữ nguyên.
- **FILE NÉN ĐANG XEM**: **Chọn file nén…** để xem danh sách bên trong, **Giải nén tại chỗ** hoặc **Giải nén thư mục riêng**. Giải nén được .zip, .7z, .rar, .tar và các dạng nén tar.

**Giới hạn:** chưa hỗ trợ file nén có mật khẩu. Một số file RAR (ví dụ chia nhiều phần) có thể không giải nén được.

<a id="dung-luong"></a>
### Dung lượng thư mục và file trùng lặp

**Dùng để:** tìm thư mục, file chiếm nhiều chỗ và file trùng nội dung.

**Mở ở:** công cụ **Dung lượng thư mục** và **File trùng lặp**; menu Finder **Trans Tools ▸ Phân tích dung lượng…** và **Tìm file trùng lặp…**; **Quét đĩa** trên Finder nổi.

**Thao tác chính:**

- Chọn nơi quét: **Thư mục Finder**, **Downloads**, **Documents**, **Desktop**, **Home** hoặc **Chọn thư mục…**; đặt **Dung lượng tối thiểu**; bấm **Quét dung lượng**.
- Mỗi mục: số mục con, **Hiện trong Finder**, **Bỏ vào Thùng rác**.
- File trùng: app so nội dung file (SHA-256) và nhóm các bản giống nhau, cho biết dung lượng thừa. **Chọn tất cả** / **Bỏ chọn**, rồi **Xoá bản sao**: chuyển các bản sao đã chọn vào Thùng rác của macOS, giữ bản gốc.

**Giới hạn:** muốn lấy lại file đã xoá, mở Thùng rác của macOS. Một số thư mục hệ thống hoặc thư mục được bảo vệ có thể không quét được nếu macOS chưa cho quyền.

<a id="xu-ly-anh"></a>
### Xử lý ảnh

**Dùng để:** nén, đổi định dạng, đổi kích thước, đóng dấu và ghép nhiều ảnh cùng lúc.

**Mở ở:** công cụ **Xử lý ảnh**; Services **TransTools: Xử lý Ảnh / PDF / Media** khi chọn ảnh; Finder nổi (**Nén ảnh**, **Đổi ảnh**, **Khung EXIF**).

**Thao tác chính:**

- Thêm ảnh: kéo thả (HEIC, PNG, JPG, WebP, TIFF), **Thêm ảnh…**, **Lấy từ Finder**, **Chụp màn hình**.
- **Định dạng đầu ra**: JPEG, PNG (giữ nền trong suốt), HEIC, TIFF.
- **Chất lượng nén tối ưu** (%).
- **Kích thước ảnh xuất (Resize Preset)**: giữ nguyên, tối đa 2560 / 1920 / 1280 / 800 điểm ảnh (cạnh dài), thu nhỏ còn 75% hoặc 50%.
- **Chèn chữ ký / Đóng dấu bản quyền (Watermark)**.
- **Khung viền thông số máy ảnh (Polaroid EXIF Frame)**.
- **Ghép ảnh Collage & Contact Sheet**: **Lưới tự động (Grid 2×2 / 3×3)**, **Ghép ngang**, **Ghép dọc**; **Trang PDF** tạo trang contact sheet.
- Xem trước ảnh lớn, thông số EXIF, chấm sao (đồng bộ với Finder Tags).

**Kết quả:** lưu vào thư mục mới tên `TransTools_Images_<thời gian>` cạnh ảnh đầu tiên. Ảnh gốc giữ nguyên. App báo dung lượng trước và sau.

**Giới hạn:** chưa xuất được WebP (chỉ đọc WebP).

<a id="cong-cu-pdf"></a>
### Công cụ PDF

**Dùng để:** ghép, tách, nén, đóng dấu PDF và chuyển tài liệu sang PDF ngay trên máy.

**Mở ở:** công cụ **Công cụ PDF**; Services **TransTools: Xử lý Ảnh / PDF / Media** khi chọn PDF; Finder nổi (**Nén PDF**, **Gộp PDF**, **Xuất ảnh**); khay gom file (**Ghép PDF**).

**Thao tác chính:**

- **Ghép nhiều file PDF thành 1 file**.
- **Tách từng trang thành file PDF rời**.
- **Trích xuất theo trang (VD: 1-3, 5)**.
- **Giảm dung lượng PDF (Nén trang ảnh)** với **Mức chất lượng ảnh PDF**.
- **Đóng dấu chữ (Watermark) lên PDF**.
- **Xuất các trang PDF thành ảnh PNG**.
- **Chuyển Word / Văn bản / Ảnh → PDF**: ảnh (PNG, JPG, HEIC, TIFF, WebP, BMP), Word (.doc, .docx), RTF, Markdown, TXT, HTML.

**Kết quả:** lưu cạnh file nguồn đầu tiên.

**Giới hạn:** chưa chuyển được file Excel và PowerPoint. Markdown được chuyển như văn bản thường, không hiện định dạng.

<a id="video-audio"></a>
### Video & Audio

**Dùng để:** cắt nhanh, tách nhạc, ghép audio, đổi sang MP4 và tạo GIF.

**Mở ở:** công cụ **Video & Audio**; Services **TransTools: Xử lý Ảnh / PDF / Media** khi chọn video hoặc audio; Finder nổi (**Tách MP3**).

**Thao tác chính:**

- Nhận video .mp4, .mov hoặc audio .mp3, .m4a, .wav (kéo thả hoặc **Lấy từ Finder**).
- Chọn khoảng **Bắt đầu** / **Kết thúc** hoặc **Chọn toàn bộ**.
- Thao tác:
  - **Cắt đoạn Video / Audio (Trim & Chỉnh âm lượng)**, có **Khuếch đại âm lượng (Volume)**.
  - **Tách nhạc sang MP3 (thiếu FFmpeg thì ra M4A)**: cần FFmpeg trên máy để ra MP3.
  - **Tách âm thanh gốc (.m4a)**.
  - **Ghép nối nhiều file Âm thanh thành 1 file**: từ 2 file .mp3, .m4a, .wav trở lên, ra một file M4A.
  - **Chuyển đổi / Nén sang MP4 (H.264)**.
  - **Tạo ảnh động GIF từ đoạn Video**: 8, 10, 12 hoặc 15 khung hình/giây; rộng 360, 480 hoặc 640 điểm ảnh.

**Kết quả:** lưu cạnh file gốc, tên có thêm hậu tố thời gian.

**Giới hạn:** chưa tách nhạc ra WAV được.

<a id="dieu-khien-nhanh"></a>
### Điều khiển nhanh

**Dùng để:** các công tắc và thông tin hệ thống hay dùng.

**Mở ở:** công cụ **Điều khiển nhanh**; khối điều khiển trên [bảng menu bar](#bang-menu-bar).

**Thao tác chính:**

- Lối tắt: **Tạo file**, **Copy Path**, **Terminal**, **AirDrop**, **Khay thả**, **Ghi chú nổi**.
- **Chống ngủ máy**: **Thời lượng** **Luôn bật**, **Trong 30 phút**, **Trong 1 giờ**, **Trong 2 giờ**. Giữ màn hình sáng khi trình chiếu, tải file hoặc họp; tự tắt khi thoát app. Phím ⇧⌘K khi app ở phía trước.
- Công tắc: **Chế độ tối**, **Tắt tiếng**, **Hiện icon Desktop**, **Hiện file ẩn trong Finder**.
- Chia nhanh cửa sổ đang dùng: nửa trái, nửa phải, toàn màn hình (⌃⌥←, ⌃⌥→, ⌃⌥↩ khi app ở phía trước; hoặc menu bar › **Tiện ích Mac & Finder**).
- Thông tin: tải CPU (số nhân), RAM đang dùng, ổ Macintosh HD, IP mạng LAN (bấm để sao chép), thời gian bật máy, pin %, nhiệt độ (từ cảm biến pin và nhân chip nóng nhất; một số máy không có nhiệt độ pin), ổ đĩa ngoài (**Chi tiết / Đẩy ra**, **Đẩy an toàn tất cả ổ đĩa ngoài**).
- **Dọn Thùng rác**, **Khóa màn hình**.

**Điều kiện:** chia cửa sổ cần quyền Trợ năng. Chế độ tối cần quyền Tự động hoá với System Events.

<a id="hoat-dong"></a>
### Hoạt động

**Dùng để:** xem lại các thao tác file đã làm trong app, mở lại kết quả hoặc hoàn tác.

**Mở ở:** công cụ **Hoạt động**; khối **Hoạt động gần đây** trong Tiện ích Mac (**Xem tất cả**).

**Thao tác chính:**

- Danh sách gồm: Đổi tên, Phân loại, Gom thư mục, Tạo file, Nén, Giải nén, Xử lý ảnh, PDF, Video & Audio, Dọn file trùng, Xuất ảnh chụp.
- **Hiện kết quả trong Finder**.
- **Hoàn tác thao tác này**: chỉ có cho lần đổi tên gần nhất và lần phân loại hoặc gom thư mục gần nhất.
- **Xoá lịch sử…**.

**Giới hạn:** giữ tối đa 200 thao tác trong 30 ngày gần nhất.

<a id="finder-services"></a>
### Menu chuột phải trong Finder và macOS Services

**Menu chuột phải Trans Tools ▸** (tiện ích mở rộng Finder, cần bật trong Cài đặt hệ thống › Tiện ích mở rộng › Finder):

- Luôn có: **Mở Terminal tại đây**, **Tạo file mới** (Văn bản .txt, Markdown .md, Word .docx, Excel .xlsx, PowerPoint .pptx, CSV, JSON, HTML, Python, Shell), **Copy đường dẫn**, **Phân tích dung lượng…**, **Tìm file trùng lặp…**.
- Khi chọn file: **Đổi tên hàng loạt…**, **Thêm vào Khay thả**, và **Chỉnh ảnh trong Trans Tools** khi có ảnh.

**macOS Services** (chuột phải › Dịch vụ, hoặc menu tên app › Dịch vụ):

| Mục | Tác dụng |
|---|---|
| **TransTools: Thêm vào Khay thả (Drop Tray)** | Thêm file vào khay và mở khay nổi |
| **TransTools: Đổi tên hàng loạt (Batch Rename)** | Mở Tiện ích Mac với các file đã chọn |
| **TransTools: Xử lý Ảnh / PDF / Media** | Mở đúng công cụ theo file đầu tiên: PDF → Công cụ PDF; ảnh → Xử lý ảnh; video/audio (mp4, mov, mkv, m4v, mp3, wav, m4a) → Video & Audio; file khác → Đổi tên hàng loạt |
| **TransTools: Sao chép đường dẫn (Copy Path)** | Sao chép đường dẫn đầy đủ của file đã chọn |

---

<a id="cau-hinh"></a>
## 7. Cấu hình và dữ liệu

Mở **Cài đặt hệ thống** ở cuối thanh điều hướng (hoặc **Cài đặt & Cấu hình AI...** trong menu bar, **Cài đặt** trên bảng menu bar). Các mục: **Dịch & Phụ đề**, **AI & Kết nối**, **Mô hình AI**, **Chip Chip & Sức khỏe**, **Giọng đọc & Phát âm**, **Quyền & Phím tắt**, **Hệ thống & Cập nhật**, **Lưu trữ & Dữ liệu**, **Sao lưu & iCloud**.

<a id="cac-loai-ai"></a>
### Các loại AI và nơi xử lý

Trans Tools dùng nhiều công nghệ khác nhau. Bảng dưới cho biết mỗi loại chạy ở đâu.

| Công nghệ | Chạy ở đâu | Dùng cho | Cần gì |
|---|---|---|---|
| **Translate** của Apple | Trên máy | Dịch cuộc họp, dịch nhanh, OCR, **Dịch Việt** trong Trò chuyện, dịch phụ đề video | macOS 15, gói ngôn ngữ đã tải trong macOS |
| **Apple Vision** | Trên máy | Nhận chữ (OCR), phân tích ảnh, tách chủ thể, tìm vật thể thừa, chấm điểm thẩm mỹ, hiểu tư liệu Reel | Không cần gì thêm |
| **Nhận dạng giọng nói** của Apple | Trên máy nếu ngôn ngữ hỗ trợ; nếu không thì máy chủ Apple | Cuộc họp, Trò chuyện, phụ đề video, kiểm tra Giọng của tôi | Quyền Nhận diện giọng nói |
| **SpeechAnalyzer** (engine mới của Apple) | Trên máy | Cuộc họp (khi bật), phụ đề video, Reel | macOS 26 |
| **Apple Intelligence** | Trên máy | Xem [Apple Intelligence](#apple-intelligence) | macOS 26, máy hỗ trợ, đã bật |
| **Mô hình Offline** tải về (Supertonic, VieNeu, LaMa, bộ trích xuất giọng) | Trên máy sau khi tải | Giọng đọc tự nhiên, xoá vật thể, Giọng của tôi | Tải một lần |
| **Google Dịch** | Trực tuyến | Bộ máy dịch miễn phí và dự phòng | Internet |
| **AI trực tuyến** (OpenAI, Claude, Gemini, DeepSeek, OpenRouter, Groq, Mistral, xAI, endpoint riêng) | Máy chủ của nhà cung cấp | Dịch AI, trợ lý cuộc họp, biên bản, hỏi đáp, trò chuyện… | API key, Internet |
| **AI trên máy qua Ollama hoặc LM Studio** | Trên máy (bạn tự chạy máy chủ) | Như AI trực tuyến | Cài và chạy Ollama hoặc LM Studio |
| **Giọng AI trực tuyến · Edge** | Máy chủ giọng nói của Microsoft | Đọc văn bản, đọc phụ đề | Internet |

<a id="cai-dat-dich"></a>
### Dịch & Phụ đề

- **Chuyên ngành & Ngữ cảnh**: Công nghệ & Lập trình (giữ nguyên PR, commit, deploy, staging…), Kinh doanh & Hội họp, Giao tiếp thường nhật, Tài chính & Đầu tư, Y tế & Đời sống. Áp dụng cho dịch AI và soạn câu.
- **Nhịp dịch cuộc họp** (**Độ trễ bản dịch**): **Nhanh**, **Cân bằng**, **Đủ ngữ cảnh**. Tiếng gốc luôn hiện ngay. Bản dịch chờ câu ngắt khoảng 0,08 / 0,12 / 0,45 giây; khi nói liên tục, app bắt đầu dịch sau tối đa 0,25 / 0,45 / 1 giây.
- **Bộ máy dịch thuật chính**: **Translate · Trên thiết bị**, **Google Dịch (Miễn phí)**, **Cloud AI (Google Gemini, OpenAI, Claude, DeepSeek)**. Chọn Cloud AI khi chưa có key thì app chuyển sang trang AI & Kết nối.
- **Engine nhận dạng giọng nói**: **Dùng engine mới của Apple (SpeechAnalyzer · thử nghiệm)**, cần macOS 26.
- **Bảng thuật ngữ cuộc họp**: mỗi dòng một quy tắc `thuật ngữ = cách dịch`, hoặc chỉ ghi thuật ngữ để giữ nguyên. Chỉ áp dụng khi dịch bằng Cloud AI.

Lưu ý về bộ máy dịch:

- Bấm **Lưu & Áp dụng** khi nhập key ở thẻ Gemini, OpenAI, DeepSeek hoặc Claude thì AI đó trở thành bộ máy dịch chính ngay.
- Nếu bạn chưa từng tự chọn bộ máy dịch mà máy đã có key của Gemini, OpenAI, DeepSeek hoặc Claude, lần mở app sau app tự chuyển sang dùng AI đó để dịch.
- Muốn mọi bản dịch cuộc họp ở trên máy, hãy chọn lại **Translate · Trên thiết bị**.

<a id="ai-ket-noi"></a>
### AI & Kết nối

**Kết nối có sẵn:** Apple Intelligence (trên máy, miễn phí), OpenAI, Anthropic Claude, Google Gemini, DeepSeek, OpenRouter, Groq, Mistral, xAI Grok, Ollama (trên máy), LM Studio (trên máy).

**Thao tác chính:**

- Nhập key và **Lưu key**; **Lấy danh sách** model từ nhà cung cấp; nhập tên **Model**; **Kiểm tra** kết nối.
- **Nhà cung cấp khác & máy chủ trên máy** › **Thêm endpoint**: thêm máy chủ tương thích OpenAI với tên hiển thị, Base URL, model mặc định và API key (bỏ trống nếu không cần). Có thể xoá endpoint đã thêm.
- **Model cho từng loại việc**:

| Loại việc | Dùng cho |
|---|---|
| **Dịch & trả lời nhanh** | Dịch phụ đề video và các việc ngắn |
| **Tóm tắt & biên bản** | Biên bản, tóm tắt trực tiếp, hỏi đáp khi không có agent |
| **Agent (dùng công cụ)** | Hỏi đáp cuộc họp, Hỏi Sổ tay |

  Mỗi loại có thể để **Tự động** hoặc chọn một model. Tự động chọn theo thứ tự: model bạn đã chọn (nếu còn dùng được) → nhà cung cấp đầu tiên có key → Apple Intelligence. Loại Agent cần kết nối hỗ trợ công cụ (AI có key, Ollama hoặc LM Studio), không dùng Apple Intelligence.

- Thẻ **Google Gemini**, **OpenAI (ChatGPT)**, **DeepSeek**, **Anthropic Claude**: **Nhập Key** / **Đổi Key**, **Lưu & Áp dụng**, **Xóa Key**, **Sử dụng** (đặt làm bộ máy dịch), chọn model, liên kết **Lấy API Key trên trang …**.

**Key được lưu thế nào:** xem [Quyền riêng tư](#quyen-rieng-tu).

**Giới hạn:** chi phí và hạn mức dùng do nhà cung cấp AI quy định.

<a id="apple-intelligence"></a>
### Apple Intelligence

**Điều kiện:** macOS 26 trở lên, máy hỗ trợ Apple Intelligence, đã bật Apple Intelligence trong Cài đặt hệ thống và mô hình đã tải xong. Khi không dùng được, app hiện lý do (chưa bật, mô hình đang tải, máy không hỗ trợ, hoặc macOS quá cũ).

**Dùng ở:**

| Tính năng | Vai trò của Apple Intelligence |
|---|---|
| Trò chuyện AI | Dùng khi chưa có AI nào có key |
| Gợi ý AI trong Trò chuyện | Luôn ưu tiên khi dùng được; chỉ khi không dùng được mới chuyển sang AI có key |
| Tóm tắt tự động khi dừng cuộc họp, ghi chú, biên bản, việc cần làm, tóm tắt trực tiếp, Hỏi Sổ tay, hỏi đáp cuộc họp | Dùng khi chưa có AI có key (trừ phần cần agent) |
| Chuẩn hoá cách đọc, tạo bài học theo mục tiêu | Dùng khi chưa có AI có key |
| Dịch phụ đề video | Dùng khi thiếu gói Translate và chưa có AI có key |
| Tạo Reel | Đặt tên, tóm tắt, câu Hook, chú thích, thứ tự cảnh (macOS 26); xem bảng ảnh (macOS 27) |
| Ảnh: Chỉnh thông minh, gợi ý xoá vật thể | Chỉ trên macOS 27 trở lên |

**Không dùng cho:** dịch cuộc họp (dùng Translate, Google Dịch hoặc Cloud AI) và trợ lý cuộc họp **Gợi ý trả lời** / **Soạn nhanh** (cần AI có key).

<a id="mo-hinh-offline"></a>
### Mô hình Offline

**Mở ở:** **Cài đặt › Mô hình AI**, tab **Mô hình** (hoặc nút **Quản lý bộ giọng** trong Giọng đọc & Phát âm).

**Thao tác chính:**

- **Cập nhật danh mục** (tải danh mục mô hình mới nhất từ GitHub), **Làm mới dung lượng**, lọc theo nhóm.
- Mỗi mô hình hiện dung lượng tải và dung lượng đã lưu. **Cài mô hình**, **Tạm dừng**, **Tiếp tục tải**, **Hủy**, **Dùng cho <ngôn ngữ>**, **Gỡ mô hình** (chuyển vào Thùng rác; ngôn ngữ đang dùng mô hình đó trở về giọng cơ bản).
- **So sánh giọng đọc**: nghe thử Supertonic và VieNeu đã cài với câu tiếng Việt, Anh, Nhật hoặc Hàn (tối đa 600 ký tự), xem thời gian tạo audio.
- File tải về được kiểm tra toàn vẹn trước khi dùng.
- **Qwen3-TTS 0.6B** nằm trong khung **Mô hình bổ sung**, hiện ở nhóm **Đề xuất**, **TTS**, và ở **Đã cài** khi đã cài:
  - **Tải & Cài**: app tải Python từ GitHub, thư viện từ PyPI và mô hình từ Hugging Face, rồi đọc thử một câu tiếng Trung. Đọc thử đạt thì mới tính là đã cài. Bấm **Hủy** để dừng.
  - **Dùng cho Tiếng Trung**: đặt Qwen làm bộ giọng tiếng Trung. Ngôn ngữ khác chọn ở [Giọng đọc & Phát âm](#giong-doc).
  - **Gỡ mô hình**: chuyển mô hình vào Thùng rác, giữ lại Python và thư viện để cài lại nhanh hơn. Xoá hai phần này ở [Lưu trữ & Dữ liệu](#luu-tru).

| Mô hình | Dùng cho | Ngôn ngữ | Giấy phép | Tải từ |
|---|---|---|---|---|
| Supertonic 3 | Giọng đọc tự nhiên | Việt, Anh, Nhật, Hàn | BigScience Open RAIL-M (đồng ý trước khi tải) | Hugging Face |
| VieNeu-TTS v3 Turbo | Giọng tiếng Việt tự nhiên, hồ sơ Giọng của tôi | Tiếng Việt | Apache 2.0 | Hugging Face |
| Qwen3-TTS 0.6B | Giọng đọc tự nhiên có giọng dựng sẵn, hợp nhất với tiếng Trung (khoảng 2 GB) | Trung, Anh, Nhật, Hàn, Pháp, Đức, Ý | Apache 2.0 | Hugging Face (mô hình), GitHub (Python), PyPI (thư viện) |
| LaMa | Xoá vật thể trong ảnh (khoảng 200 MB, tải trong trình chỉnh ảnh) | — | Apache 2.0 | Hugging Face |

**Giới hạn của Qwen3-TTS:** chỉ chạy trên chip Apple Silicon. Lần cài cần Internet và tải nhiều. Trong lúc cài, các giọng Offline tạm dùng giọng dự phòng. Nếu cài lỗi, xem **Nhật ký cài giọng Offline** trong [Lưu trữ & Dữ liệu](#luu-tru).

Các thành phần do macOS quản lý (gói Translate, mô hình SpeechAnalyzer, giọng đọc của macOS) được tải trong Cài đặt hệ thống hoặc do macOS tự tải.

<a id="giong-doc"></a>
### Giọng đọc & Phát âm

**Dùng để:** chọn giọng đọc cho từng ngôn ngữ. Lựa chọn này dùng chung cho Trò chuyện, phụ đề, từ vựng, flashcard và Đọc văn bản.

**Mở ở:** **Cài đặt › Giọng đọc & Phát âm**; **Giọng đọc & Phát âm (TTS)...** trong menu bar; **Cấu hình giọng theo ngôn ngữ…** trong menu tai nghe của Cuộc họp.

**Thao tác chính:**

- **Ngôn ngữ**: chọn ngôn ngữ cần cấu hình.
- **Bộ giọng**:

| Bộ giọng | Ghi chú |
|---|---|
| **Theo cấu hình mặc định** | Supertonic 3 nếu đã cài và hỗ trợ ngôn ngữ; nếu không thì VieNeu (tiếng Việt, nếu đã cài); cuối cùng là giọng cơ bản của macOS |
| **Supertonic 3 · Offline** | Cần tải mô hình |
| **VieNeu-TTS v3 Turbo · Offline** | Chỉ tiếng Việt, cần tải mô hình; có giọng dựng sẵn và giọng cá nhân |
| **Qwen3-TTS 0.6B · Offline** | Chỉ Mac Apple Silicon; tiếng Trung, Anh, Nhật, Hàn, Pháp, Đức, Ý; cài ở [Mô hình Offline](#mo-hinh-offline). Chỉ dùng khi chọn trực tiếp, cấu hình mặc định không tự chọn Qwen |
| **Giọng cơ bản · Offline** | Giọng của macOS, không cần tải |
| **Giọng AI trực tuyến · Edge** | Cần Internet; văn bản được gửi tới dịch vụ giọng nói của Microsoft |

  Bộ giọng chưa cài hiện chữ "· Chưa cài". Khi thiếu mô hình, app dùng giọng dự phòng trên máy, không tự cài và không tự lên mạng.

- **Giọng đọc**: chọn giọng của mô hình, gồm cả giọng bạn đã tạo trong [Giọng của tôi](#giong-cua-toi).
- **Điều chỉnh**: **Giọng** (giọng macOS, hoặc giọng dự phòng), **Phong cách** (**Tự nhiên & Chuẩn mực (Khuyên dùng)**, **Ấm áp & Truyền cảm**, **Tươi sáng & Năng động**, **Rõ ràng & Từng chữ (Học tập)**; chỉ cho giọng cơ bản và Supertonic), **Tốc độ đọc**, **Âm lượng**.
- **Nghe thử** (tối đa 600 ký tự, để trống dùng câu mẫu), **Dừng**, **Giọng rõ, dễ nghe** (đặt nhanh tốc độ và âm lượng dễ nghe).
- **Tùy chọn thêm**: cách xử lý khi có câu mới trong lúc đang đọc.

**Giới hạn:** giọng macOS mặc định có chất lượng tiêu chuẩn. Tải giọng Nâng cao hoặc Cao cấp trong Cài đặt hệ thống › Trợ năng › Nội dung được đọc để nghe tự nhiên hơn.

<a id="giong-cua-toi"></a>
### Giọng của tôi

**Dùng để:** tạo giọng đọc tiếng Việt mang đặc trưng giọng của bạn.

**Mở ở:** **Cài đặt › Mô hình AI**, tab **Giọng của tôi**.

**Thao tác chính:**

1. **Thu giọng mới**: đọc tự nhiên đoạn mẫu trong 3–8 giây ở nơi yên tĩnh. **Tô chữ dẫn nhịp đọc** làm sáng chữ theo nhịp gợi ý.
2. **Nghe bản thu**, **Kiểm tra lời đọc** (app nhận dạng tiếng Việt trên máy để so với đoạn mẫu), đặt **Tên giọng**, **Lưu bản thu**.
3. **Tạo hồ sơ giọng** cho VieNeu. Lần đầu app tải bộ trích xuất đặc trưng giọng từ Hugging Face.
4. Chọn giọng "<tên> · Cá nhân" trong **Giọng đọc & Phát âm** khi dùng VieNeu. **Đọc thử câu mới** để nghe.

Quản lý: **Nghe bản gốc**, **Đổi tên**, **Thư mục**, **Xóa bản thu** (bản gốc và hồ sơ vào Thùng rác), **Gỡ hồ sơ** (giữ bản gốc để tạo lại sau).

**Điều kiện:** đã cài VieNeu-TTS v3 Turbo; quyền Microphone và Nhận diện giọng nói; máy hỗ trợ nhận dạng tiếng Việt trên máy.

**Giới hạn:** chỉ tiếng Việt. VieNeu hiện dùng đặc trưng người nói, chưa sao chép đầy đủ phong cách nói và chưa có huấn luyện thêm. Bản thu chỉ lưu trên máy.

<a id="cai-dat-chip-chip"></a>
### Chip Chip & Sức khỏe

- **Tên trợ lý**: tối đa 24 ký tự, để trống dùng tên Chip Chip; nút đặt lại tên. Tên hiện trong trợ lý, trò chuyện và bảng học.
- **Bật Trợ lý Chip Chip nổi trên màn hình**.
- **Đi dạo dọc Dock Bar khi rảnh rỗi** (mặc định tắt): khi máy rảnh và không có cuộc họp, Chip Chip đi dạo phía trên thanh Dock.
- **Tạo hình nhân vật**: **Minh họa hoạt hình** hoặc **Pixel Art**.
- **Trợ lý sức khỏe công thái học (Pomodoro Ergonomics)** › **Chu kỳ nhắc giải lao**: mỗi 30 phút, 45 phút (khuyên dùng, mặc định), 60 phút, hoặc tắt. Tới giờ, Chip Chip chuyển sang hoạt cảnh uống trà và nhắc chớp mắt, uống nước, thả lỏng vai.

**Giới hạn:**

- Nhắc giải lao chỉ chạy khi đang dịch một cuộc họp.
- Lựa chọn **Pixel Art** chưa được giữ: lần mở app sau, Chip Chip trở về **Minh họa hoạt hình**.

<a id="luu-tru"></a>
### Lưu trữ & Dữ liệu

**Dùng để:** xem dung lượng từng nhóm dữ liệu và dọn bớt.

**Thao tác chính:**

- Danh sách nhóm: cache tải mô hình, Supertonic 3, VieNeu-TTS v3 Turbo, Qwen3-TTS và các thành phần của nó, nhật ký cài giọng Offline, Giọng của tôi, cache giọng trực tuyến, cache hướng dẫn nét viết, phát âm tiếng Anh / Nhật / Trung offline, Sổ tay & Hội thoại, học liệu đi kèm app.
- **Làm mới**, **Xem thư mục**, **Chuyển vào Thùng rác** từng nhóm.
- Nhóm có biểu tượng **Dữ liệu được bảo vệ** không dọn được ở đây. Dọn cache không xoá Sổ tay, từ vựng và API key.
- Dung lượng ổ đĩa chỉ được giải phóng khi bạn làm trống Thùng rác.

**Giới hạn:** dừng cuộc họp, phần đọc hoặc việc tải mô hình trước khi dọn.

**Dữ liệu nằm ở đâu:** hầu hết dữ liệu nằm trong `~/Library/Application Support/TransTools` trên máy: key AI đã mã hoá, ghi chú, sổ tay, ảnh, dự án video và reel, nhạc nhập, mô hình, giọng cá nhân.

<a id="sao-luu"></a>
### Sao lưu & iCloud

**Dùng để:** sao lưu mã hoá dữ liệu của bạn lên iCloud Drive và vào máy, khôi phục khi cần.

**Thao tác chính:**

1. **Đặt mật khẩu…** để bắt đầu. Mật khẩu dùng để mã hoá bản sao lưu và cần để khôi phục trên máy khác. Mật khẩu được giữ trong Keychain đăng nhập của máy này. Quên mật khẩu thì không mở được bản sao lưu.
2. Bật **Tự động sao lưu** (mặc định tắt): app kiểm tra mỗi 5 phút và chỉ sao lưu khi có thay đổi. App giữ bản mới nhất, 7 bản theo ngày và 4 bản theo tuần.
3. **Sao lưu ngay** bất cứ lúc nào; **Mở thư mục**; **Đổi mật khẩu…**.

**Nội dung sao lưu:**

- Luôn có: ghi chú và lịch sử ghi chú, sổ tay cuộc họp, hội thoại, từ vựng, tiến độ học, cài đặt.
- Tuỳ chọn: **Kèm thư viện ảnh (ảnh gốc và chỉnh sửa)** (mặc định bật), **Kèm dự án video (có thể rất lớn)** (mặc định tắt).
- API key không bao giờ nằm trong bản sao lưu.

**Nơi lưu:** iCloud Drive › TransTools › Backups › <tên máy> (nếu máy có iCloud Drive) và `~/Library/Application Support/TransTools-Backups` trên máy. File có đuôi `.transtools-backup`.

**Khôi phục:** danh sách **Các bản sao lưu** (Mới nhất, Hằng ngày, Hằng tuần, Thủ công, Trước khi khôi phục) có **Khôi phục…**; hoặc **Khôi phục từ file…**. Dữ liệu được thay ở lần mở app kế tiếp, trước khi app đọc dữ liệu. App giữ một bản "Trước khi khôi phục".

**Điều kiện:** iCloud Drive đã bật nếu muốn bản sao trên iCloud. Tải bản sao từ iCloud về cần mạng.

<a id="cap-nhat"></a>
### Hệ thống & Cập nhật

- **Phiên bản & Cập nhật**: trạng thái, phiên bản hiện tại, thời điểm kiểm tra gần nhất; **Kiểm tra cập nhật**; khi có bản mới thì hiện ghi chú phát hành và nút **Tải & Cài đặt**; **Lịch sử phiên bản** mở trang phát hành trên GitHub.
- **Tự động kiểm tra cập nhật** (mặc định bật): kiểm tra khoảng 3 giây sau khi mở app. Bạn quyết định khi nào cài.
- **Tải & Cài đặt**: app tải file ZIP, kiểm tra mã SHA-256, thay bản cũ rồi mở lại app. Sai mã kiểm tra thì app dừng cập nhật.
- **Tự động mở Trans Tools khi khởi động máy Mac**: giữ phím tắt và Chip Chip luôn sẵn sàng.
- Nguồn cập nhật: trang phát hành GitHub của Trans Tools.

<a id="quyen-rieng-tu"></a>
### Quyền riêng tư và dữ liệu gửi ra ngoài

**API key:**

- Lưu trong một file mã hoá AES-GCM (CryptoKit) ở thư mục dữ liệu của app, không dùng Keychain. Khoá giải mã gắn với phần cứng của máy, nên chép file sang máy khác thì không đọc được.
- Mã hoá không thay cho việc bảo vệ tài khoản macOS: người dùng được tài khoản này trên máy này vẫn có thể dùng key qua app.
- Key không nằm trong bản sao lưu.

**Những gì có thể gửi ra ngoài:**

| Đích đến | Khi nào | Gửi gì | Cách tránh |
|---|---|---|---|
| Google Dịch | Chọn Google Dịch; Translate lỗi ở Dịch nhanh, ⌥D, ⌥E; chọn Cloud AI mà chưa có key; OCR khi không có Translate và AI; sửa ngữ pháp khi không có key; Siêu từ điển | Văn bản cần dịch | Dùng Translate trong cuộc họp (không tự chuyển lên mạng); cài gói ngôn ngữ |
| Nhà cung cấp AI trực tuyến | Dịch AI, tự tóm tắt khi dừng cuộc họp, trợ lý cuộc họp, biên bản, hỏi đáp, Trò chuyện, gợi ý khi không có Apple Intelligence, chuẩn hoá cách đọc, tạo bài học, dịch phụ đề video | Đoạn lời thoại hoặc văn bản liên quan (tóm tắt cuộc họp gửi toàn bộ lời gốc), thuật ngữ, tên người học (khi tạo lời chào) | Dùng Apple Intelligence, Ollama hoặc LM Studio; không thêm key |
| Máy chủ Apple (nhận dạng giọng nói) | Ngôn ngữ không hỗ trợ nhận dạng trên máy | Âm thanh lời nói | Dùng ngôn ngữ có nhận dạng trên máy hoặc SpeechAnalyzer |
| Microsoft (giọng Edge) | Chọn **Giọng AI trực tuyến · Edge** | Văn bản cần đọc | Dùng giọng Offline |
| Free Dictionary API | Tra từ, lấy phiên âm từ tiếng Anh | Từ cần tra | — |
| GitHub | Kiểm tra và tải cập nhật; **Cập nhật danh mục** mô hình | Yêu cầu tải, kèm số phiên bản app | Tắt **Tự động kiểm tra cập nhật** |
| Hugging Face | Tải Supertonic, VieNeu, LaMa, bộ trích xuất giọng | Yêu cầu tải | Không cài mô hình |
| GitHub, PyPI, Hugging Face | Bấm **Tải & Cài** Qwen3-TTS | Yêu cầu tải Python, thư viện và mô hình | Không cài Qwen3-TTS |
| Homebrew | **Cài FFmpeg qua Homebrew** | Yêu cầu tải gói | Lưu WAV thay cho MP3 |
| NHK World | Sơ đồ nét Kana | Yêu cầu tải ảnh | — |
| Wikisource, Project Gutenberg | Kho truyện | Từ khoá tìm, yêu cầu tải | — |
| Wikimedia Commons, OpenGameArt | Tải nhạc CC0 trong Kho nhạc | Yêu cầu tải | Nhập nhạc từ máy |
| Trang nguồn phát âm (Cambridge, British Council, NHK, zim.vn, King Sejong…) | Nghe phát âm khi chưa có bản ghi offline | Mở trang web | — |
| iCloud Drive | Sao lưu | Bản sao đã mã hoá | Tắt sao lưu |

Những phần chạy hoàn toàn trên máy: Translate (khi đã có gói), Apple Vision (OCR, phân tích ảnh, tách phông), Apple Intelligence, giọng Offline, chỉnh ảnh và xoá vật thể, quay và xuất video, dựng Reel, các công cụ Tiện ích Mac. Nút **Đăng lên** ở Reel chỉ mở trang tải lên; app không tự tải video lên mạng xã hội.

---

<a id="bang-yeu-cau"></a>
## 8. Bảng tổng hợp yêu cầu

"Tuỳ chọn" nghĩa là tính năng vẫn dùng được khi thiếu, nhưng có thêm khả năng khi có.

| Tính năng | Internet | API key | Tải mô hình | Quyền hệ thống | macOS / Apple Intelligence |
|---|---|---|---|---|---|
| Phụ đề cuộc họp (tiếng gốc) | Không, trừ ngôn ngữ phải nhận dạng trên máy chủ Apple | Không | Không (SpeechAnalyzer do macOS tải) | Ghi màn hình & Âm thanh hệ thống hoặc Microphone; Nhận diện giọng nói | macOS 14; SpeechAnalyzer cần macOS 26 |
| Dịch cuộc họp bằng Translate | Không | Không | Gói ngôn ngữ của macOS | Như trên | macOS 15 |
| Dịch cuộc họp bằng Google Dịch | Có | Không | Không | Như trên | macOS 14 |
| Dịch cuộc họp bằng Cloud AI | Có | Có | Không | Như trên | macOS 14 |
| Trợ giúp cuộc họp: Gợi ý trả lời, Soạn nhanh | Có | Có (mặc định Gemini) | Không | — | — |
| Tóm tắt khi dừng họp, tóm tắt trực tiếp, biên bản, hỏi đáp | Có nếu dùng AI trực tuyến | Có, hoặc Apple Intelligence | Không | Nhắc nhở (khi thêm việc) | Apple Intelligence: macOS 26 |
| Dịch nhanh | Tuỳ bộ máy dịch | Tuỳ chọn | Gói Translate (tuỳ chọn) | — | Translate: macOS 15 |
| ⌥D, ⌥E, ⌥F | Tuỳ bộ máy dịch | Tuỳ chọn (⌥F cần key để sửa thật) | Không | Trợ năng | — |
| Chụp & Dịch (OCR) | Chỉ khi dịch bằng Google hoặc AI trực tuyến | Tuỳ chọn | Không | Ghi màn hình | Translate: macOS 15 |
| Đọc văn bản | Chỉ với giọng Edge, kho truyện, chuẩn hoá bằng AI trực tuyến | Tuỳ chọn | Supertonic / VieNeu / Qwen3-TTS (tuỳ chọn) | — | — |
| Sổ tay, Hỏi Sổ tay | Hỏi Sổ tay: có nếu dùng AI trực tuyến | Hỏi Sổ tay: có, hoặc Apple Intelligence | Không | — | — |
| Siêu từ điển | Có (nghĩa mở rộng, nghĩa dịch) | Không | Không | — | — |
| Học ngôn ngữ | Sơ đồ nét Kana, trang nguồn phát âm, tạo bài bằng AI | Tuỳ chọn | Không | Microphone khi luyện nói | — |
| Trò chuyện AI | Có nếu dùng AI trực tuyến | Có, hoặc Apple Intelligence | Không | Microphone, Nhận diện giọng nói | Apple Intelligence: macOS 26; Dịch Việt: macOS 15 |
| Chip Chip, phụ đề nổi, ghi chú cạnh màn hình | Không | Không | Không | — | — |
| Finder nổi, thanh Finder | Không | Không | Không | Tự động hoá (Finder) | — |
| Thư viện Ảnh, chụp màn hình | Không | Không | Không | Ghi màn hình | — |
| Chỉnh ảnh, xoá phông | Không | Không | Không | — | Chấm điểm thẩm mỹ: macOS 15 |
| Xoá vật thể chất lượng cao | Lần tải LaMa | Không | LaMa (~200 MB) | — | — |
| Chỉnh thông minh có Apple Intelligence | Không | Không | Không | — | macOS 27 + Apple Intelligence |
| Quay màn hình | Không | Không | Không | Ghi màn hình; Microphone nếu thuyết minh | — |
| Biên tập video | Kho nhạc (lần tải đầu); dịch phụ đề bằng AI trực tuyến | Tuỳ chọn | Không | Nhận diện giọng nói (phụ đề) | Engine phụ đề mới: macOS 26 |
| Tạo Reel | Kho nhạc (lần tải đầu); mở trang đăng | Không | Không | Nhận diện giọng nói (tuỳ chọn) | Apple Intelligence (tuỳ chọn): macOS 26 / 27 |
| Tiện ích Mac (file, ổ đĩa, ảnh, PDF, media) | Không (trừ cài FFmpeg) | Không | FFmpeg cho MP3 (tuỳ chọn) | Tự động hoá (Finder) khi lấy file từ Finder | — |
| Chia cửa sổ | Không | Không | Không | Trợ năng | — |
| Chế độ tối | Không | Không | Không | Tự động hoá (System Events) | — |
| Giọng Qwen3-TTS | Chỉ lần cài | Không | Qwen3-TTS (khoảng 2 GB), Python và thư viện | — | Chip Apple Silicon |
| Giọng của tôi | Lần tải bộ trích xuất | Không | VieNeu | Microphone, Nhận diện giọng nói | Cần nhận dạng tiếng Việt trên máy |
| Sao lưu iCloud | Có (iCloud) | Không | Không | — | iCloud Drive bật |
| Cập nhật app | Có | Không | Không | — | — |

---

<a id="phim-tat"></a>
## 9. Phím tắt

Chỉ liệt kê phím đã có trong app. Phím tắt chưa đổi được.

**Toàn cục (dùng ở mọi ứng dụng, cần quyền Trợ năng cho ⌥D, ⌥T, ⌥E, ⌥F):**

| Phím | Tác dụng |
|---|---|
| ⌥D | Dịch chữ đang bôi đen |
| ⌥T | Dịch chữ đang bôi đen (giống ⌥D) |
| ⌥E | Dịch chữ tiếng Việt đang bôi đen sang tiếng Anh |
| ⌥F | Sửa ngữ pháp câu tiếng Anh đang bôi đen |
| ⌥S | Chụp vùng màn hình và dịch chữ |

**Trong menu của app (chỉ khi cửa sổ chính đang mở và app ở phía trước):**

| Phím | Tác dụng |
|---|---|
| ⇧⌘U | Mở trợ lý trong phụ đề |
| ⇧⌘J | Mở bảng trợ giúp cuộc họp |
| ⇧⌘P | Bảng truy cập nhanh trên menu bar |
| ⇧⌘N | Tất cả ghi chú |
| ⇧⌘M | Mở bảng Tiện ích Mac |
| ⇧⌘R | Mở Video Studio |
| ⇧⌘D | Bật/tắt khay thả file nổi |
| ⇧⌘K | Bật/tắt chống ngủ máy |
| ⌥⌘N | Tạo file mới tại thư mục Finder hiện tại |
| ⌥⌘C | Sao chép đường dẫn mục đang chọn trong Finder |
| ⌥⌘T | Mở Terminal tại thư mục Finder hiện tại |
| ⌃⌥← / ⌃⌥→ / ⌃⌥↩ | Chia cửa sổ đang dùng: nửa trái / nửa phải / toàn màn hình |
| ⌃⌘F | Thu phóng cửa sổ chính vừa màn hình |

**Trong từng màn hình:**

| Nơi | Phím |
|---|---|
| Dịch nhanh | ⌘↩ dịch ngay |
| Soạn nhanh (Trợ giúp cuộc họp), Hỏi Sổ tay, Hỏi đáp cuộc họp | ⌘↩ gửi |
| Trò chuyện AI | ⌘↩ đồng ý khi AI xin sửa dữ liệu |
| Bộ chọn vùng màn hình | Tab đổi Vùng / Cửa sổ / Màn hình; ↩ xác nhận; Esc hoặc bấm phải huỷ; phím mũi tên dịch vùng (Shift: 10 điểm ảnh) |
| Kết quả OCR | Esc đóng |
| Thư viện Ảnh | ⌘A chọn hết; ⌘Z hoàn tác chuyển vào Thùng rác |
| Trình chỉnh ảnh | ⌘Z / ⇧⌘Z; ⌘C / ⌘V; ⌘D; ⌘A; ⌘] / ⌘[; ⌫ xoá; ↩ sửa chữ hoặc xoá vùng chọn ở tab Xoá; ⌘S lưu ra; ⌘E lưu nhanh; ⌘0 / ⌘1 / ⌘+ / ⌘− thu phóng; Esc lưu và quay lại |
| Biên tập video | Phím Cách; J / K / L; ← / → (Shift: 1 giây); I / O; C; R; ⌘Z / ⇧⌘Z; ⌘S; ⌘E; ⌥⌘I |
| Tạo Reel | Phím Cách hoặc K; J / L; ← / →; ⌥← / ⌥→; S hoặc ⌘B; M; ⌫; ⌘Z / ⇧⌘Z; ⇧⌘P xem thử; ⌘E xuất; ⌘V dán sticker |
| Flashcard, ôn tập | Bấm thẻ hoặc phím Cách để lật; Esc đóng |
| Ghi chú cạnh màn hình | Esc đóng ghi chú |

---

<a id="chua-co"></a>
## 10. Chưa có trong bản này

Các phần dưới đây có dấu vết trong mã nguồn nhưng người dùng chưa dùng được. Đừng dựa vào chúng.

- **Chấm điểm phát âm**: mới có khung cho bộ chấm, chưa có bộ chấm thật.
- **YouTube Music** trong app: có mã trình phát web nhưng chưa có lối vào.
- **Mini tool** Sổ tay, Ôn nhanh, Tiện ích Mac, Video Studio, Tùy chọn nhanh cạnh Chip Chip: chưa có lối mở. Chỉ có Dịch nhanh, Đọc văn bản, Trò chuyện.
- **Chỉnh ảnh bằng Private Cloud Compute** của Apple: chưa bật.
- **Đổi nhà cung cấp cho trợ lý cuộc họp** (Gợi ý trả lời, Soạn nhanh): chưa có nút; app dùng Google Gemini.
- **Tải bản ghi phát âm offline** (tiếng Anh, Nhật, Trung): app đọc được nếu đã có bản ghi hợp lệ trong thư mục dữ liệu, nhưng không phát hành kèm và chưa có nút tải.
- **Đổi phím tắt**: chưa có.
- **Bản Mac Intel**: chưa có bản phát hành đã kiểm chứng.

---

<a id="windows"></a>
## 11. Windows

Trạng thái đã xác minh từ mã nguồn và ghi chú phát hành:

- Có mã nguồn bản Windows riêng, viết bằng .NET 9 (WPF), và quy trình build tự động trên Windows.
- Ghi chú phát hành v1.4.0 và v1.4.2 có bộ cài Windows (TransTools-Setup.exe và bản portable).
- Từ v1.4.3, bản phát hành chỉ có macOS; ghi chú v1.4.6 nói Windows không được build lại.
- Tài liệu nội bộ về bản Windows ghi đây là bản phát triển, chưa ngang bản macOS: không có Translate của Apple (chỉ có Google Dịch và Cloud AI), phím tắt chữ bôi đen, chọn vùng OCR và hoạt cảnh mascot còn cần kiểm thử trên máy Windows thật.

Tài liệu này không mô tả bản Windows như một bản đầy đủ tính năng.
