# Bộ quy chuẩn giao diện Trans Tools

Áp dụng cho màn hình Cuộc họp và phụ đề nổi (spec 001, FR-017a); các màn hình khác áp dụng dần ở
các spec sau. Token nằm trong `Sources/SharedCore/Theme.swift`. Không dùng giá trị cứng ngoài các
token dưới đây (SC-009); nếu cần giá trị mới, thêm token trước rồi mới dùng.

## 1. Kiểu chữ — `TransToolsTypography`

Dựa trên text style của hệ thống nên tự co giãn theo cỡ chữ người dùng chọn trong macOS.

| Token | Text style | Dùng cho |
|---|---|---|
| `caption` | `.caption` | Chip trạng thái, mốc thời gian, nhãn luồng gọn |
| `footnote` | `.footnote` | Dòng phụ, gợi ý, dòng kiểm tra sẵn sàng |
| `body` | `.body` | Nội dung câu trong danh sách, văn bản thường |
| `headline` | `.headline` | Tiêu đề thẻ, tên nguồn của luồng |
| `title` | `.title3` đậm | Tiêu đề màn hình |

Phụ đề nổi có 5 mức cỡ chữ cố định: 15 / 18 / 21 / 24 / 28 pt (`subtitleSize(step:)`, mặc định
18 pt). Dòng phụ (ngữ cảnh, lời gốc dưới bản dịch) nhỏ hơn 3–4 pt so với dòng chính.

## 2. Màu

### Bề mặt
Nền cửa sổ `TransToolsTheme.background`, thẻ `cardSurface`, thẻ nổi `elevatedSurface`; mỗi màu có
giá trị sáng và tối. Phụ đề nổi luôn là bảng giấy trắng với chữ `subtitleInk` (20, 24, 28).

### Màu trạng thái — `TransToolsStatusColor`

| Token | Ý nghĩa | Sáng | Tối |
|---|---|---|---|
| `listening` | Đang nghe | 18, 112, 52 | 110, 214, 140 |
| `paused` | Tắt / chuẩn bị / tạm dừng; thông tin trung tính | 88, 96, 104 | 170, 178, 186 |
| `onDevice` | Xử lý trên máy | 20, 108, 96 | 106, 212, 188 |
| `online` | Gửi qua mạng | 28, 92, 170 | 128, 180, 240 |
| `warning` | Có lỗi nhưng vẫn chạy, trễ cao, gợi ý | 140, 84, 0 | 246, 194, 78 |
| `error` | Bị chặn, cần người dùng xử lý | 180, 30, 36 | 255, 138, 128 |
| `streamPartner` | Luồng Đối tác | 0, 108, 116 | 96, 206, 214 |
| `streamMe` | Luồng Tôi | 70, 76, 170 | 176, 182, 255 |

Chip và nhãn dùng chữ màu token trên nền chính màu đó với độ mờ 14% (`tintOpacity`).
**Không bao giờ chỉ dùng màu** để truyền thông tin: luôn có chữ ("Đối tác", "Đang nghe",
"Trực tuyến") hoặc biểu tượng đi kèm.

### Tương phản
Mọi cặp chữ/nền đạt tối thiểu 4.5:1 ở giao diện sáng và tối; `ContrastChecker` kiểm trong
`Tests/LocalTTSTests/DesignSystemTests.swift`. Chữ phụ trên phụ đề dùng mực 65%
(`subtitleSecondaryInkOpacity`), không thấp hơn: 55% chỉ đạt 3.97:1. Khi nền phụ đề dưới 100%,
chữ có viền cùng màu nền (`SubtitleTextHalo`), vì nền mờ 40% không thể bảo đảm 4.5:1 trên mọi
màn hình phía sau.

## 3. Vỏ thanh menu, panel và kính mờ

Trans Tools là app thanh menu: không có cửa sổ chính, không có biểu tượng Dock thường trực. Hợp
đồng đầy đủ ở `specs/001-realtime-en-vi-translation/contracts/shell-ui.md`.

**Bề mặt**

