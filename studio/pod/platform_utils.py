#!/usr/bin/env python3
"""
Cross-Platform Runtime Helpers (Windows + macOS + Linux) for AnhEmEverlas Studio.
Provides dynamic studio root resolution, system font discovery, and mounted Google Drive discovery
with zero hardcoded usernames or OS-specific paths.
"""

from __future__ import annotations

import os
from pathlib import Path
import platform
import string


def studio_root() -> Path:
    """Resolves the studio root dynamically (either `Compositor-Studio/` or `AnhEmEverlas/studio/`)."""
    override = os.environ.get("ANHEMEVERLAS_STUDIO_DIR") or os.environ.get("COMPOSITOR_STUDIO_DIR")
    if override:
        return Path(override).expanduser().resolve()
    return Path(__file__).resolve().parent.parent


def cache_root() -> Path:
    sys_name = platform.system()
    if sys_name == "Darwin":
        return Path.home() / "Library" / "Caches" / "AnhEmEverlas"
    if sys_name == "Windows":
        base = Path(os.environ.get("LOCALAPPDATA", str(Path.home() / "AppData" / "Local")))
        return base / "AnhEmEverlas" / "Cache"
    return Path(os.environ.get("XDG_CACHE_HOME", str(Path.home() / ".cache"))) / "anhemeverlas"


def find_font(kind: str = "serif_bold") -> str | None:
    """
    Locates a crisp TrueType/OpenType font across Windows, macOS, and Linux.
    `kind`: "serif", "serif_bold", "sans", "sans_bold", "script"
    """
    candidates_by_kind: dict[str, list[str]] = {
        "serif_bold": [
            # macOS
            "/System/Library/Fonts/Supplemental/Georgia Bold.ttf",
            "/System/Library/Fonts/Supplemental/Times New Roman Bold.ttf",
            # Windows
            r"C:\Windows\Fonts\georgiab.ttf",
            r"C:\Windows\Fonts\timesbd.ttf",
            r"C:\Windows\Fonts\cambriab.ttf",
            # Linux
            "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf",
        ],
        "serif": [
            "/System/Library/Fonts/Supplemental/Georgia.ttf",
            "/System/Library/Fonts/Supplemental/Times New Roman.ttf",
            r"C:\Windows\Fonts\georgia.ttf",
            r"C:\Windows\Fonts\times.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",
        ],
        "sans_bold": [
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/System/Library/Fonts/Helvetica.ttc",
            r"C:\Windows\Fonts\arialbd.ttf",
            r"C:\Windows\Fonts\segoeuib.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ],
        "sans": [
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/System/Library/Fonts/Helvetica.ttc",
            r"C:\Windows\Fonts\arial.ttf",
            r"C:\Windows\Fonts\segoeui.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        ],
        "script": [
            "/System/Library/Fonts/Supplemental/SignPainter.ttc",
            "/System/Library/Fonts/Supplemental/SnellRoundhand.ttc",
            "/System/Library/Fonts/Supplemental/Brush Script.ttf",
            r"C:\Windows\Fonts\segoesc.ttf",
            r"C:\Windows\Fonts\SCRIPTBL.TTF",
            r"C:\Windows\Fonts\FRSCRIPT.TTF",
            r"C:\Windows\Fonts\georgiab.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSerif-BoldItalic.ttf",
        ],
    }

    # Check local studio `fonts/` folder first so custom bundled fonts always win on every OS!
    local_fonts = studio_root() / "fonts"
    if local_fonts.is_dir():
        for ext in ("*.ttf", "*.otf", "*.ttc"):
            for p in sorted(local_fonts.glob(ext)):
                if kind.replace("_", "") in p.stem.lower().replace("_", "").replace("-", ""):
                    return str(p)

    for path_str in candidates_by_kind.get(kind, candidates_by_kind["serif_bold"]):
        if os.path.isfile(path_str):
            return path_str
    return None


def find_google_drive_roots() -> list[Path]:
    """Discovers mounted Google Drive Stream folders on both macOS and Windows (EN + VI locales)."""
    drive_subdirs = ("My Drive", "Drive của tôi", "Shared drives", "Bộ nhớ dùng chung")
    roots: list[Path] = []
    sys_name = platform.system()

    if sys_name == "Darwin":
        cloud = Path.home() / "Library" / "CloudStorage"
        if cloud.is_dir():
            for entry in sorted(cloud.iterdir()):
                if entry.name.startswith("GoogleDrive-") and entry.is_dir():
                    roots.append(entry)
    elif sys_name == "Windows":
        for letter in string.ascii_uppercase[3:]:  # D: through Z:
            drive = Path(f"{letter}:\\")
            if drive.exists() and any((drive / sub).is_dir() for sub in drive_subdirs):
                roots.append(drive)
    return roots
