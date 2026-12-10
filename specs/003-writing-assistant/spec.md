# Feature Specification: Trợ lý viết tiếng Anh kiểu Grammarly

**Feature Branch**: `003-writing-assistant`

**Created**: 2026-12-09

**Status**: Draft

**Input**: User description: "Muốn build thêm tính năng như Grammarly luôn"

**Platforms**: Ứng dụng Mac "Trans Tools" (macOS 14 trở lên). Bản Windows và ứng dụng iPhone
không thuộc phạm vi đợt này; khoảng trống này được ghi lại trong `docs/`.

**Đã có sẵn (nền tảng để nâng cấp)**:
- Option + F: bôi đen một đoạn tiếng Anh ở bất kỳ ứng dụng nào, mascot trả về cả đoạn đã
  được AI sửa, người dùng bấm thay thế để dán đè lên đoạn gốc.
- Dịch nhanh có nút "Sửa ngữ pháp" theo ngôn ngữ nguồn hoặc đích.
- Bảng lệnh nhanh, sổ từ vựng, vòng ôn tập hằng ngày và các kết nối AI người dùng đã cấu hình.

Hiện tại người dùng chỉ nhận về một đoạn văn mới: không biết mình sai ở đâu, sai vì sao, và
không thể nhận từng chỗ sửa riêng. Tính năng này biến việc sửa câu thành trợ lý viết: chỉ ra
từng lỗi, giải thích bằng tiếng Việt, gợi ý giọng văn, và giúp người dùng ít mắc lại lỗi cũ.

## Clarifications

### Session 2026-12-09

- Q: Có tự báo lỗi ngay khi đang gõ trong mọi ứng dụng không, hay chỉ kiểm tra khi bôi đen rồi bấm phím tắt? → A: Để đợt sau. Đợt này chỉ kiểm tra khi người dùng bôi đen và bấm phím tắt.
- Q: Gợi ý hiện ở đâu? → A: Trong một popover nằm ngay tại đoạn văn đang bôi đen, như Grammarly, không phải cửa sổ riêng; lỗi được gạch chân ngay trên chữ gốc khi ứng dụng cho biết vị trí chữ.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Kiểm tra đoạn văn và nhận từng gợi ý (Priority: P1)

Một người Việt đang viết email, tin nhắn Slack hoặc bình luận code bằng tiếng Anh. Họ bôi đen
đoạn vừa viết và bấm phím tắt kiểm tra. Giống Grammarly, các chữ sai được gạch chân ngay trên
đoạn văn gốc và một popover nhỏ bật ra sát chỗ chữ đó, có mũi tên chỉ vào đoạn văn. Popover
liệt kê từng lỗi tìm thấy (chính tả, ngữ pháp, dấu câu, từ dùng chưa tự nhiên) dưới dạng thẻ:
chữ gốc gạch ngang, chữ đề xuất nổi bật và một câu giải thích ngắn bằng tiếng Việt. Rê chuột
hoặc chọn một thẻ thì chữ tương ứng được tô sáng. Người dùng nhận hoặc bỏ qua từng gợi ý,
hoặc nhận tất cả, rồi đưa đoạn đã sửa trở lại ứng dụng đang viết.

**Why this priority**: Đây là khác biệt cốt lõi so với Option + F hiện có và là lý do người
dùng tìm đến một công cụ "như Grammarly": thấy rõ mình sai chỗ nào và tự quyết định sửa gì.

**Independent Test**: Bôi đen một đoạn tiếng Anh có sẵn 5 lỗi đã biết trong Notes, bấm phím
tắt, kiểm tra rằng popover hiện sát đoạn văn, các chữ sai được gạch chân và popover liệt kê
các lỗi đó, nhận 3 gợi ý, bỏ qua 2, rồi đưa đoạn văn
về Notes và thấy đúng 3 chỗ đã đổi, phần còn lại giữ nguyên.

**Acceptance Scenarios**:

