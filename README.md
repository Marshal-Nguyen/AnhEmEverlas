<div align="center">

<img src="Compositor/Assets.xcassets/AppIcon.appiconset/app-icon-512.png" width="148" height="148" alt="AnhEmEverlas App Icon" />

# AnhEmEverlas

**Studio thiết kế ảnh, ghép Clipart đa biến thể, tự động hóa POD bằng AI & xuất Adobe Photoshop `.psd` chuẩn in ấn 300 DPI.**

![Desktop](https://img.shields.io/badge/Desktop%20App-macOS%20Apple%20Silicon-111827?style=for-the-badge&logo=apple&logoColor=white)
![Studio](https://img.shields.io/badge/AI%20Studio%20Engine-Windows%20%26%20macOS-4F46E5?style=for-the-badge)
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
        <li><strong>Đọc động không giới hạn (Schema-Free)</strong>: Tự nhận diện mọi cấu trúc thư mục clipart (1–30+ lớp thuộc tính, thư mục lồng nhau, thư mục dùng chung) mà không fix cứng cấu trúc.</li>
        <li><strong>Google Drive Stream đa tài khoản</strong>: Tự quét các tài khoản Drive đã gắn trên máy (hỗ trợ cả <em>My Drive</em>, <em>Drive của tôi</em>, <em>Shared drives</em>, <em>Bộ nhớ dùng chung</em>), kéo-thả thư mục hoặc dán link Drive trực tiếp.</li>
        <li><strong>Anatomical Auto-Fit &amp; Lọc bụi pixel</strong>: Tự cân chỉnh tỷ lệ mũ/tóc/trang phục theo giải phẫu và dọn pixel rác tự động.</li>
        <li><strong>Đồng bộ mã &amp; Xuất hàng loạt 300 DPI</strong>: Khóa nhóm đồng bộ (<code>Link A/B/C</code>), chỉnh Z-Order, <code>Load Layered into Canvas</code>, và Batch Export sang PNG / TIFF / PDF / JPEG kèm <code>manifest.csv</code> động.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🎨 POD, CMYK &amp; DTG Print Studio</h3>
      <ul>
        <li><strong>Thanh công cụ POD Quick Strip</strong>: Bật/tắt tức thì trên thanh menu cửa sổ kiểu Photoshop (<code>File • Edit • Image • Layer • Select • Filter • View • POD</code>).</li>
        <li><strong>CMYK Soft-Proof &amp; Gamut Warning</strong>: Mô phỏng màu in thực tế qua 6 hồ sơ ICC chuẩn quốc tế (FOGRA39, PSO v3, GRACoL 2013, SWOP 2013) và khoanh vùng màu vượt dải in.</li>
        <li><strong>Bản đồ mực TAC% &amp; Khóa đen 100% K</strong>: Cảnh báo vùng tổng mực vượt ngưỡng (240%–320%) và ép chữ đen thuần K sắc nét.</li>
        <li><strong>Chuẩn hóa in áo DTG / DTF</strong>: Cảnh báo vùng bán trong suốt (<code>DTG α</code>), xuất <strong>Hard Edge</strong> sạch viền nền trắng và lưới hạt <strong>45° Halftone</strong> tùy chỉnh LPI.</li>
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
      <h3>🤖 AI Automation &amp; Local MCP Control (v1.8.1)</h3>
      <ul>
        <li><strong>Tích hợp sẵn Local MCP Server (<code>compositor-mcp</code>)</strong>: AI (Antigravity, ChatGPT/Codex, Claude Desktop, Claude Code) điều khiển trực tiếp <strong>AnhEmEverlas</strong> theo thời gian thực ngay trong lịch sử Undo — mở/tạo dự án, thêm layer/text/shape, vẽ, chỉnh mask/filter, xem preview và xuất file. Bật tại <em>Settings → General → Allow MCP control</em> (chi tiết: <a href="docs/mcp.md">docs/mcp.md</a>).</li>
        <li><strong>Kéo task &amp; ảnh gốc từ Lark Base (<code>studio/pod/lark_fetch.py</code>)</strong>: Lấy 100% nội dung các cột + tải trọn ảnh gốc Attachment trong ~1.5 giây qua Lark Open API (hỗ trợ cả Base bên ngoài &amp; link rút gọn <code>/record/…</code>).</li>
        <li><strong>Xuất <code>.PSD</code>, tách kính v3 &amp; CMYK đa nền tảng</strong>: <code>comp_to_psd.py</code>, <code>matte_ai_acrylic_ornament.py</code> và <code>pod_preflight.py</code> chạy mượt trên cả Windows &amp; macOS kèm sổ tay QA (<code>GEMINI.md</code>, <code>SKILL TÁCH DS</code>, <code>lessons-learned.md</code>).</li>
      </ul>
    </td>
  </tr>
</table>

---

## 🛠️ Chi tiết bộ công cụ đồ họa & hậu kỳ

### 🧱 Hệ thống Layer, Mask & Hiệu ứng GPU
- Layer, Folder, Layer Mask, Clipping Mask, Folder Mask, đầy đủ Blend Mode, Adjustment Layers (Curves, Levels, Hue/Saturation, Exposure, Gradient Map, Color Balance, Black & White, Grain, Invert) và GPU Layer Effects (Stroke, Drop Shadow, Inner Shadow, Glow, Color Overlay) chỉnh sửa không phá hủy.
- Chọn vùng & tách nền thông minh: **Select Subject**, **Remove Background**, Magic Wand/Object, Lasso, Color Range, Expand/Contract/Feather và **Content-Aware Fill**.
- Bộ lọc hậu kỳ: **Camera Raw**, Gaussian/Motion/Progressive Blur, Sharpen, Reduce Noise, Bloom/Glow, Lens Effects, Volumetric Light, Rim Light, Lens Correction.

### 📐 Bố cục chính xác, Retouch & Đa định dạng
- Biến đổi không giảm chất lượng ảnh gốc (move, scale, rotate, flip, free distort), thước đo (`⌘R`), đường gióng (Guides), lưới bố cục (Grid), Snap, hiển thị khoảng cách pixel (`Distances`), Align & Distribute.
- **Brush & Eraser** hỗ trợ lực nhấn bảng vẽ, **Spot Healing Brush**, **Clone Stamp**, **Blur**, **Gradient**, **Shape** & **Type Tool** giữ nguyên chỉnh sửa vector/văn bản.
- Đa dự án theo **Tab**, **Search Commands (`⌘F`)**, toàn màn hình tập trung (`F`), **Navigator** từ 300%, lưới pixel từ 800%, nhập & xuất **PSD, PSB, PNG (8/16-bit), JPEG, TIFF (RGB/CMYK), PDF, HEIC, WebP, SVG, Camera RAW, EXR (HDR), GIF động (timeline)** và **Channel Pack**.

---

<div align="center">
  <sub>Built for creative speed &amp; production precision · <strong>AnhEmEverlas</strong></sub>
</div>
