#!/usr/bin/env python3
"""
lark_clipart_catalog.py — Fast Lark Clipart Base Catalog Sync & Preview Thumbnail Fetcher
for Compositor Clipart Variant Studio.

Syncs all records from Everlastify's Clipart Lark Base (`XvtybS0ljalouHsI4g9j96bOpMc` / `tblnzaimakHzWJK5`)
into `~/Library/Caches/CompositorClipart/lark_catalog.json` (~1.5s), parsing:
  - title, tags, tagart, detail, note, drive_url, nas_path
  - external_hair_links (extracted from Detail/Note)
  - preview attachment token + lazy thumbnail download (`--thumb <record_id>`)
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import sys
import time

POD_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(POD_DIR))
import lark_fetch as lf

DEFAULT_CATALOG_APP = os.environ.get("LARK_CLIPART_BASE_TOKEN", "XvtybS0ljalouHsI4g9j96bOpMc")
DEFAULT_CATALOG_TABLE = os.environ.get("LARK_CLIPART_TABLE_ID", "tblnzaimakHzWJK5")
CACHE_ROOT = Path.home() / "Library" / "Caches" / "CompositorClipart"
CATALOG_JSON = CACHE_ROOT / "lark_catalog.json"
THUMBS_DIR = CACHE_ROOT / "lark_thumbs"

DRIVE_URL_RE = re.compile(r"https?://drive\.google\.com/drive/(?:u/\d+/)?folders/[A-Za-z0-9_-]{10,}[^\s\"'<>]*")
NAS_PATH_RE = re.compile(r"\\\\[^\s\r\n\"'<>]+")


def extract_link(val) -> str:
    if isinstance(val, dict):
        return str(val.get("link") or val.get("text") or "").strip()
    return str(val or "").strip()


def extract_external_hints(detail: str, note: str) -> list[str]:
    text = f"{detail}\n{note}"
    found: list[str] = []
    for m in DRIVE_URL_RE.findall(text):
        cleaned = m.rstrip(".,;)")
        if cleaned not in found:
            found.append(cleaned)
    for m in NAS_PATH_RE.findall(text):
        cleaned = m.rstrip(".,;)")
        if cleaned not in found:
            found.append(cleaned)
    return found


def sync_catalog(app_token: str, table_id: str) -> dict:
    env = lf.load_dotenv(lf.ENV_PATH)
    tok, kind = lf.get_active_token(env)
    all_items = []
    page_token = None
    while True:
        url = f"{lf.OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/records?page_size=500"
        if page_token:
            url += f"&page_token={page_token}"
        res = lf.api_json(url, token=tok)
        data = res.get("data", {})
        all_items.extend(data.get("items", []))
        if not data.get("has_more"):
            break
        page_token = data.get("page_token")

    entries = []
    for r in all_items:
        rid = r.get("record_id") or r.get("id") or ""
        f = r.get("fields", {})
        title = lf.format_field_value(f.get("TITTLE") or f.get("Title") or "").strip()
        if not title:
            continue
        tags = f.get("Tag") if isinstance(f.get("Tag"), list) else []
        tags = [str(t) for t in tags if str(t).strip()]
        tagart = lf.format_field_value(f.get("tagart") or "").strip()
        detail = lf.format_field_value(f.get("Detail (slide)") or "").strip()
        note = lf.format_field_value(f.get("NOTE update clipart") or "").strip()
        drive_url = extract_link(f.get("Link Driver"))
        nas_path = lf.format_field_value(f.get("link NAS") or "").strip()
        atts = lf.extract_attachments(f)
        preview_att = atts[0] if atts else None

        entries.append({
            "id": rid,
            "title": title,
            "tags": tags,
            "tagart": tagart,
            "detail": detail,
            "note": note,
            "drive_url": drive_url,
            "nas_path": nas_path,
            "external_hints": extract_external_hints(detail, note),
            "preview_file_token": preview_att.get("file_token", "") if preview_att else "",
            "preview_download_url": preview_att.get("url", "") if preview_att else "",
            "preview_name": preview_att.get("name", "") if preview_att else "",
        })

    payload = {
        "synced_at": int(time.time()),
        "app_token": app_token,
        "table_id": table_id,
        "token_kind": kind,
        "count": len(entries),
        "items": entries,
    }
    CACHE_ROOT.mkdir(parents=True, exist_ok=True)
    tmp = CATALOG_JSON.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(CATALOG_JSON)
    return payload


def fetch_thumb(record_id: str) -> Path:
    if not CATALOG_JSON.exists():
        sync_catalog(DEFAULT_CATALOG_APP, DEFAULT_CATALOG_TABLE)
    data = json.loads(CATALOG_JSON.read_text(encoding="utf-8"))
    item = next((x for x in data.get("items", []) if x.get("id") == record_id), None)
    if not item or not item.get("preview_download_url"):
        raise RuntimeError(f"No preview attachment for record {record_id}")
    THUMBS_DIR.mkdir(parents=True, exist_ok=True)
    ext = Path(item.get("preview_name") or "preview.png").suffix or ".png"
    target = THUMBS_DIR / f"{record_id}{ext}"
    if target.exists() and target.stat().st_size > 1024:
        return target

    env = lf.load_dotenv(lf.ENV_PATH)
    tok, _ = lf.get_active_token(env)
    att = {
        "file_token": item["preview_file_token"],
        "name": f"{record_id}{ext}",
        "url": item["preview_download_url"],
    }
    downloaded = lf.download_attachment(tok, att, THUMBS_DIR, 1)
    if downloaded != target:
        downloaded.replace(target)
    return target


def main() -> int:
    p = argparse.ArgumentParser(description="Sync Everlastify Lark Clipart Base catalog for Compositor")
    p.add_argument("--sync", action="store_true", help="Sync all records into local cache JSON")
    p.add_argument("--thumb", help="Download preview image for a specific record_id")
    p.add_argument("--app", default=DEFAULT_CATALOG_APP)
    p.add_argument("--table", default=DEFAULT_CATALOG_TABLE)
    args = p.parse_args()

    try:
        if args.thumb:
            out = fetch_thumb(args.thumb)
            print(f"THUMB {out}", flush=True)
            return 0
        payload = sync_catalog(args.app, args.table)
        print(f"SYNCED {payload['count']} {CATALOG_JSON}", flush=True)
        return 0
    except Exception as e:
        print(f"ERROR {e}", file=sys.stderr, flush=True)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
