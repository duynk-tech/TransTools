# Feature Specification: Tối ưu dịch realtime Anh – Việt và giao diện chuẩn chuyên nghiệp

**Feature Branch**: `001-realtime-en-vi-translation`

**Created**: 2026-12-07

**Status**: Draft

**Input**: User description: "Muốn Tối ư dịch realtime Tiếng Anh, Tiếng việt, UI/UX theo chuẩn chuyên nghiệp"

## Clarifications

### Session 2026-12-07

- Q: Khi bỏ cửa sổ chính để tập trung vào thanh menu, mascot và panel, cửa sổ chính xử lý thế
  nào? → A: Bỏ cửa sổ chính (dashboard); chỉ giữ cửa sổ Cài đặt chuẩn macOS (⌘,).
- Q: Không còn cửa sổ chính thì thiết lập và chạy cuộc họp ở đâu? → A: Bảng mở từ biểu tượng
  thanh menu: thiết lập hai luồng và Bắt đầu ở trên, bản ghi trực tiếp ở dưới; phụ đề nổi vẫn
  tách riêng để đọc trong cuộc họp.
- Q: Các công cụ lớn (Sổ tay, Học ngôn ngữ, Trò chuyện AI, Dịch nhanh, Đọc văn bản) đi đâu?
  → A: Mỗi công cụ là một panel nổi gọn, mở từ vòng công cụ của mascot hoặc từ thanh menu, và
  được làm giao diện mới ngay trong đợt này; nội dung dài cuộn bên trong panel.
- Q: Bảng thanh menu, panel mascot và phụ đề dùng chung phong cách nào? → A: Nền kính mờ của
  macOS (thấy mờ màn hình phía sau), theo sáng/tối của hệ thống, màu nhấn mint dùng tiết chế
  cho trạng thái và hành động chính.
- Q: Mascot Chip Chip đóng vai trò gì khi không còn cửa sổ chính? → A: Lối tắt tùy chọn:
  thanh menu là lối vào chính và mở được mọi công cụ; mascot bật mặc định, ẩn được, vòng công
  cụ của nó mở cùng các panel nhanh hơn và cho thấy trạng thái cuộc họp.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Phụ đề Anh → Việt nhanh, ổn định trong cuộc họp (Priority: P1)

Người dùng tham gia cuộc họp trực tuyến bằng tiếng Anh (Zoom, Meet, Teams hoặc video). Họ
chọn nguồn âm thanh, bấm Bắt đầu và đọc phụ đề tiếng Việt gần như cùng lúc người nói. Lời
gốc hiện ngay khi đang nói; bản dịch xuất hiện ngay sau khi câu kết thúc và không nhảy chữ,
mất chữ hay lặp đoạn khiến người đọc bị rối.

**Why this priority**: Đây là lý do chính người dùng mở tính năng Cuộc họp. Nếu bản dịch
chậm hoặc chập chờn thì mọi cải tiến giao diện khác đều không có giá trị.

**Independent Test**: Phát một đoạn audio tiếng Anh chuẩn có transcript tham chiếu qua
nguồn âm thanh hệ thống, đo thời gian từ lúc câu kết thúc đến lúc bản dịch hiện, đếm số
lần câu đã hiện bị thay đổi, và so lời gốc với transcript tham chiếu.

**Acceptance Scenarios**:

1. **Given** cuộc họp đang chạy với cặp Anh → Việt, **When** người nói bắt đầu một câu,
   **Then** lời gốc tạm thời hiện trên phụ đề trong vòng 1 giây và được cập nhật liên tục.
2. **Given** người nói vừa kết thúc một câu, **When** câu được chốt, **Then** bản dịch tiếng
   Việt hiện bên dưới lời gốc trong thời gian đặt ra ở SC-001.
3. **Given** một câu đã chốt và đã dịch, **When** người nói tiếp tục câu mới, **Then** câu
   cũ không bị viết lại, không mất chữ và không xuất hiện lặp lại ở câu mới.
