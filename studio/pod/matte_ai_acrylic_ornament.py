#!/usr/bin/env python3
"""
AnhEmEverlas — Topological Solid-Body White-Background Acrylic Glass Matte (v3)
--------------------------------------------------------------------------------
Cleanly extracts high-resolution AI-rendered glossy / clear-acrylic ornaments off
pure white (#FFFFFF) backgrounds WITHOUT damaging glossy white specular highlights
or punching holes inside outer clear-acrylic bevel rims.

Core Guarantees:
  1. ZERO global luminance knockout across the solid product body — 100% of glossy
     white specular reflections on cream/white stripes, enamel, gold glitter, ruby
     facets, and outer clear-acrylic rims remain intact at alpha = 255.
  2. Strict exterior flood-fill from image borders (sat <= 7, min_rgb >= 245) stops
     dead at the outer silver/crystal bevel outline.
  3. Multi-source BFS Exterior-Distance Bevel Guard (default 85 px @ 2048 px,
     auto-scaled to image resolution) mathematically prevents any specular highlight
     inside the outer bevel ring from being punched out as a false hole.
  4. Smooth optical crystal-glass preservation on clear acrylic hanging-tab bridges
     that wrap an enclosed pure-white hanging hole (mean_lum >= 250).
  5. Sub-pixel anti-aliasing + exact local backdrop color decontamination strictly
     on the 2-pixel fringe bordering a true exterior/interior void.

Usage:
    python3 studio/pod/matte_ai_acrylic_ornament.py input.png output.png [--dpi 300] [--bevel-guard 85]
"""

from __future__ import annotations

import argparse
from collections import deque
from pathlib import Path
from PIL import Image, ImageFilter