1. **Given** người dùng bôi đen đoạn "She don't knows the answer yesterday." trong một ứng
   dụng bất kỳ, **When** bấm phím tắt kiểm tra, **Then** popover hiện ngay dưới (hoặc trên)
   đoạn văn đó, chữ "don't knows" được gạch chân trên đoạn gốc, và popover có thẻ cho các lỗi
   chia động từ và thì, mỗi thẻ có chữ gốc, chữ đề xuất và giải thích tiếng Việt.
2. **Given** popover đang mở, **When** người dùng rê chuột lên một thẻ gợi ý, **Then** chữ
   tương ứng được tô sáng trên đoạn gốc; **When** bấm vào một chữ đang gạch chân, **Then**
   popover cuộn tới đúng thẻ của chữ đó.
3. **Given** đoạn văn nằm sát mép dưới màn hình, **When** popover mở, **Then** popover bật lên
   phía trên đoạn văn và không bị cắt khỏi màn hình.
4. **Given** ứng dụng gốc không cho biết vị trí chữ trên màn hình, **When** kiểm tra, **Then**
   popover hiện sát vị trí con trỏ chuột lúc bấm phím tắt và các chữ sai được gạch chân trong
   phần xem trước của popover thay vì trên đoạn gốc.
5. **Given** popover có nhiều gợi ý, **When** người dùng nhận một gợi ý, **Then** chỉ đúng chỗ
   đó trong đoạn văn được đổi, và các gợi ý còn lại vẫn trỏ đúng vị trí.
6. **Given** người dùng đã nhận một số gợi ý, **When** bấm "Thay vào văn bản", **Then** đoạn
   đã bôi đen trong ứng dụng gốc được thay bằng bản đã sửa và ứng dụng gốc được đưa trở lại
   phía trước.
7. **Given** ứng dụng gốc không cho dán đè (ví dụ trang chỉ đọc), **When** bấm "Thay vào văn
   bản", **Then** bản đã sửa được chép vào bộ nhớ tạm và người dùng được báo rõ cần tự dán.
8. **Given** đoạn văn không có lỗi nào, **When** kiểm tra, **Then** popover báo "Không thấy lỗi"
   rồi tự đóng sau 2 giây và không đổi gì trong văn bản.
9. **Given** popover đang mở, **When** người dùng bấm Esc, bấm ra ngoài hoặc cuộn ứng dụng gốc
   làm đoạn văn đổi chỗ, **Then** popover đóng (hoặc đi theo đoạn văn) và các gạch chân biến
   mất, không để lại gì trên màn hình.

---

### User Story 2 - Kiểm tra ngay cả khi không có mạng (Priority: P1)

Người dùng đang trên máy bay hoặc chưa cấu hình kết nối AI. Họ vẫn bấm kiểm tra và nhận
được các lỗi chính tả và ngữ pháp cơ bản ngay trên máy. Popover ghi rõ đây là "Kiểm tra trên
máy" và các gợi ý về giọng văn, viết lại cần kết nối AI.

**Why this priority**: Nguyên tắc của dự án là tính năng phải có đường chạy trên máy khi có
công cụ phù hợp; người dùng không được mất hẳn tính năng vì thiếu mạng hay hết hạn mức.

**Independent Test**: Tắt mạng, bôi đen đoạn có lỗi chính tả và lỗi hòa hợp chủ ngữ - động
từ, kiểm tra rằng các lỗi đó vẫn được chỉ ra và popover ghi đang kiểm tra trên máy.

**Acceptance Scenarios**:

1. **Given** máy không có mạng, **When** người dùng kiểm tra một đoạn có lỗi chính tả,
   **Then** lỗi chính tả được chỉ ra trong vòng 1 giây kèm đề xuất sửa.
2. **Given** kết nối AI báo lỗi khóa sai hoặc hết hạn mức, **When** người dùng kiểm tra,
   **Then** kết quả trên máy vẫn hiện, kèm một dòng báo lỗi kết nối AI có hướng dẫn cách sửa.
