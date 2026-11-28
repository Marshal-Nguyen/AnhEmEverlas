#!/usr/bin/env python3
"""
Convert any Compositor (.comp v22) layered project into a genuine Adobe Photoshop (.psd) file
with full Layer Names (Unicode luni), Layer Groups (lsct), Visibility flags, Opacity, 300 DPI
resolution resource (0x03ED), PackBits RLE channels, and RGBA flattened composite preview.
"""

import json
import struct
import sys
from pathlib import Path
from PIL import Image


def packbits_row(row: bytes) -> bytes:
    """Adobe PackBits RLE encoder for one scanline."""
    out = bytearray()
    n = len(row)
    i = 0
    while i < n:
        # Check for run of >= 3 identical bytes
        run_len = 1
        while i + run_len < n and run_len < 128 and row[i + run_len] == row[i]:
            run_len += 1
        if run_len >= 3:
            out.append((257 - run_len) & 0xFF)
            out.append(row[i])
            i += run_len
        else:
            lit_start = i
            lit_len = 0
            while i < n and lit_len < 128:
                if i + 2 < n and row[i] == row[i + 1] == row[i + 2]:
                    break
                i += 1
                lit_len += 1
            out.append(lit_len - 1)
            out.extend(row[lit_start:lit_start + lit_len])
    return bytes(out)


def encode_channel_rle(channel_bytes: bytes, w: int, h: int) -> bytes:
    """Encodes one 8-bit channel plane as PSD RLE (compression=1 + row byte counts + packed rows)."""
    if w == 0 or h == 0:
        return struct.pack(">H", 0)
    rows = [packbits_row(channel_bytes[y * w:(y + 1) * w]) for y in range(h)]
    counts = b"".join(struct.pack(">H", len(r)) for r in rows)
    return struct.pack(">H", 1) + counts + b"".join(rows)


def pascal_string_padded4(name: str) -> bytes:
    raw = name.encode("ascii", errors="replace")[:255]
    b = bytes([len(raw)]) + raw
    pad = (4 - (len(b) % 4)) % 4
    return b + (b"\x00" * pad)


def unicode_luni_block(name: str) -> bytes:
    utf16 = name.encode("utf-16-be")
    body = struct.pack(">I", len(name)) + utf16
    if len(body) % 2 == 1:
        body += b"\x00"
    return b"8BIMluni" + struct.pack(">I", len(body)) + body


def lsct_block(divider_type: int) -> bytes:
    """Section divider setting: 1 = open folder, 2 = closed folder, 3 = bounding divider (group end)."""
    body = struct.pack(">I", divider_type)
    if divider_type in (1, 2):
        body += b"8BIMpass"  # Pass-through blend mode for open groups
    return b"8BIMlsct" + struct.pack(">I", len(body)) + body


def build_resolution_resource(dpi: float) -> bytes:
    """Image Resource Block 0x03ED (ResolutionInfo) — sets exact 300 DPI in Photoshop."""
    fixed_dpi = int(round(dpi * 65536))
    # hRes(4), hResUnit(2=1 px/in), widthUnit(2=1 in), vRes(4), vResUnit(2=1), heightUnit(2=1)
    data = struct.pack(">IHH IHH", fixed_dpi, 1, 1, fixed_dpi, 1, 1)
    # 8BIM + id(2) + empty pascal name padded to even (2 bytes: \x00\x00) + size(4) + data
    return b"8BIM" + struct.pack(">H", 0x03ED) + b"\x00\x00" + struct.pack(">I", len(data)) + data