4. **Given** người nói nói liên tục, nhanh, không ngắt nghỉ, **When** phụ đề bị dồn,
   **Then** phụ đề luôn bám theo câu mới nhất (không trễ tích lũy) và các câu bị bỏ qua
   trên phụ đề vẫn có đủ trong bản ghi của phiên.

---

### User Story 2 - Hai luồng song song: đối tác Anh → Việt, người dùng Việt → Anh (Priority: P2)

Trong cuộc họp online, đối tác nói tiếng Anh qua loa (âm thanh hệ thống) còn người dùng
nói tiếng Việt qua micro. App chạy hai luồng cùng lúc trong một phiên: luồng âm thanh hệ
thống dịch Anh → Việt, luồng micro dịch Việt → Anh. Người dùng thấy rõ câu nào của đối tác,
câu nào của mình, và có câu tiếng Anh để đọc lại, trình bày hoặc dán vào khung chat.

**Why this priority**: Người dùng Việt không chỉ nghe mà còn phải trả lời. Có chiều Việt →
Anh biến tính năng từ "nghe hiểu" thành "tham gia được cuộc họp". Gắn chiều dịch theo
nguồn âm thanh tránh phải tự đoán ngôn ngữ từng câu.

**Independent Test**: Phát đồng thời audio tiếng Anh chuẩn qua âm thanh hệ thống và audio
tiếng Việt chuẩn qua micro; kiểm tra mỗi câu được gắn đúng luồng, dịch đúng chiều, đúng
thời gian, không bị lặp giữa hai luồng và có thể sao chép một chạm.

**Acceptance Scenarios**:

1. **Given** cuộc họp đang chạy với cả hai luồng, **When** người dùng nói một câu tiếng Việt
   có dấu vào micro, **Then** lời gốc hiện đúng chính tả tiếng Việt, được đánh dấu là "Tôi",
   và bản dịch tiếng Anh hiện bên dưới.
2. **Given** cả hai luồng đang chạy, **When** đối tác và người dùng nói xen kẽ, **Then** các
   câu hiển thị theo đúng thứ tự thời gian và mỗi câu mang nhãn luồng của nó.
3. **Given** micro thu lại tiếng của đối tác từ loa, **When** cùng một lời nói xuất hiện ở
   cả hai luồng, **Then** app không hiển thị thành hai câu trùng nhau.
4. **Given** một câu đã dịch sang tiếng Anh, **When** người dùng bấm sao chép trên câu đó,
   **Then** chỉ bản dịch tiếng Anh của câu đó được đưa vào clipboard.
5. **Given** người dùng chỉ muốn nghe, **When** họ tắt luồng micro trước hoặc trong cuộc
   họp, **Then** luồng Anh → Việt tiếp tục bình thường và các câu đã có được giữ nguyên.

---

### User Story 3 - Giao diện cuộc họp và phụ đề nổi chuẩn chuyên nghiệp (Priority: P3)

Người dùng dùng app hằng ngày, kể cả khi chia sẻ màn hình hoặc trình bày. Bảng Cuộc họp
và phụ đề nổi có bố cục rõ ràng, chữ dễ đọc, trạng thái dễ hiểu và có thể điều chỉnh mà
không làm che công việc. Người dùng luôn biết app đang nghe gì, dịch bằng gì (trên máy hay
trực tuyến) và có đang gặp lỗi hay không.

