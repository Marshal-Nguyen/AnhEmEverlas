---
name: compositor-cinema-vfx
description: >
  Cinema-grade multi-layer VFX compositing, physically accurate lighting & depth logic,
  surgical cutout matting, and automated Playwright visual auditing for Compositor (.comp v22)
  projects on macOS. Use whenever designing, editing, or auditing photo composites, movie key art,
  or posters inside Compositor.
---

# Compositor Cinema VFX & Photo Compositing Skill

This skill encodes production-tested cinema lighting physics, aerial perspective, surgical alpha matting, Compositor `.comp` v22 technical guardrails, and an automated **Playwright Visual & Physics Audit** so every composite looks physically believable, razor-sharp, and gallery-ready on the first pass.

Always read [references/lighting-and-depth-physics.md](references/lighting-and-depth-physics.md) before designing a multi-plate composite, and always run `scripts/playwright_audit.mjs` before delivering a `.comp` project.

## Non-Negotiable Production Rules (Lessons Learned)

### 1. Physically Motivated Lighting & Depth Logic (Zero "Fake Paste" Look)
- **Backlight consistency**: If a strong light source sits behind the subject (eclipse, sun, neon sign, explosion, window), the **atmosphere directly behind the subject MUST scatter luminous haze / volumetric glow** — never leave a pitch-black dead void behind a backlit subject.
- **Subject front vs. back contrast**: A strongly backlit subject MUST have deeper shadow contrast on its front-facing core (away from the light), with bright directional highlights ONLY on top/rear-facing edges and areas directly lit by practicals (e.g., glowing weapon/lamp).
- **Atmospheric (aerial) perspective**: Distant background planes get **lighter, hazier, and lower-contrast** as distance increases. Pure deep blacks belong ONLY in the foreground subject/ground — never let distant background buildings be darker black than the foreground hero.
- **No harsh boxy skyline cutouts**: Feather distant rooftops into atmospheric light-wrap when placing a bright sky/eclipse behind buildings; never let a flat gray rectangle slice awkwardly through a glowing disc.
- **Horizon & grounding**: Match camera height/perspective across plates; ground standing subjects with `Multiply` contact shadows + physically matched `Screen` reflections on wet surfaces.

### 2. Surgical Subject Cutouts (Zero Halo / Zero Sticker Outline / Zero Baked Glow Spill)
- **NEVER include baked-in backdrop glow/light spill inside a subject's alpha mask**: When a glowing prop (plasma sword, lightsaber, neon tube, torch, halo) radiates light onto a studio backdrop, color-distance or neural masks will grab a fat, muddy cloud of lit studio wall around the object. Always **cut ONLY the razor-sharp solid physical geometry** (supersampled anti-aliased edge, excluding all wall spill), and then **re-synthesize clean multi-radius optical glow** (tight core + mid halo + wide atmospheric scatter) on a separate **`Linear Dodge (Add)` / `Screen`** layer!
- **NEVER fake rim lighting by eroding the mask uniformly (`MinFilter` + `Linear Dodge`)**: Uniform eroded outlines create a cheap glowing sticker halo around dark undersides and inside armpit/coat gaps.
- **Always refine raw Apple Vision (`VNGenerateForegroundInstanceMaskRequest`) masks with `guided_matte.swift` — NEVER run global color-distance keying over dark/metallic subjects on gray backdrops**:
  - Global color-distance keying will bite holes into metallic/gunmetal surfaces (e.g., helmet forehead, earpods) whose RGB happens to match the studio gray backdrop!
  - Instead, run **`scripts/guided_matte.swift`** (Compositor's exact He-Sun-Tang Guided Filter preserving Vision's high-confidence semantic interior), then confine any color-distance hole cleanup strictly to known interior background gaps (e.g., arm-coat gap), and confine any glowing-prop spill `clear_zone` strictly OUTSIDE the subject's semantic silhouette (verify with a 3-panel Vision-vs-Final red-diff crop at 300% zoom!).
  - Run **Edge Color Decontamination** on semi-transparent boundary pixels (`4 < alpha < 245`) to remove gray/green studio backdrop spill.
  - Inside Compositor UI, prefer `Filter › Remove Background › Advanced` (`Refine Edges`, `Matte Contrast`, `Shift Edge`).