3. **Given** đang kiểm tra trên máy, **When** kết nối AI có lại, **Then** người dùng có thể
   bấm "Kiểm tra sâu hơn" để nhận thêm gợi ý từ AI mà không phải bôi đen lại.

---

### User Story 3 - Chỉnh giọng văn và viết lại (Priority: P2)

Sau khi sửa lỗi, người dùng muốn email nghe lịch sự hơn, hoặc tin nhắn ngắn gọn hơn. Popover
cho biết giọng văn hiện tại (ví dụ: thân mật, trang trọng, cộc lốc) và cho chọn một
mục tiêu: Trang trọng, Thân thiện, Ngắn gọn, Rõ ràng hơn. Người dùng nhận một bản viết lại,
so sánh với bản gốc, rồi chọn dùng hay không.

**Why this priority**: Đây là phần giá trị thứ hai của Grammarly với người viết tiếng Anh
không phải tiếng mẹ đẻ, nhưng chỉ có ích khi phần sửa lỗi (P1) đã chạy tốt.

**Independent Test**: Bôi đen một tin nhắn cộc lốc, chọn "Trang trọng", kiểm tra rằng bản
viết lại giữ đủ ý, tên riêng và con số, và có thể chuyển qua lại giữa bản gốc và bản mới.

**Acceptance Scenarios**:

1. **Given** popover đang mở, **When** người dùng chọn giọng "Trang trọng", **Then** một
   bản viết lại hiện cạnh bản gốc, những chỗ khác nhau được tô rõ.
2. **Given** bản viết lại có tên người, số liệu, đường dẫn hoặc đoạn mã, **When** so với bản
   gốc, **Then** các phần đó giữ nguyên.
3. **Given** chưa có kết nối AI, **When** người dùng mở phần giọng văn, **Then** phần này
   báo cần kết nối AI và có nút mở Cài đặt kết nối.

---

### User Story 4 - Học từ lỗi của chính mình (Priority: P3)

Người dùng hay sai cùng một kiểu lỗi (ví dụ quên "s" ở động từ ngôi thứ ba, nhầm "since/for").
Trans Tools ghi lại các kiểu lỗi người dùng đã nhận sửa, cho xem trong một màn hình thống kê
đơn giản, và đưa các kiểu lỗi hay gặp vào vòng ôn tập hằng ngày có sẵn.

**Why this priority**: Gắn trợ lý viết với phần học vốn là thế mạnh riêng của Trans Tools,
nhưng chỉ có ý nghĩa sau khi người dùng đã dùng phần kiểm tra một thời gian.

**Independent Test**: Nhận sửa cùng một kiểu lỗi 3 lần ở 3 đoạn khác nhau, mở màn hình
thống kê và thấy kiểu lỗi đó đứng đầu, rồi thấy nó xuất hiện trong vòng ôn tập hôm sau.

**Acceptance Scenarios**:

1. **Given** người dùng đã nhận sửa nhiều lỗi, **When** mở thống kê viết, **Then** thấy các
   kiểu lỗi hay gặp nhất trong 30 ngày, mỗi kiểu có một ví dụ của chính họ.
2. **Given** người dùng bấm "Bỏ qua mãi" cho một từ (tên riêng, thuật ngữ), **When** kiểm tra
   lại đoạn có từ đó, **Then** từ đó không còn bị báo lỗi.
3. **Given** người dùng tắt "Ghi lại lỗi để ôn tập", **When** nhận sửa lỗi, **Then** không có
   gì được lưu vào thống kê hay vòng ôn tập.

---

### Edge Cases

- Đoạn bôi đen rất dài (trên 5.000 ký tự): kiểm tra theo từng phần, báo tiến độ, và cho dừng
  giữa chừng; không treo ứng dụng.
- Đoạn văn trộn tiếng Việt và tiếng Anh: chỉ kiểm tra phần tiếng Anh, không "sửa" tiếng Việt
  thành tiếng Anh.