Phạm vi giao diện: app không còn cửa sổ chính. Mọi thao tác đi qua biểu tượng thanh menu,
mascot và các panel nổi; chỉ còn cửa sổ Cài đặt chuẩn macOS (⌘,). Cuộc họp nằm trong bảng mở
từ thanh menu. Đợt này sửa bảng Cuộc họp và phụ đề nổi, đồng thời lập một bộ quy
chuẩn giao diện chung (kiểu chữ, màu, khoảng cách, kích thước điều khiển, trạng thái) mà
Cuộc họp áp dụng trước. Các công cụ khác (Dịch nhanh, Sổ tay, Học ngôn ngữ, Trò chuyện AI,
Đọc văn bản) chuyển thành panel nổi mở từ mascot hoặc thanh menu và dùng cùng bộ quy chuẩn
trong đợt này; cửa sổ Cài đặt áp dụng bộ quy chuẩn ở mức điều khiển chuẩn macOS.

**Why this priority**: Giao diện chuyên nghiệp giúp người dùng tin tưởng dùng trong cuộc
họp thật, nhưng chỉ có ý nghĩa khi dịch đã nhanh và ổn định (P1, P2).

**Independent Test**: Cho 5 người dùng chưa từng thấy bản mới thực hiện các tác vụ: bắt
đầu cuộc họp, bật/tắt luồng micro, đổi cỡ chữ phụ đề, ghim và trở về trực tiếp, nhận ra khi
mất kết nối; đo tỷ lệ hoàn thành và thời gian, kết hợp danh sách kiểm tra giao diện.

**Acceptance Scenarios**:

1. **Given** cuộc họp chưa bắt đầu, **When** người dùng bấm biểu tượng thanh menu, **Then**
   bảng Cuộc họp mở ra và họ thấy
   một hành động chính duy nhất để bắt đầu, hai luồng (âm thanh hệ thống, micro)
   cùng chiều dịch của từng luồng, không cần mở cài đặt.
2. **Given** cuộc họp đang chạy, **When** người dùng nhìn phụ đề nổi, **Then** có chỉ báo
   gọn cho trạng thái đang nghe, nhà cung cấp dịch, chế độ trên máy/trực tuyến và cảnh báo
   khi có lỗi hoặc trễ bất thường.
3. **Given** phụ đề nổi đang hiện, **When** người dùng đổi cỡ chữ, độ mờ nền, chế độ hiển
   thị (gốc, dịch, song ngữ) hoặc vị trí, **Then** thay đổi áp dụng ngay và được giữ cho lần
   sau.
4. **Given** hệ thống đang ở giao diện sáng hoặc tối, cỡ chữ hệ thống lớn, hoặc dùng
   VoiceOver, **When** người dùng thao tác các điều khiển của Cuộc họp, **Then** mọi điều
   khiển đọc được, có nhãn và đạt mức tương phản tối thiểu.
5. **Given** người dùng chia sẻ màn hình, **When** họ bật tùy chọn ẩn phụ đề khỏi chia sẻ
   màn hình, **Then** người xem không thấy phụ đề trong khi người dùng vẫn thấy.

---

### User Story 4 - Thuật ngữ và tên riêng nhất quán (Priority: P4)

Người dùng họp nhiều về một lĩnh vực (phần mềm, tài chính, y tế…) và có các tên riêng, tên
sản phẩm, viết tắt hay lặp lại. Họ thêm một danh sách thuật ngữ ngắn để app giữ nguyên hoặc
dịch các từ đó theo cách họ muốn trong suốt cuộc họp.

**Why this priority**: Nâng chất lượng dịch cho người dùng chuyên nghiệp, nhưng P1–P3 vẫn
có giá trị khi chưa có tính năng này.

**Independent Test**: Thêm 10 thuật ngữ, phát audio chứa các thuật ngữ đó, kiểm tra bản
dịch giữ đúng cách viết đã khai báo.

**Acceptance Scenarios**:

1. **Given** thuật ngữ "sprint review" được khai báo giữ nguyên, **When** người nói dùng từ
   này, **Then** bản dịch tiếng Việt giữ nguyên "sprint review".
2. **Given** tên riêng "Techcraft" được khai báo, **When** bộ nhận diện trả về cách viết gần
   giống, **Then** phụ đề hiển thị đúng cách viết đã khai báo.

---

### Edge Cases

