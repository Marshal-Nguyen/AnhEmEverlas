---
name: lark-pod-autopilot
description: Master End-to-End Hybrid POD Autopilot — Trigger automatically whenever a user pastes a Lark task link (/record/..., /base/..., or rec...) in ANY new chat session on macOS or Windows. Orchestrates Lark API fetch + SKILL TACH DS AI rendering + fast Python precision assembly + live AnhEmEverlas MCP editing (live text, GPU filters, export_psd) + 7-shot Customall-ready DS handoff.
---

# Lark POD Hybrid Autopilot — Zero-Prompt Turnkey Playbook

Whenever the user drops a Lark task URL (`https://.../record/...`, `https://.../base/...`, or a `rec...` Record ID), execute this **5-Stage Hybrid Pipeline** automatically from start to finish.

---

## Stage 0 — New-Machine / Session Readiness Check (1 Second)
1. Check Lark API status (prints zero secrets):
   ```bash
   python3 studio/pod/lark_fetch.py --status
   ```
   - If `app_credentials=MISSING` or `user_oauth=NEEDS --login` (e.g., on a brand-new Mac/Windows PC):
     - Tell the user to either copy `.env` from their existing machine into the repo root OR run the 1-command setup wizard once:
       ```bash
       python3 studio/pod/lark_fetch.py --setup
       ```
2. Check if the **`anhemeverlas` MCP server** (`31 tools` including `add_text`, `edit_layer`, `preview`, `export_psd`) is available in the current session:
   - **If connected (macOS)**: Use Hybrid Mode (Python builds heavy structural layers/clipart → **MCP handles live editable text, GPU adjustments, live user tweaks & `export_psd`**!).
   - **If not connected (Windows/Linux or MCP off)**: Fall back seamlessly to pure cross-platform Python (`studio/pod/comp_to_psd.py` + `pod_preflight.py`) — remind macOS users they can connect 1-click via **AnhEmEverlas → `⚙` Settings → General → Allow MCP control → Connect**.

---

## Stage 1 — Fetch Full Task Brief & Original Attachments (~2 Seconds)
```bash
python3 studio/pod/lark_fetch.py "<LARK_URL_OR_RECORD_ID>"
```
- Automatically resolves `/record/<short_code>` links (parallel `batch_get` + local cache), saves `lark_brief.md` + `lark_record.json`, and downloads 100% full-resolution original attachments into `Ref_Lark_Originals/` via `?extra={"bitablePerm":...}`.
- Read `lark_brief.md` and inspect EVERY downloaded reference image in `Ref_Lark_Originals/` before designing.

---

## Stage 2 — AI Art & Materiality (`SKILL TÁCH DS`)
Follow `studio/skills/tach-ds-render/SKILL.md` strictly:
- Condition the active AI agent's native image generator (Gemini / Codex — no extra `.env` keys required) directly on the Lark reference images.
- Render **1–2 detailed items per high-res frame** (never 5–10 tiny items upscaled 3×).
- Render **slim 6%–8% edge-hugging borders**, **tactile sculpted 3D title effects** (bevel, warm shading, texture), and **sleek props** on pure `#FFFFFF` (or contrasting flat backdrop for pure-white/clear-glass items).
- **NEVER fall back to flat procedural 2D PIL/SDF code** for 3D/glitter/organic/painted artwork — if image-gen hits quota, pause cleanly and inform the user.

---

## Stage 3 — Fast Precision Assembly (Python + Authentic Drive Clipart + POD Fonts)
1. **Clean Matting**:
   - Glossy white / clear-acrylic ornaments on `#FFFFFF`: use `studio/pod/matte_ai_acrylic_ornament.py` (v3 Topological Solid-Body Matte + BFS Exterior-Distance Bevel Guard — **ZERO global luminance knockout**, ZERO bevel holes!).
   - Solid opaque illustrations: use border flood-fill + backdrop color decontamination + connected-component separation.
