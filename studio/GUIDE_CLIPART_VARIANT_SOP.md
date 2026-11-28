# Hướng Dẫn Sử Dụng Clipart Variant Studio (SOP Đào Tạo Team POD)

Tài liệu hướng dẫn từng bước từ khâu **chuẩn hóa thư mục Clipart**, **gắn folder vào Compositor**, **phối & căn kích thước nhân vật**, đến **xuất hàng loạt tổ hợp biến thể chuẩn POD (DTG / DTF / Offset CMYK)** để dùng nội bộ và đào tạo nhân sự mới.

---

## Phần 1: Chuẩn Bị & Tổ Chức Thư Mục Clipart (Để App Tự Nhận Diện Chuẩn 100%)

Trước khi gắn vào Compositor, cần đặt ảnh PNG (nền trong suốt RGBA, khuyến nghị đồng khung ví dụ `2000×2000 px`) theo đúng cấu trúc cây thư mục:

```text
Ten_Bo_Clipart/
├── Man/                                  <-- Nhánh Giới tính 1 (tùy chọn, nếu bộ chỉ có 1 nhân vật thì để thẳng Body/ và Outfit/ ở gốc)
│   ├── Body/
│   │   ├── Body/                         <-- Thân nhân vật theo mã màu da
│   │   │   ├── body man 001.png          (Mã 001 = da sáng)
│   │   │   ├── body man 002.png          (Mã 002 = da trung bình)
│   │   │   ├── body man 003.png          (Mã 003 = da rám nắng)
│   │   │   └── body man 004.png          (Mã 004 = da nâu đậm)
│   │   ├── Young face/                   <-- Thư mục chứa chữ "face" sẽ tự thành 1 nhóm Độ tuổi
│   │   │   ├── young face 001.png        (Số cuối 001..004 tự khóa đồng bộ với Body!)
│   │   │   ├── ...
│   │   │   └── eyes/                     <-- Mắt nằm bên trong từng nhóm face để tự khóa đúng tuổi
│   │   │       ├── young eyes 001.png
│   │   │       └── ...
│   │   ├── Old face/
│   │   │   ├── old face 001.png
│   │   │   └── eyes/
│   │   │       └── old eyes 001.png
│   │   └── Hair/                         <-- (Tùy chọn) Nếu thêm folder tên "Hair", app tự hiện mục chọn Tóc!
│   └── Outfit/                           <-- Mỗi thư mục con bên trong là 1 Nghề / Chủ đề trang phục
│       ├── Police/
│       │   ├── police 001.png            (Áo/đồ chính)
│       │   └── police hat 001.png        (Từ khóa "hat / helmet / construction / cap" → tự xếp vào Mũ)
│       ├── Nurse/
│       │   ├── Nurse 001.png             (Áo chính)
│       │   ├── blouse doctor.png         (Từ khóa "blouse / doctor / overalls / safety / gile / vest / suit / blazer" → Lớp khoác ngoài)
│       │   ├── stethoscope.png           (Từ khóa "stethoscope / glasses / badge" → Phụ kiện)
│       │   └── Hand/                     <-- Thư mục tên "Hand" chứa tay khoanh theo mã da 001..004 (tự đè lên trên áo/ống nghe!)
│       │       ├── hand man 001.png
│       │       └── ...
│       └── Plumber - Electrician/
│           ├── Áo sơ mi caro 001.png
│           ├── overalls 001.png
│           ├── safety reflective 001.png
│           └── construction 001.png
└── Woman/                                <-- Nhánh Giới tính 2 (cấu trúc tương tự)
```

