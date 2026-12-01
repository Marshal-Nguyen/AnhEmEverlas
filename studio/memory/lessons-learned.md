# Compositor VFX Lessons Learned & Permanent Memory

This log captures the exact root causes of every defect encountered during our first Compositor VFX production run, and the permanent automated guardrails now enforced in `~/.gemini/GEMINI.md` (Directive 22), `skills/compositor-cinema-vfx/SKILL.md`, and `skills/compositor-cinema-vfx/scripts/playwright_audit.mjs`.

---

## Mistake Log & Root Causes

### 1. Silent `.comp` Manifest Rejection on Filter Layers
- **Symptom**: Compositor failed to load the `.comp` package silently without error dialog.
- **Root Cause**: Swift's synthesized `Codable` for `FilterLayerSettings` has 11 non-optional fields (`progressiveFrom`, `progressiveTo`, `progressiveRadial`, `progressiveInverted`, `bloomAmount`, `bloomRadius`, `rgbSplitDistance`, `rgbSplitBlur`, `rgbSplitAngle`, `rgbSplitRadial`, `rgbSplitReach`). Passing only `{"tonal": {...}}` throws `keyNotFound`.
- **Permanent Fix**: Always populate all 11 defaults via `base_filter_layer_settings(...)` and verify via `CHECK_1_SCHEMA_V22`.

