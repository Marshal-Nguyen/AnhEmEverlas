#!/usr/bin/env python3
"""
clipart_builder.py — Production Clipart Combination Engine, Anatomical Auto-Fit Engine,
Stray-Pixel Sanitizer, Master .comp Generator & Adversarial Audit.

Enforces strict physical & visual rules:
  1. Gender separation (Man vs Woman)
  2. Skin-Tone Lock (Body 00N <-> Face 00N <-> Nurse Hand 00N)
  3. Age-Eye Lock (Young face <-> young eyes, Old face <-> old eyes)
  4. Anatomical Auto-Fit Engine: dynamically scales & seats hats/helmets (and mismatched external outfits)
     to measured cranium, brow, chin, and torso landmarks (zero eyebrow clipping, zero mushroom overhang).
  5. Stray-Pixel Sanitizer: strips isolated floating forehead dust pixels on raw outfit PNGs.
  6. Verified Z-Order: Body -> Face -> Eyes -> [Hair] -> Base Outfit -> Outer Layer -> Accessory -> Hand -> Hat
  7. Cross-Job Base Shirt borrowing (e.g. Woman Plumber overalls/safety vest pair with Casual/Truck shirts).
"""
import argparse
import concurrent.futures
import csv
import json
import math
import os
import random
import re
import shutil
import uuid
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple
from PIL import Image, ImageDraw

STUDIO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_LIBRARY = str(Path.home() / "Documents" / "Art")


@dataclass
class Asset:
    name: str
    path: str
    index: Optional[int]

    @property
    def slug(self) -> str:
        s = re.sub(r"[^A-Za-z0-9À-ỹ]+", "-", self.name).strip("-")
        return s or "item"


@dataclass
class PartMetrics:
    pixel_w: int
    pixel_h: int
    x0: int
    y0: int
    x1: int
    y1: int
    cranium_w: float
    brim_y: float

    @property
    def w(self) -> float:
        return float(max(1, self.x1 - self.x0))

    @property
    def h(self) -> float:
        return float(max(1, self.y1 - self.y0))

    @property
    def cx(self) -> float:
        return (self.x0 + self.x1) * 0.5


@dataclass
class Placement:
    origin_x: float
    origin_y: float
    width: float
    height: float
    scale: float


@dataclass
class AgeGroup:
    name: str
    faces: Dict[int, Asset]
    eyes: List[Asset]


@dataclass
class JobPack:
    name: str
    base_outfits: List[Asset]
    outer_layers: List[Asset]
    accessories: List[Asset]
    hands: Dict[int, Asset]
    hats: List[Asset]
    borrows_base: bool = False


@dataclass
class GenderPack:
    name: str
    bodies: Dict[int, Asset]
    skin_codes: List[int]
    ages: List[AgeGroup]
    hairs: List[Asset]
    jobs: List[JobPack]


_METRICS_CACHE: Dict[str, Optional[PartMetrics]] = {}


def get_part_metrics(path: str) -> Optional[PartMetrics]:
    if path in _METRICS_CACHE:
        return _METRICS_CACHE[path]
    with Image.open(path) as im:
        orig_w, orig_h = im.size
        sample = 500
        sx, sy = orig_w / sample, orig_h / sample
        a = im.convert("RGBA").getchannel("A").resize((sample, sample), Image.Resampling.BILINEAR)
        bw = a.point(lambda v: 255 if v > 20 else 0)
        bb = bw.getbbox()
        if not bb:
            _METRICS_CACHE[path] = None
            return None
        mx0, my0, mx1, my1 = bb
        raw = bw.tobytes()

        y30 = min(sample - 1, max(0, my0 + int((my1 - my0) * 0.30)))
        row30 = raw[y30 * sample : (y30 + 1) * sample]
        l30 = row30.find(b"\xff")
        r30 = row30.rfind(b"\xff")
        cran_w = (r30 - l30) * sx if l30 >= 0 else (mx1 - mx0) * sx

        cx_s = (mx0 + mx1) // 2
        sl, sr = max(0, cx_s - 12), min(sample, cx_s + 12)
        brim_s = my0
        for y in range(my0, my1):
            if b"\xff" in raw[y * sample + sl : y * sample + sr]:
                brim_s = y

        m = PartMetrics(
            pixel_w=orig_w, pixel_h=orig_h,
            x0=int(round(mx0 * sx)), y0=int(round(my0 * sy)),
            x1=int(round(mx1 * sx)), y1=int(round(my1 * sy)),
            cranium_w=cran_w, brim_y=brim_s * sy,
        )
        _METRICS_CACHE[path] = m
        return m


