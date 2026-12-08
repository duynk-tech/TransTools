# Contract: Giao diện Cuộc họp và phụ đề nổi

Hợp đồng giao diện người dùng cho US1–US3. Cập nhật 2026-12-07 (lần 2): Cuộc họp nằm trong bảng
mở từ biểu tượng thanh menu, không còn cửa sổ chính; vỏ ứng dụng, panel công cụ và phím tắt ở
[shell-ui.md](shell-ui.md). Token (cỡ chữ, màu, kích thước) lấy từ bộ quy chuẩn
`docs/design/ui-guidelines.md` (FR-017a); không dùng giá trị cứng ngoài bộ quy chuẩn (SC-009).

## 1. Bảng Cuộc họp (thanh menu) — trước khi bắt đầu

Bảng rộng 420 pt, cao theo nội dung tới 70% vùng nhìn thấy của màn hình; nền kính mờ
([shell-ui.md](shell-ui.md) §6). Đầu bảng: trạng thái, cặp ngôn ngữ, nhà cung cấp + nhãn Trên
máy/Trực tuyến, nút ghim bảng (ghim thì không tự đóng khi bấm ra ngoài).

| Vùng | Nội dung | Yêu cầu |
|---|---|---|
| Hành động chính | Nút "Bắt đầu" (control primary 36 pt, `primaryActionFill`; "Dừng" dùng `stopActionFill`) | Duy nhất một hành động chính trong bảng (FR-014) |
| Thẻ luồng "Đối tác" | Nguồn (Âm thanh hệ thống / tên ứng dụng), cặp "Anh → Việt", nhà cung cấp + nhãn Trên máy/Trực tuyến | Bật mặc định; đổi được nguồn và cặp ngay trên thẻ |
| Thẻ luồng "Tôi" | Micro (tên thiết bị), cặp "Việt → Anh", nhà cung cấp + nhãn | Công tắc bật/tắt; khi tắt thẻ thu gọn, không ẩn |
| Kiểm tra sẵn sàng | Mỗi luồng: quyền, bộ ngôn ngữ đã cài, nhận diện on-device | Thiếu gì hiện một dòng + nút hành động ("Cấp quyền", "Cài bộ ngôn ngữ") |
| Gợi ý tai nghe | "Dùng tai nghe để micro không thu tiếng loa" | Chỉ hiện khi cả hai luồng bật và đầu ra là loa |

## 2. Bảng Cuộc họp — đang chạy

Cuộc họp vẫn chạy khi bảng đóng (FR-022b). Bảng chỉ dựng tối đa 200 câu gần nhất; câu cũ hơn
xem trong Sổ tay. Tự cuộn theo câu mới trừ khi người dùng đã cuộn lên.

- Danh sách câu theo thời gian; mỗi câu: nhãn luồng (chữ "Đối tác"/"Tôi" **và** màu luồng —
  FR-009a), lời gốc, bản dịch bên dưới, trạng thái (đang nói / đang dịch / xong).
- Câu `echoSuspected` không hiện trong danh sách trực tiếp; có bộ lọc "Hiện câu bị lọc" trong
  chế độ xem lại.
- Thao tác trên mỗi câu (hiện khi di chuột hoặc focus bàn phím): Sao chép gốc, Sao chép dịch,
  Sao chép cả hai (FR-020). Sao chép đúng một câu, không kèm nhãn.
- Thanh trạng thái: thời lượng, trạng thái từng luồng (MeetingStreamState), độ trễ dịch gần
  nhất của mỗi luồng.
- Chân bảng: Xuất (Word/TXT/SRT), Lưu vào Sổ tay, Xóa bảng ghi; dưới cùng là dải công cụ
  ([shell-ui.md](shell-ui.md) §2).
- Lỗi lưu dữ liệu (kể cả khi thoát app mà Sổ tay chưa lưu được) mở bảng và hiện ở thanh cảnh báo.

## 3. Phụ đề nổi

| Thành phần | Hợp đồng |
|---|---|
| Nội dung | Câu trực tiếp mới nhất + 0–2 câu ngữ cảnh (theo tùy chọn); chế độ Gốc / Dịch / Song ngữ |
| Nhãn luồng | Chấm màu + chữ ngắn "Đối tác"/"Tôi" khi cả hai luồng bật; ẩn khi chỉ một luồng |
| Chỉ báo trạng thái (FR-016) | Một hàng gọn: chấm đang nghe/tạm dừng · tên nhà cung cấp · "Trên máy"/"Trực tuyến" · biểu tượng cảnh báo khi có lỗi hoặc trễ |
| Cảnh báo trễ | Hiện khi `translationDelay` p50 của 10 câu gần nhất > 3 s; tự ẩn khi về dưới 2 s |
| Tùy chỉnh (FR-015) | Cỡ chữ 5 mức, độ mờ nền 40–100%, chế độ, vị trí, số câu ngữ cảnh, ẩn khỏi chia sẻ màn hình, dịch sớm; áp dụng ngay, lưu giữa các phiên |
| Ghim (FR-019) | Ghim giữ nội dung đang xem, vẫn thu/dịch; "Về trực tiếp" trở lại câu mới nhất |
| Vị trí | Luôn nằm trong `visibleFrame` của màn hình đang chứa phụ đề; không che menu bar/Dock |

## 4. Phím tắt (FR-022)

Phím hoạt động khi một panel của Trans Tools đang focus; hiện trong menu chuột phải của biểu
tượng thanh menu và trong tooltip ([shell-ui.md](shell-ui.md) §5).

| Thao tác | Phím |
|---|---|
| Bắt đầu / Dừng cuộc họp | ⌘⇧R |
| Ẩn / hiện phụ đề nổi | ⌘⇧T |
| Bật / tắt luồng micro ("Tôi") | ⌘⇧M |
| Ghim / bỏ ghim phụ đề | ⌘⇧L |

Không trùng phím đang dùng (⌘⇧U, ⌘⇧J, ⌘K, ⌃⌘F, Option + D/S/F/E). Phím tắt toàn cục (khi
app không ở phía trước) chỉ có ⌥M mở bảng thanh menu; các phím ⌘⇧ không đăng ký toàn cục.

## 5. Trợ năng (FR-018, SC-007)

- Mọi nút/công tắc có `accessibilityLabel` tiếng Việt mô tả hành động, và giá trị trạng thái
  (ví dụ "Luồng Tôi, đang tắt").
- Mỗi câu trên phụ đề/danh sách đọc theo thứ tự: nhãn luồng, lời gốc, bản dịch.
- Điều hướng toàn bộ bằng Tab/Shift-Tab; focus ring hiển thị rõ.
- Chữ trên nền (kể cả nền bán trong suốt ở độ mờ tối thiểu 40%) đạt ≥ 4.5:1 ở giao diện sáng và
  tối; kiểm bằng `ContrastChecker` trong test.
- Theo cỡ chữ hệ thống: thang `TransToolsTypography` co giãn theo text style.

## 6. Thông báo lỗi (FR-012)

Mẫu: **[Luồng] + điều gì xảy ra + hành động**. Ví dụ: "Tôi · Chưa có quyền micro. [Mở Cài đặt
hệ thống]"; "Đối tác · Gemini hết hạn mức, lời gốc vẫn tiếp tục. [Chuyển sang Apple trên máy]".
Không tự chuyển nhà cung cấp; nút chuyển chỉ thực hiện khi người dùng bấm (FR-013).
