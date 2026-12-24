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
DEFAULT_NIGHTLY_NOTES = "Nightly build from the main branch; may be unstable."
VERSION_RE = re.compile(r"^(\d+\.\d+\.\d+)(?:-nightly\.(\d{8}))?$")

# 与客户端 kbupdate.lua 的 `valid_plugin_file_path`（暴露为 `kbupdate.isValidPluginFilePath`）
# 同款两条路径白名单：根目录 *.lua，或 icons/*.svg；禁止 .. / 绝对路径 / 隐藏文件 /
# locale/ 等任何其它目录。生成清单前必须逐条匹配，否则拒绝出包（与客户端校验同口径）。
ROOT_LUA_RE = re.compile(r"^[A-Za-z0-9_-]+\.lua$")
ICONS_SVG_RE = re.compile(r"^icons/[A-Za-z0-9_-]+\.svg$")

# 仅开发/自动化测试使用、不进生产 manifest/zip 的文件（P3-03）。
# 生产包默认排除；本地调试可用 --include-dev 打入开发包。
DEV_ONLY_FILES = {"kbdevauto.lua"}


def is_allowed_plugin_path(rel: str) -> bool:
    return bool(ROOT_LUA_RE.match(rel) or ICONS_SVG_RE.match(rel))


def assert_allowed_paths(entries: list[tuple[str, Path]]) -> None:
    bad = [rel for rel, _ in entries if not is_allowed_plugin_path(rel)]
    if bad:
        for rel in bad:
            print(f"非法清单路径（不在客户端白名单内）: {rel}", file=sys.stderr)
        raise SystemExit("更新清单包含非法文件路径: " + ", ".join(bad))


UNRELEASED_HEADING = "未发布（Nightly）"
NOTES_MAX = 1900  # 客户端清单 notes 上限 2000，留出余量


def _extract_bullet_notes(section_text: str) -> str | None:
    """Flatten a CHANGELOG section's bullet list into one paragraph."""
    bullets: list[str] = []
    current: str | None = None
    for raw_line in section_text.splitlines():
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
    return notes or None


def _read_changelog_section(pattern: str) -> str | None:
    changelog = ROOT / "CHANGELOG.md"
    if not changelog.is_file():
        return None
    text = changelog.read_text(encoding="utf-8")
    m = re.search(
        rf"{pattern}.*?\n(.*?)(?=^##\s|\Z)",
        text,
        re.MULTILINE | re.DOTALL,
    )
    if not m:
        return None
    return _extract_bullet_notes(m.group(1))


def read_changelog_notes(version: str) -> str | None:
    """Read the matching stable CHANGELOG section (``## v<version>``)."""
    notes = _read_changelog_section(rf"^##\s+v{re.escape(version)}(?:\s|$)")
    if not notes:
        return None
    # Keep comfortably under the client's 2000-character cap.
    return notes[:NOTES_MAX]


def read_changelog_unreleased() -> str | None:
    """Read the ``## 未发布（Nightly）`` section (None when absent or empty)."""
    notes = _read_changelog_section(rf"^##\s+{re.escape(UNRELEASED_HEADING)}(?:\s|$)")
    if not notes:
        return None
    return notes[:NOTES_MAX]


def _git_log_update_notes(base_version: str) -> str | None:
    """Fallback: commit subjects since the previous stable tag (v*, < base_version)."""
    try:
        import subprocess

        tags = subprocess.check_output(
            ["git", "-C", str(ROOT), "tag", "--list", "v*", "--sort=-v:refname"],
            stderr=subprocess.DEVNULL, text=True,
        ).split()
    except Exception:
        return None

    def parse(v: str) -> tuple[int, ...] | None:
        parts = v.lstrip("v").split(".")
        if len(parts) != 3 or not all(x.isdigit() for x in parts):
            return None
        return tuple(int(x) for x in parts)

    base = parse(base_version)
    if base is None:
        return None
    prev = None
    for tag in tags:
        v = parse(tag)
        if v is not None and v < base:
            prev = tag
            break
    if not prev:
        return None
    try:
        subjects = subprocess.check_output(
            ["git", "-C", str(ROOT), "log", "--no-merges", "--pretty=format:%s", f"{prev}..HEAD"],
            stderr=subprocess.DEVNULL, text=True,
        ).splitlines()
    except Exception:
        return None
    bullets = [f"- {s.strip()}" for s in subjects if s.strip()]
    if not bullets:
        return None
    return "\n".join(bullets)[:NOTES_MAX]


