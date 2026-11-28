# CONTEXT.md — Session Handoff for Compositor Studio

> **For any AI agent starting a new chat in this workspace (on any machine):** Read `GEMINI.md` (or `AGENTS.md`), this file (`CONTEXT.md`), `memory/lessons-learned.md`, and `skills/compositor-cinema-vfx/SKILL.md` before designing, editing, or building any `.comp`/`.psd` project. All rules are 100% self-contained inside `Compositor-Studio/`.

## 1. Machine & Installed App Environment
- **OS / Hardware**: macOS 26.7.3 (`25G342`), Apple Silicon (`arm64`), **Xcode 27.2** (`27B52`, macOS 27.2 SDK).
- **Compositor App (Custom POD Studio Build)**: Built from source in Release mode and installed at `/Applications/Compositor.app` (backup of official v1.7.1 saved at `backups/Compositor-v1.7.1-official.app`).
  - **Custom features added in `repo/`**:
    - `Compositor/UI/WindowMenuBar.swift` — Classic in-window Photoshop-style menu bar (`File • Edit • Image • Layer • Select • Filter • View • POD`) + one-click right-side POD Quick Strip (`ICC Profile`, `Proof`, `Gamut`, `TAC 300%`, `DTG α`, `Export POD`).
    - `Compositor/IO/PODPrint.swift` — Real-time Metal/CoreImage GPU `TAC %` ink-coverage heatmap (`CIColorCubeWithColorSpace`), real-time `DTG/DTF Semi-Alpha Hazard` overlay (`CIColorMatrix` + `CIColorMap`), CMYK TAC ink cap & Pure-Black 100% K lock, DTG Hard Edge & 45° Halftone dot screen export, and live POD Pre-Flight telemetry (`PODPreflightReport`).
    - `Compositor/UI/ExportAsSheet.swift` — Upgraded with 300 DPI print selector, inline CMYK ICC Profile picker, TAC Limit cap & Lock Pure Black toggles, DTG/DTF Hard Edge & 45° Halftone LPI options, and live POD Pre-Flight telemetry strip.
    - `Compositor/IO/DynamicClipartKit.swift`, `Compositor/IO/ClipartKit.swift` & `Compositor/UI/ClipartBuilderSheet.swift` — Schema-free **Universal Dynamic Clipart Studio** (`POD › Clipart Variant Studio…` & top-bar `Clipart` button): recursive arbitrary folder scanner (1..30+ slots, shared sibling folders, Sync Groups, multi-account Google Drive Stream including Vietnamese `"Drive của tôi"`, Anatomical Auto-Fit, stray-pixel sanitizer, live Z-order customizer, and full-library 300 DPI Batch Exporter to PNG/TIFF/PDF/JPEG + dynamic `manifest.csv`).
    - `pod/comp_to_psd.py` — Genuine multi-layer Adobe Photoshop `.psd` exporter (8-bit RGBA, PackBits RLE, Unicode layer names, `lsct` layer groups, 300 DPI resource, verified in real Adobe Photoshop).
    - `CompositorTests/PODPrintTests.swift` & `CompositorTests/ClipartKitTests.swift` — Unit tests covering POD overlays/exports and ClipartKit rules.
  - **1-command rebuild & install**: `scripts/build_pod_compositor.sh` (builds Release with `CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" ENABLE_HARDENED_RUNTIME=NO`, ad-hoc re-signs `Sparkle.framework` + `Compositor.app` without conflicting sandbox container entitlements, syncs ICC profiles into `~/Library/Application Support/CMYK Profiles/`, and installs to `/Applications/Compositor.app`).
- **Source Code**: `repo/` (`robbietilton/Compositor` — `main` tracks upstream **v1.7.6**, and local branch `pod-studio` holds our custom In-Window Menu Bar + POD/CMYK Studio + Universal Dynamic Clipart Studio extensions cleanly rebased on top of `main`).
- **Portable Workspace Rules & Skills**:
  - All project/POD/VFX/retouching/DS-handoff rules live inside **`GEMINI.md`** & **`AGENTS.md`** right at the root of `Compositor-Studio/` (zero global `~/.gemini/GEMINI.md` lock-in — copy this folder to another Mac and everything works identically!).
  - Local project skills live in `skills/`:
    - `compositor-cinema-vfx` (custom VFX, `.comp` v22/v23, GuidedMatte, Playwright 8-check audit)
    - `cinematography` (from `fal-ai-community/skills`)
    - `photo-editing` (from `fal-ai-community/skills`)

## 2. How Compositor `.comp` Live Workflow Works
- A `.comp` project is a macOS package directory containing `manifest.json` (format version `23` as of v1.7.2+; v1–v22 remain readable) and `images/<UUID>.png` (+ optional `<UUID>.mask.png`).
- Writing new/updated PNGs into `images/` first and atomically renaming `.manifest.json.tmp` → `manifest.json` triggers live reload in an open Compositor tab (~0.3–0.5s).
- Full schema reference: `repo/docs/project-format.md` and `repo/docs/writing-comp-files.md`.
- Critical schema rules:
  - Every `.mask.png` MUST be **8-bit grayscale monochrome with NO alpha** (`mode="L"`).
  - Every `filterLayerSettings` JSON object MUST include **all 11 non-optional Swift `Codable` fields** (`progressiveFrom`, `progressiveTo`, `progressiveRadial`, `progressiveInverted`, `bloomAmount`, `bloomRadius`, `rgbSplitDistance`, `rgbSplitBlur`, `rgbSplitAngle`, `rgbSplitRadial`, `rgbSplitReach`) or `JSONDecoder` silently rejects the file!
  - Live `LayerTextStyle` & `LayerShapeStyle` PNGs MUST be rendered via `skills/compositor-cinema-vfx/scripts/render_native.swift` (`NSLayoutManager`, `padding = 12`) so live editing in Compositor has zero visual jump.

