# Contract: Bản ghi phiên và file khôi phục

Áp dụng cho `meeting_sessions.json` (Sổ tay) và `meeting-in-progress.json` / `.backup` /
`.journal` (khôi phục). Quy tắc chung: **chỉ thêm trường tùy chọn**; không đổi tên, không xóa
trường cũ; bản ghi cũ đọc được không lỗi và không bị gán metadata đoán mò.

## CaptionRecord — trường thêm

```json
{
  "id": "UUID",
  "start": 12.4,
  "end": 15.9,
  "original": "Can we move the sprint review to Friday?",
  "vietnamese": "Chúng ta dời sprint review sang thứ Sáu được không?",
  "sourceLanguage": "en",
  "targetLanguage": "vi",
  "translationProvider": "apple",

  "streamRole": "partner",
  "echoSuspected": false,
  "latency": {
    "speechStartAt": 12.4,
    "firstPartialShownAt": 12.9,
    "speechEndAt": 15.9,
    "finalizedAt": 16.1,
    "translationShownAt": 16.6
  }
}
```

| Trường | Bắt buộc | Khi thiếu |
|---|---|---|
| `streamRole` | Không | Hiển thị như phiên một luồng cũ, không nhãn |
| `echoSuspected` | Không | Coi là `false` |
| `latency` | Không | Không tính vào thống kê độ trễ |

`vietnamese` giữ tên cũ nhưng chứa bản dịch theo `targetLanguage` (tiếng Anh với `me`). Xuất
Word/TXT/SRT dùng `streamRole` để thêm nhãn "Đối tác:"/"Tôi:" khi có.

## MeetingSession — trường thêm

| Trường | Kiểu | Khi thiếu |
|---|---|---|
| `streams` | mảng `{ role, audioSource, sourceLanguage, targetLanguage, provider }` | Phiên một luồng; dùng `audioSource` cũ |

`audioSource` cũ vẫn được ghi (nguồn của luồng `partner`, hoặc `"microphone"` khi chỉ có luồng
`me`) để bản cũ của app và bản Windows đọc được.

## Journal khôi phục

Sự kiện journal mang nguyên `CaptionRecord` mới; bản khôi phục giữ `streamRole` và
`echoSuspected`. Quy tắc khôi phục hiện có không đổi (bỏ sự kiện ghi dở ở cuối, không ghi đè
revision mới hơn, không ghi đè phiên khác).

## Kiểm thử bắt buộc

- Giải mã bản ghi cũ (không có trường mới) → thành công, trường mới nil/false.
- Mã hóa rồi giải mã bản ghi mới → bằng nhau.
- Khôi phục phiên hai luồng sau thoát bất thường → đủ câu, đúng `streamRole`.
