#!/usr/bin/env python3
"""
AnhEmEverlas — Unified Molded-Acrylic SDF & 300 DPI Glitter Engine (Cross-Platform: Windows / macOS / Linux)
------------------------------------------------------------------------------------------------------------
Reusable studio engine built from Lesson 14 to eliminate:
  1. Blurry upscaled multi-item ornament sheets (renders natively at full 300 DPI).
  2. Disconnected hanging loops ("lỗ móc") & double-ring seams at candy-cane / acrylic intersections
     (fuses ALL structural strokes + outer clear beveled acrylic + hanging hole into ONE continuous
     molded SDF via polynomial smooth-minimum `smin`).
  3. Stepped circular halo artifacts on optical bling sparkles (uses true Gaussian radial bloom).
  4. Enclosed dark pinholes inside threshold-isolated glitter silhouettes (flood-fills interior holes).
"""

from __future__ import annotations

from collections import deque
import math
import random
from PIL import Image, ImageDraw, ImageFilter, ImageFont


def smin(a: float, b: float, k: float = 12.0) -> float:
    """Polynomial smooth-minimum (Inigo Quilez) for organic molded acrylic & candy-cane fillets."""
    h = max(k - abs(a - b), 0.0) / k
    return min(a, b) - h * h * k * 0.25


def catmull_rom_polyline(
    pts: list[tuple[float, float]],
    closed: bool = True,
    samples: int = 16,
) -> list[tuple[float, float]]:
    """Interpolates smooth Catmull-Rom spline samples along a control polyline."""
    n = len(pts)
    if n < 2:
        return pts
    out: list[tuple[float, float]] = []
    segs = n if closed else n - 1
    for i in range(segs):
        p0 = pts[(i - 1) % n] if closed else pts[max(0, i - 1)]
        p1 = pts[i]
        p2 = pts[(i + 1) % n] if closed else pts[min(n - 1, i + 1)]
        p3 = pts[(i + 2) % n] if closed else pts[min(n - 1, i + 2)]
        for s in range(samples):
            t = s / float(samples)
            t2, t3 = t * t, t * t * t
            x = 0.5 * (
                (2 * p1[0])
                + (-p0[0] + p2[0]) * t
                + (2 * p0[0] - 5 * p1[0] + 4 * p2[0] - p3[0]) * t2
                + (-p0[0] + 3 * p1[0] - 3 * p2[0] + p3[0]) * t3
            )
            y = 0.5 * (
                (2 * p1[1])
                + (-p0[1] + p2[1]) * t
                + (2 * p0[1] - 5 * p1[1] + 4 * p2[1] - p3[1]) * t2
                + (-p0[1] + 3 * p1[1] - 3 * p2[1] + p3[1]) * t3
            )
            out.append((x, y))
    if not closed:
        out.append(pts[-1])
    return out