def read_nightly_update_notes(base_version: str) -> tuple[str, str] | None:
    """Nightly 「本次更新内容」 with a deterministic 3-level fallback.

    1. CHANGELOG「未发布（Nightly）」section (non-empty);
    2. CHANGELOG stable section for the current base version (``## v<base>``,
       i.e. right after cutting a release while the unreleased section is empty);
    3. git log subjects since the previous stable tag (v* < base), last resort.
    Returns (source, notes) or None.
    """
    notes = read_changelog_unreleased()
    if notes:
        return ("changelog-unreleased", notes)
    notes = read_changelog_notes(base_version)
    if notes:
        return ("changelog-stable", notes)
    notes = _git_log_update_notes(base_version)
    if notes:
        return ("git-log", notes)
    return None


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def collect_plugin_files(include_dev: bool = False) -> list[tuple[str, Path]]:
    entries: list[tuple[str, Path]] = []
    for p in sorted(PLUGIN_DIR.iterdir(), key=lambda x: x.name):
        if p.is_file() and p.suffix == ".lua" and not p.name.startswith("."):
            if not include_dev and p.name in DEV_ONLY_FILES:
                continue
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
    m = re.search(r'^local PLUGIN_VERSION = "([^"]+)"', main_lua, re.MULTILINE)
    if not m:
        raise SystemExit("main.lua 中未找到合法的 PLUGIN_VERSION")
    version = m.group(1)
    if not VERSION_RE.match(version):
        raise SystemExit(
            f"main.lua 中 PLUGIN_VERSION 不合法：{version}（仅支持 x.y.z 或 x.y.z-nightly.YYYYMMDD）"
        )
    return version


def parse_version(version: str) -> tuple[str, bool]:
    """Return (base three-part version, is_nightly).

    Nightly builds carry the suffix in PLUGIN_VERSION / manifest version_name;
    the manifest `version` field must stay plain x.y.z for all clients.
    """
    m = VERSION_RE.match(version)
    if not m:
        raise SystemExit(f"非法版本：{version}")
    return m.group(1), m.group(2) is not None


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
    # Nightly：version 仍为三段基版本，展示/目录用 version_name（<base>-nightly.<YYYYMMDD>）。
    base_version, is_nightly = parse_version(version)
    version_name = version if is_nightly else base_version
    files_base = f"files/{version_name}"
    files_dir = out_dir / files_base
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
        "version": base_version,
        "version_code": version_code,
    }
    if is_nightly:
        # 稳定模式输出字段与既有清单完全一致；仅 Nightly 追加展示名与通道标识。
        manifest["version_name"] = version_name
        manifest["channel"] = "nightly"
    manifest.update({
        "min_koreader": "v2020.01",
        "published_at": datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds"),
        "notes": notes,
        "files_base": files_base,
        "total_size": total_size,
        "files": files_meta,
        "zip": ZIP_NAME,
        "zip_size": len(zip_bytes),
        "zip_sha256": sha256_bytes(zip_bytes),
    })
    (out_dir / "latest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser(description="Build a Kavita Books KOReader plugin release")
    ap.add_argument("--out-dir", default=str(DEFAULT_OUT_DIR))
    ap.add_argument("--notes", default=None, help="Release notes (defaults to the matching CHANGELOG section)")
    ap.add_argument("--include-dev", action="store_true", help="Include dev-only files (kbdevauto.lua) for local debugging packages")
    ap.add_argument("--print-nightly-updates", metavar="BASE_VERSION", default=None,
                    help="Print the nightly update-notes body for BASE_VERSION (x.y.z) and exit (no files written)")
    args = ap.parse_args()

    if args.print_nightly_updates is not None:
        res = read_nightly_update_notes(args.print_nightly_updates)
        if not res:
            return 0
        print(res[1])
        return 0

    entries = collect_plugin_files(include_dev=args.include_dev)
    assert_allowed_paths(entries)
    version = read_version()
    base_version, is_nightly = parse_version(version)
    version_code = read_version_code()
    if args.notes is not None:
        notes = args.notes
    elif is_nightly:
        notes = DEFAULT_NIGHTLY_NOTES
    else:
        notes = read_changelog_notes(base_version) or DEFAULT_NOTES
    out_dir = Path(args.out_dir)
    manifest = build_release(out_dir, version, version_code, notes, entries)
    print(
        f"version={base_version} version_code={version_code} files={len(entries)} total={manifest['total_size']}B "
        f"zip_sha256={manifest['zip_sha256']}" + (f" version_name={version}" if is_nightly else "")
    )
    print(f"manifest={out_dir / 'latest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())