#!/usr/bin/env python3
"""
drive_sync.py — Fast Google Drive folder downloader & uploader for Compositor Clipart Variant Studio.
  - Supports authenticated private Google Drive folders via `gdrive` CLI (recursive + 4 parallel workers)
  - Automatic fallback to `/opt/homebrew/bin/gdown` for public shared Drive folder links
  - Smart resume: skips files already present in cache with matching size
  - Emits machine-readable progress lines (`PROGRESS <done> <total> <name>`) for Compositor SwiftUI UI
"""
import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import List, Optional, Tuple

FOLDER_MIME = "application/vnd.google-apps.folder"
ALLOWED_EXTS = {".png", ".jpg", ".jpeg", ".tif", ".tiff", ".webp", ".psd", ".icc", ".icm", ".csv", ".json"}


def extract_folder_id(url_or_id: str) -> str:
    s = url_or_id.strip()
    m = re.search(r"/folders/([A-Za-z0-9_-]{10,})", s)
    if m:
        return m.group(1)
    m = re.search(r"[?&]id=([A-Za-z0-9_-]{10,})", s)
    if m:
        return m.group(1)
    if re.fullmatch(r"[A-Za-z0-9_-]{10,}", s):
        return s
    raise ValueError(f"Could not extract Google Drive Folder ID from: {url_or_id}")


def find_executable(name: str, extra_paths: List[str]) -> Optional[str]:
    found = shutil.which(name)
    if found:
        return found
    for p in extra_paths:
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    return None


def gdrive_ls(gdrive_bin: str, folder_id: str) -> List[dict]:
    res = subprocess.run(
        [gdrive_bin, "readonly", "ls", folder_id, "--max", "0", "--json"],
        capture_output=True, text=True, check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip() or res.stdout.strip() or "gdrive ls failed")
    out = res.stdout.strip()
    if not out:
        return []
    return json.loads(out)


def crawl_gdrive(gdrive_bin: str, folder_id: str, rel_dir: Path, files_out: List[Tuple[str, Path, int]]) -> None:
    entries = gdrive_ls(gdrive_bin, folder_id)
    for item in entries:
        mime = item.get("mimeType", "")
        name = item.get("name", "").strip()
        fid = item.get("id", "")
        if not name or not fid or name.startswith("."):
            continue
        if mime == FOLDER_MIME:
            crawl_gdrive(gdrive_bin, fid, rel_dir / name, files_out)
        elif not mime.startswith("application/vnd.google-apps."):
            ext = Path(name).suffix.lower()
            if ext in ALLOWED_EXTS:
                size = int(item.get("size") or 0)
                files_out.append((fid, rel_dir / name, size))


def download_with_gdrive(gdrive_bin: str, folder_id: str, dest: Path) -> int:
    print(f"STATUS Scanning Google Drive folder {folder_id} via gdrive CLI…", flush=True)
    files: List[Tuple[str, Path, int]] = []
    crawl_gdrive(gdrive_bin, folder_id, Path("."), files)
    if not files:
        raise RuntimeError("No clipart image files found in that Google Drive folder.")
    total = len(files)
    dest.mkdir(parents=True, exist_ok=True)

    def fetch_one(item: Tuple[str, Path, int]) -> str:
        fid, rel_path, expected_size = item
        target = dest / rel_path
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() and expected_size > 0 and target.stat().st_size == expected_size:
            return rel_path.name
        res = subprocess.run(
            [gdrive_bin, "readonly", "download", fid, "--out", str(target)],
            capture_output=True, text=True, check=False,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Failed downloading {rel_path}: {res.stderr.strip()}")
        return rel_path.name

    done = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(fetch_one, item) for item in files]
        for fut in concurrent.futures.as_completed(futures):
            name = fut.result()
            done += 1
            print(f"PROGRESS {done} {total} {name}", flush=True)
    return done


def download_with_gdown(gdown_bin: str, folder_id: str, dest: Path) -> int:
    url = f"https://drive.google.com/drive/folders/{folder_id}"
    dest.mkdir(parents=True, exist_ok=True)
    print(f"STATUS Downloading public Google Drive folder {folder_id} via gdown…", flush=True)
    res = subprocess.run(
        [gdown_bin, "--folder", url, "-O", str(dest), "--remaining-ok"],
        capture_output=True, text=True, check=False,
    )
    if res.returncode != 0:
        err = (res.stderr or res.stdout).strip()
        raise RuntimeError(f"Public Drive download failed. Make sure folder sharing is 'Anyone with the link' or use Google Drive Stream.\n{err[-400:]}")
    pngs = list(dest.rglob("*.png"))
    print(f"PROGRESS {len(pngs)} {len(pngs)} Downloaded via gdown", flush=True)
    return len(pngs)