def render_unified_acrylic_candy_cane(
    w: int,
    h: int,
    polylines: list[tuple[list[tuple[float, float]], bool, float]],
    glass_pad: float = 13.5,
    stripe_period: float = 52.0,
    top_loop: tuple[float, float, float, float] | None = None,
    joint_fillet: float = 11.0,
) -> Image.Image:
    """
    Renders a single unified molded crystal-clear beveled acrylic ornament with glossy 3D red-white
    micro-glitter candy-cane tubes and a seamlessly integrated hanging loop (`top_loop = (lx, ly, r_mid, tube_r)`).
    """
    all_segs = []
    for pid, (pts, closed, rad) in enumerate(polylines):
        dense = catmull_rom_polyline(pts, closed=closed, samples=14)
        n = len(dense)
        arc = 0.0
        count = n if closed else n - 1
        for i in range(count):
            x0, y0 = dense[i]
            x1, y1 = dense[(i + 1) % n]
            dx, dy = x1 - x0, y1 - y0
            seg_len = math.hypot(dx, dy)
            if seg_len < 1e-4:
                continue
            all_segs.append((x0, y0, dx, dy, seg_len * seg_len, seg_len, arc, rad, pid))
            arc += seg_len

    max_r = max(s[7] for s in all_segs) + glass_pad + 18
    bx0 = max(0, int(min(min(s[0], s[0] + s[2]) for s in all_segs) - max_r))
    by0 = max(0, int(min(min(s[1], s[1] + s[3]) for s in all_segs) - max_r))
    bx1 = min(w, int(max(max(s[0], s[0] + s[2]) for s in all_segs) + max_r) + 1)
    by1 = min(h, int(max(max(s[1], s[1] + s[3]) for s in all_segs) + max_r) + 1)
    if top_loop is not None:
        lx, ly, lr_mid, lt_r = top_loop
        lpad = lr_mid + lt_r + 24
        bx0 = max(0, min(bx0, int(lx - lpad)))
        by0 = max(0, min(by0, int(ly - lpad)))
        bx1 = min(w, max(bx1, int(lx + lpad) + 1))
        by1 = min(h, max(by1, int(ly + lpad) + 1))

    cell = 48
    grid: dict[tuple[int, int], list[int]] = {}
    for idx, (x0, y0, dx, dy, _, _, _, rad, _) in enumerate(all_segs):
        pad = rad + glass_pad + 18
        gx0 = int(min(x0, x0 + dx) - pad) // cell
        gx1 = int(max(x0, x0 + dx) + pad) // cell
        gy0 = int(min(y0, y0 + dy) - pad) // cell
        gy1 = int(max(y0, y0 + dy) + pad) // cell
        for gy in range(gy0, gy1 + 1):
            for gx in range(gx0, gx1 + 1):
                grid.setdefault((gx, gy), []).append(idx)

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = out.load()
    inv_period = (2.0 * math.pi) / stripe_period

    has_loop = top_loop is not None
    if has_loop:
        lx, ly, lr_mid, lt_r = top_loop
        l_hole_r = max(8.0, lr_mid - lt_r)

    for y in range(by0, by1):
        gy = y // cell
        for x in range(bx0, bx1):
            cand = grid.get((x // cell, gy))
            d_loop = 1e9
            d_hole = -1e9
            if has_loop:
                ld = math.hypot(x - lx, y - ly)
                d_loop = abs(ld - lr_mid) - lt_r
                d_hole = l_hole_r - ld

            if not cand and d_loop > 20.0:
                continue

            best_nd = 1e9
            second_nd = 1e9
            best_pid = -1
            best_s = 0.0
            best_signed_d = 0.0
            best_rad = 20.0
            best_nx, best_ny = 0.0, -1.0

            if cand:
                per_pid_best: dict[int, float] = {}
                for idx in cand:
                    x0, y0, dx, dy, l2, slen, arc, rad, pid = all_segs[idx]
                    t = max(0.0, min(1.0, ((x - x0) * dx + (y - y0) * dy) / l2))
                    cx, cy = x0 + dx * t, y0 + dy * t
                    vx, vy = x - cx, y - cy
                    dist = math.hypot(vx, vy)
                    nd = dist - rad
                    prev_p = per_pid_best.get(pid)
                    if prev_p is None or nd < prev_p:
                        per_pid_best[pid] = nd
                    if nd < best_nd:
                        best_nd = nd
                        best_pid = pid
                        best_rad = rad
                        best_s = arc + t * slen
                        if dist > 1e-4:
                            best_nx, best_ny = vx / dist, vy / dist
                        best_signed_d = (dx * vy - dy * vx) / slen

                for pid, pnd in per_pid_best.items():
                    if pid != best_pid and pnd < second_nd:
                        second_nd = pnd

            d_candy = smin(best_nd, second_nd, k=joint_fillet) if (second_nd < 1e8 and joint_fillet > 0.0) else best_nd
            d_glass_candy = d_candy - glass_pad
            if has_loop:
                d_acrylic = smin(d_glass_candy, d_loop, k=16.0)
                if d_hole > d_acrylic:
                    d_acrylic = d_hole
            else:
                d_acrylic = d_glass_candy

            if d_acrylic > 1.6 and d_candy > 1.2:
                continue

            if d_candy <= 0.8 and d_hole < 0.0:
                u = max(0.0, min(1.0, 1.0 + d_candy / best_rad))
                wave = math.sin((best_s + best_signed_d * 0.92) * inv_period)
                blend = max(0.0, min(1.0, (wave + 0.18) / 0.36))

                hval = ((x * 374761393 + y * 668265263) ^ (x * y * 1274126177)) & 255
                glit = (1.0 if hval > 234 else (-0.14 if hval < 36 else (hval / 255.0 - 0.5) * 0.16)) * (1.0 - blend)
                br = 206.0 * (1.0 - blend) + 254.0 * blend + 48.0 * max(0.0, glit)
                bg = 16.0 * (1.0 - blend) + 244.0 * blend + 32.0 * max(0.0, glit)
                bb = 26.0 * (1.0 - blend) + 218.0 * blend + 34.0 * max(0.0, glit)
                if glit < 0:
                    br *= 1.0 + glit
                    bg *= 1.0 + glit
                    bb *= 1.0 + glit

                edge_gold = math.exp(-((wave / 0.14) ** 2)) * 0.22
                br = br * (1.0 - edge_gold) + 240.0 * edge_gold
                bg = bg * (1.0 - edge_gold) + 196.0 * edge_gold
                bb = bb * (1.0 - edge_gold) + 92.0 * edge_gold

                nz = math.sqrt(max(0.02, 1.0 - min(0.98, u * u)))
                nx, ny = best_nx * u, best_ny * u
                ndotl = max(0.0, nx * (-0.38) + ny * (-0.56) + nz * 0.74)
                shade = 0.42 + 0.64 * ndotl
                spec = max(0.0, nx * (-0.22) + ny * (-0.35) + nz * 0.91) ** 22

                r = min(255.0, br * shade + 255.0 * spec * 0.78)
                g = min(255.0, bg * shade + 252.0 * spec * 0.76)
                b = min(255.0, bb * shade + 242.0 * spec * 0.72)
                if u > 0.86:
                    gt = min(1.0, (u - 0.86) / 0.14)
                    r = r * (1.0 - gt * 0.55) + 218.0 * (gt * 0.55)
                    g = g * (1.0 - gt * 0.55) + 172.0 * (gt * 0.55)
                    b = b * (1.0 - gt * 0.55) + 84.0 * (gt * 0.55)
                px[x, y] = (int(r), int(g), int(b), 255)
            elif d_acrylic <= 1.5:
                aa = 1.0 if d_acrylic <= 0.0 else max(0.0, 1.0 - d_acrylic / 1.5)
                edge_d = max(0.0, -d_acrylic)
                bevel_lip = math.exp(-(((edge_d - 2.4) / 2.2) ** 2))
                inner_sheen = math.exp(-(((edge_d - 6.5) / 3.5) ** 2)) * 0.25
                if has_loop and d_loop < d_glass_candy + 6.0:
                    ld = max(1e-4, math.hypot(x - lx, y - ly))
                    gnx, gny = (x - lx) / ld, (y - ly) / ld
                    if ld < lr_mid:
                        gnx, gny = -gnx, -gny
                else:
                    gnx, gny = best_nx, best_ny
                top_sheen = max(0.0, -gny * 0.55 - gnx * 0.35 + 0.48)
                glass_alpha = (0.28 + 0.58 * bevel_lip + inner_sheen + 0.14 * top_sheen * bevel_lip) * aa
                val = 216.0 + 39.0 * bevel_lip * min(1.0, top_sheen + 0.32)
                px[x, y] = (
                    int(min(255, val)),
                    int(min(255, val + 2)),
                    int(min(255, val + 7)),
                    int(min(255, round(glass_alpha * 255))),
                )
    return out


def fill_interior_holes(mask_l: Image.Image) -> Image.Image:
    """Flood-fills exterior background from image borders so enclosed interior pinholes in silhouettes become solid."""
    w, h = mask_l.size
    mpx = mask_l.load()
    ext = bytearray(w * h)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        if mpx[x, 0] < 128:
            ext[x] = 1
            q.append((x, 0))
        if mpx[x, h - 1] < 128:
            ext[(h - 1) * w + x] = 1
            q.append((x, h - 1))
    for y in range(h):
        if mpx[0, y] < 128 and not ext[y * w]:
            ext[y * w] = 1
            q.append((0, y))
        if mpx[w - 1, y] < 128 and not ext[y * w + w - 1]:
            ext[y * w + w - 1] = 1
            q.append((w - 1, y))
    while q:
        cx, cy = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = cx + dx, cy + dy
            if 0 <= nx < w and 0 <= ny < h:
                idx = ny * w + nx
                if not ext[idx] and mpx[nx, ny] < 128:
                    ext[idx] = 1
                    q.append((nx, ny))
    out = Image.new("L", (w, h), 255)
    opx = out.load()
    for y in range(h):
        row = y * w
        for x in range(w):
            if ext[row + x]:
                opx[x, y] = 0
    return out


def draw_bling_star(canvas: Image.Image, cx: int, cy: int, radius: int = 48, color=(255, 250, 224)):
    """Draws a smooth optical diamond bling star sparkle using true Gaussian radial bloom (zero flat disc rings)."""
    glow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gr = max(4, int(radius * 0.24))
    gd.ellipse((cx - gr, cy - gr, cx + gr, cy + gr), fill=color + (235,))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=max(3.0, radius * 0.26)))
    canvas.alpha_composite(glow)

    sp = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(sp)
    thin = max(2, int(radius * 0.095))
    d.polygon([(cx, cy - radius), (cx + thin, cy), (cx, cy + radius), (cx - thin, cy)], fill=(255, 255, 250, 255))
    d.polygon([(cx - radius, cy), (cx, cy - thin), (cx + radius, cy), (cx, cy + thin)], fill=(255, 255, 250, 255))
    dr = int(radius * 0.44)
    dt = max(2, int(thin * 0.50))
    d.polygon([(cx - dr, cy - dr), (cx + dt, cy - dt), (cx + dr, cy + dr), (cx - dt, cy + dt)], fill=(255, 252, 238, 200))
    d.polygon([(cx + dr, cy - dr), (cx + dt, cy + dt), (cx - dr, cy + dr), (cx - dt, cy - dt)], fill=(255, 252, 238, 200))
    cr = max(3, int(radius * 0.11))
    d.ellipse((cx - cr, cy - cr, cx + cr, cy + cr), fill=(255, 255, 255, 255))
    sp = sp.filter(ImageFilter.GaussianBlur(radius=0.6))
    canvas.alpha_composite(sp)
