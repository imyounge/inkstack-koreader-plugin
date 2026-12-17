#!/usr/bin/env python3
"""Build a Kavita Books KOReader plugin release for GitHub Pages.

Reads PLUGIN_VERSION from main.lua and writes:
  <out>/latest.json
  <out>/files/<version>/*.lua and icons/*.svg
  <out>/kavitabooks-koreader-plugin.zip

The default output directory is docs/koreader in the repository root, which can
be served directly by GitHub Pages (Settings -> Pages -> main /docs).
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

DEFAULT_NOTES = (
    "首页阅读概览改为三列紧凑卡片（今日阅读 / 连续阅读 / 今年读完，设置目标时显示目标）；"
    "顶部入口换用自定义书架图标；阅读统计页全新卡片化布局（今日阅读 / 连续阅读 / 本周打卡 / 今年读完 + 本周圆点）；"
    "打开书籍时保持书架界面不闪回，打开失败停留在书架；文末「下一话」按 Kavita 系列顺序定位；"
    "顶部书架名称可自定义（默认「我的书架」）；本地阅读统计与可选目标（未设置时仅展示阅读记录，设置后显示目标进度）。"
)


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


def build_release(out_dir: Path, version: str, notes: str, entries: list[tuple[str, Path]]) -> dict:
    if out_dir.exists():
        shutil.rmtree(out_dir)
    files_dir = out_dir / "files" / version
    files_dir.mkdir(parents=True)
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
    ap.add_argument("--notes", default=DEFAULT_NOTES)
    args = ap.parse_args()

    entries = collect_plugin_files()
    version = read_version()
    out_dir = Path(args.out_dir)
    manifest = build_release(out_dir, version, args.notes, entries)
    print(
        f"version={version} files={len(entries)} total={manifest['total_size']}B "
        f"zip_sha256={manifest['zip_sha256']}"
    )
    print(f"manifest={out_dir / 'latest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())