| Bề mặt | Kích thước | Cách mở |
|---|---|---|
| Bảng Cuộc họp | rộng 420 pt, cao tối đa 70% `visibleFrame` | bấm trái biểu tượng thanh menu, ⌥M, vòng mascot |
| Panel công cụ, cỡ gọn | 440 × 320 (Trò chuyện 440 × 720) | dải công cụ, vòng mascot, menu chuột phải |
| Panel công cụ, mở rộng | tối thiểu 720 × 560, đổi cỡ được, nhớ khung theo công cụ | nút "Mở rộng" ở đầu panel |
| Bảng lệnh | 580 × 420, giữa phía trên màn hình | ⌘K, menu chuột phải |
| Cửa sổ Cài đặt | tối thiểu 820 × 560 | ⌘,, dải công cụ, menu chuột phải, vòng mascot |

- Chỉ một panel công cụ; mở công cụ khác thì thay nội dung. Mở từ thanh menu thì đặt cạnh bảng
  Cuộc họp, mở từ mascot thì đặt cạnh mascot, luôn trong `visibleFrame`.
- Bảng Cuộc họp từ trên xuống: đầu bảng (chấm trạng thái, tiêu đề, cặp ngôn ngữ · bộ dịch, ghim),
  thanh cảnh báo, hàng luồng với nút Bắt đầu/Dừng, danh sách câu (200 câu gần nhất), thanh dưới
  (mức âm, số câu, Xóa, Xuất, Lưu vào Sổ tay), dải công cụ.
- Dải công cụ: 5 công cụ có nhãn chữ và huy hiệu số, rồi công tắc Phụ đề nổi · mascot · Eco, rồi
  Cài đặt · Thoát. Công tắc hiện rõ trạng thái bật/tắt.
- Cửa sổ Cài đặt là cửa sổ chuẩn: danh sách mục bên trái (`List` kiểu `.sidebar`), nội dung mục
  bên phải, nền cửa sổ chuẩn, không kính mờ.
- Trạng thái trống dùng `ContentUnavailableView`; thao tác với một câu nằm trong menu "…" và menu
  chuột phải.

**Kính Liquid Glass** (`GlassPanelBackground`, `.glassPanelStyle()`), kiểu macOS 27: giữ độ
trong của kính macOS 26, nhưng tương phản và độ dễ đọc cao hơn.

- Lớp kính: `NSGlassEffectView` (kiểu `.regular`) trên macOS 26 trở lên, vật liệu `.popover` trên
  bản cũ hơn. Mép trên có viền sáng mờ dần xuống dưới, cùng một đường viền mảnh `primary` 10%
  (16% ở chế độ tối).
- Lớp phủ `TransToolsSurface.glassTint` ở độ đục 0.74 (sáng) / 0.80 (tối). **Quy tắc tint**: độ đục
  phải đủ để `glassText`, `glassSecondaryText` và `glassTertiaryText` đạt 4.5:1 khi phía sau là
  trắng tuyệt đối (chế độ tối) hoặc đen tuyệt đối (chế độ sáng); chữ chính đạt 7:1
  (`ContrastTests.testGlassTextOverWorstCaseWallpaper`, `testGlassPrimaryTextReachesAAA`).
  Không giảm độ đục mà không chạy lại kiểm tra.
- Trợ năng: "Tăng độ tương phản" nâng lớp phủ lên 0.94 và vẽ viền đậm (`primary` 45%); "Giảm độ
  trong suốt" bỏ lớp kính, lớp phủ đặc 100% (`glassTintOpacity(dark:increasedContrast:reduceTransparency:)`).
- Chữ phụ dùng `.glassSecondary`, chữ mờ dùng `.glassTertiary`; không dùng `.secondary` /
  `.tertiary` của SwiftUI. Trên macOS chúng là màu chữ chính giảm độ đục (đo được 148,150,150 trên
  nền trắng, khoảng 3:1) và bỏ qua màu phụ truyền vào `foregroundStyle(_:_:_:)`.
- Thẻ và ô nhập bên trong panel là lớp sáng hơn kính (trắng 62% ở chế độ sáng, 7% ở chế độ tối)
  với viền `primary` 12–16%, để chữ trên thẻ rõ hơn chữ trên kính.