### 3. GPU Filter Stack Order & Restraint (Razor-Sharp Clarity)
- **Foreground Typography & HUD MUST sit ABOVE scene-wide optical filters**: Never place `Bloom / Glow`, `Lens Effects (Anamorphic Flare)`, `Progressive Blur`, or `RGB Split` above foreground titles/credits — otherwise bright white text triggers horizontal flares and becomes blurry/washed out.
- **Restrained GPU values** (Compositor's Metal/CoreImage filters are strong):
  - `Bloom / Glow`: `bloomAmount: 10–18`, `bloomRadius: 14–22`, opacity `35–55%`.
  - `Lens Effects (Anamorphic Flare)`: `threshold: 94–97`, `flareAmount: 22–34`, opacity `50–70%` so only true peak speculars flare.
  - Add a subtle `Sharpen` (Unsharp Mask, `amount: 90–125, radius: 1.0–1.2`) + `Tonal Contrast` pass for crisp micro-detail.
  - Keep foreground mist/smoke layers subtle (`15–28%` opacity) so foreground blacks stay rich and clear.
- **Clean presentation state**: Omit default alignment `guides` unless explicitly requested (or remind user `⌘;` toggles them), and set `activeLayerID` to a finishing folder rather than a hero text layer so a blue transform bounding box doesn't cover the headline on open.

### 4. Compositor `.comp` v22 Technical Schema Rules
- Every `.mask.png` MUST be **8-bit grayscale monochrome with NO alpha** (`mode="L"`).
- Every `filterLayerSettings` JSON object MUST include **all non-optional Swift `Codable` fields**:
  `progressiveFrom`, `progressiveTo`, `progressiveRadial`, `progressiveInverted`, `bloomAmount`, `bloomRadius`, `rgbSplitDistance`, `rgbSplitBlur`, `rgbSplitAngle`, `rgbSplitRadial`, `rgbSplitReach`.
- Render live `LayerTextStyle` and `LayerShapeStyle` PNGs using AppKit/CoreGraphics (`NSLayoutManager`, `padding = 12`, flipped coordinates) so double-clicking to edit in Compositor produces zero jump.
- Write updated assets into `images/` first, then atomically rename `.manifest.json.tmp` → `manifest.json`.

## Bundled Scripts (Ready to Reuse Every Session)

- `scripts/vision_matte.swift` — Runs Apple Vision Neural Engine (`VNGenerateForegroundInstanceMaskRequest`) to extract a baseline 8-bit grayscale subject matte.
- `scripts/guided_matte.swift` — Runs Compositor's exact He-Sun-Tang Guided Filter (`radius=8, eps=1e-4`) on Apple Vision's mask, sharpening edges without biting holes into gunmetal/gray surfaces.
- `scripts/render_native.swift` — Renders exact AppKit/CoreGraphics PNG fallbacks for live `LayerTextStyle` and `LayerShapeStyle` layers (`padding = 12`, zero jump when edited in Compositor).
- `scripts/playwright_audit.mjs` — Automated 8-check Playwright Chromium visual, semantic-head-integrity, cutout-edge, glowing-prop-spill, filter-order, and backlight/depth-physics auditor (`--vision-mask` optional for semantic diff check).

### Glowing-Prop Extraction Recipe (Standard Procedure)
1. Extract baseline matte with `vision_matte.swift` + refine non-glowing boundaries via trimap backdrop-distance matting + edge color decontamination.
2. **Clear** any bloated studio-backdrop glow spill around glowing props (blades, sabers, neon, fire) from the opaque alpha mask, leaving **strictly the supersampled (4×) razor-sharp solid object silhouette** (verify over bright white stripes at 200% zoom!).
3. Extract ONLY peak luminous core pixels from inside the clean solid prop mask and synthesize a **3-stage optical Gaussian falloff** (tight `6–8px` + mid `18–24px` + wide `48–60px`) onto a **separate `Linear Dodge (Add)` layer** so the glow adds pure luminous energy cleanly over both dark backgrounds and bright white typography.

## Mandatory Pre-Delivery Adversarial Stress-Test Gate (NEVER SKIP!)

Never deliver after fixing just one local crop or inspecting a small thumbnail. Before showing ANY `.comp` composite to the user, ALL FOUR gates must pass:

1. **Dual-Background Cutout Stress Test (200% zoom)**: Inspect the isolated subject cutout over **BOTH bright white (`#F5F7FA`) AND jet black (`#05070A`)** — white exposes muddy brown/gray studio-wall glow spill & bitten earpods; black exposes gray halo fringes.
2. **Red Semantic-Mask Diff Check**: Diff Apple Vision's raw mask against the final refined mask (`--vision-mask` in `playwright_audit.mjs`) — **zero accidental bites/holes** on head, earpods, hands, or metallic surfaces (`CHECK_8_SEMANTIC_HEAD_INTEGRITY <= 2.2%`).
3. **Full-Frame Lighting & Depth Physics Audit**: Verify motivated backlight vs. front-shaded subject core, aerial perspective (distant background black floor lighter than foreground hero shadow core), and clean focal surfaces (`CHECK_4` & `CHECK_5`).
4. **Full Re-Verification After EVERY Edit**: Any touch to a mask, polygon, or GPU filter requires re-running `playwright_audit.mjs` and visually inspecting ALL panels of `playwright_audit_report.png` (8/8 PASS) before replying.

## Automated Playwright Audit Workflow (Mandatory Gate)

Before delivering ANY `.comp` composite, run the bundled Playwright audit harness and verify **7/7 PASS**:

```bash
node ~/.gemini/config/skills/compositor-cinema-vfx/scripts/playwright_audit.mjs \
  --comp "/path/to/Project.comp" \
  --preview "/path/to/flattened_preview.png" \
  --out-dir "/path/to/audit-output"
```

Outputs:
- `playwright_audit_report.json` (7 quantitative PASS/FAIL checks: v22 schema, no sticker halo, no baked glow spill on props, GPU filters below foreground text, mask-aware backlight & aerial perspective physics, subtitle contrast & clean focal coat, clean canvas presentation state)
- `playwright_audit_report.png` (visual contact sheet with composite, 200% edge crops, false-color luminance depth map, and checklist)

Inspect `playwright_audit_report.png` visually and fix EVERY failing check before opening the final `.comp` for the user.
