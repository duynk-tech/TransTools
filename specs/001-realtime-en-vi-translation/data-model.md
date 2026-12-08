# Data Model: Tối ưu dịch realtime Anh – Việt

Phase 1 của [plan.md](plan.md). Thực thể lấy từ phần Key Entities của [spec.md](spec.md).
"Đã có" = kiểu hiện tại trong code; "Mới" = thêm trong feature này. Mọi trường mới trong dữ
liệu lưu trữ là **tùy chọn** để đọc được Sổ tay và file khôi phục cũ.

## MeetingStreamRole (Mới, enum)

| Giá trị | Ý nghĩa | Nguồn âm thanh mặc định | Nhãn hiển thị |
|---|---|---|---|
| `partner` | Đối tác | Âm thanh hệ thống hoặc một ứng dụng | "Đối tác" |
| `me` | Người dùng | Micro | "Tôi" |

Lưu dạng chuỗi (`"partner"`, `"me"`). Bản ghi cũ không có trường này được hiển thị như hiện
tại (không nhãn), không tự gán.

## MeetingStreamConfig (Mới)

| Trường | Kiểu | Ràng buộc |
|---|---|---|
| `role` | MeetingStreamRole | Duy nhất trong một phiên |
| `audioSource` | chuỗi (`"system"`, `"microphone"`, hoặc bundle ID ứng dụng) | `me` chỉ nhận `"microphone"`; `partner` không nhận `"microphone"` |
| `sourceLanguage` | AppLanguage | Mặc định `partner` = en, `me` = vi |
| `targetLanguage` | AppLanguage | Khác `sourceLanguage` |
| `provider` | AIProvider | Mặc định Apple local nếu có; không tự đổi sang trực tuyến (FR-013) |
| `enabled` | Bool | Luồng `partner` bật mặc định; `me` bật theo lựa chọn đã lưu |

Lưu trong `UserDefaults` (một bản cho mỗi role). Thay đổi trong phiên chỉ áp dụng cho câu mới
(FR-008).

## MeetingStreamState (Mới, trạng thái chạy)

```text
off ──start──▶ preparing ──audio+recognizer ready──▶ listening
                  │                                   │   ▲
                  │ thiếu quyền / thiếu bộ ngôn ngữ    │ pause / resume
                  ▼                                   ▼   │
               blocked(reason) ◀──lỗi không phục hồi── paused
listening ──lỗi tạm thời (mạng, hạn mức)──▶ degraded(reason) ──phục hồi──▶ listening
mọi trạng thái ──stop──▶ off
```

- `blocked` và `degraded` mang lý do + hành động gợi ý (FR-012). Một luồng `blocked` không làm
  luồng kia dừng (edge case quyền micro).

## Caption (Đã có — mở rộng)

Kiểu trong bộ nhớ (`App.swift`). Trường mới:

| Trường | Kiểu | Ghi chú |
|---|---|---|
| `streamRole` | MeetingStreamRole? | nil chỉ với dữ liệu cũ |
| `state` | `partial` / `finalized` / `locked` | `locked` = đã chốt và đã hiện bản dịch; chỉ người dùng sửa được (FR-003) |
| `echoSuspected` | Bool | true → ẩn khỏi phụ đề, vẫn giữ trong bản ghi (R2) |
| `latency` | CaptionLatency? | xem dưới |

Trường đã có giữ nguyên: `id`, `start`, `end` (giây tính từ đầu phiên, dùng chung cho cả hai
luồng để sắp thứ tự), `original`, `vietnamese` (bản dịch — tên lịch sử, chứa cả bản dịch tiếng
Anh với luồng `me`), `sourceLanguage`, `targetLanguage`, `translationProvider`,
`translationModel`, `translationSource`, `translationRevision`, `sourceRevision`.

**Quy tắc**:
- `state` chỉ tiến: `partial → finalized → locked`.
- Bản dịch chỉ được nhận nếu `translationSource == original` và cặp ngôn ngữ/nhà cung cấp
  khớp cấu hình lúc gửi (quy tắc hiện có, giữ nguyên).
- Thứ tự hiển thị: theo `start`, hòa thì `partner` trước.

## CaptionLatency (Mới)

| Trường | Kiểu | Ý nghĩa |
|---|---|---|
| `speechStartAt` | giây từ đầu phiên | từ đầu tiên theo timed words |
| `firstPartialShownAt` | giây | lời gốc tạm thời hiện lần đầu (SC-002) |
| `speechEndAt` | giây | từ cuối theo timed words |
| `finalizedAt` | giây | câu được chốt |
| `translationShownAt` | giây? | bản dịch cuối hiện (SC-001); nil nếu chưa dịch |