## 3. Mandatory Pre-Delivery Pipeline (Do Not Skip!)
1. **Cutouts**: Run `vision_matte.swift` → `guided_matte.swift` (He–Sun–Tang Guided Filter) → edge color decontamination. NEVER use global studio-color distance keying across gray/metallic subjects (it bites holes into helmets/armor).
2. **Glowing Props**: Cut ONLY razor-sharp solid geometry (4× supersampled) excluding baked studio-wall glow spill, strictly outside the subject's semantic silhouette; re-synthesize clean 3-stage optical glow on a separate `Linear Dodge (Add)` layer.
3. **Lighting & Depth Physics**: Obey motivated light direction (backlit atmosphere behind hero brighter than hero's front shadow core), aerial perspective (distant blacks lifted higher than foreground hero blacks), and zero artificial uniform eroded rim-halo layers.
4. **GPU Filter Order**: Place `Bloom / Glow`, `Lens Effects`, `Progressive Blur`, and `RGB Split` **strictly BELOW** foreground typography/HUD folders. Keep Bloom restrained (`10–18%`) and Anamorphic Flare high-threshold (`94–97%`).
5. **Playwright 8-Check Adversarial Audit**: Run `skills/compositor-cinema-vfx/scripts/playwright_audit.mjs` with `--vision-mask`, inspect ALL 3 stress-test panels (`WHITE #F5F7FA cutout`, `Red Semantic Diff`, `Luminance Depth Map`), and confirm **8/8 PASS** before delivering.

## 4. Installed Standard CMYK ICC Profiles (POD & Print Soft-Proofing)
Saved in `icc-profiles/` AND pre-installed into Compositor's sandboxed `CMYK Profiles` directory (`~/Library/Containers/com.wonderassembly.compositor/Data/Library/Application Support/CMYK Profiles/`):
- `Coated_Fogra39L_VIGC_300.icc` — Classic FOGRA39 (300% ink limit), standard for Vietnam & EU Offset / Coated print shops.
- `PSOcoated_v3.icc` — Modern FOGRA51 Premium Coated standard.
- `PSOuncoated_v3_FOGRA52.icc` — Modern FOGRA52 Uncoated (matte paper / absorbent fabric).
- `GRACoL2013_CRPC6.icc` — Modern US Commercial Coated standard (POD US posters/packaging).
- `GRACoL2013UNC_CRPC3.icc` — Modern US Uncoated standard.
- `SWOP2013C3_CRPC5.icc` — US Web Coated SWOP standard.

## 5. POD Pre-Flight & CMYK Production Pipeline (`pod/`)
Run before sending ANY design to a POD / DTG / DTF / Offset / UV print shop:
```bash
python3 <STUDIO_ROOT>/pod/pod_preflight.py \
  --input <file.png|jpg|comp> \
  --icc <STUDIO_ROOT>/icc-profiles/Coated_Fogra39L_VIGC_300.icc \
  --dpi 300 --tac-limit 300 \
  --out-dir <STUDIO_ROOT>/outputs/pod-check
```
Outputs:
- `pod_preflight_report.png` + `.json` (Playwright 6-panel visual report: RGB vs CMYK Soft-Proof, Out-of-Gamut map, Total Ink Coverage TAC% heatmap, DTG semi-alpha hazard map, 200% zoom 45° Halftone dot preview).
- `print_cmyk_300dpi.tif` (4-channel ICC-embedded CMYK LZW TIFF, 300 DPI, Black-Locked & TAC-capped) + `print_cmyk_300dpi.pdf`.
- `gamut_safe_srgb_300dpi.png`, `dtg_hard_alpha_300dpi.png` (0% semi-alpha), and `dtg_halftone_300dpi.png` (45° halftone dots for dark garments).

## 6. Existing Flagship Outputs
- **`outputs/projects/SOLARIS_2099_VFX_KeyArt.comp`**: 1600×2144 (300 DPI), 7 folders / 45 layers — Cyberpunk Neo-Kyoto + Solar Eclipse behind skyline + behind-hero live editable `SOLARIS` typography with clipped chrome texture + GuidedMatte Cyber-Ronin cutout + pure additive plasma katana glow + backlit canyon aerial haze + GPU finishing stack. Verified **8/8 PASS** (`outputs/audits/playwright_audit_report.png`).
- **`outputs/projects/MoulinDeDanang_Showcase.comp`**: 1600×2200 (300 DPI), 5 folders / 34 layers — Multi-photo editorial luxury poster built from local Moulin de Danang photos.
