#!/usr/bin/env python3
"""Verify that the committed ``docs/koreader`` artifacts are safe to publish.

The Release workflow no longer rebuilds its own zip: the Release assets are the
artifacts already committed under ``docs/koreader`` (the same bytes Pages
serves).  This script is the gate in front of ``gh release create``.

Checks (any violation -> exit 1, nothing is uploaded):

  1. manifest ``version`` == tag (leading ``v`` stripped);
  2. zip SHA-256 == manifest ``zip_sha256`` (and ``zip_size`` when present);
  3. every ``files[].path`` is accepted by the **client** whitelist, which is
     extracted from ``kavitabooks.koplugin/kbupdate.lua``
     (``valid_plugin_file_path``) so the release side cannot drift from the
     client side;
  4. extra: every ``files[]`` entry exists inside the zip with the same size and
     SHA-256, and the zip carries no unlisted plugin file;
  5. every ``files[]`` entry also exists as a **loose file** under
     ``files_base`` (``<manifest dir>/<files_base>/<path>``, served by Pages as
     ``koreader/files/<version>/<path>``) with the same size and SHA-256 — this
     is what the in-app updater actually downloads, so a zip-only check would
     not catch a tampered / stale loose file.

Usage::

    python3 kavitabooks.koplugin/scripts/verify_release_assets.py \
        --manifest docs/koreader/latest.json \
        --zip docs/koreader/kavitabooks-koreader-plugin.zip \
        --tag "$GITHUB_REF_NAME" \
        --client kavitabooks.koplugin/kbupdate.lua

    # negative-case self test (no file is written into the repo):
    python3 kavitabooks.koplugin/scripts/verify_release_assets.py \
        --manifest docs/koreader/latest.json \
        --zip docs/koreader/kavitabooks-koreader-plugin.zip \
        --tag v0.1.0 --client kavitabooks.koplugin/kbupdate.lua --self-test

``--self-test`` 只是一个开关，**必须与 ``--manifest`` / ``--zip`` / ``--tag`` /
``--client`` 一起使用**；单独调用（例如只写 ``--self-test``）会因缺少必填参数被
argparse 拒绝并以 **exit 2** 退出，不会执行任何自测。
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

PLUGIN_DIR_NAME = "kavitabooks.koplugin"

# Lua character classes -> Python regex character class bodies.
LUA_CLASSES = {
    "a": "A-Za-z",
    "d": "0-9",
    "l": "a-z",
    "u": "A-Z",
    "w": "A-Za-z0-9",  # Lua %w is alphanumeric (no underscore)
    "s": r" \t\n\r\f\v",
    "p": r"!-/:-@\[-`{-~",
    "c": r"\x00-\x1f",
    "x": "0-9A-Fa-f",
}


UNSUPPORTED = set("bf123456789")  # %b / %f / %1..%9 are not supported


def _set_item(ch: str) -> str:
    """Escape one literal character for use inside a regex character class."""
    return "\\" + ch if ch in "\\^]-[" else ch


def lua_pattern_to_regex(pattern: str) -> str:
    """Translate a Lua ``string.match`` pattern into an equivalent Python regex.

    Supports what ``valid_plugin_file_path`` actually uses: anchors, ``%x``
    escapes, ``[...]`` sets (including negated ones and ``%`` classes inside
    them), the ``+ * ?`` quantifiers and the ``.`` wildcard.  Anything else
    (``%b``, ``%f``, back-references) raises instead of silently mismatching.
    """
    out: list[str] = []
    i = 0
    n = len(pattern)
    while i < n:
        ch = pattern[i]

        if ch == "%" and i + 1 < n:
            nxt = pattern[i + 1]
            if nxt in UNSUPPORTED:
                raise ValueError(f"不支持的 Lua 模式转义：%{nxt}（{pattern}）")
            if nxt in LUA_CLASSES:
                out.append("[" + LUA_CLASSES[nxt] + "]")
            else:
                out.append(re.escape(nxt))
            i += 2
            continue

        if ch == "[":
            j = i + 1
            neg = j < n and pattern[j] == "^"
            if neg:
                j += 1
            body: list[str] = []
            if j < n and pattern[j] == "]":  # leading ']' is a literal in Lua
                body.append("\\]")
                j += 1
            while j < n and pattern[j] != "]":
                c = pattern[j]
                if c == "%" and j + 1 < n:
                    nxt = pattern[j + 1]
                    if nxt in UNSUPPORTED:
                        raise ValueError(f"不支持的 Lua 模式转义：%{nxt}（{pattern}）")
                    body.append(
                        LUA_CLASSES[nxt] if nxt in LUA_CLASSES else _set_item(nxt)
                    )
                    j += 2
                    continue
                # keep a-b ranges, escape everything else
                if (
                    j + 2 < n
                    and pattern[j + 1] == "-"
                    and pattern[j + 2] != "]"
                ):
                    body.append(_set_item(c) + "-" + _set_item(pattern[j + 2]))
                    j += 3
                    continue
                body.append(_set_item(c))
                j += 1
            if j >= n:
                raise ValueError(f"Lua 模式中的字符集未闭合：{pattern}")
            out.append("[" + ("^" if neg else "") + "".join(body) + "]")
            i = j + 1
            continue

        if ch in "^$+*?":
            out.append(ch)
            i += 1
            continue

        if ch == ".":
            out.append(".")  # Lua '.' matches any character, including newline
            i += 1
            continue

        out.append(re.escape(ch))
        i += 1

    return "".join(out)


def extract_client_whitelist(client_path: Path) -> tuple[list[str], int | None]:
    """Return (regexes, max_path_length) taken from ``valid_plugin_file_path``."""
    text = client_path.read_text(encoding="utf-8")
    start = text.find("local function valid_plugin_file_path")
    if start < 0:
        raise SystemExit(f"未在 {client_path} 中找到 valid_plugin_file_path")
    end = text.find("\nend", start)
    if end < 0:
        raise SystemExit(f"{client_path} 的 valid_plugin_file_path 未闭合")
    block = text[start:end]

    patterns = re.findall(r'p:match\("([^"]+)"\)', block)
    if not patterns:
        raise SystemExit(f"{client_path} 的 valid_plugin_file_path 未解析出任何 p:match 模式")

    max_len = None
    m = re.search(r"#p\s*>\s*(\d+)", block)
    if m:
        max_len = int(m.group(1))

    return [lua_pattern_to_regex(p) for p in patterns], max_len


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def check(
    manifest: dict,
    zip_bytes: bytes,
    tag: str,
    whitelist: list[str],
    max_len: int | None,
    loose_root: Path | None = None,
) -> list[str]:
    """Return a list of human readable violations (empty list == OK).

    ``loose_root`` is the directory ``files_base`` points at (the loose files
    Pages serves and the in-app updater downloads).  ``None`` is treated as a
    violation: the loose files must be verified, not skipped.
    """
    errors: list[str] = []

    # 1. version vs tag
    expected_version = tag.lstrip("v")
    manifest_version = manifest.get("version")
    if manifest_version != expected_version:
        errors.append(
            f"清单 version 与 tag 不一致：manifest={manifest_version!r} tag={tag!r}"
        )

    # 2. zip hash / size vs manifest
    declared_sha = str(manifest.get("zip_sha256", "")).lower()
    actual_sha = sha256_bytes(zip_bytes)
    if not declared_sha:
        errors.append("清单缺少 zip_sha256")
    elif actual_sha != declared_sha:
        errors.append(
            f"zip SHA-256 与清单 zip_sha256 不一致：actual={actual_sha} manifest={declared_sha}"
        )
    declared_size = manifest.get("zip_size")
    if isinstance(declared_size, int) and declared_size != len(zip_bytes):
        errors.append(
            f"zip 大小与清单 zip_size 不一致：actual={len(zip_bytes)} manifest={declared_size}"
        )

    # 3. files[].path vs client whitelist
    files = manifest.get("files")
    if not isinstance(files, list) or not files:
        errors.append("清单 files[] 缺失或为空")
        return errors

    compiled = [re.compile(rx, re.DOTALL) for rx in whitelist]
    seen: set[str] = set()
    for entry in files:
        if not isinstance(entry, dict):
            errors.append(f"files[] 条目不是对象：{entry!r}")
            continue
        path = entry.get("path")
        if not isinstance(path, str) or path == "":
            errors.append(f"files[].path 非法：{path!r}")
            continue
        if max_len is not None and len(path) > max_len:
            errors.append(f"files[].path 超过客户端长度上限 {max_len}：{path}")
        if path in seen:
            errors.append(f"files[].path 重复：{path}")
        seen.add(path)
        if not any(rx.match(path) for rx in compiled):
            errors.append(
                "files[].path 不符合客户端白名单（客户端会整份拒绝清单）："
                f"{path}（白名单={whitelist}）"
            )

    # 4. zip content vs manifest (per-file size + sha256, no unlisted plugin file)
    try:
        with zipfile.ZipFile(__import__("io").BytesIO(zip_bytes)) as zf:
            names = [n for n in zf.namelist() if not n.endswith("/")]
            by_rel: dict[str, str] = {}
            prefix = PLUGIN_DIR_NAME + "/"
            for name in names:
                if not name.startswith(prefix):
                    errors.append(f"zip 含插件目录外条目：{name}")
                    continue
                by_rel[name[len(prefix):]] = name

            for entry in files:
                if not isinstance(entry, dict) or not isinstance(entry.get("path"), str):
                    continue
                rel = entry["path"]
                if rel not in by_rel:
                    errors.append(f"zip 缺少清单声明的文件：{rel}")
                    continue
                data = zf.read(by_rel[rel])
                want_sha = str(entry.get("sha256", "")).lower()
                if want_sha and sha256_bytes(data) != want_sha:
                    errors.append(f"zip 内文件 SHA-256 与清单不一致：{rel}")
                want_size = entry.get("size")
                if isinstance(want_size, int) and want_size != len(data):
                    errors.append(f"zip 内文件大小与清单不一致：{rel}")

            extra = sorted(set(by_rel) - seen)
            if extra:
                errors.append(f"zip 含清单未声明的文件：{extra}")
    except zipfile.BadZipFile:
        errors.append("zip 无法解析（BadZipFile）")

    # 5. files_base 指向的散文件（Pages: koreader/files/<version>/<path>）。
    #    客户端应用内更新实际下载的是这些散文件，只校验 zip 会漏掉被篡改 / 过期的一份。
    files_base = manifest.get("files_base")
    if not isinstance(files_base, str) or not files_base:
        errors.append("清单缺少 files_base（客户端按它拼接散文件 URL）")
    elif loose_root is None:
        errors.append("未提供 files_base 散文件目录，无法校验客户端实际下载的散文件")
    else:
        root = Path(loose_root)
        if not root.is_dir():
            errors.append(f"files_base 指向的散文件目录不存在：{root}")
        else:
            root_real = os.path.realpath(root)
            for entry in files:
                if not isinstance(entry, dict) or not isinstance(entry.get("path"), str):
                    continue
                rel = entry["path"]
                p = root / rel
                # 白名单已挡住 .. / 绝对路径；这里再确认解析后仍落在 root 内
                if os.path.realpath(p) != root_real and not os.path.realpath(p).startswith(
                    root_real + os.sep
                ):
                    errors.append(f"散文件路径越出 files_base 目录：{rel}")
                    continue
                if not p.is_file():
                    errors.append(f"散文件缺失（files_base 目录内找不到）：{rel}")
                    continue
                data = p.read_bytes()
                want_sha = str(entry.get("sha256", "")).lower()
                if want_sha and sha256_bytes(data) != want_sha:
                    errors.append(f"散文件 SHA-256 与清单不一致：{rel}")
                want_size = entry.get("size")
                if isinstance(want_size, int) and want_size != len(data):
                    errors.append(f"散文件大小与清单不一致：{rel}")

    return errors


def run_self_test(
    manifest: dict,
    zip_bytes: bytes,
    tag: str,
    whitelist: list[str],
    max_len: int | None,
    loose_root: Path | None,
) -> int:
    """Assert that each guard actually fails on a tampered input."""
    cases: list[tuple[str, dict, bytes, str, Path | None]] = []

    files_base = str(manifest.get("files_base", ""))
    if loose_root is None or not loose_root.is_dir():
        print(f"self-test FAIL · files_base 散文件目录不可用：{loose_root}")
        return 1
    if not manifest.get("files"):
        print("self-test FAIL · 清单 files[] 为空，无法构造散文件负例")
        return 1

    with tempfile.TemporaryDirectory(prefix="kb-verify-") as td:
        td_path = Path(td)
        good = td_path / "good"
        shutil.copytree(loose_root, good)

        victim_rel = str(manifest["files"][0]["path"])

        tampered_sha = td_path / "tampered-sha"
        shutil.copytree(loose_root, tampered_sha)
        victim = tampered_sha / victim_rel
        raw = victim.read_bytes()
        if not raw:
            print(f"self-test FAIL · 散文件为空，无法构造同尺寸篡改负例：{victim_rel}")
            return 1
        # 同尺寸、只翻转一个字节：只有逐条 SHA-256 校验能拦住
        victim.write_bytes(raw[:-1] + bytes([raw[-1] ^ 0xFF]))

        tampered_size = td_path / "tampered-size"
        shutil.copytree(loose_root, tampered_size)
        (tampered_size / victim_rel).write_bytes(raw + b"x")

        missing = td_path / "missing"
        shutil.copytree(loose_root, missing)
        (missing / victim_rel).unlink()

        no_base = json.loads(json.dumps(manifest))
        no_base.pop("files_base", None)

        bad_version = json.loads(json.dumps(manifest))
        bad_version["version"] = "9.9.9"
        cases.append(("version 与 tag 不一致", bad_version, zip_bytes, tag, good))

        bad_sha = json.loads(json.dumps(manifest))
        bad_sha["zip_sha256"] = "0" * 64
        cases.append(("zip_sha256 不一致", bad_sha, zip_bytes, tag, good))

        bad_path = json.loads(json.dumps(manifest))
        bad_path["files"] = list(bad_path["files"]) + [
            {"path": "../evil.lua", "size": 1, "sha256": "0" * 64}
        ]
        cases.append(("非法 files[].path", bad_path, zip_bytes, tag, good))

        cases.append(("zip 字节被篡改", manifest, zip_bytes + b"x", tag, good))

        cases.append(("散文件内容被篡改（同尺寸）", manifest, zip_bytes, tag, tampered_sha))
        cases.append(("散文件大小被篡改", manifest, zip_bytes, tag, tampered_size))
        cases.append(("散文件缺失", manifest, zip_bytes, tag, missing))
        cases.append(
            ("files_base 目录不存在", manifest, zip_bytes, tag, td_path / "nope")
        )
        cases.append(("清单缺少 files_base", no_base, zip_bytes, tag, good))
        cases.append(("未提供散文件目录", manifest, zip_bytes, tag, None))

        failures = 0

        # 正向对照：未篡改的散文件目录必须零错误通过
        baseline = check(manifest, zip_bytes, tag, whitelist, max_len, good)
        if baseline:
            print(f"self-test FAIL · 未篡改产物应通过但被拦：{baseline[0]}")
            failures += 1
        else:
            print(
                f"self-test OK  · 正向对照：files_base={files_base} "
                f"散文件 {len(manifest['files'])} 条全部一致"
            )

        # 白名单语义：防止 Lua 模式 -> 正则 的翻译出错（当前客户端白名单 =
        # 根 *.lua + icons/*.svg；若客户端有意放宽白名单，请同步调整这里）
        must_accept = ["main.lua", "kbupdate.lua", "kblocale.lua", "icons/cloud.svg"]
        must_reject = ["locale/en_US.lua", "../evil.lua", "icons/cloud.png", "sub/dir.lua"]
        rxs = [re.compile(rx, re.DOTALL) for rx in whitelist]
        sem_failures = 0
        for p in must_accept:
            if not any(rx.match(p) for rx in rxs):
                print(f"self-test FAIL · 白名单应接受但被拒：{p}")
                sem_failures += 1
        for p in must_reject:
            if any(rx.match(p) for rx in rxs):
                print(f"self-test FAIL · 白名单应拒绝但被接受：{p}")
                sem_failures += 1
        if not sem_failures:
            print(
                f"self-test OK  · 白名单语义（应接受 {len(must_accept)} / 应拒绝 {len(must_reject)}）"
            )
        failures += sem_failures

        for label, m, z, t, root in cases:
            errs = check(m, z, t, whitelist, max_len, root)
            if errs:
                print(f"self-test OK  · {label} → 被拦截：{errs[0]}")
            else:
                print(f"self-test FAIL · {label} → 未被拦截")
                failures += 1

    if failures:
        print(f"self-test 失败 {failures} 项")
        return 1
    print(f"self-test 全部通过（{len(cases)} 个负例均被拦截）")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--manifest", required=True, type=Path)
    ap.add_argument("--zip", required=True, type=Path)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--client", required=True, type=Path)
    ap.add_argument(
        "--self-test",
        action="store_true",
        help=(
            "负例自测开关；必须与 --manifest/--zip/--tag/--client 一起用，"
            "单独调用会因缺必填参数被 argparse 拒绝（exit 2）"
        ),
    )
    ap.add_argument(
        "--loose-root",
        type=Path,
        default=None,
        help="files_base 指向的散文件目录；默认 = <manifest 所在目录>/<files_base>",
    )
    args = ap.parse_args()

    if not args.manifest.is_file():
        print(f"清单不存在：{args.manifest}", file=sys.stderr)
        return 2
    if not args.zip.is_file():
        print(f"zip 不存在：{args.zip}", file=sys.stderr)
        return 2
    if not args.client.is_file():
        print(f"客户端源码不存在：{args.client}", file=sys.stderr)
        return 2

    manifest = json.loads(args.manifest.read_text(encoding="utf-8"))
    zip_bytes = args.zip.read_bytes()
    whitelist, max_len = extract_client_whitelist(args.client)

    files_base = manifest.get("files_base")
    if args.loose_root is not None:
        loose_root: Path | None = args.loose_root
    elif isinstance(files_base, str) and files_base:
        loose_root = args.manifest.parent / files_base
    else:
        loose_root = None

    print(f"tag={args.tag} manifest.version={manifest.get('version')!r}")
    print(f"客户端白名单（取自 {args.client}）：{whitelist} 长度上限={max_len}")
    print(f"散文件目录（files_base={files_base!r}）：{loose_root}")

    if args.self_test:
        return run_self_test(
            manifest, zip_bytes, args.tag, whitelist, max_len, loose_root
        )

    errors = check(manifest, zip_bytes, args.tag, whitelist, max_len, loose_root)
    if errors:
        print(f"校验失败（{len(errors)} 项）：", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        return 1

    print(
        f"校验通过：version={manifest.get('version')} "
        f"files={len(manifest.get('files', []))} "
        f"散文件目录={loose_root} "
        f"zip={len(zip_bytes)} B sha256={sha256_bytes(zip_bytes)}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