### Quy tắc đặt tên để Engine tự hiểu (rất quan trọng khi hướng dẫn họa sĩ / team):
1. **Mã màu da (`001`, `002`, `003`, `004`) đặt ở cuối tên file:** App tự đọc số cuối để **khóa đồng bộ `Body 00N` ↔ `Face 00N` ↔ `Hand 00N`** — tuyệt đối không bao giờ ghép lệch màu da.
2. **Mã màu đồng phục ↔ Mũ (`001` ↔ `001`):** Ví dụ `Army Soldier 001.png` đi với `Hat 001.png` → khi bật `Match uniform ↔ hat color`, app chỉ ghép đúng bộ màu khớp nhau.
3. **Phân loại tự động trong thư mục nghề (`Outfit/<Tên nghề>/`):**
   - **Mũ / Nón:** tên chứa `hat`, `helmet`, `construction`, `cap`.
   - **Lớp khoác ngoài (Outer):** tên chứa `overalls`, `safety`, `reflective`, `gile`, `vest`, `blouse` hoặc đúng tên `doctor`, `suit`, `blazer`.
   - **Phụ kiện (Accessory):** tên chứa `stethoscope`, `glasses`, `badge`.
   - **Áo/Đồ chính (Base Outfit):** toàn bộ các file PNG còn lại. *(Nếu một nghề chỉ có yếm/áo phản quang mà thiếu áo lót bên trong, app tự mượn áo nền từ `Casual` / `Truck driver` để không bị hở ngực.)*
4. **Thứ tự chồng lớp (Z-Order) chuẩn tự động từ dưới lên trên:**
   `1. Body → 2. Face → 3. Eyes → 4. Hair (nếu có) → 5. Base Outfit → 6. Outer Layer → 7. Accessory → 8. Hand (nếu nghề có Hand) → 9. Hat / Helmet`

---

## Phần 2: Gắn Folder & Phối Thử Biến Thể Trong Compositor

### Bước 1: Mở Clipart Variant Studio
- Mở ứng dụng **Compositor** (`/Applications/Compositor.app`).
- Trên thanh menu ngang phía trên cùng bên trong cửa sổ:
  - Bấm nút **`Clipart`** (góc trên bên phải), **hoặc**
  - Chọn menu **`POD › Clipart Variant Studio…`**.

### Bước 2: Gắn thư mục Clipart
- Bấm nút **`Choose Folder…`** ở góc trên phải hộp thoại.
- Chọn **thư mục gốc** chứa bộ clipart (ví dụ: `<CLIPART_PACK>`) → bấm **Open**.
- App sẽ quét trong `< 0.2 giây`, hiện tổng số file và kích thước chuẩn (ví dụ: `222 assets · 2000×2000 px`), đồng thời **tự ghi nhớ đường dẫn này** cho các lần mở sau.

### Bước 3: Kiểm tra & phối thử nhân vật ở tab `Customize`
1. Ở cột bên phải, lần lượt chọn:
   - **`Gender`** (`Man` / `Woman`)
   - **`Skin Tone`** (`001` / `002` / `003` / `004`) — quan sát cả thân, mặt và tay tự đổi màu đồng bộ.
   - **`Age / Face`** (`Young` / `Old`) và **`Eyes`** (chỉ hiện đúng mắt theo độ tuổi).
   - **`Job / Outfit`** → chọn **`Base Outfit`**, **`Outer Layer`**, **`Accessory`**, **`Hat / Helmet`**.
2. Kiểm tra trực quan ở khung bên trái:
   - Đổi nền **`Checker` / `White` / `Dark`** để soi kỹ viền áo/mũ trên cả nền áo sáng lẫn áo tối.
   - Bấm **`Randomize`** để xoay nhanh nhiều tổ hợp kiểm tra độ khớp.
   - Quan sát dải **`Z-Order Stack (Bottom → Top)`** ở đáy khung xem trước để chắc chắn thứ tự lớp đúng.
3. Kiểm tra tự động căn kích thước (Auto-Fit):
   - Luôn để bật **`Anatomical Auto-Fit (Head ↔ Hat & Torso)`** (tự đo bề rộng sọ, đường lông mày, đỉnh cằm để scale mũ vừa khít, không cắt lông mày, không phình đầu) và **`Scrub stray dust pixels above torso`** (tự xóa các chấm rác trôi nổi trên trán nếu file áo gốc bị bẩn).
   - Nếu có mũ mới cần tinh chỉnh nhẹ theo gu thẩm mỹ, kéo 2 thanh **`Hat Scale`** (`80%–120%`) và **`Hat Y`** (`±80 px`).