2. **Authentic Clipart & Fonts from Drive**:
   - Locate exact Drive clipart folders (wake Google Drive Desktop if needed) and read official artist `Left.psd` / `Right.psd` transforms for 0.1px part fit.
   - Keep EVERY character sub-part (`Contact_Shadow`, `Body`, `Sneakers`, `Jeans`, `Tshirt`, `Face`, `Eyes`, `Hair`) as **separate editable sub-layers inside Layer Groups**!
   - Pick commercial POD `.ttf`/`.otf` fonts from the mounted DS font pool (`DS - 2026/`) — never generic system fonts — and **copy the exact custom-name `.ttf`/`.otf` into the task root folder** for PS/Customall upload!
3. **Strict 3-Tier Chính – Phụ – Nền Layout**:
   - **Tier 1 (Chính)**: Personalized clipart **~50%–54% of canvas height** + sculpted display title + unified full-width focal phrase.
   - **Tier 2 (Phụ)**: Tight cohesive quote lockups (`2.8×–3.8×` scale contrast between hero script and setup serif) + slim bench/prop + high-contrast custom names.
   - **Tier 3 (Nền/Khung)**: Slim 6%–8% edge-hugging border bleeding off edges; include hidden `safe zone` guide group and hide optional clutter props if they crowd Tier 1.
4. Write the layered `.comp` master project.

---

## Stage 4 — Live Polish, Editable Text & `export_psd` (AnhEmEverlas MCP)
When `anhemeverlas` MCP is available:
1. Call `open_project` on the generated `.comp` so the user sees it live in **AnhEmEverlas**.
2. Add or refine **live editable text layers** (`add_text`) for custom names/quotes and apply non-destructive GPU adjustments/masks (`add_adjustment`, `set_adjustment`, `add_mask`, `run_command`).
3. Verify visually via `preview`. Whenever the user requests tweaks (*"nhích trái 15px, đổi màu đậm hơn, ẩn layer phụ"*), execute live via `edit_layer` / `move_layer` / `undo` in 1 second without re-running the whole build script!
4. Export the final multi-layer Adobe Photoshop file directly via **`export_psd`** (`<Product Type>.psd`) — or use `studio/pod/comp_to_psd.py` as cross-platform fallback.

---

## Stage 5 — Consistent 7-Shot `MK/`, Customall `PREVIEW.jpg`, Macro QA & Approval-Gated ZIP
1. **7-Shot Consistent `MK/` (`1200×1200`)** — condition EVERY lifestyle mockup strictly on our finished `TP/<RecordID> Sample.png` (never mix conflicting-border RnD refs; keep the same human models & outfits across shots):
   - `MK/ADS.jpg` (hero lifestyle WITH editable `"CUSTOMIZE YOUR DESIGN"` top-right badge)
   - `MK/MK-DF.jpg` (exact same hero photo WITHOUT badge)
   - `MK/MK-1.jpg` (3/4 angled scene/bed drape)
   - `MK/MK-2.jpg` (full flat upright view for true scale)
   - `MK/MK-3.jpg` (secondary lifestyle featuring the same models/outfits)
   - `MK/MK-review.jpg` (natural top-down customer review photo)
   - `MK/PREVIEW.jpg` (**BLANK product mockup with NO clipart & NO custom names** for Customall live preview!)
2. **Lean DS + PS + Customall Output Folder**:
   - Root: `<Product Type>.psd`, `<CustomNameFont>.ttf`/`.otf`
   - `TP/`: `File in.png` (clean fulfillment blank) + `<RecordID> Sample.png` (full sample)
   - `MK/`: 7 shots above
   - `QA/`: 200%–400% Dual-Backdrop (`#F5F7FA` white & `#000000` black) & Ref-vs-Ours comparison sheet
3. **Verify & Present (NO `.zip` Yet!)**:
   - Verify `.psd` dimensions/integrity via `sips`/PIL and visually inspect all `QA/` sheets.
   - Present clickable `file://` previews & open `.comp` for user review; **ONLY pack a versioned `.zip` (`_v1.zip`, `_v2.zip`) when the user explicitly says `"giao file"` / `"đóng zip"`!**
