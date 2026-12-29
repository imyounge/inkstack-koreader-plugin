#!/usr/bin/env python3
"""Unit tests for release_koreader.py version-code and user-facing notes rules."""
import sys
import tempfile
import unittest
import zipfile
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import release_koreader as rk  # noqa: E402


class ReleaseNotesTests(unittest.TestCase):
    def test_notes_keep_newlines_and_filter_internal_bullets(self):
        section = (
            "- 修复书架进度条位置\n"
            "  并保留原样式\n"
            "- 版本：插件显示为 0.1.7，PLUGIN_VERSION_CODE 由 10 递增为 11\n"
            "- i18n：中英文 README 与 release notes 同步更新\n"
            "- 减少列表内存占用\n"
        )
        notes = rk._extract_bullet_notes(section)
        self.assertIn("\n- ", notes)
        self.assertIn("修复书架进度条位置", notes)
        self.assertIn("减少列表内存占用", notes)
        self.assertNotIn("PLUGIN_VERSION_CODE", notes)
        self.assertNotIn("i18n", notes)

    def test_notes_strip_bold_and_truncate_on_bullet_boundary(self):
        section = "\n".join(f"- 第{i}项：**修复** 问题{i}" + ("内容" * 120) for i in range(1, 40))
        notes = rk._extract_bullet_notes(section, max_chars=1200)
        self.assertLessEqual(len(notes), 1200)
        self.assertNotIn("**", notes)
        self.assertTrue(notes.endswith("…"))
        # 不以半截句子硬切：除末行省略号外，每行均以 "- " 开头
        for line in notes.rstrip("…\n").splitlines():
            self.assertTrue(line.startswith("- "), line[:30])

    def test_compute_monotonic_code_for_stable(self):
        # 固定时间：2026-12-25T00:00:00Z，分钟码远大于当前 Nightly 的 514843
        epoch = datetime(2026, 12, 25, tzinfo=timezone.utc).timestamp()
        minute = int(epoch // 60) - 1767225600 // 60
        code = rk.compute_monotonic_version_code(9, [9, 514843], now_epoch=epoch)
        self.assertGreater(code, 514843)
        self.assertEqual(code, max(minute, 9, 514843) + 1)
        # 本地常量已更大时也必须继续递增
        code2 = rk.compute_monotonic_version_code(code + 500, [code], now_epoch=epoch)
        self.assertGreater(code2, code + 500)

    def test_build_release_patches_main_lua_consistently_in_zip_and_loose(self):
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            entries = []
            for src_rel, fake_rel in [("main.lua", "main.lua"), ("kbupdate.lua", "kbupdate.lua")]:
                p = tmp / fake_rel
                if fake_rel == "main.lua":
                    p.write_text('local PLUGIN_VERSION = "0.1.6"\nlocal PLUGIN_VERSION_CODE = 9\n', encoding="utf-8")
                else:
                    p.write_text("-- updater\n", encoding="utf-8")
                entries.append((src_rel, p))
            patched_main = 'local PLUGIN_VERSION = "0.1.6"\nlocal PLUGIN_VERSION_CODE = 515123\n'
            out = tmp / "out"
            m = rk.build_release(out, "0.1.6", 515123, "- 测试说明\n- 第二条", entries, main_lua_text=patched_main)
            self.assertEqual(m["version_code"], 515123)
            self.assertNotIn("Kavita Books", m["name"])
            loose = (out / m["files_base"] / "main.lua").read_text(encoding="utf-8")
            self.assertIn("PLUGIN_VERSION_CODE = 515123", loose)
            with zipfile.ZipFile(out / m["zip"]) as zf:
                in_zip = zf.read("kavitabooks.koplugin/main.lua").decode("utf-8")
            self.assertIn("PLUGIN_VERSION_CODE = 515123", in_zip)
            # 源文件未被意外改写
            self.assertIn("PLUGIN_VERSION_CODE = 9", (tmp / "main.lua").read_text(encoding="utf-8"))

    def test_build_release_uses_versioned_files_base_for_nightly_only(self):
        with tempfile.TemporaryDirectory() as td:
            tmp = Path(td)
            main_lua = tmp / "main.lua"
            main_lua.write_text('local PLUGIN_VERSION = "0.1.6"\nlocal PLUGIN_VERSION_CODE = 9\n', encoding="utf-8")
            entries = [("main.lua", main_lua)]
            stable = rk.build_release(tmp / "stable", "0.1.6", 9, "- 稳定说明", entries)
            nightly = rk.build_release(tmp / "nightly", "0.1.6-nightly.20261230", 522410, "- 测试说明", entries)
            self.assertEqual(stable["files_base"], "files/0.1.6")
            self.assertEqual(nightly["files_base"], "files/0.1.6-nightly.20261230-522410")
            self.assertTrue((tmp / "nightly" / nightly["files_base"] / "main.lua").is_file())


class CliBuildTests(unittest.TestCase):
    def test_cli_build_with_explicit_version_code_passes(self):
        import json
        import subprocess
        with tempfile.TemporaryDirectory() as td:
            out = Path(td) / "dist"
            script = Path(rk.__file__)
            subprocess.run(
                [sys.executable, str(script), "--out-dir", str(out), "--version-code", "515456", "--no-write-main"],
                check=True, capture_output=True, text=True,
            )
            m = json.loads((out / "latest.json").read_text(encoding="utf-8"))
            self.assertEqual(m["version_code"], 515456)
            self.assertTrue(m["notes"])
            print_line = subprocess.run(
                [sys.executable, str(script), "--print-stable-notes", m["version"]],
                check=True, capture_output=True, text=True,
            ).stdout.strip()
            self.assertTrue(print_line.startswith("- "))


if __name__ == "__main__":
    unittest.main(verbosity=2)