4. **Nếu cần chỉnh sửa tay sâu hơn (thêm tóc, thêm chữ Job Title, chỉnh màu, hiệu ứng):**
   - Bấm **`Load Layered into Canvas`** (góc dưới phải).
   - App mở ra một **tab Compositor mới (300 DPI)** với đầy đủ từng mảnh là **1 layer riêng biệt**, giữ nguyên transform Auto-Fit không phá hủy để bạn tự do chỉnh bằng công cụ Move (`V`), thêm Text (`T`), hoặc kiểm tra màu in bằng **`Proof` / `Gamut` / `TAC 300%` / `DTG α`**.

---

## Phần 3: Tạo & Xuất Hàng Loạt Nhiều Biến Thể (`Batch Export`)

Chuyển sang tab **`Batch Export`** (hoặc vào thẳng từ menu **`File › Batch Export Clipart Combinations…`**).

### Bước 1: Chọn Phạm Vi Tổ Hợp (`1. Combination Scope`)
- **`Current Job`**: Xuất toàn bộ biến thể của **1 nghề đang chọn** (ví dụ chỉ xuất nghề `Police` của Nam — rất gọn để chạy thử hoặc làm từng listing theo nghề).
- **`All Jobs (This Gender)`**: Xuất toàn bộ **8 nghề** của Nam (hoặc Nữ).
- **`All Genders & All Jobs`**: Xuất **toàn bộ thư viện** (Nam + Nữ × 8 nghề).
- Kiểm tra số lượng tổ hợp hiển thị góc trên phải (tính tức thì):
  - Tick bỏ bớt các lựa chọn không cần thiết để khống chế số file (ví dụ: bỏ chọn `No hat` nếu chỉ muốn nhân vật có mũ; bật **`Match uniform ↔ hat color`** để không ghép lộn màu mũ).

### Bước 2: Thiết Lập Định Dạng, Màu Sắc & In Ấn (`2. File Type, Color & Print Settings`)

Chọn đúng cấu hình theo kênh bán / máy in POD của bạn:

| Mục đích sử dụng | Format | Color | Cài đặt chi tiết khuyến nghị |
| :--- | :--- | :--- | :--- |
| **Áo thun DTG / DTF / Customily / Teeinblue / Etsy Clipart** | **`PNG`** | `sRGB` | `DTG Alpha`: **`Keep Smooth`** (nếu bán clipart/upload Customily) hoặc **`Hard Edge (DTG Safe)`** / **`45° Halftone Dots (45 LPI)`** (nếu gửi thẳng xưởng in áo tối màu). `Size`: `Original (2000 px)` hoặc `3000–4000 px`. `DPI`: **`300 DPI`**. |
| **In Offset / Decal / Poster / Bao bì xưởng in CMYK** | **`TIFF`** hoặc **`PDF`** | **`CMYK (Print)`** | Chọn **`ICC Profile`**: `FOGRA39 300%` (xưởng VN/Châu Âu) hoặc `GRACoL 2013` (xưởng Mỹ). Bật **`TAC ≤ 300%`** và **`Lock 100% K`**. `Background`: `White`. `DPI`: **`300 DPI`**. |
| **Ảnh Mockup / Catalog xem nhanh / Upload web nhẹ** | **`JPEG`** | `sRGB` | `Quality`: `90–95%`, `Background`: `White` hoặc `Black`, `Size`: `1500 px`, `DPI`: `150` hoặc `300 DPI`. |

### Bước 3: Chọn Số Lượng & Tổ Chức Thư Mục
- **`Quantity`**:
  - Chọn **`All`** để xuất toàn bộ tổ hợp hợp lệ.
  - Hoặc chọn **`25 / 50 / 100 / 250 / 500 / 1,000`** + tick **`Shuffle sample`** nếu bạn chỉ cần lấy ra một bộ mẫu đa dạng (ví dụ 100 nhân vật ngẫu nhiên đủ màu da/nghề để đăng gói clipart Etsy).
- Tick **`Organize in Gender/Job folders`**: Tự động phân loại gọn gàng thành `Man/Police/...`, `Woman/Nurse/...` (tránh dồn hàng nghìn file vào 1 thư mục).
- Tick **`Export manifest.csv`**: Xuất kèm file bảng Excel/CSV liệt kê tên file, thư mục, màu da, tuổi, mắt, nghề, áo, mũ, kích thước, DPI, hệ màu — dùng cực tiện để import dữ liệu hàng loạt lên shop POD.