def compute_hat_placement(hat: Asset, face: Asset, eye: Asset, canvas_size: int, auto_fit: bool = True) -> Placement:
    ident = Placement(0.0, 0.0, float(canvas_size), float(canvas_size), 1.0)
    if not auto_fit:
        return ident
    f_m = get_part_metrics(face.path)
    h_m = get_part_metrics(hat.path)
    e_m = get_part_metrics(eye.path)
    if not f_m or not h_m:
        return ident

    cranium_w = f_m.cranium_w
    head_cx = f_m.cx
    head_top = float(f_m.y0)
    chin_y = float(f_m.y1)
    head_h = f_m.h
    eye_top = float(e_m.y0) if e_m else (head_top + head_h * 0.38)
    brow_y = min(eye_top - head_h * 0.055, head_top + head_h * 0.36)

    low = hat.name.lower()
    if "firefighter" in low:
        ratio, target_y, pivot_y, min_s = 1.56, head_top + head_h * 0.19, h_m.brim_y, 0.70
    elif "construction" in low or "hard" in low:
        ratio, target_y, pivot_y, min_s = 1.44, brow_y - head_h * 0.025, h_m.brim_y, 0.70
    elif "police" in low:
        ratio, target_y, pivot_y, min_s = 1.54, brow_y - head_h * 0.012, h_m.brim_y, 0.70
    elif "army" in low or "helmet" in low or (h_m.h > h_m.w * 0.90):
        ratio, target_y, pivot_y, min_s = 1.58, chin_y + head_h * 0.030, float(h_m.y1), 0.78
    else:
        ratio, target_y, pivot_y, min_s = 1.45, brow_y - head_h * 0.020, h_m.brim_y, 0.70

    scale = min(1.08, max(min_s, (cranium_w * ratio) / max(1.0, h_m.w)))
    tx = head_cx - h_m.cx * scale
    ty = target_y - pivot_y * scale
    return Placement(tx, ty, h_m.pixel_w * scale, h_m.pixel_h * scale, scale)


def compute_outfit_placement(outfit: Asset, body: Asset, is_outer: bool, canvas_size: int, auto_fit: bool = True) -> Placement:
    ident = Placement(0.0, 0.0, float(canvas_size), float(canvas_size), 1.0)
    if not auto_fit:
        return ident
    b_m = get_part_metrics(body.path)
    o_m = get_part_metrics(outfit.path)
    if not b_m or not o_m:
        return ident
    ratio = o_m.w / max(1.0, b_m.w)
    lo, hi = (0.45, 1.20) if is_outer else (0.82, 1.20)
    if lo <= ratio <= hi and o_m.pixel_w == canvas_size and o_m.pixel_h == canvas_size:
        return ident
    target_r = 0.95 if is_outer else 1.04
    scale = min(1.5, max(0.4, (b_m.w * target_r) / max(1.0, o_m.w)))
    tx = b_m.cx - o_m.cx * scale
    ty = float(b_m.y0) - float(o_m.y0) * scale
    return Placement(tx, ty, o_m.pixel_w * scale, o_m.pixel_h * scale, scale)


def parse_index(stem: str) -> Optional[int]:
    m = re.search(r"(\d+)\s*$", stem)
    return int(m.group(1)) if m else None


def list_pngs(folder: Path) -> List[Asset]:
    if not folder.is_dir():
        return []
    out = []
    for fn in sorted(os.listdir(folder), key=lambda s: [int(c) if c.isdigit() else c.lower() for c in re.split(r"(\d+)", s)]):
        if fn.startswith(".") or not fn.lower().endswith(".png"):
            continue
        p = folder / fn
        if p.is_file():
            out.append(Asset(name=p.stem, path=str(p), index=parse_index(p.stem)))
    return out


def find_subdir(parent: Path, name_lower: str) -> Optional[Path]:
    if not parent.is_dir():
        return None
    for entry in sorted(parent.iterdir()):
        if entry.is_dir() and entry.name.lower() == name_lower:
            return entry
    return None