- Đoạn có mã nguồn, đường dẫn, email, thẻ @tên, biểu tượng cảm xúc: giữ nguyên, không báo lỗi.
- Đoạn văn trải trên nhiều dòng hoặc một phần bị cuộn khuất: popover bám theo phần đang thấy
  của đoạn văn; chữ sai nằm ngoài màn hình chỉ có trong danh sách thẻ, không gạch chân.
- Nhiều màn hình hoặc ứng dụng ở chế độ toàn màn hình: popover hiện trên đúng màn hình chứa
  đoạn văn, nằm trên ứng dụng toàn màn hình.
- Văn bản trong ứng dụng gốc bị đổi trong lúc popover đang mở: không dán đè mù quáng; báo
  cho người dùng và chép bản sửa vào bộ nhớ tạm.
- Không bôi đen gì mà bấm phím tắt: mascot nhắc cách dùng như Option + F hiện nay.
- Chưa cấp quyền Trợ năng (Accessibility): hướng dẫn cấp quyền, không báo lỗi khó hiểu.
- AI trả về bản sửa làm đổi nghĩa hoặc bỏ mất câu: gợi ý đó bị loại, không đưa cho người dùng.
- Người dùng bấm kiểm tra liên tục nhiều lần: chỉ giữ yêu cầu mới nhất, yêu cầu cũ bị hủy.

## Requirements *(mandatory)*

### Functional Requirements

**Kiểm tra và gợi ý**

- **FR-001**: Người dùng MUST kiểm tra được đoạn tiếng Anh đang bôi đen ở bất kỳ ứng dụng nào
  bằng một phím tắt riêng, từ bảng lệnh nhanh và từ menu của mascot.
- **FR-002**: Hệ thống MUST trả về danh sách gợi ý riêng lẻ; mỗi gợi ý có loại lỗi (chính tả,
  ngữ pháp, dấu câu, cách dùng từ, độ rõ ràng), vị trí trong đoạn, chữ gốc, chữ đề xuất và
  một câu giải thích tiếng Việt không quá 2 câu.
- **FR-003**: Người dùng MUST nhận được từng gợi ý, bỏ qua từng gợi ý, hoặc nhận tất cả; nhận
  một gợi ý không được làm lệch vị trí của các gợi ý còn lại.
- **FR-004**: Người dùng MUST đưa được bản đã sửa trở lại ứng dụng gốc bằng một nút; nếu không
  dán đè được, bản sửa MUST được chép vào bộ nhớ tạm kèm thông báo.
- **FR-005**: Hệ thống MUST giữ nguyên tên riêng, số liệu, đường dẫn, địa chỉ email, đoạn mã
  và các phần không phải tiếng Anh trong mọi gợi ý.
- **FR-006**: Hệ thống MUST loại bỏ gợi ý nào làm mất hoặc đổi nghĩa câu gốc trước khi hiển thị.

**Popover tại chỗ văn bản**

- **FR-007**: Kết quả kiểm tra MUST hiện trong một popover bám sát đoạn văn đang bôi đen trong
  ứng dụng gốc, có mũi tên chỉ vào đoạn văn, không mở cửa sổ riêng.
- **FR-008**: Popover MUST luôn nằm trọn trong màn hình chứa đoạn văn, tự lật lên trên hoặc
  sang bên khi không đủ chỗ, và không che chính dòng đang được kiểm tra.
- **FR-009**: Khi ứng dụng gốc cho biết vị trí chữ trên màn hình, mỗi chữ sai MUST được gạch
  chân ngay trên đoạn gốc bằng màu theo loại lỗi; khi không có vị trí, popover MUST hiện sát
  con trỏ chuột và gạch chân trong phần xem trước của popover.
- **FR-010**: Rê chuột lên một thẻ MUST tô sáng chữ tương ứng; bấm vào chữ đang gạch chân MUST
  đưa tới thẻ của chữ đó; nhận hay bỏ qua một thẻ MUST bỏ gạch chân của chữ đó ngay.