- Im lặng dài (trên 30 giây) hoặc chỉ có tiếng nhạc/tạp âm: không sinh câu rác, không dịch
  câu rỗng, chỉ báo vẫn cho thấy app đang nghe.
- Hai người nói chồng tiếng hoặc chuyển ngôn ngữ giữa câu (trộn Anh – Việt): app giữ lời
  gốc như nghe được và không xóa phần đã chốt.
- Người dùng không đeo tai nghe nên micro thu cả tiếng loa, hoặc người dùng và đối tác nói
  cùng lúc: không nhân đôi câu, không gắn nhầm câu của đối tác thành "Tôi".
- Không có quyền micro hoặc quyền ghi âm thanh hệ thống: hiện hướng dẫn cấp quyền cho đúng
  luồng bị thiếu, luồng còn lại vẫn chạy.
- Bộ ngôn ngữ dịch trên máy chưa được cài: hiện hướng dẫn cài trước khi bắt đầu, không âm
  thầm chuyển sang dịch trực tuyến.
- Mất mạng hoặc hết hạn mức khi dùng nhà cung cấp trực tuyến: thông báo rõ, lời gốc vẫn tiếp
  tục, có lựa chọn chuyển sang dịch trên máy nếu có.
- Cuộc họp kéo dài 2–3 giờ: tốc độ hiển thị, bộ nhớ và CPU không tăng dần theo thời gian.
- Người dùng đóng bảng thanh menu, khóa màn hình ngắn hoặc chuyển giữa nhiều màn hình: cuộc họp
  và phụ đề nổi tiếp tục, phụ đề nằm trong vùng nhìn thấy của màn hình đang dùng.
- App bị thoát bất thường giữa cuộc họp: các câu đã chốt và bản dịch được khôi phục như cơ
  chế lưu khôi phục hiện có.

## Requirements *(mandatory)*

### Functional Requirements

**Tốc độ và độ ổn định dịch**

- **FR-001**: App PHẢI hiển thị lời gốc tạm thời trong khi người nói đang nói và cập nhật
  liên tục cho tới khi câu được chốt.
- **FR-002**: App PHẢI dịch mỗi câu đã chốt và hiển thị bản dịch ngay bên dưới lời gốc của
  chính câu đó.
- **FR-003**: Một câu đã chốt và hiển thị bản dịch KHÔNG ĐƯỢC bị viết lại, cắt bớt hoặc
  lặp sang câu kế tiếp, trừ khi người dùng tự sửa.
- **FR-004**: Khi lời nói nhanh hơn tốc độ dịch, phụ đề PHẢI ưu tiên câu mới nhất và giới
  hạn số câu chờ, trong khi bản ghi phiên vẫn giữ đầy đủ mọi câu.
- **FR-005**: App PHẢI chia câu dài ở ranh giới tự nhiên (dấu câu, khoảng ngắt) để một câu
  hiển thị không vượt quá 3 dòng phụ đề ở cỡ chữ mặc định.
- **FR-006**: App PHẢI có thể hiển thị bản dịch tạm thời cho câu đang nói khi chế độ "dịch sớm"
  bật, và thay bằng bản dịch cuối khi câu được chốt. "Dịch sớm" bật mặc định (đổi ngày
  2026-12-07 theo phản hồi dịch chậm); người dùng tắt được và lựa chọn được giữ.

**Chiều dịch và ngôn ngữ**

- **FR-007**: App PHẢI hỗ trợ dịch Anh → Việt và Việt → Anh với tiếng Việt có dấu đầy đủ ở
  cả lời gốc và bản dịch.
- **FR-008**: Một phiên PHẢI chạy được đồng thời hai luồng: âm thanh hệ thống dịch Anh → Việt
  và micro dịch Việt → Anh. Người dùng PHẢI bật/tắt từng luồng và đổi ngôn ngữ của từng
  luồng ngay trên bảng Cuộc họp; thay đổi chỉ áp dụng cho các câu mới.