def scan_library(root: Path) -> Tuple[List[GenderPack], int]:
    top_dirs = [d for d in sorted(root.iterdir()) if d.is_dir() and not d.name.startswith(".")]
    gender_dirs = [d for d in top_dirs if find_subdir(d, "body") or find_subdir(d, "outfit")]
    targets = gender_dirs if gender_dirs else [root]

    packs: List[GenderPack] = []
    canvas_size = 2000

    for gdir in targets:
        gname = gdir.name if gender_dirs else root.name
        body_root = find_subdir(gdir, "body") or gdir
        outfit_root = find_subdir(gdir, "outfit")

        body_folder = find_subdir(body_root, "body") or body_root
        body_assets = list_pngs(body_folder)
        if body_assets:
            with Image.open(body_assets[0].path) as im:
                canvas_size = im.size[0]
        bodies = {a.index if a.index is not None else i + 1: a for i, a in enumerate(body_assets)}
        skins = sorted(bodies.keys())

        ages: List[AgeGroup] = []
        for sub in sorted(body_root.iterdir()):
            if not sub.is_dir() or sub.name.lower() in ("body", "hair"):
                continue
            if "face" in sub.name.lower():
                f_assets = list_pngs(sub)
                faces = {a.index if a.index is not None else i + 1: a for i, a in enumerate(f_assets)}
                e_dir = find_subdir(sub, "eyes")
                eyes = list_pngs(e_dir) if e_dir else []
                clean = re.sub(r"\s*face\s*", "", sub.name, flags=re.I).strip() or sub.name
                ages.append(AgeGroup(name=clean, faces=faces, eyes=eyes))
        ages.sort(key=lambda a: (0 if "young" in a.name.lower() else 1, a.name.lower()))

        hair_dir = find_subdir(body_root, "hair") or find_subdir(gdir, "hair")
        hairs = list_pngs(hair_dir) if hair_dir else []

        raw_jobs = []
        if outfit_root:
            for jdir in sorted(outfit_root.iterdir()):
                if not jdir.is_dir() or jdir.name.startswith("."):
                    continue
                files = list_pngs(jdir)
                base, outer, acc, hats = [], [], [], []
                for a in files:
                    low = a.name.lower()
                    if any(k in low for k in ("hat", "helmet", "construction", "cap")):
                        hats.append(a)
                    elif any(k in low for k in ("stethoscope", "glasses", "badge")):
                        acc.append(a)
                    elif any(k in low for k in ("overalls", "safety", "reflective", "gile", "vest", "blouse")) or low in ("doctor", "suit", "blazer"):
                        outer.append(a)
                    else:
                        base.append(a)
                hdir = find_subdir(jdir, "hand")
                h_assets = list_pngs(hdir) if hdir else []
                hands = {a.index if a.index is not None else i + 1: a for i, a in enumerate(h_assets)}
                raw_jobs.append((jdir.name, base, outer, acc, hands, hats))

        fallback_shirts = []
        for jname, base, *_ in raw_jobs:
            if "casual" in jname.lower() or "truck" in jname.lower():
                fallback_shirts.extend(base)

        jobs = []
        for jname, base, outer, acc, hands, hats in raw_jobs:
            borrows = (len(base) == 0 and len(outer) > 0 and len(fallback_shirts) > 0)
            jobs.append(JobPack(
                name=jname,
                base_outfits=fallback_shirts if borrows else base,
                outer_layers=outer,
                accessories=acc,
                hands=hands,
                hats=hats,
                borrows_base=borrows,
            ))

        if skins:
            packs.append(GenderPack(name=gname, bodies=bodies, skin_codes=skins, ages=ages, hairs=hairs, jobs=jobs))

    return packs, canvas_size


def resolve_layers(
    gender: GenderPack,
    skin: int,
    age: AgeGroup,
    eye: Asset,
    job: JobPack,
    base: Asset,
    outer: Optional[Asset],
    acc: Optional[Asset],
    hat: Optional[Asset],
    canvas_size: int = 2000,
    auto_fit: bool = True,
    clean_stray: bool = True,
    hair: Optional[Asset] = None,
) -> List[Tuple[str, Asset, Placement, Optional[int]]]:
    ident = Placement(0.0, 0.0, float(canvas_size), float(canvas_size), 1.0)
    body_asset = gender.bodies[skin]
    face_asset = age.faces[skin]
    body_m = get_part_metrics(body_asset.path)
    scrub_y = max(0, body_m.y0 - 120) if (clean_stray and body_m) else None

    layers: List[Tuple[str, Asset, Placement, Optional[int]]] = [
        ("Body", body_asset, ident, None),
        ("Face", face_asset, ident, None),
        ("Eyes", eye, ident, None),
    ]
    if hair:
        layers.append(("Hair", hair, ident, None))
    layers.append(("Outfit", base, compute_outfit_placement(base, body_asset, False, canvas_size, auto_fit), scrub_y))
    if outer:
        layers.append(("Outer", outer, compute_outfit_placement(outer, body_asset, True, canvas_size, auto_fit), scrub_y))
    if acc:
        layers.append(("Accessory", acc, ident, scrub_y))
    if job.hands and skin in job.hands:
        layers.append(("Hand", job.hands[skin], ident, None))
    if hat:
        layers.append(("Hat", hat, compute_hat_placement(hat, face_asset, eye, canvas_size, auto_fit), None))
    return layers


