# UI Contract: Entry points and popover

All user-facing strings are Vietnamese. Existing Option + F behaviour is unchanged (FR-025).

## Entry points

| Where | Label | Action |
|-------|-------|--------|
| Global shortcut | Option + G | Check the selected text in the frontmost app. Toggle: `GlobalHotkeyKind.writing`. |
| Cài đặt → Phím tắt toàn cục | "Option + G — Kiểm tra bài viết: gạch chân lỗi và gợi ý từng chỗ sửa" | On/off row, same style as the others. |
| Command palette | "Kiểm tra bài viết (Option + G)" | Keywords: grammar, grammarly, kiem tra, chinh ta, ngu phap. |
| Mascot menu, next to "Sửa ngữ pháp · Option + F" | "Kiểm tra bài viết · Option + G" | Same action. |
| Cài đặt → new group "Trợ lý viết" | Ghi lại lỗi để ôn tập · Dùng kết nối AI để kiểm tra sâu hơn · Từ điển riêng (list, remove) · Ứng dụng không kiểm tra (list, add, remove) · Thống kê lỗi viết · Xóa lịch sử lỗi… | FR-019–FR-023. |

## Popover layout (top to bottom)

1. Header: mode chip ("Trên máy" or "Trực tuyến · <connection>"), tone label when known,
   count ("3 gợi ý"), close button.
2. Notice line when needed (AI error with "Mở Kết nối AI", protected field, chunk progress
   with "Dừng", fallback paste).
3. Preview of the text, shown only when underlines cannot be drawn on the original
   (FR-009 fallback), with the same underlines.
4. Cards, one per pending suggestion: kind colour dot, ~~original~~ → **replacement**,
   explanation, source label, buttons "Nhận" and "Bỏ qua" and a ⋯ menu with "Bỏ qua mãi".
5. Footer: "Nhận tất cả", tone menu "Viết lại…" (Trang trọng, Thân thiện, Ngắn gọn, Rõ ràng
   hơn), primary "Thay vào văn bản".
6. Rewrite view replaces the cards when a tone is picked: original and rewrite with the
   diff highlighted, buttons "Dùng bản này" and "Quay lại".

Width 360 pt; height fits content up to 420 pt, then the card list scrolls. Arrow on the
edge facing the selection.

## Underline colours

| Kind | Colour |
|------|--------|
| spelling, grammar, punctuation | red |
| wordChoice | blue |
| clarity | purple |

Focused card's word: filled highlight in the same colour at 25 % opacity.

## Keyboard (FR-012)

↑/↓ move between cards · Return accepts · Delete ignores · ⌘Return "Thay vào văn bản" ·
⌘A "Nhận tất cả" · Esc closes.

## Messages

| Situation | Text |
|-----------|------|
| No selection | "Hãy bôi đen đoạn tiếng Anh rồi bấm Option + G để kiểm tra." |
| No Accessibility permission | Existing "Cần quyền Trợ năng" bubble and request. |
| Secure field | "Đây là ô mật khẩu, Trans Tools không đọc nội dung." |
| Excluded app | "Trợ lý viết đã tắt cho <app>. Bật lại trong Cài đặt → Trợ lý viết." |
| No mistakes | "Không thấy lỗi" (closes after 2 s). |
| AI not ready | "<lock reason>" + "Mở Kết nối AI"; on-device results still shown. |
| Text changed before paste | "Văn bản đã thay đổi, bản sửa đã được chép vào bộ nhớ tạm." |
| Paste not possible | "Không dán được vào đây, bản sửa đã được chép vào bộ nhớ tạm." |