def download_folder(url_or_id: str, dest: Path) -> Path:
    folder_id = extract_folder_id(url_or_id)
    gdrive_bin = find_executable("gdrive", [])
    gdown_bin = find_executable("gdown", ["/opt/homebrew/bin/gdown", "/usr/local/bin/gdown"])

    if gdrive_bin:
        try:
            download_with_gdrive(gdrive_bin, folder_id, dest)
            print(f"READY {dest}", flush=True)
            return dest
        except Exception as e:
            print(f"STATUS gdrive CLI fallback ({e}); trying public gdown…", flush=True)

    if gdown_bin:
        download_with_gdown(gdown_bin, folder_id, dest)
        # gdown sometimes nests inside a single subfolder matching the Drive folder's name; unwrap if so.
        children = [c for c in dest.iterdir() if not c.name.startswith(".")]
        if len(children) == 1 and children[0].is_dir():
            sub_names = {s.name.lower() for s in children[0].iterdir() if s.is_dir()}
            if any(k in sub_names for k in ("man", "woman", "body", "outfit")):
                dest = children[0]
        print(f"READY {dest}", flush=True)
        return dest

    raise RuntimeError("Neither gdrive CLI nor gdown is available. Install Google Drive for Desktop or gdown.")


def gdrive_mkdir(gdrive_bin: str, name: str, parent_id: str) -> str:
    # Reuse existing subfolder with same name if already present
    for item in gdrive_ls(gdrive_bin, parent_id):
        if item.get("mimeType") == FOLDER_MIME and item.get("name") == name:
            return item["id"]
    res = subprocess.run(
        [gdrive_bin, "mutate", "mkdir", name, "--parent", parent_id, "--json"],
        capture_output=True, text=True, check=False,
    )
    if res.returncode != 0:
        raise RuntimeError(f"gdrive mkdir '{name}' failed: {res.stderr.strip()}")
    data = json.loads(res.stdout)
    return data["id"]


def upload_folder(local_dir: Path, parent_url_or_id: str, subfolder_name: Optional[str] = None) -> Tuple[str, int]:
    gdrive_bin = find_executable("gdrive", [])
    if not gdrive_bin:
        raise RuntimeError("Authenticated gdrive CLI is required to upload files back to Google Drive.")
    parent_id = extract_folder_id(parent_url_or_id)
    root_id = gdrive_mkdir(gdrive_bin, subfolder_name, parent_id) if subfolder_name else parent_id

    folder_id_map = {local_dir.resolve(): root_id}
    upload_jobs: List[Tuple[Path, str]] = []

    for dirpath, dirnames, filenames in os.walk(local_dir):
        dirnames.sort()
        cur_path = Path(dirpath).resolve()
        cur_drive_id = folder_id_map[cur_path]
        for dn in dirnames:
            if dn.startswith("."):
                continue
            child_path = (cur_path / dn).resolve()
            folder_id_map[child_path] = gdrive_mkdir(gdrive_bin, dn, cur_drive_id)
        for fn in sorted(filenames):
            if fn.startswith("."):
                continue
            upload_jobs.append((cur_path / fn, cur_drive_id))

    total = len(upload_jobs)
    done = 0

    def push_one(job: Tuple[Path, str]) -> str:
        fpath, pid = job
        res = subprocess.run(
            [gdrive_bin, "mutate", "upload", str(fpath), "--parent", pid, "--json"],
            capture_output=True, text=True, check=False,
        )
        if res.returncode != 0:
            raise RuntimeError(f"Upload failed for {fpath.name}: {res.stderr.strip()}")
        return fpath.name

    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        futures = [pool.submit(push_one, j) for j in upload_jobs]
        for fut in concurrent.futures.as_completed(futures):
            name = fut.result()
            done += 1
            print(f"UPLOAD {done} {total} {name}", flush=True)

    drive_url = f"https://drive.google.com/drive/folders/{root_id}"
    print(f"UPLOADED {done} {drive_url}", flush=True)
    return drive_url, done


def main():
    p = argparse.ArgumentParser(description="Google Drive sync helper for Compositor Clipart Studio")
    sub = p.add_subparsers(dest="cmd", required=True)

    dl = sub.add_parser("download", help="Download a Google Drive folder to local cache")
    dl.add_argument("url", help="Google Drive folder URL or Folder ID")
    dl.add_argument("--out", required=True, help="Destination directory")

    ul = sub.add_parser("upload", help="Upload a local folder to a Google Drive parent folder")
    ul.add_argument("local_dir", help="Local folder to upload")
    ul.add_argument("--parent", required=True, help="Destination Google Drive folder URL or ID")
    ul.add_argument("--subfolder", default=None, help="Optional subfolder name to create inside parent")

    args = p.parse_args()
    try:
        if args.cmd == "download":
            download_folder(args.url, Path(args.out))
        elif args.cmd == "upload":
            upload_folder(Path(args.local_dir), args.parent, args.subfolder)
    except Exception as e:
        print(f"ERROR {e}", file=sys.stderr, flush=True)
        sys.exit(1)


if __name__ == "__main__":
    main()