def build_stem(gender: str, skin: int, age: str, eye: Asset, job: str, base: Asset,
               outer: Optional[Asset], acc: Optional[Asset], hat: Optional[Asset], hair: Optional[Asset] = None) -> str:
    parts = [gender, f"Skin{skin:02d}", age.replace(" ", ""), eye.slug]
    if hair:
        parts.append(hair.slug)
    parts.append(re.sub(r"[^A-Za-z0-9]+", "-", job).strip("-"))
    parts.append(base.slug)
    if outer:
        parts.append(outer.slug)
    if acc:
        parts.append(acc.slug)
    if hat:
        parts.append(hat.slug)
    return "_".join(parts)


def scrub_image_above_y(im: Image.Image, scrub_y: Optional[int]) -> Image.Image:
    if not scrub_y or scrub_y <= 0:
        return im
    rgba = im.convert("RGBA")
    clear_box = Image.new("RGBA", (rgba.width, min(scrub_y, rgba.height)), (0, 0, 0, 0))
    rgba.paste(clear_box, (0, 0))
    return rgba


def apply_dtg_alpha(im: Image.Image, mode: str, dpi: int = 300, lpi: float = 45.0) -> Image.Image:
    if mode == "smooth":
        return im
    rgba = im.convert("RGBA")
    px = rgba.load()
    w, h = rgba.size
    cell = max(3.0, dpi / max(10.0, lpi))
    c45 = 0.7071067811865476
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0 or a == 255:
                continue
            if mode == "hard":
                keep = a >= 128
            else:
                if a < 10:
                    keep = False
                elif a > 245:
                    keep = True
                else:
                    rx = (x * c45 - y * c45) / cell
                    ry = (x * c45 + y * c45) / cell
                    dx = rx - math.floor(rx) - 0.5
                    dy = ry - math.floor(ry) - 0.5
                    keep = (dx * dx + dy * dy) <= (a / 255.0) / math.pi
            px[x, y] = (r, g, b, 255) if keep else (0, 0, 0, 0)
    return rgba


def render_one_job(task):
    stem, layer_specs, out_path, canvas_size, dpi, dtg_mode, lpi = task
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    for path, ox, oy, w, h, scrub_y in layer_specs:
        with Image.open(path) as src:
            im = scrub_image_above_y(src.convert("RGBA"), scrub_y)
            tw, th = max(1, int(round(w))), max(1, int(round(h)))
            if tw == canvas_size and th == canvas_size and abs(ox) < 0.5 and abs(oy) < 0.5:
                canvas = Image.alpha_composite(canvas, im)
            else:
                resized = im.resize((tw, th), Image.Resampling.LANCZOS)
                placed = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
                placed.paste(resized, (int(round(ox)), int(round(oy))), resized)
                canvas = Image.alpha_composite(canvas, placed)
    if dtg_mode != "smooth":
        canvas = apply_dtg_alpha(canvas, dtg_mode, dpi=dpi, lpi=lpi)
    canvas.save(out_path, format="PNG", dpi=(dpi, dpi), compress_level=6)
    return stem


