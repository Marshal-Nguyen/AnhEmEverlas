#!/usr/bin/env python3
"""
drive_batch_pipeline.py — Zero-Disk-Bloat Google Drive Batch Clipart Pipeline.

For every task (single Drive URL OR multi-row CSV exported from Google Sheets):
  1. Downloads source clipart folder from Google Drive into temporary cache
  2. Renders rule-checked, Anatomically Auto-Fitted POD combinations (300 DPI + manifest.csv)
  3. Uploads all outputs directly back to the destination Google Drive folder
  4. Immediately deletes local temp source & output folders so Mac SSD stays 100% clean!
"""
import argparse
import csv
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Optional

STUDIO = Path(__file__).resolve().parent.parent
DRIVE_SYNC = STUDIO / "pod" / "drive_sync.py"
CLIPART_BUILDER = STUDIO / "pod" / "clipart_builder.py"
CACHE_ROOT = Path(os.environ.get("LOCALAPPDATA", str(Path.home() / "Library" / "Caches"))) / "AnhEmEverlas" / "pipeline"


def run_task(
    task_name: str,
    source_drive: str,
    output_drive: str = "",
    gender: str = "all",
    job: str = "all",
    skins: str = "all",
    ages: str = "all",
    dpi: int = 300,
    dtg_mode: str = "smooth",
    limit: int = 0,
    shuffle: bool = False,
    keep_local: bool = False,
    local_out_fallback: Optional[Path] = None,
) -> dict:
    safe_name = "".join(c if c.isalnum() or c in "-_" else "_" for c in task_name).strip("_") or "task"
    work_dir = CACHE_ROOT / safe_name
    src_dir = work_dir / "source"
    out_dir = local_out_fallback if (local_out_fallback and not output_drive) else (work_dir / "output")

    print(f"\n================ TASK: {task_name} ================", flush=True)
    if work_dir.exists():
        shutil.rmtree(work_dir)
    src_dir.mkdir(parents=True, exist_ok=True)
    out_dir.mkdir(parents=True, exist_ok=True)

    try:
        # 1. Fetch source clipart from Google Drive (or use local path directly if given)
        if os.path.isdir(source_drive):
            resolved_src = Path(source_drive)
            print(f"Using local folder: {resolved_src}", flush=True)
        else:
            res = subprocess.run(
                [sys.executable, str(DRIVE_SYNC), "download", source_drive, "--out", str(src_dir)],
                capture_output=True, text=True, check=False,
            )
            if res.returncode != 0:
                raise RuntimeError(res.stderr.strip() or res.stdout.strip())
            ready_lines = [ln for ln in res.stdout.splitlines() if ln.startswith("READY ")]
            resolved_src = Path(ready_lines[-1][6:].strip()) if ready_lines else src_dir

        # 2. Render combinations via clipart_builder.py (Anatomical Auto-Fit + Stray-Pixel Scrub)
        cmd = [
            sys.executable, str(CLIPART_BUILDER),
            "--library", str(resolved_src),
            "--mode", "batch",
            "--out-dir", str(out_dir),
            "--gender", gender or "all",
            "--job", job or "all",
            "--skins", skins or "all",
            "--ages", ages or "all",
            "--dpi", str(dpi),
            "--dtg-mode", dtg_mode or "smooth",
            "--limit", str(limit),
            "--auto-fit",
        ]
        if shuffle:
            cmd.append("--shuffle")
        res = subprocess.run(cmd, text=True, check=False)
        if res.returncode != 0:
            raise RuntimeError("clipart_builder.py failed")

        rendered_count = len(list(out_dir.rglob("*.png")))
        drive_out_url = ""

        # 3. Upload rendered outputs directly back to Google Drive if output_drive is provided
        if output_drive:
            res = subprocess.run(
                [sys.executable, str(DRIVE_SYNC), "upload", str(out_dir), "--parent", output_drive, "--subfolder", safe_name],
                capture_output=True, text=True, check=False,
            )
            if res.returncode != 0:
                raise RuntimeError(res.stderr.strip() or res.stdout.strip())
            up_lines = [ln for ln in res.stdout.splitlines() if ln.startswith("UPLOADED ")]
            if up_lines:
                parts = up_lines[-1].split(" ", 2)
                drive_out_url = parts[2] if len(parts) >= 3 else ""
            print(f"Uploaded {rendered_count} files -> {drive_out_url}", flush=True)

        return {
            "task": task_name,
            "status": f"DONE ({rendered_count} files)",
            "output_url": drive_out_url or str(out_dir),
        }
    finally:
        # 4. Auto-clean temporary cache so Mac SSD never fills up across 100+ tasks!
        if not keep_local and work_dir.exists():
            shutil.rmtree(work_dir, ignore_errors=True)
            print(f"Auto-cleaned temp cache: {work_dir}", flush=True)