### 2. Blurry / Washed-Out Typography & Distracting Default Guides
- **Symptom**: Canvas looked hazy/blurry with horizontal flare bars cutting across white titles, plus cyan alignment guides and a blue transform box covering the title.
- **Root Cause**: Placed strong GPU `Bloom / Glow` (`36%`) and low-threshold `Anamorphic Flare` (`88%`) ABOVE foreground typography layers, and checked only a Pillow preview (which skipped Compositor's GPU filters).
- **Permanent Fix**:
  - Always place all optical GPU filters (`Bloom`, `Lens Effects`, `Progressive Blur`, `RGB Split`) **BELOW** foreground typography folders (`CHECK_3_FILTER_ORDER_TEXT_CRISP`).
  - Keep Bloom gentle (`10–18%`), Anamorphic Flare high-threshold (`94–97%`), add `Sharpen` (Unsharp Mask), omit stray default guides, and set `activeLayerID` to a non-text group (`CHECK_6_CLEAN_CANVAS_UI`).

### 3. Artificial "Sticker Halo" Around Subject Silhouette
- **Symptom**: Thick uniform orange/cyan glowing outline wrapped around dark armor crevices, katana underside, and armpit gaps.
- **Root Cause**: Created a clipped `Linear Dodge (Add)` layer by eroding the subject mask uniformly (`MinFilter(15)`), then inspected only a small full-frame thumbnail.
- **Permanent Fix**: **NEVER** fabricate rim light by uniformly eroding a mask (`CHECK_2_NO_STICKER_HALO`). Preserve real studio/directional rim light or use true motivated directional light wrap only where a bright background touches an edge.

### 4. Backlight & Atmospheric Depth Physics Contradiction
- **Symptom**: A colossal blazing Solar Eclipse sat behind the hero, yet the air behind the hero's shoulders was pitch dark, flat boxy tower roofs chopped into the circular eclipse, and the hero's front chest (facing away from the eclipse) looked brightly front-lit.
- **Root Cause**: Composited plates mechanically without checking motivated light direction and aerial perspective.
- **Permanent Fix**:
  - Backlit atmosphere behind a hero must scatter luminous haze (`Backlit Canyon Aerial Haze`) so distant blacks sit lighter than the foreground hero's shadow core (`CHECK_4_BACKLIGHT_DEPTH_PHYSICS`).
  - Sculpt a clipped `Multiply` front-shadow core on a backlit hero's chest/torso while preserving top/edge rim highlights.
  - Frame celestial light sources cleanly inside skyline gaps without harsh flat horizontal roof cutoffs.

### 5. Muddy Baked Studio-Wall Glow Spill on Glowing Props
- **Symptom**: Around the glowing orange plasma katana blade, a bloated 15–25px cloud of orange-tinted gray studio wall bled across the bright white letters of `SOLARIS`.
- **Root Cause**: Tested cutout only on a dark navy background (hiding brown wall spill) and let neural/color-distance masks retain studio-wall light bounce around the glowing blade.
- **Permanent Fix**: Cut **strictly the 4× supersampled solid blade geometry** (0% wall spill), then re-synthesize clean 3-stage optical glow (`7px / 22px / 54px`) on a separate `Linear Dodge (Add)` layer (`CHECK_7_NO_BAKED_GLOW_SPILL`). Always stress-test cutouts on **BRIGHT WHITE `#F5F7FA`**.

### 6. Bitten Helmet Earpod & Holes in Gunmetal Forehead
- **Symptom**: 1,334 pixels of the hero's helmet were bitten off — a straight vertical guillotine cut clipped the right earpod (`x = 554..564`), and gray-distance keying punched holes into the gunmetal forehead.
- **Root Cause**: Applied global studio-gray color-distance keying (`dist <= 9.5`) across a gunmetal helmet whose RGB matched the studio backdrop, placed `clear_zone` overlapping the earpod, and only inspected a narrow blade crop instead of a full semantic diff map.
- **Permanent Fix**:
  - Always use `guided_matte.swift` (Compositor's exact He–Sun–Tang Guided Filter protecting Apple Vision's semantic interior) instead of global color-distance keying on gray/metallic subjects.
  - Keep prop `clear_zone` strictly outside the subject's semantic contour.
  - Mandatory `CHECK_8_SEMANTIC_HEAD_INTEGRITY` + visual inspection of the **Red Semantic Diff panel** in `playwright_audit_report.png` after EVERY edit.

---

## The Meta-Rule (Why Mistakes Repeated)
Every defect escaped because of **local checking instead of full-system adversarial QA**. From now on, NO visual asset is delivered until the full **8-check Playwright Adversarial Stress-Test** passes AND all 3 visual panels (`WHITE #F5F7FA Cutout`, `Red Semantic Diff`, `Luminance Depth Map`) are inspected at 200% zoom.

## Lesson 7: Never Call Uncached Disk-I/O Helpers (`CMYK.installed()` / `CMYK.chosen`) Inside SwiftUI `body`
- **Root Cause**: Stock Compositor's `CMYK.installed()` read all `.icc` files (`~22.5 MB`) from 3 folders and constructed 7 `CGColorSpace(iccData:)` objects from scratch on every call without caching. Calling `CMYK.installed()` / `CMYK.chosen` inside `WindowMenuBar` and `ContentView.statusBar` cost **`122 ms` + `90 MB` RAM per SwiftUI body evaluation** on the main thread, starving WindowServer and freezing macOS during mouse/zoom/brush interaction.
- **Fix Applied**:
  1. Cached `CMYK.installed()` in memory behind `CMYK.lock` (`Compositor/IO/CMYK.swift`), invalidating only in `load(_:)` and `adopt(_:)` — reduced latency from `57.8 ms` to **`0.0009 ms/call`** (130,000× faster, 0 disk I/O).
  2. Split `WindowMenuBar` into per-menu isolated SwiftUI structs (`WindowFileMenu`, `WindowEditMenu`, ..., `PODQuickStrip`) so high-frequency canvas updates do not re-evaluate unrelated menus.
  3. Cropped `EditorCanvas.gpuFrame` CMYK/Alpha overlays strictly to `rect.intersection(full)` and wrapped `PODPrint` export/analysis `CGContext` work in `autoreleasepool`.
- **Prevention Rule**: Before adding any toolbar/status-bar indicator in SwiftUI, always verify that every helper called from `body` is O(1) memory-cached with zero synchronous disk I/O or `CGColorSpace` allocation, and verify live CPU % & RSS stability over 10s after installing.

## Lesson 8: Always Run Pixel-Level Anatomical Landmark & Stray-Pixel Audits on Modular Clipart Packs
- **What Went Wrong Initially**: Assuming all `2000×2000` pre-aligned clipart PNGs fit accurately at raw 100% scale missed major anatomical defects only visible at 200% zoom with landmark guides:
  1. Oversized hats (`firefighter hat` at `1.81×–1.85×` cranium width, `police hat` at `1.69×`, `army helmet` chin strap floating 47px under the chin).
  2. Eyebrow & eyelash clipping (`police hat` dipping `-11px` into Woman Young's eyes; `construction` hard hat slicing eyebrows on Man & Woman).
  3. Stray floating dirt pixels (`56–69 px` at `y=476` on the forehead inside `Man/Outfit/firefighter/firefighter 001..003.png`).
  4. Master `.comp` generator enum-case bug (`"normal"` / `"high"` instead of `"Normal"` / `"High quality"` + missing `"colorSpace": "sRGB"`).
- **Permanent Solution Built**:
  - `AnatomicalFitEngine` in both `Compositor/IO/ClipartKit.swift` and `pod/clipart_builder.py` measures cached `craniumWidth`, `headCenterX`, `browTopY`, `chinY`, and `bodyWidth` dynamically from alpha masks, scales & seats hats/helmets (and mismatched external outfits) non-destructively via `LayerTransform`, and automatically scrubs stray pixels above `bodyTopY - 120`.
  - Mandatory `playwright_clipart_audit.mjs` visual + quantitative gate checking 16/16 jobs on both `#F5F7FA` white & `#05070A` black + 200% zoom head-hat crops before delivery.

## Lesson 9: Never Hardcode Data-Ingestion Schemas (2026-11-27)
- **Rule**: No feature that ingests user/artist data (clipart packs, templates, batch pipelines, manifests, CSV exports) may hardcode folder names, fixed slot counts, or rigid attribute lists (`Gender/Skin/Age/Eyes/Job`).
- **Implementation**: Built `DynamicClipartKit.swift` — a 100% schema-free recursive folder engine that discovers arbitrary 1..30+ slots, nested sub-groups, shared sibling folders (`Hair/`, `Props`), multi-variant/multi-subject packs (`All Combined`), per-slot Z-order & transforms (`Scale/X/Y`), optional index-code Sync Groups (`Link A/B/C`), overflow-safe O(1) batch estimation, per-slot `Lock`/`Vary` controls, dynamic `manifest.csv` columns, and per-folder local presets (`~/Library/Application Support/Compositor/ClipartPresets/`).
- **Verified on**: 5 completely different real Everlastify packs (`Pixar Job Title`, `FRONTVIEW WOMAN TC`, `COUPLE - PUMPKIN PATCH`, `2D SNOOPY DOG / CÙNG TỶ LỆ`, `HANUKKAH ALPHABET 2`).

## Lesson 10: Always Deliver Individually Separated, Movable Photoshop `.psd` Layers + Modular Extra Poses for DS (2026-11-27)
- **Rule**: For every POD handoff to DS (especially multi-character / customizable 2–6 people designs):
  1. Never flatten multiple characters or nameplates into a single merged layer — **separate every character, hairstyle group, nameplate, and background/prop into individually movable layers** inside a genuine Adobe Photoshop `.psd` (via `comp_to_psd.py`, verified with PIL & `sips`).
  2. When a design supports variable counts (e.g. 2–6 friends/family members), proactively include **extra modular center/filler poses** (e.g. tucked-arms relaxed center, single-side hug left/right) both as standalone transparent PNGs and as toggleable hidden layers in the master `.psd` so DS can drag, rearrange, or duplicate effortlessly.
  3. Always verify individual cutouts and overlapping hands/arms at **200%–300% zoom over both `#F5F7FA` white and `#05070A` black** before delivering.

## Lesson 11: Never Guess Design Artwork from Tiny Thumbnails — Always Retrieve Full-Res Originals First (2026-11-27)
- **Mistake**: On Lark task `recvBYwLWpT9lA`, before the user logged into Lark, we guessed character design & hairstyles from a blurry 120px screenshot thumbnail (producing bare skeleton ribcages and wrong hairstyles instead of bronze knit sweaters + jeans + exact 5 original Lark RGBA hairstyles).
- **Root Cause**: Improvising from low-resolution previews instead of pulling authentic full-resolution attachments.
- **Permanent Fix**: Always open the source task/link properly (waiting for user login in the browser pane when auth is required), download full-resolution attachments, and **reuse authentic transparent PNGs directly** (`image.png` 5 hairstyles, official company Drive mockups) with zero unnecessary re-generation.

## Lesson 12: Overlapping Fine-Detail Cutouts (Fingers/Limbs) Must Use 4× Vector Pen-Tool Paths + Edge-Ink Retouching, Never Luminance Thresholds (2026-11-27)
- **Mistake 1 (Smeared / ragged finger bones — "đốt tay bị lem")**: Extracting bronze skeleton fingers overlapping a same-hue bronze sweater via `lum >= 68` + `diff` + box `MaxFilter` produced ragged stair-step notches, dropped darker bottom fingers (ring/pinky), bit holes into dark sleeve folds, and left muddy brown sweater triangles between fingers.
- **Mistake 2 (Linebacker shoulder misalignment during torso synthesis)**: Calling `x_center_of(left_clean, y=120..260)` included the raised peace-sign hand in `min(xs)`, shifting `left_clean` by `80 px` and inflating `03_Person_Center_Relaxed` to `527 px` wide with hard horizontal shelves at `y=315` and `y=588`.
- **Mistake 3 (2× oversized hairstyles on `TP-1`)**: Calling `measure_head_in_band` (`dy = h * 0.06..0.16`) on a full `910 px` Face-2 canvas instead of the tight `420 px` scaled figure measured shoulder width instead of head width, doubling hair scale.
- **Permanent Fix**:
  1. **5× Coordinate Grid Inspection**: Before tracing fine overlapping parts (fingers, knuckles, cuffs, props), render a 5× zoomed pixel grid with 10px/20px axis rulings to verify exact anchor coordinates.
  2. **4× Supersampled Pen-Tool Vector Mask (`Catmull-Rom` closed splines)**: Trace smooth vector paths at 4× resolution along every phalanx, carpal, cuff, and sleeve edge, then Lanczos-downsample to 1× for Photoshop-grade sub-pixel anti-aliasing (zero threshold stairs, zero shadow blobs between fingers).
  3. **Edge-Ink Brush Retouching**: Sample the authentic dark contour RGB from an uncontaminated white-background region (e.g., `(51, 24, 3)` from the peace-sign hand) and stroke a smooth ~1px inner rim (`hi_mask - MinFilter(9)`) along cut boundaries to seal off 100% of background color bleed on both `#F5F7FA` white and `#05070A` black.
  4. **Tight-Crop Landmark Discipline**: Always measure anatomical landmarks (`head_cx`, `head_y0`, `head_w`, `torso_h`) on tight figure bounding boxes with explicit limb-excluding horizontal bands — NEVER on padded full canvases — and inspect the final rendered templates (`TP-1`, `TP-3`, `TP-4`, `MK-1`) plus 300% cutout crops after every refactor.

## Lesson 13: DS Handoff Structure & Approval-Gated ZIP Packaging (2026-11-27)
- **Mistake**: First ZIP (`version0.1`) shipped `.comp` only without `.psd` and with merged 3-person bodies; later updates silently overwrote the same `.zip` filename and packaged before the user asked to deliver.
- **Permanent Fix**:
  1. **Photoshop `.psd` Ready on Draft 1**: Export genuine multi-layer `.psd` files (verified via PIL + `sips` and proven compatible with real Adobe Photoshop) right from the first draft, using clean DS folder naming (`DS *.psd`, `MK/`, `TP/`, `Clipart_Pack/`, `Ref_Lark_Originals/`, `QA/`, `ADS.jpg`, `README_DS_CHECKLIST.txt`).
  2. **Review First, Zip Only When Asked**: Present QA sheets and editable outputs for user approval first; ONLY create/deliver the final `.zip` when the user explicitly requests `"giao file"` / `"đóng zip"`.
  3. **Versioned Archives**: Whenever re-packaging a revised deliverable, append explicit version suffixes (`_v1.zip`, `_v2.zip`) instead of silently overwriting a previous `.zip`.

## Lesson 14: Never Upscale Multi-Item Sprite Sheets to 300 DPI — Use Unified Molded-Acrylic SDF (`smin`) for Seamless Hanging Loops & Intersecting Joints (2026-11-28)
- **Mistake 1 (Soft/blurry frames next to crisp text — "khung cứ mờ mờ")**: On Lark task `recvC8LV3qFVZh` (*Personalized Acrylic Ornament*), cropping 5 ornaments out of a single `1376×768` sheet yielded only `~380×390 px` per frame, which was then upscaled `~2.75×` onto a `1200×1200 @ 300 DPI` canvas. Placed beside native 2×-supersampled gold glitter text and crisp optical bling sparkles, the upscaled frames looked visibly blurry inside AnhEmEverlas and Photoshop.
- **Mistake 2 (Disconnected hanging loops & double-ring seams at intersections — "thiếu liền mạch ở các chi tiết giao nhau và lỗ móc")**: Pasting a separate hanging-loop ring PNG (`motif_top_loop`) on top of the candy-cane frame and drawing touching strokes (paw toes, crossbars, ribbon bows, bauble caps, tree garlands) as independent overlapping tubes produced double translucent glass rings crossing over the red-white stripes and internal silver border seams cutting across joints.
- **Mistake 3 (Minor matting & flare artifacts caught at 200% zoom)**:
  - Rectangular crops of packed sheets leaked neighbor ornament corners when `keep_largest_component` kept all components `>= 120 px`.
  - Stepped `ImageDraw.ellipse` alpha rings in `draw_bling_star` created visible circular disc halos on pure black.
  - Threshold-isolated glitter silhouettes (Bigfoot / Standing Deer) retained tiny enclosed dark shadow pinholes inside the body.
- **Permanent Fix** (reusable cross-platform module in `pod/acrylic_mold_sdf.py`):
  1. **Native 300 DPI Frame & Motif Rendering**: Never upscale ~380px packed-sheet crops by 2.5×–3× for print deliverables. Render structural frames, bows, stars, snowflakes, and pine motifs natively at full 300 DPI (or 2× supersampled Lanczos-downsampled) so every element matches typography sharpness.
  2. **Unified Molded-Acrylic SDF (`smin` Smooth Boolean Union)**:
     - Fuse ALL structural candy-cane / neon / wood / metal strokes in a single SDF pass via polynomial smooth-min `d_candy = smin(d_closest_poly, d_second_poly, k=10..14)` so every Y-junction (paw clefts, crossbars, bauble crowns, ribbon bows, tree garlands) flows organically into ONE solid piece with **zero internal glass seams**.
     - Integrate the hanging loop `(lx, ly, r_mid, tube_r)` directly into the **same outer clear-acrylic mold SDF**: `d_acrylic = max(smin(d_candy - glass_pad, d_loop, k=16.0), d_hole)`. Anywhere `d_candy <= 0` renders opaque fused stripes (never overwritten by a loop edge); outside `d_candy`, one continuous beveled acrylic lip sweeps smoothly around the hanging hole like a real laser-cut 3mm acrylic piece.
     - Anchor interior decorative motifs (snowflakes, sprigs) flush against structural walls so physical cutouts look structurally connected rather than floating.
  3. **Pinhole-Free Glitter Silhouettes & True Gaussian Optical Bling**: Flood-fill enclosed interior holes (`fill_interior_holes`) before re-rendering 2× gold-glitter silhouettes; use blurred Gaussian bloom behind sharp 4-point rays for optical bling (zero stepped circle rings); and inspect **200% zoom directly on the hanging loop & fused joints** over both `#F5F7FA` white and `#05070A` black before delivery.

## Lesson 15: Modular Per-Part Clipart Layering, Exact Source-PSD Hair Calibration, Anatomical Interaction Logic & Commercial Illustrated Borders (2026-11-30)
- **Mistake 1 (Crude procedural PIL border looked unrecognizable — "không thể định hình được luôn")**: On Lark task `recvBMGE5dy6YE` (*My Unbiological Sister - Personalized Fleece Blanket*), drawing cow-print patches and leopard rosettes with geometric PIL polygons (`draw_cow_blob` + `draw_leopard_rosette`) produced rock-like brown shapes overlapped by parentheses-looking rings instead of authentic Western cowhide & fashion leopard textile art.
- **Mistake 2 (Broken 2-person hugging anatomy)**: Placing `GIRL 1/NORMAL` (left) and `GIRL 1/FLIP` (right) at `dx = 0` caused `GIRL 1`'s extra far-side back arm to terminate abruptly behind the partner's chest while the partner's blonde bangs overlapped the left girl's eye/cheek.
- **Mistake 3 (Hair-to-face ear/forehead gap & monolithic baked character layers)**: Estimating `HAIR_SCALE = 0.542, dy = -10` instead of reading exact artist layer rects from `PIXAR BESTIE 1/PSD/Right.psd` left visible background gaps around both ears and pulled the hairline too high — and flattening all body/outfit/face/hair parts into one single PNG layer made fine per-part adjustment impossible in AnhEmEverlas and Photoshop.
- **Permanent Fix**:
  1. **Always Keep Character Sub-Parts Separated Inside Layer Groups**: Never bake `Body + Sneakers + Jeans + Tshirt + Face + Eyes + Hair` into a single monolithic PNG layer inside `.comp` or `.psd`. Always group them into clean editable sub-layers (`05_Right_Bestie_Sophia` / `06_Left_Bestie_Amelia` folders containing `Contact_Shadow`, `Body`, `Sneakers`, `Jeans`, `Tshirt`, `Face`, `Eyes`, `Hair`) so individual parts can be nudged, re-ordered, or swapped cleanly without fighting a flattened mass.
  2. **Read Exact Artist Coordinates from Source PSDs (`Left.psd` / `Right.psd`)**: Whenever clipart parts (like `hair/*.png`) live in a different canvas scale than `Body`/`Face`, inspect the official artist source `.psd` layer bounding boxes directly (e.g., `PIXAR BESTIE 1/PSD/Right.psd` → `sx = 0.519897`, `sy = 0.519623`, `ox = +654.0`, `oy = +126.8`, accurate to `0.1 px` across all 34 hairstyles) and verify at **300% face-and-ear zoom** for zero hairline/ear gaps.
  3. **Verify Physical & Anatomical Multi-Person Interaction Logic**: Inspect every available body variant (`GIRL 1` dual-arm vs. `GIRL 2` single front-arm) before compositing hugs; use clean interlocking single-arm poses (`GIRL 2` mirrored left on top + `GIRL 2` right behind, spaced `±48 px` @ 2000px) so arms clasp naturally with zero amputated limbs and clear faces.
  4. **Use Commercial Illustrated Assets for Organic Textiles & Painted Props**: Never fake organic cowhide, fashion leopard print, floral tooled leather, or botanicals with naive geometric PIL blobs; generate/source clean high-res commercial illustrations matted onto separate background/border/prop layers while keeping typography & layout crisp at 300 DPI.
  5. **Wake Google Drive Desktop Before Accessing CloudStorage**: If `~/Library/CloudStorage/GoogleDrive-<designer-email>` returns `Errno 60` timeouts, check `pgrep -fl "Google Drive"` and launch `/Applications/Google Drive.app` first, then locate exact Drive folder IDs instantaneously via macOS `com.google.drivefs.item-id#S` xattr.

## Lesson 16: Real DS Workflow ("SKILL TÁCH DS") — AI Render Owns 3D/Textured Art & Ref-Faithful Mockups; Never Fall Back to Procedural 2D Code (2026-11-30)
- **DS Team Feedback (Critical Quality Reality Check)**: Reviewing task `recvC8LV3qFVZh` (*Personalized Acrylic Ornament*), the DS lead pointed out two fatal defects:
  1. Our first draft extracted 5 ornaments from one small sheet (`~380 px` each) and Lanczos-upscaled 2.75× → *"nhìn nhỏ thì đẹp, phóng to thì mờ, không dùng được"*.
  2. When built-in image-gen quota hit a 5-hour cap, our fallback procedural Python SDF renderer turned luxury 3D gold-bevel/glitter art into flat plastic → *"file design nó bị thuần 2D, nhìn nhựa nhựa"*.
- **How Pro DS Actually Works (Verified from Team DS Example)**:
  - DS uses the **active AI agent's native image generator (Gemini / Codex — no extra `.env` API keys required)** directly conditioned on the reference photo (`SKILL TÁCH DS`) to re-render the designs flat on pure `#FFFFFF` white (or `#000000` black for clear glass) while preserving **100% of the rich 3D gold metallic bevels, realistic glitter, faceted crystals, and glossy depth**, and uses AI / real PSD mockups so mockups match the ref's exact lighting and bling.
  - Only AFTER obtaining crisp AI-rendered art layers does the studio software (`AnhEmEverlas` / Photoshop / Python) step in for background matting, blank-frame prep, modular per-part clipart assembly, crisp 300 DPI typography, and layered `.psd` export.
- **Permanent Fix** (documented in full in `skills/tach-ds-render/SKILL.md`):
  1. **Zero 2D-Code Fallback for 3D/Textured Art**: NEVER substitute Python/PIL 2D geometry (`render_candy_cane_glass_stroke`, `draw_cow_blob`, etc.) for 3D/glitter/organic/painted artwork. If the active agent's image generator hits quota (`HTTP 429`), **stop cleanly and inform the user** (so they can switch to Codex / another session or wait) instead of delivering plastic 2D art.
  2. **1–2 Items Max per High-Res AI Render**: Never pack 5–10 detailed ornaments into one low-res image and Lanczos-upscale 3×; render 1–2 large items per high-res frame so extracted layers stay crisp at 300 DPI.
  3. **Ref-Anchored Style Continuity & Mockups**: Always pass the reference photo (and extracted flat art) into the AI renderer for both new variants (e.g., `#10 1st Christmas`) and lifestyle mockups so material quality, lighting, and bling stay 100% faithful to the ref.

## Lesson 17: Topological Solid-Body Matting with Exterior-Distance Bevel Guard for Glossy White & Clear-Acrylic AI Renders (2026-11-30)
- **Mistake 1 (Global luminance knockout ate glossy white specular highlights)**: In our first white-background acrylic matting script (`matte_ai_acrylic_ornament.py` v1), running `if sat <= 18 and lum >= 168` globally across the whole image misclassified glossy white specular reflections on cream candy-cane stripes (`rgb ≈ 252,247,234`, `sat = 15–18`) and clear-acrylic bevel glints (`lum = 245–252`) as translucent background — dropping their alpha to `8%–32%` and punching dark dashed holes into the stripes on dark backdrops while deleting the clear-acrylic hanging-tab bridge.
- **Mistake 2 (Small-area interior cutout rule punched black holes inside the outer clear-acrylic bevel rim)**: In v2, lowering the interior cutout area threshold to `>= 140 px` without an exterior-distance guard cleared tiny snowflake gaps, but also punched black holes through bright neutral specular patches (`450–479 px`, `6–28 px` from the outer border) sitting inside the outer clear-acrylic bevel rim! Meanwhile, a chunky procedural PIL 8-point starburst placed over the hanging hole looked fake next to the photorealistic 3D AI render.
- **Permanent Fix** (`studio/pod/matte_ai_acrylic_ornament.py` v3):
  1. **NEVER Apply Global Luminance Knockout on Glossy/White Products**: Protect 100% of the solid ornament body (`alpha = 255`, exact original RGB untouched) so EVERY glossy white highlight on cream stripes, red enamel, gold glitter, and ruby facets stays 100% crisp. Apply color decontamination strictly on the **2 px anti-aliased fringe** immediately touching a true void.
  2. **BFS Exterior-Distance Bevel Guard (`ext_dist >= 85 px` @ 2048px)**: Compute multi-source BFS pixel distance inward from the exterior `#FFFFFF` boundary (`sat <= 7, min_rgb >= 245`). Any neutral bright patch inside the outer clear-acrylic bevel band (`min_ext_d < 85 px`) is **strictly protected at `alpha = 255`** (except the enclosed pure-white hanging hole `mean_lum >= 250, area >= 1500` and its wrapping translucent crystal hanging-tab bridge). Only deep enclosed flat voids (`min_ext_d >= 85 px`, `sat <= 6`, `mean_lum <= 244.8`, `area >= 300`) become transparent.
  3. **Macro 300%–400% Outer-Bevel & Specular QA on Pure `#000000` Black**: Always zoom 300%–400% directly into curved outer bevel highlights, hanging tab glass, and glossy white/cream stripes over pure `#000000` black before sign-off. Never cover photorealistic 3D hanging holes with chunky procedural PIL starbursts (keep optional bling hidden or ultra-subtle).
  4. **Contrasting Backdrop Option for Future Glass/White Renders**: When prompting AI (`SKILL TÁCH DS`) for pure-white, silver, or clear-acrylic ornaments, rendering on a **solid contrasting matte backdrop** (e.g., flat cobalt blue `#1B4FD8` or dark charcoal `#181C24`, avoiding any color present in the art) eliminates white-highlight vs. white-background ambiguity at the source.

## Lesson 18: Real DS + PS + Customall Production Benchmark (Audited from Shipped `recvBMGE5dy6YE` Deliverable, 2026-11-30)
- **What We Audited**: Direct inspection of the shipped production DS handoff folder (`DS - 2026/2026 Nov/recvBMGE5dy6YE - My Unbiological Sister - Personalized Fleece Blanket`) — exact file structure, 29-layer `Fleece Blanket.psd` (`5315×6102`), custom font file, `TP/` pair, and full 7-shot `MK/` gallery.
- **7 Production Standards Adopted Permanently**:
  1. **Exact Lean DS Folder & File Convention (Customall-Ready)**:
     - Root: `<Product Type>.psd` (master print PSD) + exact `<CustomNameFont>.ttf`/`.otf` included so PS can upload the exact custom-name font into Customall without guessing!
     - `TP/`: Exactly 2 files — `File in.png` (clean fulfillment blank without clipart/names) and `<RecordID> Sample.png` (full sample showing exact clipart & custom-name placement).
     - `MK/` (7 standardized `1200×1200` shots):
       - `ADS.jpg` (hero lifestyle WITH `"CUSTOMIZE YOUR DESIGN"` top-right badge)
       - `MK-DF.jpg` (EXACT same hero photo WITHOUT badge — Store default thumbnail)
       - `MK-1.jpg` (3/4 angled bed drape showing scale & softness)
       - `MK-2.jpg` (person holding full blanket upright in sunlit room — full flat view + size ref)
       - `MK-3.jpg` (cozy sofa lifestyle featuring the **same models & outfits** as `ADS.jpg`)
       - `MK-review.jpg` (realistic top-down bed flat-lay for review section)
       - `PREVIEW.jpg` (**BLANK hanging/flat product mockup WITHOUT clipart or custom names** — used by Customall as the live interactive personalization preview canvas!).
  2. **Master PSD Structure (`safe zone` + `custom` / `custom name`)**:
     - Include a hidden `safe zone` guide group (outer bleed + inner print safe frame + center clipart/text safe zone), separate `Color Fill` + border + props + quote groups, optional props toggled off cleanly when they crowd the hero, and a top `custom` group containing the sample clipart + `custom name` editable text layers.
  3. **Slim Edge-Hugging Borders (6%–8%) → Massive Hero Subjects (50%+ Height!)**:
     - Never let bulky corner motifs swallow 18%–22% of the canvas. Keep decorative borders tight and flat along the outer 6%–8% perimeter (bleeding off the edges) so the title (`y = 200..1300`), central clipart characters (**~50%–54% of blanket height!**), and full-width bottom quote (`4,100+ px` wide) breathe boldly and read clearly even in tiny mobile ad thumbnails.
  4. **100% Cross-Mockup Design & Model Consistency**:
     - Every single mockup (`ADS`, `MK-DF`, `MK-1`, `MK-2`, `MK-3`, `MK-review`) MUST display the **exact same pixel-consistent design** from `TP/<RecordID> Sample.png` — NEVER pass a conflicting-border RnD ref (like `02_image.png`) into an AI mockup render where it can overwrite our finished `TP` border! Condition lifestyle mockups strictly on our finished `TP` (and keep the same human models/outfits across `ADS` and `MK-3`).
  5. **Clean Intentional Decluttering**: If a secondary motif (like side cactuses) shrinks or crowds the central custom clipart or footer text, keep it as a **hidden optional layer** inside the `.psd` and omit it from the final `TP`/`MK` so the hero characters & typography maximize visual impact.

## Lesson 19: DS Typography Mastery — Commercial POD Font Library, Strict 3-Tier Chính/Phụ Hierarchy & Tactile Title Effects (2026-12-01)
- **DS Lead Feedback (3 Direct Design-Craft Upgrades)**: Comparing our `recvBMGE5dy6YE` build against the shipped DS deliverable, the DS lead highlighted three craft dimensions that elevate an automated build to senior-DS commercial polish:
  1. **"Tham khảo bố cục font"** (Font pairing & tight typographic lockup)
  2. **"Design làm có nhấn có chính phụ rõ ràng"** (Clear primary-vs-secondary focal hierarchy)
  3. **"Effect title cũng khác"** (Rich sculpted/tactile title effects vs. flat stark text)
- **Permanent Rules**:
  1. **Use Real Commercial POD Fonts from the Local DS Font Pool (570+ `.ttf`/`.otf` in `DS - 2026/`) — Never Default to Generic System Fonts**: Dynamically search and reuse proven commercial POD fonts from the mounted DS archive (e.g., `Back to Black Bold Demo.ttf`, `Adelica Brush`, `Adobe Garamond Pro`, `Adobe Caslon Pro`, bouncy brush scripts & vintage Western serifs) AND copy the exact `.ttf`/`.otf` used for custom names into the task root folder for PS/Customall upload!
  2. **Tight Cohesive Quote Lockups with 2.8×–3.8× Scale Contrast**: Never space quote lines evenly like a Word document. Pair a **clean compact serif/slab** for setup words (`BECAUSE OF YOU`, `A LITTLE`, `AND`, `A LOT MORE`) with a **2.8×–3.8× larger expressive script** for emotional punch words (`I laugh`, `harder`, `less`, `smile`, `Unbiological Sister`), using **tight vertical leading** so each side block reads as one sculpted typographic lockup, and keep the main hero phrase (`Unbiological Sister`) in **one unified punchy accent color** spanning nearly full width.
  3. **Strict 3-Tier Focal Hierarchy (Chính – Phụ – Nền)**:
     - **Tier 1 (Chính — Unmistakable Hero)**: Personalized clipart (~50%–54% canvas height) + hero title & main focal phrase.
     - **Tier 2 (Phụ — Clean Support)**: Setup quote lines, slim bench/prop, and high-contrast custom names (dark bold script + subtle light halo).
     - **Tier 3 (Nền / Khung — Frame Only)**: Slim 6%–8% edge-hugging border bleeding off canvas edges; hide optional clutter props (`xuong rong`, extra flourishes) in the PSD whenever they steal space or visual focus from Tier 1.
  4. **Sculpted, Warm Tactile Title Effects (`Effect Title`)**: Match the reference's tactile material depth on display titles (soft rounded inner bevel, warm 3D shading, harmonious double-rim outline, rich leather/cowhide/gold-glitter/enamel/foil texture, subtle studio drop shadow) via ref-conditioned `SKILL TÁCH DS` AI title rendering or multi-pass bevel/texture shading — NEVER stiff, flat, stark black-outlined text.
