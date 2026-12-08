# Contract: Vỏ ứng dụng thanh menu, panel công cụ, mascot và Cài đặt

Hợp đồng giao diện cho FR-017, FR-017b, FR-022, FR-022a–d (Clarifications 2026-12-07, lần 2).
Token lấy từ `docs/design/ui-guidelines.md`; quyết định kỹ thuật ở research R12–R18. Bảng Cuộc
họp và phụ đề nổi ở [meeting-ui.md](meeting-ui.md).

## 1. Cửa sổ và biểu tượng

| Thành phần | Hợp đồng |
|---|---|
| Cửa sổ chính | Không có (FR-022a). Không đường nào trong app mở cửa sổ dashboard. |
| Dock | Không có biểu tượng thường trực; chỉ hiện khi cửa sổ Cài đặt đang mở. |
| Biểu tượng thanh menu | Bấm trái: mở/đóng bảng Cuộc họp. Bấm phải: menu (§5). Có chấm trạng thái khi cuộc họp chạy. |
| Cửa sổ Cài đặt | Cửa sổ duy nhất; mở bằng ⌘, khi một panel đang focus, từ dải công cụ, menu chuột phải, vòng mascot. Bên trái là danh sách mục, bên phải là nội dung mục. Gồm cả Giới thiệu và Cập nhật. |

## 2. Dải công cụ và đầu bảng thanh menu

Hàng cuối bảng Cuộc họp, thứ tự cố định, chia đều chiều rộng bảng:

Dịch nhanh · Sổ tay · Học · Trò chuyện · Đọc

- Mỗi công cụ là ô màu của sidebar trước đây (`FeatureIcon`, màu `FeatureColor.forTab`) kèm nhãn
  chữ đầy đủ, không cắt chữ. Sổ tay và Học có huy hiệu số (phiên, thẻ đến hạn).
- 5 công cụ mở panel công cụ (§3) cạnh bảng.

Đầu bảng, bên phải tiêu đề: Phụ đề nổi · Chip Chip · Eco | Ghim · Cài đặt · Thoát.

- Phụ đề nổi, Chip Chip, Eco và Ghim là công tắc có trạng thái hiển thị (nền nhấn khi bật) và
  giá trị trợ năng "Đang bật/Đang tắt".
- Mỗi nút có tooltip kèm phím tắt nếu có.
- (Bản đầu đặt các công tắc, Cài đặt và Thoát ở dải dưới; dời lên đầu bảng để 5 công cụ đủ chỗ
  cho nhãn.)

## 3. Panel công cụ

| Thuộc tính | Hợp đồng |
|---|---|
| Số panel | Một panel dùng chung; mở công cụ khác thì thay nội dung. |
| Cỡ gọn | 440 × 320 (Trò chuyện 440 × 720): view mini hiện có. |
| Cỡ mở rộng | Nút "Mở rộng" ở đầu panel: view đầy đủ của công cụ, đổi cỡ được, tối thiểu 720 × 560; nhớ khung theo từng công cụ. Nút "Thu gọn" quay lại. |
| Đầu panel | Biểu tượng + tên công cụ, Mở rộng/Thu gọn, Đóng. Kéo đầu panel để di chuyển. |
| Vị trí | Mở từ thanh menu: cạnh bảng thanh menu (dưới biểu tượng nếu bảng đã đóng). Mở từ mascot: cạnh mascot, không đè mascot. Luôn trong `visibleFrame`. |
| Đóng | Esc, nút Đóng, hoặc mở lại cùng công cụ. Đóng thì giải phóng view đang host. |
| Tính năng | Mọi tính năng của tab cũ tương ứng có trong cỡ mở rộng (FR-022c). |

## 4. Vòng công cụ của mascot

- Mục: Bảng cuộc họp, Phụ đề nổi, OCR, Dịch clipboard, 5 công cụ, Cài đặt, Tắt. Không còn mục
  mở cửa sổ chính.
- Khi cuộc họp chạy: mục Bảng cuộc họp và mascot có chấm màu "đang nghe".
- Mọi mục trên vòng đều có trong bảng thanh menu hoặc menu chuột phải (FR-022d). Ẩn mascot
  không ẩn tính năng nào.
- Mascot bật mặc định; ẩn/hiện từ dải công cụ và menu chuột phải; lựa chọn được lưu.

## 5. Menu chuột phải và phím tắt (FR-022)

Menu chuột phải của biểu tượng thanh menu:

| Mục | Phím (khi panel Trans Tools đang focus) |
|---|---|
| Bắt đầu / Dừng cuộc họp | ⌘⇧R |
| Ẩn / hiện phụ đề nổi | ⌘⇧T |
| Bật / tắt luồng micro ("Tôi") | ⌘⇧M |
| Ghim / bỏ ghim phụ đề | ⌘⇧L |
| Bảng lệnh | ⌘K |
| Hiện / ẩn Chip Chip | — |
| Cài đặt… | ⌘, |
| Thoát Trans Tools | ⌘Q |

Phím toàn cục: chỉ ⌥M "Mở bảng Cuộc họp" (bật/tắt trong Cài đặt) cùng các phím Option đã
có (⌥D, ⌥T, ⌥F, ⌥E, ⌥S). Các phím ⌘⇧ trên **không** đăng ký toàn cục.

## 6. Phong cách kính mờ (FR-017b)

| Thành phần | Hợp đồng |
|---|---|
| Nền | Vật liệu hệ thống `.popover`, làm mờ phía sau cửa sổ, theo sáng/tối; về nền đặc khi bật "Giảm độ trong suốt". |
| Lớp phủ | `TransToolsSurface.glassTint` trên vật liệu; độ đục đủ để chữ phụ đạt 4.5:1 khi phía sau là trắng tuyệt đối hoặc đen tuyệt đối. |
| Khung | Góc 14 pt, viền mảnh màu `separator`, bóng hệ thống. |
| Màu nhấn | Mint chỉ cho trạng thái và tối đa một hành động chính mỗi panel. Nút khác dùng kiểu chuẩn hệ thống. |
| Áp dụng cho | Bảng thanh menu, panel công cụ, vòng mascot, bảng lệnh. Phụ đề nổi theo [meeting-ui.md](meeting-ui.md) §3. Cửa sổ Cài đặt dùng nền cửa sổ chuẩn. |

## 7. Trợ năng

- Bảng thanh menu, panel công cụ và vòng mascot điều hướng được bằng Tab/Shift-Tab và phím mũi
  tên; Esc đóng panel đang focus.
- VoiceOver đọc tên panel khi mở ("Bảng Cuộc họp", "Sổ tay, panel công cụ").
- Mọi nút chỉ có biểu tượng phải có `accessibilityLabel` tiếng Việt.