def comp_to_psd(comp_dir: Path, out_psd: Path):
    manifest = json.loads((comp_dir / "manifest.json").read_text(encoding="utf-8"))
    W = int(manifest["width"])
    H = int(manifest["height"])
    dpi = float(manifest.get("resolution", 300.0))
    raw_layers = manifest["layers"]
    imgs_dir = comp_dir / "images"

    # Build hierarchical bottom-to-top PSD layer list (in PSD, a group starts with a type-3 divider at bottom
    # and ends with the type-1 group header at top!).
    by_parent: dict[str | None, list[dict]] = {}
    for l in raw_layers:
        by_parent.setdefault(l.get("parentID"), []).append(l)

    psd_records = []  # Each item: {name, visible, opacity, rect, channels, extra}

    # Flattened RGBA composite for apps that read composite preview
    composite = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    def emit_node(node: dict, ancestor_visible: bool):
        vis = bool(node.get("isVisible", True))
        eff_vis = ancestor_visible and vis
        op = max(0, min(255, int(round(float(node.get("opacity", 1.0)) * 255))))
        name = node.get("name", "Layer")

        if node.get("isGroup"):
            # PSD bottom-to-top order: closing divider first, then children, then group header on top!
            psd_records.append({
                "name": "</Layer group>",
                "visible": vis,
                "opacity": 255,
                "rect": (0, 0, 0, 0),
                "channels": {ch_id: struct.pack(">H", 0) for ch_id in (-1, 0, 1, 2)},
                "extra": lsct_block(3),
            })
            for ch in by_parent.get(node["id"], []):
                emit_node(ch, eff_vis)
            psd_records.append({
                "name": name,
                "visible": vis,
                "opacity": op,
                "rect": (0, 0, 0, 0),
                "channels": {ch_id: struct.pack(">H", 0) for ch_id in (-1, 0, 1, 2)},
                "extra": unicode_luni_block(name) + lsct_block(1),
            })
        else:
            img_path = imgs_dir / node["imageFile"]
            im = Image.open(img_path).convert("RGBA")
            if im.size != (W, H):
                canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
                ox = int(round(node.get("transform", {}).get("origin", [0, 0])[0]))
                oy = int(round(node.get("transform", {}).get("origin", [0, 0])[1]))
                canvas.alpha_composite(im, (ox, oy))
                im = canvas

            if eff_vis:
                if op < 255:
                    r, g, b, a = im.split()
                    a = a.point(lambda v: (v * op) // 255)
                    composite.alpha_composite(Image.merge("RGBA", (r, g, b, a)))
                else:
                    composite.alpha_composite(im)

            # Crop layer tightly to non-zero alpha bounding box (standard Photoshop optimization!)
            bb = im.getbbox()
            if bb:
                left, top, right, bottom = bb
                crop = im.crop(bb)
                cw, ch = crop.size
                r_b, g_b, b_b, a_b = [c.tobytes() for c in crop.split()]
                channels = {
                    -1: encode_channel_rle(a_b, cw, ch),
                    0: encode_channel_rle(r_b, cw, ch),
                    1: encode_channel_rle(g_b, cw, ch),
                    2: encode_channel_rle(b_b, cw, ch),
                }
                rect = (top, left, bottom, right)
            else:
                rect = (0, 0, 0, 0)
                channels = {ch_id: struct.pack(">H", 0) for ch_id in (-1, 0, 1, 2)}

            psd_records.append({
                "name": name,
                "visible": vis,
                "opacity": op,
                "rect": rect,
                "channels": channels,
                "extra": unicode_luni_block(name),
            })

    for root_node in by_parent.get(None, []):
        emit_node(root_node, True)

    # Assemble Layer Info section
    layer_info = bytearray()
    # Negative layer count tells Photoshop that first alpha channel of merged composite is transparency!
    layer_info.extend(struct.pack(">h", -len(psd_records)))
    chan_order = [-1, 0, 1, 2]

    for rec in psd_records:
        top, left, bottom, right = rec["rect"]
        layer_info.extend(struct.pack(">iiii", top, left, bottom, right))
        layer_info.extend(struct.pack(">H", len(chan_order)))
        for ch_id in chan_order:
            layer_info.extend(struct.pack(">hI", ch_id, len(rec["channels"][ch_id])))
        layer_info.extend(b"8BIMnorm")  # Normal blend mode
        # Opacity(1), Clipping(1=0), Flags(1: bit1 = hidden -> 0x02 if not visible), Filler(1=0)
        flags = 0x00 if rec["visible"] else 0x02
        layer_info.extend(struct.pack(">BBBB", rec["opacity"], 0, flags, 0))
        extra_data = bytearray()
        extra_data.extend(struct.pack(">I", 0))  # Layer mask data length = 0
        extra_data.extend(struct.pack(">I", 0))  # Blending ranges length = 0
        extra_data.extend(pascal_string_padded4(rec["name"]))
        extra_data.extend(rec["extra"])
        if len(extra_data) % 2 == 1:
            extra_data.append(0)
        layer_info.extend(struct.pack(">I", len(extra_data)))
        layer_info.extend(extra_data)

    for rec in psd_records:
        for ch_id in chan_order:
            layer_info.extend(rec["channels"][ch_id])

    if len(layer_info) % 2 == 1:
        layer_info.append(0)

    # Layer and Mask Information Section: [layer_info len + layer_info] + [global mask len=0]
    layer_mask_section = struct.pack(">I", len(layer_info)) + bytes(layer_info) + struct.pack(">I", 0)

    # Image Resources Section (DPI)
    res_section = build_resolution_resource(dpi)

    # Merged Composite Image Data (4 channels R, G, B, A with PackBits RLE)
    comp_planes = [c.tobytes() for c in composite.split()]
    packed_planes = [[packbits_row(plane[y * W:(y + 1) * W]) for y in range(H)] for plane in comp_planes]
    comp_data = bytearray()
    comp_data.extend(struct.pack(">H", 1))  # RLE compression
    for rows in packed_planes:
        for r in rows:
            comp_data.extend(struct.pack(">H", len(r)))
    for rows in packed_planes:
        for r in rows:
            comp_data.extend(r)

    # Full PSD Binary File
    out_psd.parent.mkdir(parents=True, exist_ok=True)
    with open(out_psd, "wb") as f:
        # 1. File Header (26 bytes): 8BPS, v1, 6 zero bytes, 4 channels (RGBA), H, W, 8-bit, RGB(3)
        f.write(struct.pack(">4sH6sHIIHH", b"8BPS", 1, b"\x00" * 6, 4, H, W, 8, 3))
        # 2. Color Mode Data (empty)
        f.write(struct.pack(">I", 0))
        # 3. Image Resources
        f.write(struct.pack(">I", len(res_section)))
        f.write(res_section)
        # 4. Layer & Mask Information
        f.write(struct.pack(">I", len(layer_mask_section)))
        f.write(layer_mask_section)
        # 5. Merged Image Data
        f.write(comp_data)

    print(f"Wrote layered PSD: {out_psd.name} ({W}x{H} @ {int(dpi)} DPI, {len(psd_records)} records, {out_psd.stat().st_size / 1e6:.2f} MB)")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Usage: comp_to_psd.py <input.comp> <output.psd>")
    comp_to_psd(Path(sys.argv[1]), Path(sys.argv[2]))
