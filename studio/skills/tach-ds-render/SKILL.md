---
name: tach-ds-render
description: Pro DS Hybrid Workflow ("SKILL TÁCH DS") — Use the active agent's native AI image generator (Gemini / Codex) with reference images attached to extract flat high-res designs, generate matching new style variants, and render ref-faithful mockups BEFORE matting & layering in AnhEmEverlas / Photoshop (.psd). Never fall back to flat 2D procedural Python drawings for 3D/textured artwork.
---

# SKILL TÁCH DS — Pro DS Hybrid Render & Layer Assembly Workflow

Use this workflow whenever a POD task includes reference photos (Etsy/Lark/Pinterest) containing 3D/textured/glitter/metallic/painted artwork, multi-design ornaments, or lifestyle mockups.

---

## Core Rule: Division of Labor (AI Renders Art · Studio/Python Handles Precision Assembly)

1. **AI Image Model (Built-in Gemini `image-generator` / Codex Image Gen) owns ART & MATERIALITY:**
   - Extracting flat, clean design assets from a busy reference mockup photo (`Tách DS`).
   - Creating new variants in the EXACT same 3D/material style (e.g., adding a 10th *1st Christmas* shape matching 9 reference shapes).
   - Rendering photorealistic mockups that faithfully match the reference lighting, folds, shadows, tree bokeh, and optical bling.
2. **AnhEmEverlas / Python (`studio/pod/`) owns TECHNICAL PRECISION:**
   - Clean background matting with color decontamination (`matte_solid_bg` / pure-black glass matting) — verified at **200%–300% zoom over BOTH `#F5F7FA` white and `#05070A` black**.
   - Removing sample names cleanly to produce fulfillment Blank Frames (`Clipart_Pack/`).
   - Assembling authentic Drive clipart with exact source-PSD coordinates (`Left.psd` / `Right.psd`) in **modular per-part Layer Groups** (`Shadow`, `Body`, `Outfit`, `Face`, `Eyes`, `Hair`).
   - Crisp 300 DPI typography, layout alignment, CMYK preflight, and multi-layer `.comp` + Adobe Photoshop `.psd` export (`comp_to_psd.py`).

---

## Hard Guardrails (NEVER Violate)

1. **NEVER Fall Back to Procedural 2D Code for 3D/Textured/Organic Art:**
   - Do **NOT** replace 3D candy-cane glass, gold glitter, faceted jewels, organic cowhide/leopard textiles, floral tooled leather, or painted botanicals with PIL/Python 2D math shapes (produces flat *"thuần 2D, nhựa nhựa"* output rejected by DS QA).
   - If the active agent's image generator hits a temporary quota cap (`HTTP 429`), **STOP and report the quota pause cleanly to the user** (or ask which model/session should finish the remaining renders) rather than silently shipping procedural 2D substitutes.
2. **NEVER Pack 5–10 Intricate Items into One Low-Res Sheet and Lanczos-Upscale 3×:**
   - Rendering 5 ornaments in one `1376×768` sheet gives only `~380 px` per ornament — stretching 3× to `1200×1200` makes print files blurry (*"nhìn nhỏ thì đẹp, phóng to thì mờ"*).
   - **Rule:** Render **1 item (or at most 2 large items) per high-resolution frame** so each extracted artwork is already near print resolution (`≥ 900–1200+ px` native) before any minimal sharpening/upscaling.
3. **Always Condition on the Reference Image Directly:**
   - Attach/pass the user's exact reference image into the AI image generator so the model preserves the exact material richness (metallic gold trim, glitter grain, bevel highlights, color palette, proportions).

---

## Standard 4-Step Execution Playbook

### Step 1 — `TÁCH DS` (Reference-Conditioned Flat Extraction)
- Pass the reference image to the built-in image generator (Gemini / Codex) with these exact constraints:
  - **Flat front-facing 2D print-ready layout** (zero perspective tilt, zero hanging cords, zero tree branches/shadows).
  - **Pure solid `#FFFFFF` white background** (for opaque/gold-rimmed designs) OR **pure solid `#000000` black background** (ONLY when preserving translucent clear glass/crystal bevels).
  - **Preserve 100% of original 3D materiality**: exact gold metallic bevels, fine glitter shimmer, faceted ruby gems, glossy highlights, lush pine needles — NO flattening to 2D vector/cartoon!
  - **Blank-center or sample-name option**: request clean blank center for fulfillment templates, OR extract with sample name cleanly separated so names can be replaced in PSD.
  - **Resolution budget**: 1–2 designs per render (NEVER 5–10 tiny items squeezed into one image).

### Step 2 — Generate Matching New Variants (Style-Anchored)
- When the brief adds new shapes/designs (e.g., *"9 mẫu ref + 1 mẫu 1st Christmas"*):
  - Pass a Step 1 extracted flat image as the **style anchor** to the image generator so the new shape inherits the **exact same 3D material, bevel thickness, gold glitter grain, and lighting**.

