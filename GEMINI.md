# AnhEmEverlas — Portable Cross-Platform Rules (Windows & macOS)

> **100% Self-Contained & Cross-Platform:** Open this repository on **Windows or macOS** in any AI IDE (Antigravity, Gemini CLI, Cursor, Claude Code, Codex). All POD/VFX/Retouching/DS-Handoff rules, Python engines (`studio/pod/`), 6 CMYK ICC profiles (`studio/icc-profiles/`), skills (`studio/skills/`), and engineering lessons (`studio/memory/lessons-learned.md`) travel together inside this repo.

Before modifying code or producing POD/Photoshop artwork, read:
1. `studio/skills/lark-pod-autopilot/SKILL.md` (**Lark POD Hybrid Autopilot** — Master 5-Stage End-to-End Playbook triggered automatically on any Lark task link, combining Lark API + `SKILL TÁCH DS` + Python + live `anhemeverlas` MCP!)
2. `studio/skills/tach-ds-render/SKILL.md` (**SKILL TÁCH DS** — AI-First Reference Render & Ref-Faithful Mockup Workflow for Gemini & Codex)
3. `studio/memory/lessons-learned.md` (Lessons 1–19)
4. `studio/CONTEXT.md` & `studio/GUIDE_CLIPART_VARIANT_SOP.md`

---

## Mandatory Project Directives

### 1. Adversarial Visual QA Before Delivery
Never deliver a cutout, composite, template, or mockup after inspecting only a small thumbnail or a single dark/local crop:
- Inspect cutouts over **BOTH bright white (`#F5F7FA`) and jet black (`#05070A`)** at **200%–300% zoom**.
- Check semantic diff integrity on neural cutouts (zero holes/bites on heads, limbs, or metallic surfaces).
- Verify physical lighting & depth logic (motivated backlight, aerial perspective, zero baked wall-glow spill, zero uniform eroded rim-halo outlines).
- Inspect real final rendered outputs (`TP-*`, `MK-*`, `.psd`) rather than partial previews.

### 2. Schema-Free Dynamic Data Ingestion
Never hardcode fixed slot counts, folder names, or rigid attribute schemas for any clipart, template, batch, or CSV ingestion feature. Always discover structure dynamically from input data.

### 3. Authentic Full-Res Sources & Pro Retouching for Overlapping Cutouts
- **Never guess artwork from tiny thumbnails**: Always fetch full-resolution originals first (`python3 studio/pod/lark_fetch.py <URL|RECORD_ID>`) and reuse authentic transparent PNGs directly.
- **No raw luminance thresholding on overlapping fine details**: When separating fingers, hands, limbs, or accessories over same-hue backgrounds, trace **4× supersampled smooth vector Pen-Tool curves (`Catmull-Rom`/Bezier)** from a 5× coordinate grid, apply an authentic **~1px Edge-Ink contour brush** sampled from a clean white-background region, and verify at **300% zoom over BOTH `#F5F7FA` white and `#05070A` black**.
- **Tight-Crop Anatomical Landmarks**: Always measure head center, head width, and torso height on tight figure crops (excluding raised limbs), NEVER on padded full canvases.
- **AI-First Art Rendering (`SKILL TÁCH DS`) & Topological Solid-Body Matting — ZERO 2D-Code Fallback for 3D/Textured Art**: Always use the active AI agent's built-in image generator (Gemini / Codex — no extra `.env` keys needed) conditioned directly on the reference photo to extract flat high-res designs (**max 1–2 detailed items per high-res render**, never 5–10 tiny crops Lanczos-upscaled 3×), generate style-matched new variants, and render ref-faithful mockups. Use `AnhEmEverlas`/Python strictly for precision matting (`studio/pod/matte_ai_acrylic_ornament.py` — **never global luminance knockout**; enforce BFS exterior-distance bevel guard so 100% of glossy white highlights & outer acrylic rims stay unbroken, verified at **300%–400% macro zoom on `#000000` black**, with zero chunky fake PIL starbursts), blank-frame prep, modular per-part clipart assembly, crisp 300 DPI typography, and layered `.psd` export. **NEVER** fall back to procedural 2D PIL/SDF code for 3D/glitter/organic art when image-gen quota runs out — pause and inform the user cleanly instead.
- **Native 300 DPI Molded-Acrylic Continuity (For Structural Vector/Glass Masks)**: When rendering structural acrylic clear-glass rims or hanging-loop cutouts (`studio/pod/acrylic_mold_sdf.py`), fuse hanging loops and intersecting joints into ONE continuous SDF via `smin` smooth-union, flood-fill enclosed silhouette pinholes, and verify **200% zoom right on the hanging loop & fused joints** over both `#F5F7FA` white and `#05070A` black.

### 4. DS-Ready Photoshop `.psd` Handoff & Approval-Gated Packaging
- **Genuine Adobe Photoshop `.psd` from Draft 1**: Export real multi-layer `.psd` files via `studio/pod/comp_to_psd.py` (or the app's 1-click `Export PSD` / `⇧⌘P`), keeping EVERY character sub-part (`Shadow`, `Body`, `Sneakers`, `Jeans`, `Tshirt`, `Face`, `Eyes`, `Hair`), nameplate, border, and prop as **separate editable sub-layers inside Layer Groups** (never baked into one monolithic character PNG). Always calibrate part transforms directly from official artist source PSDs (`Left.psd` / `Right.psd`), verify multi-person hugging anatomy & 300% ear/hairline fit, and use real commercial illustrated artwork (never crude PIL blobs) for organic textile borders & painted props.
- **Modular Extra Poses for Variable-Count Designs (2–6 people)**: Proactively include extra center/filler poses (relaxed tucked arms, hug left, hug right) as both standalone transparent 300 DPI PNGs and toggleable layers in the master `.psd`.
- **Clean DS Folder Layout**: `DS *.psd`, `MK *.psd`, `ADS.jpg`, `MK/`, `TP/`, `Clipart_Pack/`, `Ref_Lark_Originals/`, `QA/`, `README_DS_CHECKLIST.txt`.
- **Review First, Zip Only When Asked**: Present QA proofs for user review first; ONLY pack/deliver a `.zip` when the user explicitly requests delivery, and version updated archives (`_v1.zip`, `_v2.zip`) instead of silently overwriting.

### 5. Cross-Platform Python Studio (`studio/pod/`)
- On **Windows, macOS, and Linux**, use `studio/pod/platform_utils.py` for dynamic font/Drive/path resolution, `studio/pod/pod_preflight.py` (auto-uses Pillow `ImageCms`/LittleCMS2 on Windows & Linux, Apple ColorSync on macOS), `studio/pod/comp_to_psd.py`, and `studio/pod/lark_fetch.py`.
- Keep local credentials strictly in `.env` (gitignored — never commit secrets or customer assets).