- **FR-009**: Mỗi câu PHẢI lưu luồng (đối tác/tôi), ngôn ngữ nguồn, ngôn ngữ đích và nhà cung
  cấp đã dùng để dịch.
- **FR-009a**: Phụ đề và bản ghi PHẢI xếp câu của hai luồng theo thứ tự thời gian, với nhãn
  luồng phân biệt được bằng cả chữ và màu.
- **FR-009b**: Khi micro thu lại tiếng từ loa, app PHẢI loại bỏ câu trùng để cùng một lời nói
  không xuất hiện ở cả hai luồng.

**Nhà cung cấp, quyền riêng tư và xử lý lỗi**

- **FR-010**: Mặc định, nhận diện và dịch PHẢI chạy trên máy khi bộ ngôn ngữ cần thiết đã
  được cài; nội dung chỉ được gửi lên dịch vụ trực tuyến khi người dùng đã chọn dịch vụ đó.
- **FR-011**: Giao diện PHẢI luôn cho biết nhà cung cấp dịch đang dùng và đó là trên máy hay
  trực tuyến.
- **FR-012**: Khi nhà cung cấp gặp lỗi (mất mạng, sai key, hết hạn mức, thiếu bộ ngôn ngữ),
  app PHẢI hiện thông báo có hành động cụ thể và tiếp tục hiển thị lời gốc.
- **FR-013**: App KHÔNG ĐƯỢC tự chuyển từ dịch trên máy sang dịch trực tuyến mà không có sự
  đồng ý của người dùng.

**Giao diện và trải nghiệm**

- **FR-014**: Bảng Cuộc họp (mở từ biểu tượng thanh menu) PHẢI có một hành động chính (Bắt đầu/Dừng) nổi bật, cùng
  trạng thái và chiều dịch của từng luồng hiển thị trực tiếp, không cần mở cài đặt.
- **FR-015**: Phụ đề nổi PHẢI cho chỉnh cỡ chữ (ít nhất 5 mức), độ mờ nền, chế độ hiển thị
  (gốc, dịch, song ngữ), vị trí và số câu ngữ cảnh; các tùy chọn được lưu giữa các phiên.
- **FR-016**: Phụ đề nổi PHẢI có chỉ báo trạng thái gọn: đang nghe/tạm dừng, nhà cung cấp,
  trên máy/trực tuyến, và cảnh báo khi trễ vượt ngưỡng hoặc có lỗi.
- **FR-017**: Mọi điều khiển của bảng thanh menu, panel công cụ, mascot và phụ đề nổi PHẢI
  dùng hệ thống kiểu chữ, khoảng cách, kích thước điều khiển và màu thống nhất trong app, hoạt
  động đúng ở giao diện sáng và tối.
- **FR-017b**: Bảng thanh menu, panel công cụ và vòng công cụ mascot PHẢI dùng nền kính mờ
  (vật liệu trong suốt của hệ thống) theo sáng/tối của hệ thống; màu nhấn chỉ dùng cho trạng
  thái và một hành động chính mỗi panel; chữ vẫn đạt tương phản ở FR-018 trên mọi hình nền.
- **FR-017a**: Bộ quy chuẩn giao diện chung PHẢI được ghi thành tài liệu (thang cỡ chữ, bảng
  màu sáng/tối, khoảng cách, kích thước điều khiển, các trạng thái thường/di chuột/nhấn/tắt/
  lỗi, cách viết nhãn tiếng Việt) để các màn hình khác áp dụng mà không phải tự quyết lại.
- **FR-018**: Mọi điều khiển PHẢI có nhãn cho VoiceOver, thao tác được bằng bàn phím, và chữ
  đạt tỷ lệ tương phản tối thiểu 4.5:1 với nền (kể cả trên phụ đề nổi bán trong suốt).