- **FR-011**: Popover và mọi gạch chân MUST biến mất khi người dùng bấm Esc, bấm ra ngoài,
  chuyển ứng dụng, hoặc khi đoạn văn gốc bị đổi chỗ hay bị sửa.
- **FR-012**: Popover MUST dùng được hoàn toàn bằng bàn phím: phím mũi tên chuyển thẻ, Enter
  nhận gợi ý, Delete bỏ qua, Esc đóng.

**Trên máy và trực tuyến**

- **FR-013**: Hệ thống MUST kiểm tra được chính tả và ngữ pháp cơ bản ngay trên máy, không
  cần mạng và không cần kết nối AI.
- **FR-014**: Khi người dùng đã chọn kết nối AI, hệ thống MUST bổ sung các gợi ý sâu hơn (cách
  dùng từ tự nhiên, độ rõ ràng, giọng văn) và ghi rõ gợi ý nào đến từ AI.
- **FR-015**: Popover MUST cho biết đang kiểm tra trên máy hay trực tuyến, và văn bản chỉ
  được gửi đi khi người dùng đã chọn nhà cung cấp AI.
- **FR-016**: Lỗi mạng, khóa sai hoặc hết hạn mức MUST không chặn kết quả kiểm tra trên máy
  và MUST hiện thông báo kèm cách sửa.

**Giọng văn và viết lại**

- **FR-017**: Khi có kết nối AI, hệ thống MUST cho biết giọng văn hiện tại của đoạn văn bằng
  một nhãn ngắn tiếng Việt.
- **FR-018**: Người dùng MUST chọn được ít nhất 4 mục tiêu viết lại: Trang trọng, Thân thiện,
  Ngắn gọn, Rõ ràng hơn; bản viết lại MUST hiện cạnh bản gốc với chỗ khác nhau được tô rõ.

**Ghi nhớ và học**

- **FR-019**: Người dùng MUST thêm được từ vào từ điển riêng ("Bỏ qua mãi") để không bị báo
  lỗi nữa, và MUST xem, xóa được các từ đó trong Cài đặt.
- **FR-020**: Khi người dùng bật "Ghi lại lỗi để ôn tập" (mặc định bật), hệ thống MUST lưu
  kiểu lỗi và ví dụ của các gợi ý đã nhận, chỉ trên máy.
- **FR-021**: Người dùng MUST xem được thống kê các kiểu lỗi hay gặp trong 30 ngày gần nhất,
  và các kiểu lỗi đó MUST được đưa vào vòng ôn tập hằng ngày có sẵn.
- **FR-022**: Người dùng MUST xóa được toàn bộ lịch sử lỗi; thao tác này chuyển dữ liệu vào
  Thùng rác chứ không xóa vĩnh viễn.

**Quyền riêng tư và an toàn**

- **FR-023**: Hệ thống MUST không đọc nội dung ô mật khẩu và MUST cho người dùng loại trừ từng
  ứng dụng khỏi trợ lý viết.
- **FR-024**: Nội dung được kiểm tra MUST không được lưu lại sau khi đóng popover, trừ các
  ví dụ lỗi người dùng cho phép lưu ở FR-020.
- **FR-025**: Phím tắt Option + F hiện có MUST tiếp tục hoạt động như cũ.

### Key Entities

- **Lần kiểm tra (Check Session)**: một đoạn văn bản được kiểm tra, ứng dụng gốc, chế độ
  (trên máy / trực tuyến), danh sách gợi ý và trạng thái từng gợi ý; chỉ tồn tại khi popover
  đang mở.
- **Gợi ý (Suggestion)**: loại lỗi, vị trí, chữ gốc, chữ đề xuất, giải thích tiếng Việt,
  nguồn (trên máy / AI), trạng thái (chờ, đã nhận, đã bỏ qua).
- **Từ điển riêng (Personal Dictionary)**: các từ người dùng không muốn bị báo lỗi.
- **Kiểu lỗi đã gặp (Mistake Pattern)**: loại lỗi, số lần gặp, ví dụ gần nhất, lần gặp cuối;
  dùng cho thống kê và vòng ôn tập.
