# Bộ audio kiểm thử dịch realtime Anh – Việt

Dùng cho spec `specs/001-realtime-en-vi-translation` (SC-001 → SC-004, SC-010). Bộ audio
**không** nằm trong repo và không chứa ghi âm cá nhân hay cuộc họp thật.

## Vị trí

Thư mục ngoài repo, mặc định `~/TransToolsTestAudio/realtime-en-vi/`. Mỗi người kiểm thử tự
giữ bản sao; chỉ ghi tên file và số đo vào `docs/validation/`.

## Thành phần tối thiểu

| Nhóm | Ngôn ngữ | Giọng | Thời lượng | Đặc điểm |
|---|---|---|---|---|
| `en-clean-*` | Anh | Mỹ, Anh, Ấn (≥ 1 file mỗi giọng) | 2–5 phút | Nói rõ, có khoảng nghỉ 1–3 s |
| `en-fast-*` | Anh | bất kỳ | 2 phút | Nói nhanh, không ngắt (kiểm FR-004) |
| `en-noise-*` | Anh | bất kỳ | 2 phút | Tạp âm văn phòng/nhạc nền, có đoạn im lặng > 30 s |
| `vi-clean-*` | Việt | Bắc, Nam | 2–5 phút | Tiếng Việt có dấu, câu hội thoại công việc |
| `mixed-*` | Anh + Việt | hai người | 3 phút | Hai file phát đồng thời: EN qua âm thanh hệ thống, VI qua micro (SC-010) |
| `terms-*` | Anh | bất kỳ | 1 phút | Chứa 10 thuật ngữ/tên riêng của US4 (SC-008) |

Giọng tổng hợp (`say`) chỉ dùng để kiểm luồng xử lý, không dùng để kết luận độ chính xác
(xem `docs/meeting-reliability-2026-10-07.md`).

## Transcript tham chiếu

Mỗi file audio có một file `.txt` cùng tên: UTF-8, mỗi câu một dòng, đúng chính tả (tiếng Việt
có dấu), không ghi chú thời gian. Với `mixed-*`, có hai file `.en.txt` và `.vi.txt`.

## Cách dùng

1. Bật "Bật nhật ký kiểm thử nhận dạng" trong menu ứng dụng.
2. Phát file qua đúng nguồn (âm thanh hệ thống hoặc micro), mỗi lần một phiên.
3. Chạy `scripts/evaluate-meeting-stream.py` với đúng ID phiên (xem `quickstart.md`).
4. Ghi số đo (không ghi lời hội thoại) vào `docs/validation/realtime-en-vi-*.md`.