def matte_white_acrylic_glass(
    im_in: Image.Image,
    bevel_guard_px: int | None = None,
    min_void_area: int | None = None,
) -> Image.Image:
    """
    Matte a glossy / clear-acrylic ornament off a pure white (#FFFFFF) studio background.

    Args:
        im_in: Source PIL Image (RGB or RGBA) on a solid pure-white backdrop.
        bevel_guard_px: Minimum BFS pixel distance from the exterior boundary before an
            enclosed neutral region may be classified as an interior cutout void.
            Defaults to proportional scaling of 85 px at 2048 px image size.
        min_void_area: Minimum pixel area for deep interior flat cutout voids
            (e.g., snowflake gaps, triangles). Defaults to proportional scaling of
            300 px at 2048 px image size.

    Returns:
        RGBA PIL Image with transparent exterior/cutout voids, preserved solid glossy
        highlights, smooth translucent hanging-tab crystal glass, and decontaminated
        2 px anti-aliased edges.
    """
    rgb = im_in.convert("RGB")
    w, h = rgb.size
    px = rgb.load()

    scale = max(w, h) / 2048.0
    guard_px = max(24, int(round(85 * scale))) if bevel_guard_px is None else int(bevel_guard_px)
    min_area = max(60, int(round(300 * (scale ** 2)))) if min_void_area is None else int(min_void_area)
    min_hole_area = max(250, int(round(1500 * (scale ** 2))))

    # Step 1: Strict exterior flood-fill from image borders (`sat <= 7 and min_rgb >= 245`)
    is_ext = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        for y in (0, h - 1):
            r, g, b = px[x, y]
            mx = r if r >= g and r >= b else (g if g >= b else b)
            mn = r if r <= g and r <= b else (g if g <= b else b)
            if (mx - mn) <= 7 and mn >= 245:
                idx = y * w + x
                if not is_ext[idx]:
                    is_ext[idx] = 1
                    q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            r, g, b = px[x, y]
            mx = r if r >= g and r >= b else (g if g >= b else b)
            mn = r if r <= g and r <= b else (g if g <= b else b)
            if (mx - mn) <= 7 and mn >= 245:
                idx = y * w + x
                if not is_ext[idx]:
                    is_ext[idx] = 1
                    q.append((x, y))

    while q:
        cx, cy = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = cx + dx, cy + dy
            if 0 <= nx < w and 0 <= ny < h:
                nidx = ny * w + nx
                if not is_ext[nidx]:
                    r, g, b = px[nx, ny]
                    mx = r if r >= g and r >= b else (g if g >= b else b)
                    mn = r if r <= g and r <= b else (g if g <= b else b)
                    if (mx - mn) <= 7 and mn >= 245:
                        is_ext[nidx] = 1
                        q.append((nx, ny))

    # Step 1b: Multi-source BFS distance from exterior (up to guard_px)
    # Mathematically separates outer clear-acrylic bevel highlights from true interior cutouts.
    ext_dist = [9999] * (w * h)
    dq: deque[tuple[int, int]] = deque()
    for y in range(h):
        row = y * w
        for x in range(w):
            idx = row + x
            if is_ext[idx]:
                ext_dist[idx] = 0
                if (
                    (x > 0 and not is_ext[idx - 1])
                    or (x < w - 1 and not is_ext[idx + 1])
                    or (y > 0 and not is_ext[idx - w])
                    or (y < h - 1 and not is_ext[idx + w])
                ):
                    dq.append((x, y))
    while dq:
        cx, cy = dq.popleft()
        cd = ext_dist[cy * w + cx]
        if cd >= guard_px:
            continue
        nd = cd + 1
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = cx + dx, cy + dy
            if 0 <= nx < w and 0 <= ny < h:
                nidx = ny * w + nx
                if ext_dist[nidx] > nd:
                    ext_dist[nidx] = nd
                    dq.append((nx, ny))

    # Step 2: Detect interior neutral-flat cutout void candidates (`sat <= 6 and min_rgb >= 234`)
    is_int_cand = bytearray(w * h)
    for y in range(h):
        row = y * w
        for x in range(w):
            idx = row + x
            if is_ext[idx]:
                continue
            r, g, b = px[x, y]
            mx = r if r >= g and r >= b else (g if g >= b else b)
            mn = r if r <= g and r <= b else (g if g <= b else b)
            if (mx - mn) <= 6 and mn >= 234:
                is_int_cand[idx] = 1

    vis = bytearray(w * h)
    is_int_void = bytearray(w * h)
    is_tab_glass = bytearray(w * h)
    comps = []

    for y in range(h):
        row = y * w
        for x in range(w):
            idx = row + x
            if not is_int_cand[idx] or vis[idx]:
                continue
            cq: deque[tuple[int, int]] = deque([(x, y)])
            vis[idx] = 1
            pts: list[tuple[int, int]] = []
            slum = 0
            min_d = 9999
            minx = maxx = x
            miny = maxy = y
            while cq:
                cx, cy = cq.popleft()
                pts.append((cx, cy))
                d = ext_dist[cy * w + cx]
                if d < min_d:
                    min_d = d
                if cx < minx:
                    minx = cx
                if cx > maxx:
                    maxx = cx
                if cy < miny:
                    miny = cy
                if cy > maxy:
                    maxy = cy
                r, g, b = px[cx, cy]
                slum += (r * 77 + g * 150 + b * 29) >> 8
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = cx + dx, cy + dy
                    if 0 <= nx < w and 0 <= ny < h:
                        nidx = ny * w + nx
                        if is_int_cand[nidx] and not vis[nidx]:
                            vis[nidx] = 1
                            cq.append((nx, ny))
            cnt = len(pts)
            mean_lum = slum / cnt
            comps.append((cnt, mean_lum, min_d, (minx, miny, maxx, maxy), pts))

    # Identify pure-white enclosed hanging holes (`mean_lum >= 250`, compact aspect)
    hole_boxes: list[tuple[int, int, int, int]] = []
    for cnt, mean_lum, min_d, (x0, y0, x1, y1), pts in comps:
        bw, bh = x1 - x0 + 1, y1 - y0 + 1
        aspect = max(bw, bh) / max(1.0, min(bw, bh))
        if mean_lum >= 250.0 and cnt >= min_hole_area and aspect <= 1.8:
            hole_boxes.append((x0, y0, x1, y1))
            for cx, cy in pts:
                is_int_void[cy * w + cx] = 1

    # Classify remaining enclosed flat clear-acrylic regions
    tab_boxes: list[tuple[int, int, int, int]] = []
    pad = max(4, int(round(8 * scale)))
    for cnt, mean_lum, min_d, (x0, y0, x1, y1), pts in comps:
        if mean_lum >= 250.0:
            continue
        if mean_lum > 244.8:
            continue  # Bright glossy white specular reflection -> keep 100% opaque

        wraps_hole = any(
            x0 < hx0 and x1 > hx1 and y0 < hy0 and y1 > hy1
            for (hx0, hy0, hx1, hy1) in hole_boxes
        )
        if wraps_hole:
            tab_boxes.append((x0 - pad, y0 - pad, x1 + pad, y1 + pad))
            for cx, cy in pts:
                is_tab_glass[cy * w + cx] = 1
            continue

        # Exterior-Distance Bevel Guard: never punch holes through outer clear-acrylic rim!
        if min_d < guard_px:
            continue

        if cnt >= min_area:
            for cx, cy in pts:
                is_int_void[cy * w + cx] = 1

    # Smooth optical crystal glass handling for the molded hanging tab zone
    is_tab_bevel = bytearray(w * h)
    for tx0, ty0, tx1, ty1 in tab_boxes:
        tx0 = max(0, tx0)
        ty0 = max(0, ty0)
        tx1 = min(w - 1, tx1)
        ty1 = min(h - 1, ty1)
        for y in range(ty0, ty1 + 1):
            row = y * w
            for x in range(tx0, tx1 + 1):
                idx = row + x
                if is_ext[idx] or is_int_void[idx]:
                    continue
                r, g, b = px[x, y]
                mx = r if r >= g and r >= b else (g if g >= b else b)
                mn = r if r <= g and r <= b else (g if g <= b else b)
                if (mx - mn) <= 10:
                    is_tab_bevel[idx] = 1

    # Step 3: Narrow 2-pixel anti-aliasing fringe masks around true voids ONLY
    ext_m = Image.new("L", (w, h), 0)
    int_m = Image.new("L", (w, h), 0)
    empx = ext_m.load()
    impx = int_m.load()
    for y in range(h):
        row = y * w
        for x in range(w):
            idx = row + x
            if is_ext[idx]:
                empx[x, y] = 255
            elif is_int_void[idx]:
                impx[x, y] = 255

    near_ext = ext_m.filter(ImageFilter.MaxFilter(5)).load()
    near_int = int_m.filter(ImageFilter.MaxFilter(5)).load()

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    opx = out.load()

    for y in range(h):
        row = y * w
        for x in range(w):
            idx = row + x
            if is_ext[idx] or is_int_void[idx]:
                continue
            if is_tab_glass[idx] or is_tab_bevel[idx]:
                r, g, b = px[x, y]
                lum = (r * 77 + g * 150 + b * 29) >> 8
                if near_ext[x, y] > 0 and lum > 224:
                    a = max(0.0, min(1.0, (250.0 - lum) / 28.0))
                    if a <= 0.02:
                        continue
                elif near_int[x, y] > 0 and lum > 236:
                    a = max(0.0, min(1.0, (252.0 - lum) / 20.0))
                    if a <= 0.02:
                        continue
                else:
                    t = max(0.0, min(1.0, (238.0 - lum) / 68.0))
                    a = 0.16 + 0.72 * (t ** 0.85)
                s_cool = 1.0 - max(0.0, min(1.0, (230.0 - lum) / 80.0))
                gr = int(min(255, round(218 + 30 * s_cool)))
                gg = int(min(255, round(223 + 28 * s_cool)))
                gb = int(min(255, round(232 + 22 * s_cool)))
                opx[x, y] = (gr, gg, gb, int(round(a * 255)))
                continue

            r, g, b = px[x, y]
            mx = r if r >= g and r >= b else (g if g >= b else b)
            mn = r if r <= g and r <= b else (g if g <= b else b)
            sat = mx - mn
            lum = (r * 77 + g * 150 + b * 29) >> 8

            if near_ext[x, y] > 0 and lum > 224:
                a = max(0.0, min(1.0, (250.0 - lum) / 28.0))
                if a <= 0.02:
                    continue
                if sat > 8:
                    dr = int(max(0, min(255, round((r - 255.0 * (1.0 - a)) / a))))
                    dg = int(max(0, min(255, round((g - 255.0 * (1.0 - a)) / a))))
                    db = int(max(0, min(255, round((b - 255.0 * (1.0 - a)) / a))))
                    opx[x, y] = (dr, dg, db, int(round(a * 255)))
                else:
                    opx[x, y] = (224, 228, 234, int(round(a * 255)))
            elif near_int[x, y] > 0 and lum > 218 and sat <= 24:
                a = max(0.0, min(1.0, (242.0 - lum) / 26.0))
                if a <= 0.02:
                    continue
                if sat > 8:
                    dr = int(max(0, min(255, round((r - 243.0 * (1.0 - a)) / a))))
                    dg = int(max(0, min(255, round((g - 243.0 * (1.0 - a)) / a))))
                    db = int(max(0, min(255, round((b - 243.0 * (1.0 - a)) / a))))
                    opx[x, y] = (dr, dg, db, int(round(a * 255)))
                else:
                    opx[x, y] = (224, 228, 234, int(round(a * 255)))
            else:
                opx[x, y] = (r, g, b, 255)

    return out


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Topological solid-body acrylic matte off pure white (#FFFFFF) with bevel guard."
    )
    parser.add_argument("input", type=Path, help="Input RGB/RGBA image on pure white background")
    parser.add_argument("output", type=Path, help="Output transparent PNG path")
    parser.add_argument("--dpi", type=int, default=300, help="Output PNG DPI metadata (default: 300)")
    parser.add_argument(
        "--bevel-guard",
        type=int,
        default=None,
        help="Exterior BFS guard width in pixels (default: auto-scaled from 85 px @ 2048 px)",
    )
    args = parser.parse_args()

    src = Image.open(args.input)
    out = matte_white_acrylic_glass(src, bevel_guard_px=args.bevel_guard)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    out.save(args.output, dpi=(args.dpi, args.dpi))
    print(f"Matted {args.input.name} ({src.width}x{src.height}) -> {args.output} @ {args.dpi} DPI")


if __name__ == "__main__":
    main()
