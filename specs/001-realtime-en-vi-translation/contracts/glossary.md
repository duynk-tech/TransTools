# Contract: Danh sách thuật ngữ

## Định dạng lưu

Khóa `UserDefaults` mới `TransTools_MeetingGlossaryEntries`, giá trị JSON:

```json
[
  { "id": "UUID", "sourceTerm": "sprint review", "rendering": { "keep": {} },
    "appliesTo": "both", "enabled": true },
  { "id": "UUID", "sourceTerm": "Techcraft", "rendering": { "keep": {} },
    "appliesTo": "both", "enabled": true },
  { "id": "UUID", "sourceTerm": "hợp đồng khung", "rendering": { "translate": "framework agreement" },
    "appliesTo": "me", "enabled": true }
]
```

## Chuyển đổi từ định dạng cũ

Khóa cũ `TransTools_MeetingGlossary`: chuỗi, mỗi dòng `term = translation` hoặc `term`.

- Chạy một lần khi khóa mới chưa có: dòng `a = b` → `translate(b)`; dòng `a` → `keep`;
  `appliesTo = both`; bỏ dòng trống; giữ thứ tự.
- **Không xóa** khóa cũ. Sau chuyển đổi, khi danh sách thay đổi, khóa cũ được ghi lại dạng văn
  bản tương đương để prompt AI hiện có (`AITranslator.glossaryRules`) và bản cũ của app vẫn dùng
  được.
- Kết quả chuyển đổi được test bằng các chuỗi mẫu, gồm dòng có nhiều dấu `=`, khoảng trắng thừa,
  và ký tự tiếng Việt có dấu.

## Áp dụng

| Bước | Hành vi |
|---|---|
| Nhận diện | Cụm `sourceTerm` của luồng tương ứng được đưa làm gợi ý từ vựng cho bộ nhận diện (giới hạn 100 cụm) |
| Hiển thị lời gốc | Cụm khớp gần đúng (không phân biệt hoa/thường, bỏ dấu câu) được hiển thị đúng cách viết `sourceTerm` |
| Dịch bằng Apple | Thay cụm khớp bằng token giữ chỗ trước khi dịch; sau khi dịch thay token bằng `sourceTerm` (`keep`) hoặc chuỗi `translate` |
| Dịch bằng AI | Đưa vào prompt như hiện có |

Nếu token giữ chỗ không còn trong bản dịch trả về, dùng bản dịch không có bảo vệ (bản dịch thường)
và ghi sự kiện vào trace; không chặn hiển thị.

## Giao diện quản lý

Trong Cài đặt → Cuộc họp: bảng thuật ngữ với cột Cụm từ, Cách hiển thị (Giữ nguyên / Dịch
thành…), Áp dụng cho (Cả hai / Đối tác / Tôi), Bật. Thêm, sửa tại chỗ, xóa (có hoàn tác), nhập từ
văn bản (dán nhiều dòng theo định dạng cũ).