- **FR-019**: Người dùng PHẢI ghim được phụ đề để đọc lại mà không dừng thu, và trở về câu
  trực tiếp mới nhất bằng một thao tác.
- **FR-020**: Người dùng PHẢI sao chép được lời gốc, bản dịch hoặc cả hai của một câu bằng
  một thao tác.
- **FR-021**: Người dùng PHẢI có tùy chọn ẩn phụ đề nổi khỏi chia sẻ màn hình và ghi màn
  hình.
- **FR-022a**: App KHÔNG ĐƯỢC có cửa sổ chính (dashboard). Mọi tính năng PHẢI mở được từ
  biểu tượng thanh menu, mascot hoặc panel nổi; tùy chọn đầy đủ nằm trong cửa sổ Cài đặt chuẩn
  macOS mở bằng ⌘, hoặc từ thanh menu.
- **FR-022b**: Bảng Cuộc họp PHẢI gồm thiết lập hai luồng và nút Bắt đầu/Dừng ở trên, bản ghi
  trực tiếp cuộn được ở dưới, và vẫn chạy khi bảng đóng lại.
- **FR-022c**: Dịch nhanh, Sổ tay, Học ngôn ngữ, Trò chuyện AI và Đọc văn bản PHẢI mở được
  dưới dạng panel nổi gọn từ thanh menu và từ vòng công cụ mascot; nội dung dài cuộn bên trong
  panel, không mở cửa sổ khác.
- **FR-022d**: Thanh menu PHẢI là lối vào chính và mở được mọi công cụ. Mascot bật mặc định,
  ẩn/hiện được từ thanh menu; vòng công cụ của mascot mở cùng các panel và cho thấy cuộc họp
  đang chạy hay không. Ẩn mascot không làm mất tính năng nào.
- **FR-022**: Các phím tắt chính (bắt đầu/dừng, ẩn/hiện phụ đề, bật/tắt luồng micro, ghim) PHẢI
  có sẵn và hiển thị trong menu.

**Thuật ngữ**

- **FR-023**: Người dùng PHẢI tạo, sửa, xóa được danh sách thuật ngữ gồm cụm từ nguồn và
  cách hiển thị mong muốn (giữ nguyên hoặc bản dịch cố định).
- **FR-024**: Khi có danh sách thuật ngữ, phụ đề và bản dịch PHẢI dùng đúng cách viết đã
  khai báo cho các cụm từ khớp.

**Lưu trữ**

- **FR-025**: Mọi câu, bản dịch và metadata của phiên PHẢI được lưu vào Sổ tay và khôi phục
  được sau khi app thoát bất thường, theo cơ chế khôi phục hiện có.

### Key Entities

- **Phiên cuộc họp**: một lần thu từ Bắt đầu đến Dừng; có tối đa hai luồng, thời gian bắt
  đầu/kết thúc, danh sách câu.
- **Luồng**: một nguồn âm thanh (âm thanh hệ thống hoặc micro) gắn với một chiều dịch và
  nhãn người nói (đối tác/tôi); bật/tắt độc lập.
- **Câu (đoạn phụ đề)**: thuộc một luồng; lời gốc, ngôn ngữ nguồn, trạng thái (tạm thời/đã chốt), mốc thời
  gian bắt đầu và kết thúc nói.
- **Bản dịch**: thuộc về một câu; ngôn ngữ đích, nhà cung cấp, trên máy/trực tuyến, phiên
  bản lời gốc đã dịch, thời điểm hiển thị.
- **Thuật ngữ**: cụm từ nguồn, cách hiển thị mong muốn, ngôn ngữ áp dụng, bật/tắt.
- **Tùy chọn hiển thị phụ đề**: cỡ chữ, độ mờ nền, chế độ hiển thị, vị trí, số câu ngữ cảnh,
  ẩn khỏi chia sẻ màn hình.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Với dịch trên máy, bản dịch hiện trong vòng 1,5 giây sau khi câu kết thúc ở
  ít nhất 50% số câu và trong vòng 3 giây ở ít nhất 95% số câu, đo trên bộ audio kiểm thử
  chuẩn Anh → Việt và Việt → Anh.