def main():
    p = argparse.ArgumentParser(description="Zero-disk-bloat Google Drive Clipart Batch Pipeline")
    p.add_argument("--tasks-csv", help="CSV file of tasks (exported from Google Sheets)")
    p.add_argument("--task-name", default="Clipart_Batch")
    p.add_argument("--source-drive", help="Source Google Drive folder URL/ID (or local path)")
    p.add_argument("--output-drive", default="", help="Destination Google Drive folder URL/ID")
    p.add_argument("--gender", default="all")
    p.add_argument("--job", default="all")
    p.add_argument("--skins", default="all")
    p.add_argument("--ages", default="all")
    p.add_argument("--dpi", type=int, default=300)
    p.add_argument("--dtg-mode", choices=["smooth", "hard", "halftone"], default="smooth")
    p.add_argument("--limit", type=int, default=50)
    p.add_argument("--shuffle", action="store_true")
    p.add_argument("--keep-local", action="store_true", help="Keep local temp files instead of auto-cleaning")
    p.add_argument("--local-out", default="", help="Local output folder when --output-drive is not set")
    args = p.parse_args()

    if args.tasks_csv:
        csv_path = Path(args.tasks_csv)
        with open(csv_path, newline="", encoding="utf-8") as f:
            rows = list(csv.DictReader(f))
        results = []
        for row in rows:
            if row.get("status", "").strip().upper().startswith("DONE"):
                continue
            try:
                r = run_task(
                    task_name=row.get("task_name", "Task"),
                    source_drive=row["source_drive_url"].strip(),
                    output_drive=row.get("output_drive_url", "").strip(),
                    gender=row.get("gender", "all").strip() or "all",
                    job=row.get("job", "all").strip() or "all",
                    skins=row.get("skins", "all").strip() or "all",
                    ages=row.get("ages", "all").strip() or "all",
                    dpi=int(row.get("dpi") or 300),
                    dtg_mode=row.get("dtg_mode", "smooth").strip() or "smooth",
                    limit=int(row.get("limit") or 0),
                    shuffle=str(row.get("shuffle", "")).lower() in ("1", "true", "yes"),
                    keep_local=args.keep_local,
                )
                row["status"] = r["status"]
                row["result_link"] = r["output_url"]
            except Exception as e:
                row["status"] = f"ERROR: {e}"
            results.append(row)
        out_csv = csv_path.with_name(csv_path.stem + "_results.csv")
        fieldnames = list(rows[0].keys()) if rows else ["task_name", "status"]
        if "result_link" not in fieldnames:
            fieldnames.append("result_link")
        with open(out_csv, "w", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=fieldnames)
            w.writeheader()
            w.writerows(rows)
        print(f"\nAll CSV tasks processed! Report saved to: {out_csv}")
    elif args.source_drive:
        local_out = Path(args.local_out) if args.local_out else (STUDIO / "outputs" / f"drive-{args.task_name}")
        r = run_task(
            task_name=args.task_name,
            source_drive=args.source_drive,
            output_drive=args.output_drive,
            gender=args.gender,
            job=args.job,
            skins=args.skins,
            ages=args.ages,
            dpi=args.dpi,
            dtg_mode=args.dtg_mode,
            limit=args.limit,
            shuffle=args.shuffle,
            keep_local=args.keep_local or (not args.output_drive),
            local_out_fallback=local_out,
        )
        print(f"\nDONE: {r}")
    else:
        p.error("Provide either --source-drive or --tasks-csv")


if __name__ == "__main__":
    main()
