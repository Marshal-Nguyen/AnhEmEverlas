#!/usr/bin/env python3
"""
Cross-Platform POD Pre-Flight, DTG/DTF Alpha Halftone Fixer & CMYK Production Pipeline
Works identically on Windows, macOS, and Linux!
  - On macOS: uses Apple ColorSync (`cmyk_engine.swift`) when available, or `--engine pillow` (LittleCMS2).
  - On Windows / Linux: automatically runs pure-Python Pillow `ImageCms` (LittleCMS2) with bundled ICC profiles!

Usage:
  python3 pod/pod_preflight.py \
    --input design.png \
    --icc icc-profiles/Coated_Fogra39L_VIGC_300.icc \
    --dpi 300 --tac-limit 300 --out-dir outputs/pod-preflight
"""

import argparse
import json
import math
import os
import platform
import shutil
import subprocess
import sys
from PIL import Image, ImageChops, ImageCms

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
POD_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_ICC = os.path.join(BASE, "icc-profiles", "Coated_Fogra39L_VIGC_300.icc")


def flatten_comp_to_png(comp_path, out_png):
    """Flatten a .comp package's visible pixel layers into an RGBA PNG (preserving canvas transparency)."""
    with open(os.path.join(comp_path, "manifest.json"), encoding="utf-8") as f:
        manifest = json.load(f)
    w, h = manifest["width"], manifest["height"]
    dpi = manifest.get("resolution") or 300.0
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    rendered = {}
    children = {}
    for l in manifest["layers"]:
        children.setdefault(l.get("parentID"), []).append(l)

    ordered = []

    def visit(pid):
        for l in children.get(pid, []):
            ordered.append(l)
            if l.get("isGroup"):
                visit(l["id"])

    visit(None)

    for l in ordered:
        if not l.get("isVisible") or l.get("isGroup") or not l.get("imageFile"):
            continue
        im = Image.open(os.path.join(comp_path, "images", l["imageFile"])).convert("RGBA")
        t = l["transform"]
        ox, oy = int(round(t["origin"][0])), int(round(t["origin"][1]))
        sw, sh = int(round(t["size"][0])), int(round(t["size"][1]))
        if im.size != (sw, sh):
            im = im.resize((sw, sh), Image.Resampling.LANCZOS)
        if l.get("maskFile") and l.get("maskEnabled", True):
            mk = Image.open(os.path.join(comp_path, "images", l["maskFile"])).convert("L")
            if mk.size != im.size:
                mk = mk.resize(im.size, Image.Resampling.LANCZOS)
            r, g, b, a = im.split()
            im = Image.merge("RGBA", (r, g, b, ImageChops.multiply(a, mk)))
        layer_full = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        layer_full.paste(im, (ox, oy))
        op = l.get("opacity", 1.0)
        if op < 1.0:
            r, g, b, a = layer_full.split()
            layer_full = Image.merge("RGBA", (r, g, b, a.point(lambda v: int(round(v * op)))))
        if l.get("maskSourceID") and l["maskSourceID"] in rendered:
            base_a = rendered[l["maskSourceID"]].split()[3]
            r, g, b, a = layer_full.split()
            layer_full = Image.merge("RGBA", (r, g, b, ImageChops.multiply(a, base_a)))
        rendered[l["id"]] = layer_full
        bm = l.get("blendMode", "Normal")
        if bm == "Normal":
            canvas = Image.alpha_composite(canvas, layer_full)
        elif bm == "Screen":
            blended = ImageChops.screen(canvas.convert("RGB"), layer_full.convert("RGB")).convert("RGBA")
            canvas = Image.composite(blended, canvas, layer_full.split()[3])
        elif bm == "Linear Dodge (Add)":
            blended = ImageChops.add(canvas.convert("RGB"), layer_full.convert("RGB")).convert("RGBA")
            canvas = Image.composite(blended, canvas, layer_full.split()[3])
        elif bm == "Multiply":
            blended = ImageChops.multiply(canvas.convert("RGB"), layer_full.convert("RGB")).convert("RGBA")
            canvas = Image.composite(blended, canvas, layer_full.split()[3])

    canvas.save(out_png, "PNG", dpi=(dpi, dpi))
    return dpi


