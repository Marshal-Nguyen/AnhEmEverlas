#!/usr/bin/env python3
"""
AnhEmEverlas Studio — Lightning-Fast Lark Base (Bitable) Task & Attachment Fetcher
==================================================================================
Fetches full structured record fields + original full-resolution Attachment files
directly via official Lark Open API in ~1–2 seconds (zero browser scraping!).

Supports BOTH:
  - OAuth 2.0 User Access Token (`--login`, auto-refreshing `refresh_token`) — works on
    EXTERNAL ("Bên ngoài") Bases where your Lark user has "Can view" without needing
    to add the app to the external organization's Base!
  - Tenant Access Token (`LARK_APP_ID` + `LARK_APP_SECRET`) — works automatically on
    internal AnhEmEverlas Bases where the app is added.

Setup:
  Credentials live in `<Compositor-Studio>/.env` (chmod 600, NEVER inside `repo/`).

Usage:
  # One-time OAuth login (needed for External Bases where your account has Can view):
  python3 pod/lark_fetch.py --login

  # Fetch a specific record by full Lark URL or Record ID:
  python3 pod/lark_fetch.py "https://<your-org>.larksuite.com/record/<RECORD_CODE>"
  python3 pod/lark_fetch.py <RECORD_ID>

  # List / search tasks in your configured Base table:
  python3 pod/lark_fetch.py --list --limit 15
  python3 pod/lark_fetch.py --list --search "Christmas"
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser

STUDIO_ROOT = Path(__file__).resolve().parent.parent


def _resolve_env_path() -> Path:
    """Auto-discovers `.env` across Compositor-Studio root, repo root, studio/, or pod/."""
    pod_dir = Path(__file__).resolve().parent
    candidates = [
        STUDIO_ROOT / ".env",
        STUDIO_ROOT.parent / ".env",
        pod_dir / ".env",
    ]
    for p in candidates:
        if p.exists():
            return p
    # On a fresh clone of AnhEmEverlas (`repo/studio/pod/lark_fetch.py`), default to repo root `.env`
    if STUDIO_ROOT.name == "studio":
        return STUDIO_ROOT.parent / ".env"
    return STUDIO_ROOT / ".env"


ENV_PATH = _resolve_env_path()
OPEN_API = "https://open.larksuite.com/open-apis"
OAUTH_REDIRECT = "http://127.0.0.1:8765/callback"
OAUTH_SCOPES = "bitable:app:readonly drive:drive:readonly offline_access"


def load_dotenv(path: Path) -> dict[str, str]:
    env = dict(os.environ)
    if path.exists():
        for raw in path.read_text(encoding="utf-8").splitlines():
            line = raw.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k:
                env[k] = v
    return env


def update_dotenv(path: Path, updates: dict[str, str]) -> None:
    lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    remaining = dict(updates)
    out = []
    for line in lines:
        stripped = line.strip()
        if stripped and not stripped.startswith("#") and "=" in stripped:
            k = stripped.split("=", 1)[0].strip()
            if k in remaining:
                out.append(f"{k}={remaining.pop(k)}")
                continue
        out.append(line)
    for k, v in remaining.items():
        out.append(f"{k}={v}")
    path.write_text("\n".join(out) + "\n", encoding="utf-8")
    os.chmod(path, 0o600)


def api_json(
    url: str,
    method: str = "GET",
    token: str | None = None,
    payload: dict | None = None,
) -> dict:
    headers = {"Accept": "application/json"}
    data = None
    if token:
        headers["Authorization"] = f"Bearer {token}"
    if payload is not None:
        headers["Content-Type"] = "application/json; charset=utf-8"
        data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        err_text = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code} on {url}: {err_text}") from e
    if body.get("code", 0) != 0:
        raise RuntimeError(f"Lark API error {body.get('code')} ({body.get('msg')}): {json.dumps(body, ensure_ascii=False)}")
    return body


def get_tenant_token(app_id: str, app_secret: str) -> str:
    res = api_json(
        f"{OPEN_API}/auth/v3/tenant_access_token/internal",
        method="POST",
        payload={"app_id": app_id, "app_secret": app_secret},
    )
    return res["tenant_access_token"]


def oauth_login(app_id: str, app_secret: str) -> str:
    """Runs 1-time local OAuth 2.0 callback to obtain user_access_token + refresh_token (works on External Bases!)."""
    code_box: dict[str, str | None] = {"code": None, "error": None}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            parsed = urllib.parse.urlparse(self.path)
            qs = urllib.parse.parse_qs(parsed.query)
            if "code" in qs:
                code_box["code"] = qs["code"][0]
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.end_headers()
                self.wfile.write("<h2>AnhEmEverlas-Reader: Lark OAuth connected! You can close this tab.</h2>".encode("utf-8"))
            else:
                code_box["error"] = qs.get("error", ["cancelled"])[0]
                self.send_response(400)
                self.end_headers()
                self.wfile.write(b"OAuth cancelled or failed.")

        def log_message(self, format, *args):
            return

    server = HTTPServer(("127.0.0.1", 8765), Handler)
    auth_url = (
        "https://accounts.larksuite.com/open-apis/authen/v1/authorize?"
        + urllib.parse.urlencode({
            "client_id": app_id,
            "redirect_uri": OAUTH_REDIRECT,
            "scope": OAUTH_SCOPES,
            "state": "anhemeverlas",
        })
    )
    print("Opening Lark OAuth login in your browser...")
    print(f"If it does not open automatically, visit:\n  {auth_url}")
    webbrowser.open(auth_url)
    server.handle_request()
    server.server_close()

    if not code_box["code"]:
        raise RuntimeError(f"OAuth login failed: {code_box['error']}")

    res = api_json(
        f"{OPEN_API}/authen/v2/oauth/token",
        method="POST",
        payload={
            "grant_type": "authorization_code",
            "client_id": app_id,
            "client_secret": app_secret,
            "code": code_box["code"],
            "redirect_uri": OAUTH_REDIRECT,
        },
    )
    access_token = res["access_token"]
    refresh_token = res.get("refresh_token", "")
    expires_at = str(int(time.time()) + int(res.get("expires_in", 7000)) - 120)
    updates = {
        "LARK_USER_ACCESS_TOKEN": access_token,
        "LARK_USER_TOKEN_EXPIRES_AT": expires_at,
    }
    if refresh_token:
        updates["LARK_USER_REFRESH_TOKEN"] = refresh_token
    update_dotenv(ENV_PATH, updates)
    print(f"OK! Saved User Access Token + Refresh Token to {ENV_PATH} (chmod 600).")
    return access_token


def get_active_token(env: dict[str, str], prefer_tenant: bool = False) -> tuple[str, str]:
    """Returns (token, token_kind). Prefers User Access Token when present so External Bases work seamlessly."""
    app_id = env.get("LARK_APP_ID", "")
    app_secret = env.get("LARK_APP_SECRET", "")
    if not prefer_tenant:
        u_tok = env.get("LARK_USER_ACCESS_TOKEN", "")
        u_ref = env.get("LARK_USER_REFRESH_TOKEN", "")
        exp = int(env.get("LARK_USER_TOKEN_EXPIRES_AT", "0") or "0")
        if u_tok and time.time() < exp:
            return u_tok, "user"
        if u_ref and app_id and app_secret:
            res = api_json(
                f"{OPEN_API}/authen/v2/oauth/token",
                method="POST",
                payload={
                    "grant_type": "refresh_token",
                    "client_id": app_id,
                    "client_secret": app_secret,
                    "refresh_token": u_ref,
                },
            )
            new_tok = res["access_token"]
            new_ref = res.get("refresh_token", u_ref)
            new_exp = str(int(time.time()) + int(res.get("expires_in", 7000)) - 120)
            update_dotenv(ENV_PATH, {
                "LARK_USER_ACCESS_TOKEN": new_tok,
                "LARK_USER_REFRESH_TOKEN": new_ref,
                "LARK_USER_TOKEN_EXPIRES_AT": new_exp,
            })
            return new_tok, "user"
    return get_tenant_token(app_id, app_secret), "tenant"


def parse_lark_input(raw: str, default_app: str, default_table: str) -> tuple[str, str, str | None, str | None]:
    s = raw.strip()
    app_token = default_app
    table_id = default_table
    record_id = None
    short_code = None

    if s.startswith("http://") or s.startswith("https://"):
        parsed = urllib.parse.urlparse(s)
        qs = urllib.parse.parse_qs(parsed.query)
        m_base = re.search(r"/base/([A-Za-z0-9]+)", parsed.path)
        if m_base:
            app_token = m_base.group(1)
        if "table" in qs and qs["table"]:
            table_id = qs["table"][0]
        if "record" in qs and qs["record"]:
            record_id = qs["record"][0]
        m_rec_path = re.search(r"/record/([A-Za-z0-9]+)", parsed.path)
        if m_rec_path:
            tok = m_rec_path.group(1)
            if tok.startswith("rec") and len(tok) <= 20:
                record_id = tok
            else:
                short_code = tok
    elif s.startswith("rec"):
        record_id = s
    else:
        short_code = s

    return app_token, table_id, record_id, short_code


def resolve_short_record_link(url: str) -> tuple[str | None, str | None, str | None]:
    try:
        req = urllib.request.Request(url, method="GET", headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            final_url = resp.geturl()
            m_app = re.search(r"/base/([A-Za-z0-9]+)", final_url)
            qs = urllib.parse.parse_qs(urllib.parse.urlparse(final_url).query)
            return (
                m_app.group(1) if m_app else None,
                qs.get("table", [None])[0],
                qs.get("record", [None])[0],
            )
    except Exception:
        return None, None, None


def format_field_value(val) -> str:
    if val is None:
        return ""
    if isinstance(val, (str, int, float, bool)):
        return str(val)
    if isinstance(val, list):
        parts = []
        for item in val:
            if isinstance(item, dict):
                if "text" in item:
                    parts.append(str(item["text"]))
                elif "name" in item:
                    parts.append(str(item["name"]))
                elif "link" in item:
                    parts.append(str(item["link"]))
                else:
                    parts.append(json.dumps(item, ensure_ascii=False))
            else:
                parts.append(str(item))
        return ", ".join(p for p in parts if p)
    if isinstance(val, dict):
        if "link" in val:
            return str(val["link"])
        if "text" in val:
            return str(val["text"])
        return json.dumps(val, ensure_ascii=False)
    return str(val)


def extract_attachments(fields: dict) -> list[dict]:
    found = []
    for col_name, val in fields.items():
        if not isinstance(val, list):
            continue
        for item in val:
            if isinstance(item, dict) and "file_token" in item:
                found.append({
                    "column": col_name,
                    "name": item.get("name", f"{item['file_token']}.bin"),
                    "file_token": item["file_token"],
                    "size": item.get("size", 0),
                    "type": item.get("type", ""),
                    "url": item.get("url"),
                    "tmp_url": item.get("tmp_url"),
                })
    return found


def download_attachment(token: str, att: dict, dst_dir: Path, idx: int) -> Path:
    dst_dir.mkdir(parents=True, exist_ok=True)
    safe_name = re.sub(r"[/\\:*?\"<>|]", "_", att["name"]).strip() or f"attachment_{idx}.png"
    dst = dst_dir / f"{idx:02d}_{safe_name}"

    file_token = att["file_token"]
    headers = {"Authorization": f"Bearer {token}"}

    # 1. Direct download via att["url"] (includes ?extra={"bitablePerm":...} for External/Advanced Bases!)
    if att.get("url"):
        try:
            req = urllib.request.Request(att["url"], headers=headers, method="GET")
            with urllib.request.urlopen(req, timeout=60) as resp:
                dst.write_bytes(resp.read())
            return dst
        except urllib.error.HTTPError:
            pass

    # 2. Signed temporary download URL via att["tmp_url"] (JSON -> stream URL)
    if att.get("tmp_url"):
        try:
            meta = api_json(att["tmp_url"], token=token)
            urls = meta.get("data", {}).get("tmp_download_urls") or []
            if urls and urls[0].get("tmp_download_url"):
                req_tmp = urllib.request.Request(urls[0]["tmp_download_url"], method="GET")
                with urllib.request.urlopen(req_tmp, timeout=60) as resp_tmp:
                    dst.write_bytes(resp_tmp.read())
                return dst
        except Exception:
            pass

    # 3. Fallback direct media download endpoint
    req2 = urllib.request.Request(f"{OPEN_API}/drive/v1/medias/{file_token}/download", headers=headers, method="GET")
    with urllib.request.urlopen(req2, timeout=60) as resp2:
        dst.write_bytes(resp2.read())
    return dst


def fetch_record_by_id(token: str, app_token: str, table_id: str, record_id: str) -> dict:
    """Fetches a single record via modern POST /records/batch_get (works on External & Advanced Bases)."""
    res = api_json(
        f"{OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/records/batch_get",
        method="POST",
        token=token,
        payload={"record_ids": [record_id], "with_shared_url": True},
    )
    recs = res.get("data", {}).get("records") or []
    if not recs:
        raise RuntimeError(f"Record '{record_id}' not found in table '{table_id}'.")
    return recs[0]


def list_records(token: str, app_token: str, table_id: str, limit: int = 20, search: str | None = None) -> list[dict]:
    records = []
    page_token = None
    while len(records) < limit:
        page_size = min(100, limit - len(records)) if not search else 100
        url = f"{OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/records/search?page_size={page_size}"
        if page_token:
            url += f"&page_token={urllib.parse.quote(page_token)}"
        res = api_json(url, method="POST", token=token, payload={})
        items = res.get("data", {}).get("items") or []
        for it in items:
            if search:
                blob = json.dumps(it.get("fields", {}), ensure_ascii=False).lower()
                if search.lower() not in blob and search.lower() not in it.get("record_id", "").lower():
                    continue
            records.append(it)
            if len(records) >= limit:
                break
        if not res.get("data", {}).get("has_more"):
            break
        page_token = res["data"].get("page_token")
    return records


def _shortlink_cache_path() -> Path:
    return STUDIO_ROOT / ".lark_shortlink_cache.json"


def _load_shortlink_cache() -> dict[str, dict[str, str]]:
    p = _shortlink_cache_path()
    if p.exists():
        try:
            return json.loads(p.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def _save_shortlink_cache(cache: dict[str, dict[str, str]]) -> None:
    try:
        p = _shortlink_cache_path()
        p.write_text(json.dumps(cache, indent=2, ensure_ascii=False), encoding="utf-8")
        os.chmod(p, 0o600)
    except Exception:
        pass


def _short_code_from_url(url: str | None) -> str | None:
    if not url:
        return None
    m = re.search(r"/record/([A-Za-z0-9]+)", url)
    return m.group(1) if m else None


def find_record_by_share_or_title(
    token: str,
    app_token: str,
    table_id: str,
    needle: str,
    short_code: str | None = None,
) -> dict | None:
    # 1. Instant local cache lookup for `/record/<short_code>` links!
    cache = _load_shortlink_cache()
    if short_code and short_code in cache:
        hit = cache[short_code]
        try:
            return fetch_record_by_id(token, hit["app_token"], hit["table_id"], hit["record_id"])
        except Exception:
            pass

    # 2. Scan newest-modified records first via POST /records/search
    # If resolving a `/record/<short_code>` link, resolve `shared_url` in parallel 25-record `batch_get` chunks!
    sort_payload: dict = {"field_names": ["Task"]} if short_code else {}
    try:
        flds = api_json(f"{OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/fields?page_size=100", token=token)
        field_names = {f.get("field_name") for f in (flds.get("data", {}).get("items") or [])}
        for cand in ("Modifield date", "Modified date", "Last Modified", "Start Date"):
            if cand in field_names:
                sort_payload["sort"] = [{"field_name": cand, "desc": True}]
                break
    except Exception:
        pass

    page_token = None
    for _ in range(10):
        url = f"{OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/records/search?page_size=100"
        if page_token:
            url += f"&page_token={urllib.parse.quote(page_token)}"
        res = api_json(url, method="POST", token=token, payload=sort_payload)
        items = res.get("data", {}).get("items") or []
        if not items:
            break

        if short_code:
            ids = [it["record_id"] for it in items if it.get("record_id")]
            chunks = [ids[i : i + 25] for i in range(0, len(ids), 25)]

            def _fetch_chunk(chunk_ids: list[str]) -> list[dict]:
                bg = api_json(
                    f"{OPEN_API}/bitable/v1/apps/{app_token}/tables/{table_id}/records/batch_get",
                    method="POST",
                    token=token,
                    payload={"record_ids": chunk_ids, "with_shared_url": True},
                )
                return bg.get("data", {}).get("records") or []

            matched: dict | None = None
            with ThreadPoolExecutor(max_workers=4) as pool:
                futs = [pool.submit(_fetch_chunk, ch) for ch in chunks]
                for fut in as_completed(futs):
                    for rec in fut.result():
                        sc = _short_code_from_url(rec.get("shared_url"))
                        if sc:
                            cache[sc] = {
                                "app_token": app_token,
                                "table_id": table_id,
                                "record_id": rec["record_id"],
                            }
                            if sc == short_code:
                                matched = rec
            _save_shortlink_cache(cache)
            if matched:
                return matched
        else:
            for it in items:
                if it.get("record_id") == needle:
                    return it
                blob = json.dumps(it, ensure_ascii=False)
                if needle.lower() in blob.lower():
                    return it

        if not res.get("data", {}).get("has_more"):
            break
        page_token = res["data"].get("page_token")
    return None


def interactive_setup(env_path: Path) -> int:
    """1-command new-machine setup wizard: saves Lark credentials to .env (chmod 600) and runs 1-time OAuth login."""
    cur = load_dotenv(env_path)
    print(f"=== AnhEmEverlas Lark Setup ({env_path}) ===")
    prompts = [
        ("LARK_APP_ID", "Lark App ID (cli_...)"),
        ("LARK_APP_SECRET", "Lark App Secret"),
        ("LARK_BASE_TOKEN", "Default Lark Base Token (optional)"),
        ("LARK_TABLE_ID", "Default Lark Table ID (optional)"),
    ]
    updates: dict[str, str] = {}
    for key, label in prompts:
        existing = cur.get(key, "")
        hint = " [Enter to keep current]" if existing else ""
        val = input(f"{label}{hint}: ").strip()
        if val:
            updates[key] = val
        elif existing:
            updates[key] = existing
    if not updates.get("LARK_APP_ID") or not updates.get("LARK_APP_SECRET"):
        print("ERROR: LARK_APP_ID and LARK_APP_SECRET are required.", file=sys.stderr)
        return 1
    update_dotenv(env_path, updates)
    print(f"Saved credentials to {env_path} (chmod 600). Starting 1-time OAuth login...")
    oauth_login(updates["LARK_APP_ID"], updates["LARK_APP_SECRET"])
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch Lark Base task & full-res attachments via official API")
    parser.add_argument("target", nargs="?", help="Lark record URL, Record ID (rec...), or search keyword")
    parser.add_argument("--setup", action="store_true", help="1-command new-machine wizard: configure .env + OAuth login")
    parser.add_argument("--status", action="store_true", help="Check Lark .env & OAuth readiness (prints no secrets)")
    parser.add_argument("--login", action="store_true", help="Run 1-time OAuth 2.0 login (for External Bases)")
    parser.add_argument("--tenant", action="store_true", help="Force tenant_access_token instead of user_access_token")
    parser.add_argument("--app", help="Override Lark Base app_token")
    parser.add_argument("--table", help="Override Lark Base table_id")
    parser.add_argument("--list", action="store_true", help="List records in the Base table")
    parser.add_argument("--search", help="Filter records containing text (case-insensitive)")
    parser.add_argument("--limit", type=int, default=20, help="Max records to list")
    parser.add_argument("--no-download", action="store_true", help="Skip downloading attachments")
    parser.add_argument("--out-dir", help="Custom output directory")
    args = parser.parse_args()

    if args.setup:
        return interactive_setup(ENV_PATH)

    env = load_dotenv(ENV_PATH)
    app_id = env.get("LARK_APP_ID", "")
    app_secret = env.get("LARK_APP_SECRET", "")
    default_app = args.app or env.get("LARK_BASE_TOKEN", "")
    default_table = args.table or env.get("LARK_TABLE_ID", "")

    if args.status:
        has_user = bool(env.get("LARK_USER_REFRESH_TOKEN") or env.get("LARK_USER_ACCESS_TOKEN"))
        print(f"env_path={ENV_PATH} exists={ENV_PATH.exists()}")
        print(f"app_credentials={'OK' if (app_id and app_secret) else 'MISSING'}")
        print(f"default_base={'OK' if (default_app and default_table) else 'UNSET'}")
        print(f"user_oauth={'OK (auto-refresh)' if has_user else 'NEEDS --login'}")
        return 0 if (app_id and app_secret and has_user) else 2

    if not app_id or not app_secret:
        print(
            f"ERROR: Missing LARK_APP_ID / LARK_APP_SECRET in {ENV_PATH}.\n"
            f"Run once on a new machine: python3 {Path(__file__).name} --setup",
            file=sys.stderr,
        )
        return 1

    if args.login:
        oauth_login(app_id, app_secret)
        return 0

    token, kind = get_active_token(env, prefer_tenant=args.tenant)

    if args.list or not args.target:
        if not default_app or not default_table:
            print("ERROR: Set LARK_BASE_TOKEN and LARK_TABLE_ID in .env (or pass --app and --table).", file=sys.stderr)
            return 1
        items = list_records(token, default_app, default_table, limit=args.limit, search=args.search)
        print(f"[{kind}_token] Found {len(items)} record(s):")
        for it in items:
            rid = it.get("record_id", "")
            f = it.get("fields", {})
            title = format_field_value(f.get("Task")) or next(
                (format_field_value(v) for v in f.values() if isinstance(v, (str, list)) and format_field_value(v).strip()),
                "(untitled)",
            )
            ptype = format_field_value(f.get("Product Type", ""))
            ds = format_field_value(f.get("DS Member", ""))
            atts = len(extract_attachments(f))
            print(f"  - {rid} | {title[:70]} | {ptype} | DS: {ds} | {atts} file(s)")
        return 0

    app_token, table_id, record_id, short_code = parse_lark_input(args.target, default_app, default_table)
    if short_code and args.target.startswith("http"):
        r_app, r_tbl, r_rec = resolve_short_record_link(args.target)
        app_token = r_app or app_token
        table_id = r_tbl or table_id
        record_id = r_rec or record_id

    if not app_token or not table_id:
        print("ERROR: Could not determine LARK_BASE_TOKEN / LARK_TABLE_ID. Set them in .env or pass --app / --table.", file=sys.stderr)
        return 1

    if record_id:
        rec = fetch_record_by_id(token, app_token, table_id, record_id)
    else:
        rec = find_record_by_share_or_title(token, app_token, table_id, short_code or args.target, short_code=short_code)
        if not rec:
            print(f"ERROR: Could not find record matching '{args.target}' in table {table_id}.", file=sys.stderr)
            return 1

    rid = rec["record_id"]
    fields = rec.get("fields", {})
    title = format_field_value(fields.get("Task")) or next(
        (format_field_value(v) for v in fields.values() if isinstance(v, (str, list)) and len(format_field_value(v).strip()) > 3),
        rid,
    )
    safe_title = re.sub(r"[/\\:*?\"<>|]", "-", title).strip()[:80]
    task_dir = Path(args.out_dir) if args.out_dir else (STUDIO_ROOT / "outputs/tasks" / f"{rid} - {safe_title}")
    ref_dir = task_dir / "Ref_Lark_Originals"
    task_dir.mkdir(parents=True, exist_ok=True)

    (task_dir / "lark_record.json").write_text(json.dumps(rec, indent=2, ensure_ascii=False), encoding="utf-8")
    md_lines = [f"# {title}", f"- **Record ID**: `{rid}`", f"- **Base**: `{app_token}` / Table `{table_id}`", ""]
    for k, v in fields.items():
        val_str = format_field_value(v)
        if val_str:
            md_lines.append(f"## {k}\n{val_str}\n")
    (task_dir / "lark_brief.md").write_text("\n".join(md_lines), encoding="utf-8")

    atts = extract_attachments(fields)
    downloaded = []
    if atts and not args.no_download:
        for i, att in enumerate(atts, 1):
            p = download_attachment(token, att, ref_dir, i)
            downloaded.append(p)

    print(f"OK [{kind}_token]! Fetched Lark Record {rid}: {title}")
    print(f"  Brief: {task_dir / 'lark_brief.md'}")
    print(f"  JSON : {task_dir / 'lark_record.json'}")
    for p in downloaded:
        print(f"  File : {p} ({p.stat().st_size / 1024:.1f} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
