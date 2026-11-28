<div align="center">

<img src="Compositor/Assets.xcassets/AppIcon.appiconset/app-icon-512.png" width="148" height="148" alt="AnhEmEverlas App Icon" />

# AnhEmEverlas

**Studio thiết kế ảnh, ghép Clipart đa biến thể & chuẩn hóa in ấn POD / Photoshop `.psd` chuyên nghiệp trên macOS.**

![Platform](https://img.shields.io/badge/Platform-macOS%20Apple%20Silicon-111827?style=for-the-badge&logo=apple&logoColor=white)
![Engine](https://img.shields.io/badge/GPU-Metal%20%26%20CoreImage-4F46E5?style=for-the-badge)
![Print](https://img.shields.io/badge/Print-300%20DPI%20CMYK%20%26%20DTG-059669?style=for-the-badge)
![Format](https://img.shields.io/badge/Export-1--Click%20Photoshop%20.PSD-0284C7?style=for-the-badge)

</div>

---

## ✨ Tính năng nổi bật

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🧩 Universal Dynamic Clipart Studio</h3>
      <ul>
        <li><strong>Đọc động không giới hạn (Schema-Free)</strong>: Tự động nhận diện mọi cấu trúc thư mục clipart (1–30+ lớp thuộc tính, thư mục lồng nhau, thư mục dùng chung) mà không cố định cấu trúc.</li>
        <li><strong>Tích hợp Google Drive Stream đa tài khoản</strong>: Tự quét các tài khoản Drive đã gắn trên máy (hỗ trợ cả <em>My Drive</em>, <em>Drive của tôi</em>, <em>Shared drives</em>, <em>Bộ nhớ dùng chung</em>), kéo-thả thư mục hoặc dán link Drive trực tiếp.</li>
        <li><strong>Anatomical Auto-Fit &amp; Lọc bụi pixel</strong>: Tự cân chỉnh tỷ lệ mũ/tóc/trang phục theo giải phẫu và dọn pixel rác tự động.</li>
        <li><strong>Đồng bộ mã &amp; Xuất hàng loạt 300 DPI</strong>: Hỗ trợ khóa nhóm đồng bộ (<code>Link A/B/C</code>), chỉnh Z-Order, <code>Load Layered into Canvas</code>, và Batch Export sang PNG / TIFF / PDF / JPEG kèm <code>manifest.csv</code> động.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🎨 POD, CMYK &amp; DTG Print Studio</h3>
      <ul>
        <li><strong>Thanh công cụ POD Quick Strip</strong>: Bật/tắt tức thì ngay trên thanh menu cửa sổ kiểu Photoshop (<code>File • Edit • Image • Layer • Select • Filter • View • POD</code>).</li>
        <li><strong>CMYK Soft-Proof &amp; Gamut Warning</strong>: Mô phỏng màu in thực tế qua hồ sơ ICC (FOGRA39, PSO, GRACoL, SWOP…) và khoanh vùng màu vượt dải in.</li>
        <li><strong>Bản đồ mực TAC% &amp; Khóa đen 100% K</strong>: Cảnh báo vùng tổng mực vượt ngưỡng (240%–320%) theo thời gian thực trên GPU và ép chữ đen sắc nét.</li>
        <li><strong>Chuẩn hóa in áo DTG / DTF</strong>: Cảnh báo vùng bán trong suốt (<code>DTG α</code>), hỗ trợ xuất <strong>Hard Edge</strong> (sạch viền nền trắng) và lưới hạt <strong>45° Halftone</strong> tùy chỉnh LPI.</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>📄 Xuất &amp; Mở Adobe Photoshop (.PSD)</h3>
      <ul>
        <li><strong>Xuất <code>.PSD</code> chỉ với 1 click (<code>⇧⌘P</code>)</strong>: Nút <code>Export PSD</code> ngay trên thanh Quick Strip, menu <code>File</code>, menu <code>POD</code> và tab <code>PSD</code> trong <code>Export As…</code>.</li>
        <li><strong>Giữ trọn cấu trúc chỉnh sửa cho DS</strong>: Bảo toàn đầy đủ Layer, Folder Group, Mask, Clipping Mask, Blend Mode, Opacity, trạng thái ẩn/hiện, tên layer Unicode và độ phân giải 300 DPI.</li>
        <li><strong>Mở trực tiếp <code>.PSD</code> / <code>.PSB</code></strong>: Giữ nguyên artboard theo từng tab, group, mask, shape và text ngang có thể chỉnh sửa tiếp.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>⚡ Đồ họa, Tách nền &amp; Hậu kỳ GPU</h3>
      <ul>
        <li><strong>Hệ thống Layer &amp; Mask hoàn chỉnh</strong>: Layer, Folder, Layer Mask, Clipping Mask, Folder Mask, 27+ Blend Mode, GPU Layer Effects (Stroke, Drop Shadow, Glow, Overlay) chỉnh sửa không phá hủy.</li>
        <li><strong>Chọn vùng &amp; Tách chủ thể thông minh</strong>: Select Subject, Remove Background, Magic Wand/Object, Lasso, Color Range, Expand/Contract/Feather và Content-Aware Fill.</li>
        <li><strong>Chỉnh màu &amp; Hiệu ứng chuyên sâu</strong>: Camera Raw, Curves, Levels, Hue/Saturation, Gradient Map, Color Balance, Bloom/Glow, Lens Effects, Volumetric Light, Rim Light, Gaussian/Motion/Progressive Blur.</li>
      </ul>
    </td>
  </tr>
</table>

---

## 🛠️ Chi tiết bộ công cụ

### 📐 Biến đổi & Bố cục chính xác
- Di chuyển, phóng to/thu nhỏ, xoay, lật không giảm chất lượng ảnh gốc; hỗ trợ biến dạng tự do (`⌘`-kéo góc) và biến đổi đồng thời nhiều layer hoặc cả folder.
- Thước đo (`⌘R`), đường gióng (Guides), lưới bố cục (Grid), hít cạnh thông minh (Snap) và hiển thị khoảng cách từng pixel giữa các layer (`Distances`).
- Căn lề (Align), dàn đều (Distribute), cắt cúp (Crop theo tỷ lệ), đổi kích thước Canvas / Image và Trim tự động.

### 🖌️ Vẽ, Retouch & Typography
- **Brush & Eraser** hỗ trợ lực nhấn bút bảng vẽ, độ cứng, làm mượt nét; **Spot Healing Brush**, **Clone Stamp** (lấy mẫu 1 layer hoặc toàn bộ), **Blur**, **Gradient**, **Eyedropper**.
- **Shape & Type Tool**: Hình khối vector và khung văn bản nhiều dòng giữ nguyên khả năng chỉnh sửa trực tiếp (font, cỡ chữ, khoảng cách dòng/chữ, căn lề, dùng làm Clipping Mask).

### 🎞️ Đa định dạng & Làm việc đa dự án
- Làm việc song song nhiều dự án theo **Tab**, tìm nhanh mọi lệnh bằng **Search Commands (`⌘F`)**, chế độ toàn màn hình tập trung (`F`), cửa sổ **Navigator** thu nhỏ từ mức zoom 300%, và lưới pixel từ 800%.
- Nhập & xuất linh hoạt: **PSD, PSB, PNG (8/16-bit), JPEG, TIFF (RGB/CMYK), PDF chuẩn kích thước in, HEIC, WebP, SVG, Camera RAW, EXR (HDR), GIF động** (kèm thanh timeline chỉnh từng frame & tốc độ) và **Channel Pack**.
- Tương thích quy trình tự động hóa với AI Agent: cập nhật live ngay trên canvas khi file dự án thay đổi.

---

<div align="center">
  <sub>Built for creative speed &amp; production precision · <strong>AnhEmEverlas</strong></sub>
</div>