- Khung: bo 14 pt (16 cho Phụ đề nhanh), bóng hệ thống.
- Mint chỉ cho trạng thái và tối đa một hành động chính mỗi panel; nút khác dùng kiểu chuẩn.
- Áp dụng cho bảng Cuộc họp, panel công cụ, Phụ đề nhanh, chú thích vòng mascot và bảng lệnh.
  Phụ đề nổi giữ nền sáng trơn với viền mảnh và bóng nhẹ; dưới 100% độ đậm, nền mờ dần trên vật
  liệu sáng, viền giữ nguyên và chữ có quầng.
- Không dùng nền lưới giấy, không viền màu dày. Nút biểu tượng ở đầu panel là nút không viền
  (màu phụ, chuyển sang màu chính và có nền nhạt khi rê chuột), kể cả nút Đóng.
- Đầu panel công cụ chỉ một hàng: ô màu và tên công cụ (menu đổi công cụ), Mở rộng, Đóng.
- Cỡ chữ trong panel: tiêu đề 13 đậm vừa, nội dung 13, chữ phụ 11; câu phụ đề trong Phụ đề
  nhanh 15 đậm vừa, lời gốc song ngữ 13.

Khoảng cách: 4 / 8 / 12 / 16 / 24 (`TransToolsSpacing.xs…xl`). Lề nội dung 16, khoảng giữa các
hàng 8–12. Bo góc: 8 / 12 / 16 (`TransToolsRadius`) cho thẻ bên trong panel; 14 cho khung panel.

## 4. Điều khiển

| Cỡ | Chiều cao | Dùng cho |
|---|---|---|
| `compact` | 28 pt | Nút trong thẻ, trong dòng, hành động của một câu |
| `regular` | 32 pt | Thanh công cụ, menu chọn (mặc định) |
| `large` | 36 pt | Hành động chính trong nội dung — mỗi màn hình chỉ một (FR-014) |

Hành động chính của Cuộc họp (Bắt đầu/Dừng) nằm trên thanh công cụ, có nền màu riêng (accent, đỏ
khi đang chạy) vì thanh công cụ bỏ qua `.borderedProminent`.

Trạng thái: mặc định, di chuột (nền đậm hơn), nhấn, focus bàn phím (focus ring hệ thống, luôn
hiển thị khi điều hướng bằng Tab), tắt (độ mờ 45%, không nhận thao tác). Nút chỉ có biểu tượng
phải có `.help` (tooltip) và `accessibilityLabel` tiếng Việt; nếu có phím tắt, ghi trong tooltip.

## 5. Cách viết nhãn tiếng Việt

- Động từ trước: "Bắt đầu", "Cấp quyền", "Cài bộ ngôn ngữ", "Sao chép bản dịch".
- Viết hoa chữ đầu câu, không viết hoa mọi từ; không dùng dấu chấm than.
- Tên luồng cố định: **Đối tác** (âm thanh hệ thống/ứng dụng) và **Tôi** (micro).
- Nơi xử lý: **Trên máy** / **Trực tuyến**; nhận diện qua máy chủ Apple ghi rõ "(Apple)".
- Thông báo lỗi theo mẫu **[Luồng] · điều gì xảy ra** và một nút hành động riêng, ví dụ
  "Tôi · Chưa có quyền micro. Luồng còn lại vẫn chạy." + [Mở Cài đặt hệ thống]
  (`MeetingStreamIssue.formatted(role:)`). Không tự đổi nhà cung cấp; nút đổi chỉ chạy khi
  người dùng bấm.

## 6. Trợ năng

- Mỗi câu đọc theo thứ tự: nhãn luồng, lời gốc, bản dịch, rồi các thao tác.
- Công tắc có `accessibilityValue` ("đang bật"/"đang tắt").
- Toàn bộ màn hình Cuộc họp và phụ đề dùng được bằng Tab/Shift-Tab.

## 7. Phím tắt

Khi một panel của Trans Tools đang focus: ⌘⇧R bắt đầu/dừng · ⌘⇧T ẩn/hiện phụ đề nổi · ⌘⇧M bật/tắt
luồng Tôi · ⌘⇧L ghim/bỏ ghim phụ đề · ⌘K bảng lệnh · ⌘, Cài đặt · Esc đóng panel. Các phím này
**không** đăng ký toàn cục.

Toàn cục: ⌥M mở bảng Cuộc họp (bật/tắt trong Cài đặt) cùng Option + D/T/F/E/S có sẵn. Không dùng
lại ⌘⇧U, ⌘⇧J, ⌃⌘F.