- **Ứng dụng bị loại trừ (Excluded App)**: ứng dụng mà trợ lý viết không bao giờ đọc nội dung.
- **Vị trí đoạn văn (Text Anchor)**: vùng trên màn hình của đoạn được bôi đen và của từng chữ
  sai (nếu ứng dụng gốc cho biết), dùng để đặt popover và vẽ gạch chân.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Với đoạn dưới 500 ký tự, kết quả kiểm tra trên máy hiện trong vòng 1 giây và
  gợi ý từ AI hiện trong vòng 5 giây kể từ lúc bấm phím tắt, ở 9/10 lần thử.
- **SC-002**: Trên bộ 50 câu mẫu có lỗi của người Việt viết tiếng Anh, trợ lý chỉ ra ít nhất
  85% lỗi khi có AI và ít nhất 60% lỗi chính tả, ngữ pháp cơ bản khi chỉ kiểm tra trên máy.
- **SC-003**: Trên bộ 50 câu mẫu đã đúng, dưới 10% câu bị báo lỗi sai.
- **SC-004**: 0 trường hợp tên riêng, số liệu, đường dẫn hoặc đoạn mã bị đổi trong bộ câu mẫu.
- **SC-005**: Người dùng mới hoàn thành được việc kiểm tra, nhận 2 gợi ý và đưa bản sửa về ứng
  dụng gốc trong dưới 30 giây ở lần dùng đầu tiên mà không cần hướng dẫn.
- **SC-006**: Thêm trợ lý viết không làm mức dùng CPU khi Trans Tools đứng yên tăng quá 1 điểm
  phần trăm so với bản 1.4.7.
- **SC-007**: Sau 2 tuần dùng, số lỗi cùng kiểu mà người dùng phải nhận sửa giảm so với tuần
  đầu với các kiểu lỗi đã vào vòng ôn tập.
- **SC-008**: Ở 10 ứng dụng phổ biến (Mail, Notes, Messages, Safari, Chrome, Slack, Teams,
  Pages, TextEdit, VS Code), popover hiện sát đoạn văn (cách không quá 24 điểm) ở ít nhất 8
  ứng dụng; ở các ứng dụng còn lại popover hiện sát con trỏ chuột.

## Assumptions

- Ngôn ngữ được kiểm tra trong đợt này là tiếng Anh, vì đây là ngôn ngữ người dùng viết khi
  làm việc; tiếng Nhật, Trung và các ngôn ngữ khác để đợt sau. Lời giải thích luôn bằng tiếng
  Việt.
- Phần kiểm tra trên máy dùng bộ kiểm tra chính tả và ngữ pháp có sẵn của macOS; phần sâu hơn
  dùng kết nối AI người dùng đã cấu hình trong Cài đặt, không thêm nhà cung cấp mới.
- Việc lấy và thay văn bản ở ứng dụng khác dùng lại cơ chế bôi đen - thay thế của Option + F,
  và cần quyền Trợ năng như hiện nay.
- Lịch sử lỗi, từ điển riêng và danh sách ứng dụng loại trừ được lưu trên máy, đi cùng bản sao
  lưu dữ liệu hiện có và không đồng bộ lên mạng.
- Không có tài khoản, gói trả phí, tiện ích trình duyệt hay tích hợp vào Word/Google Docs
  trong đợt này.
- Kiểm tra đạo văn, chấm điểm bài viết và tạo nội dung mới từ đầu không thuộc phạm vi.
- Tự báo lỗi khi đang gõ (theo dõi các ô nhập liệu mà không cần bôi đen) để đợt sau; đợt này
  gạch chân và popover chỉ xuất hiện sau khi người dùng bấm phím tắt kiểm tra.
- Một số ứng dụng (ví dụ trang web vẽ chữ bằng canvas, trò chơi, máy ảo) không cho biết vị trí
  chữ; ở đó popover hiện sát con trỏ chuột như FR-009.
