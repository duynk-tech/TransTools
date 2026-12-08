# Cuộc họp: lưu khôi phục và phụ đề giữ ngữ cảnh

> Cập nhật 07/12/2026: cuộc họp nay chạy qua luồng xử lý riêng cho từng nguồn và có thêm luồng micro; xem [Cuộc họp hai luồng Anh – Việt](realtime-en-vi-meeting.md).

Đợt đầu của roadmap sản phẩm, tập trung macOS. Chưa hoàn tất toàn bộ roadmap hoặc chứng nhận Windows tương đương.

## Lưu dữ liệu

- Khi cuộc họp chạy, kiểm tra thay đổi mỗi 2 giây. Lần đầu lưu bản gốc và backup; các lần sau chỉ ghi câu thay đổi vào nhật ký, trên actor riêng. Không ghi toàn bộ Sổ tay ở nhịp này, không lưu audio.
- Đóng ứng dụng bình thường chờ hoàn tất/lưu cuộc họp. Nếu chưa lưu được Sổ tay, giữ cửa sổ để người dùng thấy lỗi.
- Mở lại sau khi đóng bất thường: khôi phục tới sự kiện nhật ký hoàn chỉnh gần nhất vào Sổ tay. Khoảng cuối chưa kịp ghi và câu bộ nhận diện chưa trả về không thể phục hồi.
- Nhật ký ghi dở ở cuối được bỏ qua; sự kiện hoàn chỉnh nhưng lỗi báo lỗi và giữ file. Không ghi đè bản khôi phục thuộc phiên khác.
- Khôi phục giữ tiêu đề/ghi chú đã sửa, không ghi đè câu có revision mới hơn. Chỉ dọn file khôi phục sau khi Sổ tay lưu thành công.
- Chặn xóa bảng ghi khi đang thu. Dừng để lưu cuộc họp trước; không xóa dữ liệu Sổ tay.

Các file trong Application Support/TransTools: `meeting-in-progress.json`, `.backup`, `.journal`. Toàn bộ ở trên máy. `meeting_sessions.json` tiếp tục dùng định dạng cũ với trường mới tùy chọn.

## Ngôn ngữ và bản dịch

Mỗi câu mới lưu ngôn ngữ nguồn; mỗi bản dịch lưu ngôn ngữ đích, nhà cung cấp/model, lời nguồn đã dịch và revision. Đổi nguồn không diễn giải lại các câu cũ theo ngôn ngữ mới. Kết quả trả về theo đích/model đã đổi bị từ chối. Metadata chỉ mô tả nguồn và mức khớp văn bản, không phải điểm chứng nhận chất lượng dịch.

Sổ tay cũ vẫn đọc được; thiếu metadata không được tự đoán. Nhập bài học vẫn yêu cầu xác nhận, đồng thời loại câu biết chắc khác ngôn ngữ, khác đích tiếng Việt hoặc mới dịch một phần.

## Phụ đề

- Chuyển các câu hoàn tất theo thứ tự, với tối đa 3 câu trong hàng chờ hiển thị để không tích lũy độ trễ không giới hạn. Câu cũ vẫn giữ trong Sổ tay/xem lại.
- Theo dõi cả kết quả dịch của câu trước, thay vì chỉ quan sát câu cuối.
- Hiện một câu trước làm ngữ cảnh; có thể tắt trong menu. Nội dung dài có thể cuộn.
- Nút ghim giữ màn hình nhưng vẫn thu/dịch. `Về trực tiếp` trở lại câu hoàn tất mới nhất. Xem lại cũng không dừng thu.
- Nút `Tạm dừng` hiện có vẫn dừng thu và lưu phiên, khác với ghim màn hình.

## Kiểm chứng

Kiểm thử hồi quy riêng: checkpoint/backup/journal ghi dở, không ghi đè phiên khác, metadata cũ/mới, merge giữ sửa tay, thứ tự/backlog phụ đề, lọc cặp câu học. Kiểm thử text reconciliation và bộ đo WER/CER dùng dữ liệu cố định.

`scripts/evaluate-meeting-stream.py` so bản ghi JSON và transcript chuẩn của **đúng audio thử**, yêu cầu chỉ định ID phiên, xuất thống kê không chứa lời hội thoại. Dùng `--unit character` cho phép thử tiếng Trung/Nhật. WER/CER là sai khác nhận diện; không chứng minh dịch đúng nghĩa và không xác định riêng nguyên nhân engine hay app. Chưa đo p50/p95 và chưa có kiểm chứng nhiều giờ trong đợt này.

```sh
python3 scripts/evaluate-meeting-stream.py NOTEBOOK_JSON REFERENCE_TXT --session-id TEST_SESSION_UUID
```

Không tự chọn bản ghi cá nhân khác, không gửi dữ liệu lên mạng. Bộ audio/tham chiếu thực tế cần bổ sung nhiều giọng/ngôn ngữ và khoảng nghỉ trước phát hành rộng.

## Kết quả kiểm chứng đợt này

- 20 XCTest về checkpoint, trình bày phụ đề, chọn câu học và xuất phụ đề: đạt. 5 unittest Python về thống kê nhận diện: đạt. Các bộ speech-text và audio-policy đạt.
- Build release thành công, chữ ký được xác minh; cập nhật `/Applications/Trans Tools.app`.
- Audio thử do giọng Samantha tạo trên máy, dài 12,25 giây, gồm 34 từ theo bộ chuẩn hóa. App nhận 4 đoạn, đủ 4 bản dịch khớp source và metadata EN→VI.
- WER 5,88%: một substitution và một insertion do `its` thành `it's`, bộ tách từ tính `it`/`s`. Không có deletion hoặc ID câu trùng trong phép đối chiếu này. Không suy rộng kết quả của giọng tổng hợp ngắn sang cuộc họp thực tế.
- Trong cửa sổ đo 20 giây có audio và khoảng im lặng: CPU app trung bình 33,75% của một lõi, RSS 145–154 MB. Binary SHA256 `c85742910ba7e6aa0a6dca7c3a9fda48e078227c6572e8bafaa2c06a35d78bee`. Không có lượt baseline cùng điều kiện, không kết luận giảm CPU từ các số này.
- Đóng bất thường đúng phiên thử rồi mở app lại: đủ 4 cặp lời gốc/bản dịch và metadata được khôi phục vào một phiên Sổ tay; đối chiếu dữ liệu bằng nhau. File checkpoint/backup/journal được dọn sau khi lưu thành công. App ở trạng thái sẵn sàng, không còn thu.
- Cửa sổ phụ đề mở được trong phiên thử. Máy khóa khi kiểm tra tiếp; chưa xác minh trực tiếp nút ghim/xem lại, nhiều màn hình hoặc phiên dài. Chưa kiểm thử Windows trong đợt này.
