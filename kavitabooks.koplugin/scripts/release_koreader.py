#!/usr/bin/env python3
"""Build a Kavita Books KOReader plugin release for GitHub Pages.

Reads PLUGIN_VERSION and PLUGIN_VERSION_CODE from main.lua and writes:
  <out>/latest.json
  <out>/files/<version>/*.lua and icons/*.svg
  <out>/kavitabooks-koreader-plugin.zip

The default output directory is docs/koreader in the repository root, which can
be served directly by GitHub Pages (Settings -> Pages -> main /docs).
Historical files/<old-version>/ directories under <out>/files are preserved;
only the current version directory is rebuilt.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

PLUGIN_DIR = Path(__file__).resolve().parent.parent
ROOT = PLUGIN_DIR.parent
PLUGIN_NAME = "kavitabooks.koplugin"
ZIP_NAME = "kavitabooks-koreader-plugin.zip"
DEFAULT_OUT_DIR = ROOT / "docs" / "koreader"

DEFAULT_NOTES = "Bug fixes and security hardening."


def read_changelog_notes(version: str) -> str | None:
    """Read the matching CHANGELOG section so release notes never go stale."""
    changelog = ROOT / "CHANGELOG.md"
    if not changelog.is_file():
        return None
    text = changelog.read_text(encoding="utf-8")
    m = re.search(
        rf"^##\s+v{re.escape(version)}(?:\s|$).*?\n(.*?)(?=^##\s|\Z)",
        text,
        re.MULTILINE | re.DOTALL,
    )
    if not m:
        return None
    bullets: list[str] = []
    current: str | None = None
    for raw_line in m.group(1).splitlines():
        line = raw_line.rstrip()
        if line.startswith("- "):
            if current:
                bullets.append(current.strip())
            current = line[2:].strip()
        elif current is not None and raw_line.startswith("  ") and line.strip():
            current += " " + line.strip()
        elif not line.strip() and current:
            bullets.append(current.strip())
            current = None
    if current:
        bullets.append(current.strip())
    notes = " ".join(bullets).strip()
    if not notes:
        return None
    # Keep comfortably under the client's 2000-character cap.
    return notes[:1900]


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def collect_plugin_files() -> list[tuple[str, Path]]:
    entries: list[tuple[str, Path]] = []
    for p in sorted(PLUGIN_DIR.iterdir(), key=lambda x: x.name):
        if p.is_file() and p.suffix == ".lua" and not p.name.startswith("."):
            entries.append((p.name, p))
    icons_dir = PLUGIN_DIR / "icons"
    if icons_dir.is_dir():
        for p in sorted(icons_dir.iterdir(), key=lambda x: x.name):
            if p.is_file() and p.suffix == ".svg" and not p.name.startswith("."):
                entries.append((f"icons/{p.name}", p))
    locale_dir = PLUGIN_DIR / "locale"
    if locale_dir.is_dir():
        for p in sorted(locale_dir.iterdir(), key=lambda x: x.name):
            if p.is_file() and p.suffix == ".lua" and not p.name.startswith("."):
                entries.append((f"locale/{p.name}", p))
    if not entries or not any(rel == "main.lua" for rel, _ in entries):
        raise SystemExit("未找到插件源文件（main.lua）")
    if not any(rel == "kbupdate.lua" for rel, _ in entries):
        raise SystemExit("插件源文件缺少 kbupdate.lua")
    return entries


def read_version() -> str:
    main_lua = (PLUGIN_DIR / "main.lua").read_text(encoding="utf-8")
    m = re.search(r'^local PLUGIN_VERSION = "([0-9]+\.[0-9]+\.[0-9]+)"', main_lua, re.MULTILINE)
    if not m:
        raise SystemExit("main.lua 中未找到合法的 PLUGIN_VERSION")
    return m.group(1)


def read_version_code() -> int:
    main_lua = (PLUGIN_DIR / "main.lua").read_text(encoding="utf-8")
    m = re.search(r"^local PLUGIN_VERSION_CODE = (\d+)", main_lua, re.MULTILINE)
    if not m:
        raise SystemExit("main.lua 中未找到合法的 PLUGIN_VERSION_CODE")
    code = int(m.group(1))
    if code < 1:
        raise SystemExit("PLUGIN_VERSION_CODE 必须为正整数")
    return code


def build_zip(entries: list[tuple[str, Path]], zip_path: Path) -> None:
    zip_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_zip = zip_path.with_suffix(".zip.tmp")
    with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        root_info = zipfile.ZipInfo(f"{PLUGIN_NAME}/")
        root_info.external_attr = 0o40755 << 16
        zf.writestr(root_info, "")
        has_icons = False
        for rel, path in entries:
            if rel.startswith("icons/") and not has_icons:
                icon_info = zipfile.ZipInfo(f"{PLUGIN_NAME}/icons/")
                icon_info.external_attr = 0o40755 << 16
                zf.writestr(icon_info, "")
                has_icons = True
            zi = zipfile.ZipInfo.from_file(path, f"{PLUGIN_NAME}/{rel}")
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = (0o100644 & 0xFFFF) << 16
            zf.writestr(zi, path.read_bytes())
    tmp_zip.replace(zip_path)


def build_release(
    out_dir: Path,
    version: str,
    version_code: int,
    notes: str,
    entries: list[tuple[str, Path]],
) -> dict:
    # 只重建本次目标版本目录，保留 files/<历史版本>/ 旧资产，避免旧清单/旧 Release
    # 引用的文件被整目录清空后 404；latest.json 与 zip 仍按原样整体重写。
    files_dir = out_dir / "files" / version
    if files_dir.exists():
        shutil.rmtree(files_dir)
    files_dir.mkdir(parents=True, exist_ok=True)
    files_meta = []
    total_size = 0
    for rel, path in entries:
        data = path.read_bytes()
        dest = files_dir / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        size = len(data)
        total_size += size
        files_meta.append({"path": rel, "size": size, "sha256": sha256_bytes(data)})

    zip_path = out_dir / ZIP_NAME
    build_zip(entries, zip_path)
    zip_bytes = zip_path.read_bytes()

    manifest = {
        "schema": 1,
        "app": "KavitaBooks",
        "name": "Kavita Books (KOReader)",
        "version": version,
        "version_code": version_code,
        "min_koreader": "v2020.01",
        "published_at": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
        "notes": notes,
        "files_base": f"files/{version}",
        "total_size": total_size,
        "files": files_meta,
        "zip": ZIP_NAME,
        "zip_size": len(zip_bytes),
        "zip_sha256": sha256_bytes(zip_bytes),
    }
    (out_dir / "latest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser(description="Build a Kavita Books KOReader plugin release")
    ap.add_argument("--out-dir", default=str(DEFAULT_OUT_DIR))
    ap.add_argument("--notes", default=None, help="Release notes (defaults to the matching CHANGELOG section)")
    args = ap.parse_args()

    entries = collect_plugin_files()
    version = read_version()
    version_code = read_version_code()
    notes = args.notes if args.notes is not None else (read_changelog_notes(version) or DEFAULT_NOTES)
    out_dir = Path(args.out_dir)
    manifest = build_release(out_dir, version, version_code, notes, entries)
    print(
        f"version={version} version_code={version_code} files={len(entries)} total={manifest['total_size']}B "
        f"zip_sha256={manifest['zip_sha256']}"
    )
    print(f"manifest={out_dir / 'latest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())