def run_pillow_cmyk_engine(input_path, icc_path, out_dir, dpi=300.0, tac_limit=300.0, black_lock=True):
    """
    100% Cross-Platform (Windows + macOS + Linux) CMYK separation, Soft-Proof, Gamut Warning,
    TAC% Ink Coverage Heatmap, Pure-Black 100% K lock, and 300 DPI ICC-embedded TIFF/PDF export
    powered by Pillow ImageCms (LittleCMS2).
    """
    src_rgba = Image.open(input_path).convert("RGBA")
    w, h = src_rgba.size
    # Flatten transparent areas over white paper for CMYK separation
    rgb = Image.new("RGB", (w, h), (255, 255, 255))
    rgb.paste(src_rgba, (0, 0), src_rgba)

    srgb_prof = ImageCms.createProfile("sRGB")
    cmyk_prof = ImageCms.getOpenProfile(icc_path)
    icc_bytes = open(icc_path, "rb").read()

    # 1. Exact ICC sRGB -> CMYK separation (Relative Colorimetric + Black Point Compensation)
    rgb_to_cmyk = ImageCms.buildTransformFromOpenProfiles(
        srgb_prof, cmyk_prof, "RGB", "CMYK",
        renderingIntent=ImageCms.Intent.RELATIVE_COLORIMETRIC,
        flags=ImageCms.Flags.BLACKPOINTCOMPENSATION,
    )
    cmyk_im = ImageCms.applyTransform(rgb, rgb_to_cmyk)

    # 2. Optional Pure-Black 100% K lock & TAC% cap + TAC Heatmap generation
    cpx = cmyk_im.load()
    rpx = rgb.load()
    tac_map = Image.new("RGB", (w, h), (18, 22, 28))
    tpx = tac_map.load()

    max_tac = 0.0
    sum_tac = 0.0
    over_tac = 0
    total = max(1, w * h)

    for y in range(h):
        for x in range(w):
            c, m, yk, k = cpx[x, y]
            r, g, b = rpx[x, y]
            if black_lock:
                # Near-pure neutral black -> pure 100% K ink for razor-sharp registration
                if max(r, g, b) <= 22 and (max(r, g, b) - min(r, g, b)) <= 8:
                    c, m, yk, k = 0, 0, 0, 255
            tac = (c + m + yk + k) * (100.0 / 255.0)
            if tac > tac_limit:
                over_tac += 1
                if black_lock:
                    scale = tac_limit / max(1.0, tac)
                    c = int(round(c * scale))
                    m = int(round(m * scale))
                    yk = int(round(yk * scale))
                    k = int(round(k * scale))
                    tac = (c + m + yk + k) * (100.0 / 255.0)
            cpx[x, y] = (c, m, yk, k)
            if tac > max_tac:
                max_tac = tac
            sum_tac += tac

            # Visual TAC Heatmap: safe green/cyan (<240%), warm amber (240..limit), neon red (>limit)
            if tac > tac_limit - 0.5 and over_tac > 0 and ((c + m + yk + k) * (100.0 / 255.0) >= tac_limit - 1.0):
                tpx[x, y] = (255, 42, 64)
            elif tac >= tac_limit * 0.88:
                tpx[x, y] = (245, 168, 36)
            elif tac >= tac_limit * 0.65:
                tpx[x, y] = (46, 178, 132)
            else:
                v = int(min(255, tac * 0.55))
                tpx[x, y] = (20, 32 + v // 3, 46 + v // 2)

    # 3. Round-trip CMYK -> sRGB Soft-Proof + Out-of-Gamut Delta Map
    cmyk_to_rgb = ImageCms.buildTransformFromOpenProfiles(
        cmyk_prof, srgb_prof, "CMYK", "RGB",
        renderingIntent=ImageCms.Intent.RELATIVE_COLORIMETRIC,
        flags=ImageCms.Flags.BLACKPOINTCOMPENSATION,
    )
    soft_proof = ImageCms.applyTransform(cmyk_im, cmyk_to_rgb)
    spx = soft_proof.load()
    gamut_map = Image.new("RGB", (w, h), (22, 24, 28))
    gpx = gamut_map.load()
    oog_count = 0
    for y in range(h):
        for x in range(w):
            r0, g0, b0 = rpx[x, y]
            r1, g1, b1 = spx[x, y]
            delta = abs(r0 - r1) + abs(g0 - g1) + abs(b0 - b1)
            if delta >= 42:
                oog_count += 1
                gpx[x, y] = (255, 136, 0)
            else:
                gray = int((0.299 * r1 + 0.587 * g1 + 0.114 * b1) * 0.5)
                gpx[x, y] = (gray, gray, gray)

    # 4. Save production CMYK TIFF, CMYK PDF, Soft-Proof sRGB, Gamut Map, TAC Map
    tiff_path = os.path.join(out_dir, "print_cmyk_300dpi.tif")
    pdf_path = os.path.join(out_dir, "print_cmyk_300dpi.pdf")
    soft_path = os.path.join(out_dir, "gamut_safe_srgb_300dpi.png")
    gamut_path = os.path.join(out_dir, "out_of_gamut_map.png")
    tac_path = os.path.join(out_dir, "tac_heatmap.png")

    cmyk_im.save(tiff_path, format="TIFF", compression="tiff_lzw", dpi=(dpi, dpi), icc_profile=icc_bytes)
    cmyk_im.save(pdf_path, format="PDF", resolution=dpi)
    soft_proof.save(soft_path, format="PNG", dpi=(dpi, dpi))
    gamut_map.save(gamut_path, format="PNG")
    tac_map.save(tac_path, format="PNG")

    metrics = {
        "engine": "pillow-lcms2",
        "width": w,
        "height": h,
        "dpi": dpi,
        "icc_profile": os.path.basename(icc_path),
        "tac_limit": tac_limit,
        "black_lock": black_lock,
        "max_tac_percent": round(max_tac, 2),
        "mean_tac_percent": round(sum_tac / total, 2),
        "over_tac_percent": round((over_tac / total) * 100.0, 3),
        "out_of_gamut_percent": round((oog_count / total) * 100.0, 3),
        "outputs": {
            "cmyk_tiff": tiff_path,
            "cmyk_pdf": pdf_path,
            "soft_proof_png": soft_path,
            "out_of_gamut_map": gamut_path,
            "tac_heatmap": tac_path,
        },
    }
    with open(os.path.join(out_dir, "cmyk_metrics.json"), "w", encoding="utf-8") as f:
        json.dump(metrics, f, indent=2)
    return metrics


def analyze_and_fix_dtg_alpha(input_rgba_path, out_dir, dpi=300.0, halftone_pitch=6.0):
    """
    POD DTG/DTF Semi-Transparent Alpha Audit & Fixer (100% Cross-Platform):
    - Detects semi-transparent pixels (1 <= alpha <= 254) that cause chalky white-underbase halos on dark garments.
    - Generates alpha_hazard_map.png, dtg_hard_alpha_300dpi.png, and dtg_halftone_300dpi.png (45° dot screen).
    """
    im = Image.open(input_rgba_path).convert("RGBA")
    w, h = im.size
    px = im.load()

    hazard = Image.new("RGB", (w, h), (16, 20, 26))
    hpx = hazard.load()
    hard_im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    hdpx = hard_im.load()
    ht_im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    htpx = ht_im.load()

    semi_count = 0
    opaque_count = 0
    transparent_count = 0
    c45 = 0.7071067811865476
    inv_pitch = 1.0 / max(2.0, halftone_pitch)

    for y in range(h):
        cy = (y // 16) % 2
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                transparent_count += 1
                chk = 26 if ((x // 16) % 2 == cy) else 18
                hpx[x, y] = (chk, chk + 2, chk + 6)
            elif a == 255:
                opaque_count += 1
                gray = int((0.299 * r + 0.587 * g + 0.114 * b) * 0.48)
                hpx[x, y] = (gray, gray + 8, gray + 14)
                hdpx[x, y] = (r, g, b, 255)
                htpx[x, y] = (r, g, b, 255)
            else:
                semi_count += 1
                hpx[x, y] = (255, 52, 168)
                if a >= 165:
                    hdpx[x, y] = (r, g, b, 255)
                u = (x * c45 - y * c45) * inv_pitch
                v = (x * c45 + y * c45) * inv_pitch
                du = (u - math.floor(u)) - 0.5
                dv = (v - math.floor(v)) - 0.5
                dot_dist2 = (du * du + dv * dv) * 2.0
                if (a / 255.0) > dot_dist2 and a >= 18:
                    htpx[x, y] = (r, g, b, 255)

    non_empty = max(1, opaque_count + semi_count)
    semi_pct = (semi_count / non_empty) * 100.0

    hazard_path = os.path.join(out_dir, "alpha_hazard_map.png")
    hard_path = os.path.join(out_dir, "dtg_hard_alpha_300dpi.png")
    ht_path = os.path.join(out_dir, "dtg_halftone_300dpi.png")

    hazard.save(hazard_path, "PNG")
    hard_im.save(hard_path, "PNG", dpi=(dpi, dpi))
    ht_im.save(ht_path, "PNG", dpi=(dpi, dpi))

    return {
        "has_transparency": transparent_count > 0 or semi_count > 0,
        "opaque_pixels": opaque_count,
        "transparent_pixels": transparent_count,
        "semi_transparent_pixels": semi_count,
        "semi_transparent_percent": round(semi_pct, 3),
        "dtg_safe_original": semi_pct <= 0.5,
        "outputs": {
            "alpha_hazard_map": hazard_path,
            "dtg_hard_alpha_png": hard_path,
            "dtg_halftone_png": ht_path,
        },
    }


def main():
    parser = argparse.ArgumentParser(description="Cross-Platform POD Pre-Flight, DTG Alpha Fixer & CMYK Export Pipeline")
    parser.add_argument("--input", required=True, help="Input image (.png/.jpg/.tif) or .comp project")
    parser.add_argument("--icc", default=DEFAULT_ICC, help="CMYK ICC profile path")
    parser.add_argument("--dpi", type=float, default=300.0, help="Target print DPI (default 300)")
    parser.add_argument("--tac-limit", type=float, default=300.0, help="Max Total Ink Coverage percent (default 300)")
    parser.add_argument("--no-black-lock", action="store_true", help="Disable pure-black / TAC cap on CMYK export")
    parser.add_argument("--halftone-pitch", type=float, default=6.0, help="Halftone dot pitch in px at 300 DPI")
    parser.add_argument("--engine", choices=["auto", "pillow", "swift"], default="auto", help="CMYK separation engine")
    parser.add_argument("--no-playwright", action="store_true", help="Skip optional Playwright Chromium dashboard")
    parser.add_argument("--out-dir", required=True, help="Output directory for preflight report & production files")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    input_path = os.path.abspath(args.input)
    dpi = args.dpi

    if input_path.endswith(".comp") and os.path.isdir(input_path):
        work_input = os.path.join(args.out_dir, "_flattened_input.png")
        dpi = flatten_comp_to_png(input_path, work_input)
    else:
        work_input = input_path

    use_swift = (
        args.engine == "swift"
        or (args.engine == "auto" and platform.system() == "Darwin" and shutil.which("swift") and os.path.isfile(os.path.join(POD_DIR, "cmyk_engine.swift")))
    )

    if use_swift:
        print("[1/3] Running Apple ColorSync (Swift) CMYK separation, Soft-Proof, Gamut Warning & TAC analysis...")
        cmyk_cmd = [
            "swift",
            os.path.join(POD_DIR, "cmyk_engine.swift"),
            work_input,
            os.path.abspath(args.icc),
            args.out_dir,
            str(dpi),
            str(args.tac_limit),
            "0" if args.no_black_lock else "1",
        ]
        subprocess.check_call(cmyk_cmd, stdout=subprocess.DEVNULL)
        with open(os.path.join(args.out_dir, "cmyk_metrics.json"), encoding="utf-8") as f:
            cmyk_metrics = json.load(f)
    else:
        print("[1/3] Running Cross-Platform Pillow ImageCms (LittleCMS2) CMYK separation, Soft-Proof & TAC analysis...")
        cmyk_metrics = run_pillow_cmyk_engine(
            work_input,
            os.path.abspath(args.icc),
            args.out_dir,
            dpi=dpi,
            tac_limit=args.tac_limit,
            black_lock=not args.no_black_lock,
        )

    print("[2/3] Running DTG/DTF Semi-Transparent Alpha audit & 45-degree Halftone conversion...")
    alpha_metrics = analyze_and_fix_dtg_alpha(work_input, args.out_dir, dpi=dpi, halftone_pitch=args.halftone_pitch)

    summary = {
        "input": input_path,
        "work_input": work_input,
        "cmyk": cmyk_metrics,
        "dtg_alpha": alpha_metrics,
    }
    summary_path = os.path.join(args.out_dir, "preflight_summary.json")
    with open(summary_path, "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2)

    if not args.no_playwright and shutil.which("node"):
        print("[3/3] Generating Playwright POD Pre-Flight Visual Report...")
        pw_cmd = [
            "node",
            os.path.join(POD_DIR, "playwright_pod_report.mjs"),
            "--summary", summary_path,
            "--out-dir", args.out_dir,
        ]
        try:
            subprocess.check_call(pw_cmd)
        except subprocess.CalledProcessError:
            print("[3/3] Skipped Playwright dashboard (install playwright via `npm i -g playwright` to enable HTML report). All PNG/TIFF/PDF/JSON outputs are ready!")
    else:
        print("[3/3] Done! Saved CMYK TIFF/PDF, Soft-Proof, Gamut/TAC maps, DTG Halftone & preflight_summary.json.")


if __name__ == "__main__":
    main()