Giá trị dẫn xuất: `translationDelay = translationShownAt − speechEndAt`. Chỉ lưu khi recognition
trace bật hoặc trong bản ghi phiên dưới dạng tùy chọn; không chứa nội dung lời nói.

## CaptionRecord / MeetingSession (Đã có — mở rộng)

Xem [contracts/session-record.md](contracts/session-record.md). Thêm vào `CaptionRecord`:
`streamRole`, `echoSuspected`, `latency` (đều tùy chọn). Thêm vào `MeetingSession`:
`streams: [MeetingStreamConfig]?` (tùy chọn; nil = phiên một luồng cũ, dùng `audioSource`).

## GlossaryEntry (Mới, thay chuỗi `meetingGlossary`)

| Trường | Kiểu | Ràng buộc |
|---|---|---|
| `id` | UUID | |
| `sourceTerm` | chuỗi | Không rỗng sau khi cắt khoảng trắng; không trùng (không phân biệt hoa/thường) trong cùng `appliesTo` |
| `rendering` | `.keep` hoặc `.translate(String)` | `.translate` cần chuỗi không rỗng |
| `appliesTo` | `partner` / `me` / `both` | Mặc định `both` |
| `enabled` | Bool | Mặc định true |

Chuyển đổi từ chuỗi cũ: mỗi dòng `term = translation` → `.translate`, dòng chỉ có `term` →
`.keep`, `appliesTo = both`. Xem [contracts/glossary.md](contracts/glossary.md).

## SubtitleDisplayPreferences (Đã có một phần — gom lại)

| Trường | Kiểu | Ràng buộc |
|---|---|---|
| `fontStep` | Int | 0…4 (5 mức, FR-015); ánh xạ sang thang `TransToolsTypography` |
| `backgroundOpacity` | Double | 0,4…1,0 (dưới 0,4 không đảm bảo tương phản 4.5:1 — FR-018) |
| `mode` | `original` / `translation` / `bilingual` | đã có `SubtitleDisplayMode` |
| `position` | top / bottom / vị trí đã lưu | đã có |
| `contextSentences` | Int | 0…2 |
| `hideFromScreenSharing` | Bool | mặc định false (FR-021) |
| `earlyTranslation` | Bool | mặc định true (FR-006, đổi 2026-12-07); bật lại một lần cho bản cài cũ |

Lưu `UserDefaults`; khóa cũ được đọc trước để không mất lựa chọn hiện có.

## PanelDestination (Mới, lần 2 — vỏ thanh menu)

Đích mở thay cho chỉ số tab của cửa sổ chính (research R12). Kiểu thuần, không lưu.

| Giá trị | Mở | Chỉ số tab cũ |
|---|---|---|
| `meeting` | Bảng Cuộc họp trên thanh menu | 0 |
| `tool(.notebook)` | Panel công cụ Sổ tay | 1 |
| `tool(.quickTranslate)` | Panel công cụ Dịch nhanh | 2 |
| `tool(.learning)` | Panel công cụ Học ngôn ngữ | 3 |
| `settings(section)` | Cửa sổ Cài đặt, mục `section` (mặc định mục đầu) | 4 |
| `tool(.conversation)` | Panel công cụ Trò chuyện AI | 5 |
| `tool(.reader)` | Panel công cụ Đọc văn bản | 6 |

Ràng buộc: mọi chỉ số tab cũ ánh xạ được (chỉ số lạ → `meeting`); không có giá trị nào mở cửa
sổ chính (FR-022a).

## ToolPanelState (Mới, lần 2)

| Trường | Kiểu | Ràng buộc |
|---|---|---|
| `tool` | `ToolKind` | `quickTranslate`, `notebook`, `learning`, `conversation`, `reader`, `quickSettings` |
| `size` | `compact` / `expanded` | mặc định `compact` (FR-022c) |
| `expandedFrame` | CGRect theo từng `tool` | tối thiểu 720 × 560; kẹp vào `visibleFrame` khi mở |
| `anchor` | `menuBar` / `mascot` | quyết định vị trí mở (contracts/shell-ui.md §3) |

Lưu `UserDefaults`: `size` cuối và `expandedFrame` theo từng công cụ. `anchor` không lưu.

## MenuBarPanelPreferences (Mới, lần 2)

| Trường | Kiểu | Ràng buộc |
|---|---|---|
| `pinned` | Bool | mặc định false; true thì bảng không tự đóng khi bấm ra ngoài |
| `transcriptRowLimit` | Int | cố định 200 câu gần nhất (không phải tùy chọn người dùng) |
| `mascotVisible` | Bool | dùng khóa hiện có của mascot; mặc định true (FR-022d) |
| `openPanelHotkeyEnabled` | Bool | phím toàn cục ⌥M; mặc định true, lưu như các phím Option hiện có |