### Step 3 — Clean Matting, Modular Layering & `.psd` Export
- **Topological Solid-Body Matting (NEVER Global Luminance Knockout)**:
  - For glossy white, cream, metallic, or clear-acrylic items rendered on `#FFFFFF`, use `studio/pod/matte_ai_acrylic_ornament.py` (strict border flood-fill `sat <= 7, min_rgb >= 245` + **BFS exterior-distance bevel guard `ext_dist >= 85 px`** @ 2048px + narrow 2 px fringe color decontamination). This protects **100% of glossy white specular highlights** inside stripes and outer acrylic bevel rims from black pitting or punched holes, while preserving translucent crystal hanging-tab bridges.
  - When rendering pure-white/clear-glass items from scratch where the prompt allows, prefer a **solid contrasting flat studio backdrop** (e.g., cobalt blue `#1B4FD8` or dark charcoal `#181C24`, never colliding with art colors) so white specular glints separate cleanly from the background.
  - Never paste chunky procedural PIL starbursts over photorealistic 3D AI renders (keep optional bling hidden or ultra-subtle on a separate toggleable layer).
- Assemble into `AnhEmEverlas` `.comp` + Adobe Photoshop `.psd` via `studio/pod/comp_to_psd.py`:
  - Separate every editable element into its own movable layer / Layer Group (`BG`, `Border`, `Frame`, per-part `Clipart`, `Custom_Names`, `Quotes`, `Bling`).
- Run mandatory **200%–400% Dual-Backdrop & Outer-Bevel Macro Visual QA** (`#F5F7FA` white & `#000000`/`#05070A` black) inspecting curved outer bevels, hanging tabs, and glossy white highlights before sign-off.

### Step 3b — Typography Lockup, 3-Tier Focal Hierarchy (`Chính – Phụ`) & Tactile Title Effects
- **Commercial POD Font Discovery**: Pull authentic commercial POD `.ttf`/`.otf` fonts from the mounted DS font pool (never default to plain OS system fonts for hero quotes/names), and copy the exact custom-name `.ttf`/`.otf` into the task root folder for PS/Customall.
- **Strict 3-Tier Visual Hierarchy (`Có nhấn, có chính phụ rõ ràng`)**:
  - **Tier 1 (Chính)**: Hero custom clipart (~50%–54% canvas height) + display title + main focal phrase (1 unified punchy accent color, spanning nearly full safe width).
  - **Tier 2 (Phụ)**: Compact supporting serif/slab setup lines (`2.8×–3.8×` smaller than hero script words, tight cohesive leading — never loose floating lines) + slim prop/bench + legible custom names.
  - **Tier 3 (Nền/Khung)**: Slim 6%–8% edge-hugging border bleeding off edges; toggle non-essential secondary props hidden inside `.psd` if they crowd Tier 1.
- **Tactile Title Effects (`Effect Title`)**: Always render hero display titles with sculpted 3D bevel, warm tonal depth, cohesive double-rim outline, and rich material texture (cowhide/leather/gold-glitter/enamel/foil) faithful to the reference — never flat single-stroke text.

### Step 4 — Ref-Faithful 7-Shot Mockup Gallery (`MK/`), Customall `PREVIEW.jpg` & Lean Handoff
- **Cross-Mockup Design & Model Consistency (CRITICAL)**:
  - Always condition lifestyle AI mockups **strictly on our finished `TP/<RecordID> Sample.png`** (never pass a different-border RnD ref that overwrites our finished border!). Keep the **same human models & outfits** consistent across `ADS.jpg` / `MK-DF.jpg` and secondary lifestyle shots (`MK-3.jpg`).
- **Standard Lean DS + PS + Customall Handoff Structure**:
  - Root: `<Product Type>.psd` (with hidden `safe zone` guide group + top `custom` / `custom name` group) + exact `<CustomNameFont>.ttf`/`.otf` for Customall font upload!
  - `TP/`: `File in.png` (clean fulfillment blank) + `<RecordID> Sample.png` (full sample).
  - `MK/` (`1200×1200`): `ADS.jpg` (hero + `"CUSTOMIZE YOUR DESIGN"` badge), `MK-DF.jpg` (exact same hero, NO badge), `MK-1.jpg` (angled bed/scene), `MK-2.jpg` (full flat upright scale ref), `MK-3.jpg` (cozy lifestyle with same models), `MK-review.jpg` (realistic top-down review flat-lay), and **`PREVIEW.jpg` (BLANK product mockup with NO clipart & NO custom names — used by Customall for live customer preview!)**.
- **Edge-Hugging Borders & Massive Hero Proportions**:
  - Keep decorative borders slim (6%–8% outer perimeter, bleeding off edges) so hero personalized clipart reaches **50%–54% of canvas height** and stays bold and legible in tiny mobile ad thumbnails. Keep non-essential secondary clutter hidden/optional in the `.psd`.