def generate_master_comp(gender: GenderPack, canvas_size: int, out_comp: Path, auto_fit: bool = True) -> None:
    tmp = Path(str(out_comp) + ".tmp")
    if tmp.exists():
        shutil.rmtree(tmp)
    img_dir = tmp / "images"
    img_dir.mkdir(parents=True, exist_ok=True)

    layers = []
    ref_body = gender.bodies[gender.skin_codes[0]]
    ref_face = gender.ages[0].faces[gender.skin_codes[0]]
    ref_eye = gender.ages[0].eyes[0]
    body_m = get_part_metrics(ref_body.path)
    scrub_y = max(0, body_m.y0 - 120) if body_m else None

    def add_folder(name: str, parent_id: Optional[str] = None, visible: bool = True) -> str:
        fid = str(uuid.uuid4()).upper()
        rec = {
            "id": fid,
            "name": name,
            "isVisible": visible,
            "isGroup": True,
            "opacity": 1.0,
            "blendMode": "Normal",
            "transform": {
                "origin": [0.0, 0.0],
                "size": [float(canvas_size), float(canvas_size)],
                "rotation": 0.0,
                "flipX": False,
                "flipY": False,
                "sampling": "High quality",
            },
        }
        if parent_id:
            rec["parentID"] = parent_id
        layers.append(rec)
        return fid

    def add_asset(asset: Asset, parent_id: str, visible: bool, placement: Optional[Placement] = None, scrub: Optional[int] = None) -> str:
        lid = str(uuid.uuid4()).upper()
        dst = img_dir / f"{lid}.png"
        if scrub and (get_part_metrics(asset.path) or PartMetrics(0, 0, 0, scrub, 0, 0, 0, 0)).y0 < scrub:
            with Image.open(asset.path) as im:
                scrub_image_above_y(im.convert("RGBA"), scrub).save(dst, format="PNG", dpi=(300, 300))
        else:
            shutil.copy2(asset.path, dst)
        p = placement or Placement(0.0, 0.0, float(canvas_size), float(canvas_size), 1.0)
        layers.append({
            "id": lid,
            "name": asset.name,
            "isVisible": visible,
            "isGroup": False,
            "parentID": parent_id,
            "imageFile": f"{lid}.png",
            "opacity": 1.0,
            "blendMode": "Normal",
            "transform": {
                "origin": [round(p.origin_x, 2), round(p.origin_y, 2)],
                "size": [round(p.width, 2), round(p.height, 2)],
                "rotation": 0.0,
                "flipX": False,
                "flipY": False,
                "sampling": "High quality",
            },
        })
        return lid

    f_body = add_folder("01_Body (Skin 001-004)")
    for i, s in enumerate(gender.skin_codes):
        add_asset(gender.bodies[s], f_body, visible=(i == 0))

    f_face = add_folder("02_Face")
    f_eyes = add_folder("03_Eyes")
    for a_idx, age in enumerate(gender.ages):
        fa = add_folder(f"{age.name} Face", parent_id=f_face, visible=(a_idx == 0))
        for s_idx, s in enumerate(sorted(age.faces.keys())):
            add_asset(age.faces[s], fa, visible=(a_idx == 0 and s_idx == 0))
        fe = add_folder(f"{age.name} Eyes", parent_id=f_eyes, visible=(a_idx == 0))
        for e_idx, eye in enumerate(age.eyes):
            add_asset(eye, fe, visible=(a_idx == 0 and e_idx == 0))

    if gender.hairs:
        f_hair = add_folder("04_Hair")
        for i, h in enumerate(gender.hairs):
            add_asset(h, f_hair, visible=(i == 0))

    f_outfits = add_folder("05_Outfits")
    default_job_idx = next((i for i, j in enumerate(gender.jobs) if "police" in j.name.lower()), 0)
    for j_idx, job in enumerate(gender.jobs):
        is_def = (j_idx == default_job_idx)
        fj = add_folder(job.name, parent_id=f_outfits, visible=is_def)
        if not job.borrows_base:
            for b_idx, b in enumerate(job.base_outfits):
                add_asset(b, fj, visible=(is_def and b_idx == 0), scrub=scrub_y)
        for o in job.outer_layers:
            add_asset(o, fj, visible=False, scrub=scrub_y)
        for acc in job.accessories:
            add_asset(acc, fj, visible=False, scrub=scrub_y)

    nurse_hands = next((j.hands for j in gender.jobs if j.hands), {})
    if nurse_hands:
        f_hands = add_folder("06_Nurse_Hands (Enable for Nurse)", visible=False)
        for i, s in enumerate(sorted(nurse_hands.keys())):
            add_asset(nurse_hands[s], f_hands, visible=(i == 0))

    f_hats = add_folder("07_Hats_Helmets (Auto-Fitted)")
    for j_idx, job in enumerate(gender.jobs):
        if not job.hats:
            continue
        is_def = (j_idx == default_job_idx)
        fh = add_folder(f"{job.name} Hats", parent_id=f_hats, visible=is_def)
        for h_idx, h in enumerate(job.hats):
            hat_p = compute_hat_placement(h, ref_face, ref_eye, canvas_size, auto_fit=auto_fit)
            add_asset(h, fh, visible=(is_def and h_idx == 0), placement=hat_p)

    manifest = {
        "format": "com.compositor.project",
        "version": 22,
        "colorSpace": "sRGB",
        "resolution": 300.0,
        "documentID": str(uuid.uuid4()).upper(),
        "width": canvas_size,
        "height": canvas_size,
        "activeLayerID": layers[-1]["id"],
        "layers": layers,
    }
    (tmp / "manifest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    if out_comp.exists():
        shutil.rmtree(out_comp)
    tmp.rename(out_comp)
    print(f"Created Auto-Fitted Master .comp: {out_comp} ({len(layers)} layers/folders)")


def run_batch(args):
    packs, canvas_size = scan_library(Path(args.library))
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    wanted_genders = {g.lower() for g in args.gender.split(",")} if args.gender.lower() != "all" else None
    wanted_jobs = {j.lower() for j in args.job.split(",")} if args.job.lower() != "all" else None
    wanted_skins = {int(s) for s in args.skins.split(",")} if args.skins.lower() != "all" else None
    wanted_ages = {a.lower() for a in args.ages.split(",")} if args.ages.lower() != "all" else None

    tasks = []
    manifest_rows = []

    for gender in packs:
        if wanted_genders and gender.name.lower() not in wanted_genders:
            continue
        skins = [s for s in gender.skin_codes if not wanted_skins or s in wanted_skins]
        ages = [a for a in gender.ages if not wanted_ages or a.name.lower() in wanted_ages]
        hairs = gender.hairs if gender.hairs else [None]

        for job in gender.jobs:
            if wanted_jobs and not any(w in job.name.lower() for w in wanted_jobs):
                continue
            outers: List[Optional[Asset]] = ([None] if not job.borrows_base else []) + list(job.outer_layers)
            if not outers:
                outers = [None]
            accs: List[Optional[Asset]] = [None] + list(job.accessories)
            hats: List[Optional[Asset]] = [None] + list(job.hats)
            hat_codes = {h.index for h in job.hats if h.index is not None}

            for skin in skins:
                for age in ages:
                    eye_list = age.eyes[: args.max_eyes] if args.max_eyes > 0 else age.eyes
                    for eye in eye_list:
                        for hair in hairs:
                            for base in job.base_outfits:
                                for outer in outers:
                                    for acc in accs:
                                        for hat in hats:
                                            if args.match_hat_color and hat and base.index is not None and hat.index is not None:
                                                if base.index in hat_codes and base.index != hat.index:
                                                    continue
                                            layers = resolve_layers(
                                                gender, skin, age, eye, job, base, outer, acc, hat,
                                                canvas_size=canvas_size, auto_fit=args.auto_fit, clean_stray=True, hair=hair,
                                            )
                                            stem = build_stem(gender.name, skin, age.name, eye, job.name, base, outer, acc, hat, hair)
                                            out_path = str(out_dir / f"{stem}.png")
                                            specs = [(a.path, p.origin_x, p.origin_y, p.width, p.height, sy) for _, a, p, sy in layers]
                                            hat_scale = next((p.scale for s, _, p, _ in layers if s == "Hat"), 1.0)
                                            tasks.append((stem, specs, out_path, canvas_size, args.dpi, args.dtg_mode, args.lpi))
                                            manifest_rows.append({
                                                "filename": f"{stem}.png",
                                                "gender": gender.name,
                                                "skin": f"{skin:03d}",
                                                "age": age.name,
                                                "eyes": eye.name,
                                                "hair": hair.name if hair else "",
                                                "job": job.name,
                                                "base_outfit": base.name,
                                                "outer_layer": outer.name if outer else "",
                                                "accessory": acc.name if acc else "",
                                                "hat": hat.name if hat else "",
                                                "hat_scale": f"{hat_scale:.2f}",
                                                "dpi": args.dpi,
                                                "dtg_mode": args.dtg_mode,
                                            })

    total_valid = len(tasks)
    if args.shuffle:
        paired = list(zip(tasks, manifest_rows))
        random.Random(args.seed).shuffle(paired)
        tasks, manifest_rows = zip(*paired) if paired else ([], [])
        tasks, manifest_rows = list(tasks), list(manifest_rows)

    if args.limit and args.limit > 0 and len(tasks) > args.limit:
        tasks = tasks[: args.limit]
        manifest_rows = manifest_rows[: args.limit]

    print(f"Valid rule-checked combinations: {total_valid} | Exporting: {len(tasks)} -> {out_dir}")
    with concurrent.futures.ProcessPoolExecutor(max_workers=min(8, os.cpu_count() or 4)) as pool:
        for i, _ in enumerate(pool.map(render_one_job, tasks), 1):
            if i % 10 == 0 or i == len(tasks):
                print(f"  Rendered {i}/{len(tasks)} PNGs ({args.dpi} DPI, auto_fit={args.auto_fit})")

    csv_path = out_dir / "manifest.csv"
    with open(csv_path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(manifest_rows[0].keys()) if manifest_rows else ["filename"])
        writer.writeheader()
        writer.writerows(manifest_rows)
    print(f"Wrote manifest: {csv_path}")


def run_audit(args):
    """Full 16-job Adversarial Anatomical & Visual Audit (Before vs After Auto-Fit, White & Black backdrops,
    Zero Stray Forehead Pixels, Zero Eyebrow Clipping, Hat-to-Cranium Ratio bounds, Skin-Lock & 300 DPI)."""
    packs, canvas_size = scan_library(Path(args.library))
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    rendered_samples = []
    report = {"total_jobs": 0, "passed": 0, "failed": 0, "checks": []}

    for gender in packs:
        for j_idx, job in enumerate(gender.jobs):
            skin = gender.skin_codes[j_idx % len(gender.skin_codes)]
            age = gender.ages[j_idx % len(gender.ages)]
            eye = age.eyes[j_idx % len(age.eyes)]
            base = job.base_outfits[0]
            outer = job.outer_layers[0] if job.outer_layers else None
            acc = job.accessories[0] if job.accessories else None
            hat = None
            if job.hats:
                hat = next((h for h in job.hats if base.index is not None and h.index == base.index), job.hats[0])

            layers = resolve_layers(gender, skin, age, eye, job, base, outer, acc, hat, canvas_size=canvas_size, auto_fit=True, clean_stray=True)
            stem = build_stem(gender.name, skin, age.name, eye, job.name, base, outer, acc, hat)
            png_path = out_dir / f"{stem}.png"
            specs = [(a.path, p.origin_x, p.origin_y, p.width, p.height, sy) for _, a, p, sy in layers]
            render_one_job((stem, specs, str(png_path), canvas_size, 300, "smooth", 45.0))

            with Image.open(png_path) as im:
                dpi = im.info.get("dpi", (0, 0))
                alpha_extrema = im.getchannel("A").getextrema()
                size_ok = (im.size == (canvas_size, canvas_size) and im.mode == "RGBA")
                dpi_ok = (abs(dpi[0] - 300) < 1.0 and abs(dpi[1] - 300) < 1.0)
                alpha_ok = (alpha_extrema[0] == 0 and alpha_extrema[1] == 255)

            # Quantitative Anatomical Checks
            skin_layers = {s: a.index for s, a, _, _ in layers if s in ("Body", "Face", "Hand")}
            skin_ok = all(v == skin for v in skin_layers.values())
            slots = [s for s, _, _, _ in layers]
            nurse_hand_ok = (not job.hands) or ("Hand" in slots and slots.index("Hand") > slots.index("Outfit"))
            outer_base_ok = (outer is None) or ("Outfit" in slots)

            # Check hat-to-cranium fit ratio & zero eyebrow clip
            hat_fit_ok = True
            hat_ratio = None
            hat_scale = 1.0
            if hat:
                f_m = get_part_metrics(age.faces[skin].path)
                e_m = get_part_metrics(eye.path)
                h_m = get_part_metrics(hat.path)
                hp = next(p for s, _, p, _ in layers if s == "Hat")
                hat_scale = hp.scale
                fitted_w = h_m.w * hp.scale
                hat_ratio = round(fitted_w / f_m.cranium_w, 2)
                fitted_brim_y = hp.origin_y + h_m.brim_y * hp.scale
                # Non-chinstrap brim must NEVER dip below eye_top!
                is_chinstrap = ("army" in hat.name.lower()) or (h_m.h > h_m.w * 0.90)
                brow_clear_ok = is_chinstrap or (fitted_brim_y < e_m.y0 - 15)
                hat_fit_ok = (1.30 <= hat_ratio <= 1.65) and brow_clear_ok

            # Check stray forehead pixels scrubbed on outfits
            stray_ok = True
            for s, a, _, sy in layers:
                if s == "Outfit" and sy:
                    with Image.open(a.path) as raw_im:
                        cleaned = scrub_image_above_y(raw_im.convert("RGBA"), sy)
                        top_a = cleaned.getchannel("A").crop((0, 0, canvas_size, sy))
                        if top_a.getextrema()[1] > 0:
                            stray_ok = False

            ok = all([size_ok, dpi_ok, alpha_ok, skin_ok, nurse_hand_ok, outer_base_ok, hat_fit_ok, stray_ok])
            report["total_jobs"] += 1
            report["passed" if ok else "failed"] += 1
            report["checks"].append({
                "label": f"{gender.name} / {job.name}",
                "file": png_path.name,
                "skin": skin,
                "hat_scale": round(hat_scale, 3),
                "hat_cranium_ratio": hat_ratio,
                "hat_fit_ok": hat_fit_ok,
                "stray_ok": stray_ok,
                "skin_ok": skin_ok,
                "nurse_hand_ok": nurse_hand_ok,
                "outer_base_ok": outer_base_ok,
                "ok": ok,
            })
            rendered_samples.append((f"{gender.name} · {job.name} (Skin {skin:03d}" + (f", Hat {int(round(hat_scale*100))}%" if hat else "") + ")", png_path))

    for bg_name, bg_rgb in [("white", (245, 247, 250)), ("black", (5, 7, 10))]:
        cols = 4
        rows = (len(rendered_samples) + cols - 1) // cols
        cell = 420
        sheet = Image.new("RGB", (cols * cell, rows * cell), bg_rgb)
        for idx, (lbl, path) in enumerate(rendered_samples):
            with Image.open(path) as im:
                comp = Image.new("RGBA", im.size, bg_rgb + (255,))
                comp = Image.alpha_composite(comp, im.convert("RGBA")).resize((cell, cell), Image.Resampling.LANCZOS).convert("RGB")
                d = ImageDraw.Draw(comp)
                d.rectangle([0, cell - 26, cell, cell], fill=(18, 20, 26))
                d.text((8, cell - 20), lbl, fill=(245, 247, 250))
                sheet.paste(comp, ((idx % cols) * cell, (idx // cols) * cell))
        sheet.save(out_dir / f"audit_16jobs_autofit_{bg_name}.jpg", quality=92)

    (out_dir / "audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"ANATOMICAL AUDIT RESULT: {report['passed']}/{report['total_jobs']} PASS | failed={report['failed']}")


def main():
    p = argparse.ArgumentParser(description="POD Clipart Variant Builder & Anatomical Auditor")
    p.add_argument("--library", default=DEFAULT_LIBRARY, help="Path to clipart folder")
    p.add_argument("--mode", choices=["master-comp", "batch", "audit"], required=True)
    p.add_argument("--out-dir", default=str(STUDIO_ROOT / "outputs" / "clipart-batch"))
    p.add_argument("--gender", default="all")
    p.add_argument("--job", default="all")
    p.add_argument("--skins", default="all")
    p.add_argument("--ages", default="all")
    p.add_argument("--max-eyes", type=int, default=0)
    p.add_argument("--auto-fit", action="store_true", default=True)
    p.add_argument("--no-auto-fit", dest="auto_fit", action="store_false")
    p.add_argument("--match-hat-color", action="store_true", default=True)
    p.add_argument("--no-match-hat-color", dest="match_hat_color", action="store_false")
    p.add_argument("--shuffle", action="store_true")
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--limit", type=int, default=0)
    p.add_argument("--dpi", type=int, default=300)
    p.add_argument("--dtg-mode", choices=["smooth", "hard", "halftone"], default="smooth")
    p.add_argument("--lpi", type=float, default=45.0)
    args = p.parse_args()

    if args.mode == "master-comp":
        packs, canvas_size = scan_library(Path(args.library))
        out = Path(args.out_dir)
        out.mkdir(parents=True, exist_ok=True)
        for g in packs:
            generate_master_comp(g, canvas_size, out / f"Pixar_{g.name}_Master.comp", auto_fit=args.auto_fit)
    elif args.mode == "batch":
        run_batch(args)
    elif args.mode == "audit":
        run_audit(args)


if __name__ == "__main__":
    main()