### Bước 4: Bấm Xuất & Theo Dõi
- Bấm nút xanh **`Export … Files…`** → chọn thư mục đích (có thể bấm `New Folder` tạo thư mục mới) → bấm **`Export Here`**.
- Theo dõi thanh tiến độ phía dưới; có thể bấm **`Stop Export`** bất cứ lúc nào (các file đã xuất vẫn giữ nguyên vẹn).
- Khi hoàn tất, Finder tự động mở thẳng tới thư mục kết quả.

---

## Phần 4: Checklist Kiểm Tra Nhanh Trước Khi Bàn Giao Cho Xưởng / Khách
1. Mở ngẫu nhiên 3–5 file vừa xuất trong **Preview** hoặc kéo lại vào **Compositor**:
   - Đã đúng màu da đồng bộ (Body = Face = Hand)?
   - Mũ có cắt lông mày hay bị lệch tâm không? (Kiểm tra đã bật `Anatomical Auto-Fit` chưa).
   - Nếu in áo tối màu DTG/DTF: mở thử 1 file trong Compositor và bấm nút **`DTG α`** trên thanh trên — không còn mảng hồng neon xung quanh biên là đạt chuẩn.
   - Nếu in CMYK: kiểm tra bằng `Get Info` (`⌘I`) xác nhận Color Space là **CMYK**, Resolution **300 DPI**, và đã nhúng đúng ICC Profile.

---

## Phần 5: Làm Việc Trực Tiếp Từ Google Drive (Không Tốn Ổ Cứng Mac)

### Cách A — Dùng Google Drive Stream (Khuyên dùng cho team)
1. Cài Google Drive for Desktop 1 lần duy nhất bằng lệnh Terminal:
   ```zsh
   brew install --cask google-drive
   ```
2. Đăng nhập Google Drive (mặc định ở chế độ **Stream files** — chỉ stream tạm, không tải cả ổ về Mac).
3. Mở **Compositor → `Clipart`**: nút **`Drive Stream`** sẽ tự xuất hiện trên góc trên phải — bấm 1 chạm là mở thẳng `My Drive` để chọn folder clipart và chọn luôn folder đích trên Drive để xuất thẳng lên mây!

### Cách B — Dán trực tiếp Link Folder Google Drive trong Compositor (`Drive Link`)
1. Mở **Compositor → `Clipart`** → bấm nút **`Drive Link`** ở thanh trên.
2. Dán link folder Google Drive (`https://drive.google.com/drive/folders/...`) → bấm **`Fetch & Open`**.
3. Sau khi xuất xong, bấm nút **`Clear <dung lượng>`** ngay trên thanh trên để xóa sạch bộ nhớ đệm tạm và trả lại 100% dung lượng SSD.

### Cách C — Tự động hóa hàng loạt nhiều Task từ Google Drive / Google Sheets (Tự xóa file tạm)
- Dùng mẫu bảng task tại `pod/drive_tasks_template.csv` (import lên Google Sheets, điền danh sách task + link Drive nguồn/đích, rồi tải CSV hoặc đưa trực tiếp trong chat cho AI chạy).
- Hoặc chạy trực tiếp 1 lệnh cho 1 hoặc hàng chục task (tải tạm → ghép Auto-Fit 300 DPI → upload ngược lên Google Drive đích → **tự xóa file tạm ngay sau mỗi task**):
  ```zsh
  python3 <STUDIO_ROOT>/pod/drive_batch_pipeline.py \
    --task-name Police_Batch_01 \
    --source-drive "https://drive.google.com/drive/folders/<SOURCE_ID>" \
    --output-drive "https://drive.google.com/drive/folders/<OUTPUT_ID>" \
    --gender Man --job Police --dpi 300 --limit 50 --shuffle
  ```
- Chạy hàng loạt nhiều task từ file CSV:
  ```zsh
  python3 <STUDIO_ROOT>/pod/drive_batch_pipeline.py \
    --tasks-csv <STUDIO_ROOT>/pod/drive_tasks_template.csv
  ```