- **SC-002**: Lời gốc tạm thời xuất hiện trong vòng 1 giây sau khi người nói bắt đầu nói ở
  ít nhất 95% số câu.
- **SC-003**: Tỷ lệ lỗi nhận diện lời gốc (WER) trên bộ audio kiểm thử chuẩn giảm ít nhất
  20% so với bản v1.4.6, và không còn trường hợp mất hoặc lặp câu đã chốt.
- **SC-004**: Ít nhất 90% câu dịch trong bộ kiểm thử được người đánh giá song ngữ chấm "hiểu
  đúng ý" trở lên (thang 4 mức: sai ý, hiểu một phần, đúng ý, tự nhiên).
- **SC-005**: Trong phiên kéo dài 2 giờ, thời gian hiển thị bản dịch ở giờ cuối không chậm
  hơn giờ đầu quá 10%, và bộ nhớ của app không tăng quá 15% sau 30 phút đầu.
- **SC-006**: Ít nhất 90% người dùng thử hoàn thành 5 tác vụ chính ở US3 lần đầu, không cần
  hướng dẫn, mỗi tác vụ dưới 30 giây.
- **SC-007**: 100% điều khiển trên bảng thanh menu, panel công cụ, vòng công cụ mascot và
  phụ đề nổi có nhãn trợ năng và đạt
  tương phản 4.5:1 ở cả giao diện sáng và tối.
- **SC-008**: 100% thuật ngữ đã khai báo xuất hiện đúng cách viết trong bản dịch khi bộ
  nhận diện nghe đúng cụm từ đó.
- **SC-009**: Rà soát bảng thanh menu, panel công cụ, vòng công cụ mascot và phụ đề nổi
  không còn kiểu chữ, màu hay kích thước
  điều khiển nào nằm ngoài bộ quy chuẩn giao diện chung.
- **SC-010**: Trong phiên có cả hai luồng, 0 câu bị hiển thị trùng ở cả hai luồng và ít
  nhất 95% câu được gắn đúng luồng trên bộ audio kiểm thử.

## Assumptions

- Người dùng chính là người Việt dùng macOS 14+ trên Apple Silicon, họp với đối tác nói
  tiếng Anh; bản Windows nằm ngoài phạm vi đợt này và khoảng chênh sẽ được ghi vào `docs/`.
- Dịch trên máy là mặc định; nhà cung cấp AI/trực tuyến hiện có vẫn là tùy chọn cho người
  muốn chất lượng cao hơn, cùng tiêu chí tốc độ đo riêng.
- Nhận diện người nói (ai đang nói) và dịch giọng nói ra loa (text-to-speech realtime) nằm
  ngoài phạm vi; đây là tính năng phụ đề văn bản.
- Bộ audio kiểm thử chuẩn sẽ được lập gồm giọng nói thật nhiều giọng (Mỹ, Anh, Ấn, Việt Bắc,
  Việt Nam), có khoảng nghỉ và tạp âm, kèm transcript tham chiếu; dùng làm cơ sở cho SC-001
  đến SC-004.
- Bản v1.4.6 là mốc so sánh cho các chỉ số cải thiện.
- App chạy dạng ứng dụng thanh menu (không có biểu tượng Dock thường trực); cửa sổ Cài đặt là
  cửa sổ duy nhất. Tính năng hiện có của các tab cũ được giữ, chỉ đổi nơi mở.
- Hai luồng gắn chiều dịch theo nguồn âm thanh (âm thanh hệ thống = đối tác, micro = tôi);
  không tự nhận biết ngôn ngữ từng câu trong cùng một luồng.
- Cơ chế lưu khôi phục, ghim phụ đề và hàng đợi tối đa câu hiện có được giữ lại và mở rộng,
  không thay thế.
