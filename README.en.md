<p align="center">
  <img src="docs/icon.png" width="88" alt="InkStack icon">
</p>

# InkStack — KOReader Plugin

[简体中文](README.md) | English

Turn **Kavita, standard OPDS libraries and WebDAV folders** into one unified bookshelf inside KOReader, and share the cloud-sync folder and reading-progress conventions with InkStack for Android. Pure client-side plugin — no server modifications or extra plugins required on the server.

[![GitHub Releases](https://img.shields.io/github/v/release/imyounge/inkstack-koreader-plugin?label=Stable)](https://github.com/imyounge/inkstack-koreader-plugin/releases/latest)
[![License: AGPL-3.0-or-later](https://img.shields.io/badge/License-AGPL--3.0--or--later-blue.svg)](LICENSE)

- **Download site (Pages)**: [inkstack-koreader-releases](https://imyounge.github.io/inkstack-koreader-releases/) (Stable & Nightly zips and update manifests)
- **Source & version history**: [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) / [CHANGELOG](CHANGELOG.md)
- **Minimum version**: nominally KOReader `v2020.01`; a recent KOReader build is recommended for best icon/layout rendering

## At a Glance

- **Book sources**: Kavita (REST + OPDS with library/series/collection/author views), generic OPDS 1.x, and WebDAV directory browsing.
- **Progress sources** (independent of book source): Follow book source / Standard kosync (via KOReader's built-in Progress sync plugin) / Off (local only).
- **Formats**: Uses KOReader's native engines (EPUB, PDF, CBZ, CBR, DjVu, TXT, etc.).
- **Cross-device sync**: Built-in WebDAV sync folder `kavita-books-sync/books/` shared with InkStack for Android. The Apple (iOS / iPadOS / macOS) client is still under internal development and not publicly released; its data contract matches.

## Installation

### Option A: Manual (recommended)

1. Download the Stable zip: [kavitabooks-koreader-plugin.zip](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip) (or grab it from [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases)).
2. Extract the `kavitabooks.koplugin` folder into KOReader's `plugins/` directory (overwriting any older copy). Common paths: macOS `~/Library/Application Support/koreader/plugins/`, Android `/sdcard/koreader/plugins/`; on other devices use the `plugins/` folder inside KOReader's data directory.
3. Restart KOReader. On first launch without a configured book source, the connection settings page opens. Add a source to reach the shelf; afterwards InkStack opens directly at startup by default (can be turned off in settings).

> Overwriting the plugin folder only replaces program files. It does not delete `settings/kavitabooks.lua`, reading progress, or downloaded books. Back up the old folder if you prefer.

### Option B: Let an AI assistant install it (Skill)

Paste this prompt into an AI assistant with file/terminal access to your device:

```text
Please read and strictly follow this installation guide to install the KOReader plugin:
https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md
Inspect the environment read-only first and show me the target directory and plan before changing anything. Do not modify my existing KOReader settings.
```

Skill file: [skills/install-kavita-books-koreader/SKILL.md](skills/install-kavita-books-koreader/SKILL.md) (folder name is a legacy identifier).

## Choosing Book & Progress Sources

Add a **book source** in InkStack settings and pick a **progress source** separately:

| Book source | What to enter | Notes |
| --- | --- | --- |
| Kavita | Server URL + **API Key** (called Auth Key / 认证密钥 in Kavita's UI) | Series, library, collection and author views; falls back to local OPDS sorting if Kavita REST is disabled |
| Generic OPDS | OPDS root URL + username/password (optional) | OPDS 1.x only; **OPDS 2.0 (JSON catalog) is not supported** |
| WebDAV | WebDAV root URL + username/password | Directory browsing and downloads; uses file names when server metadata is absent |

| Progress source | When to use |
| --- | --- |
| Follow book source (default) | KOReader built-in Progress sync (kosync) for Kavita; WebDAV progress file v1 (`kavita-books-sync/progress/<docHash>.json`, < 8 KB, no title) for WebDAV; local-only for plain OPDS |
| Standard kosync | Standard kosync server via KOReader's built-in Progress sync plugin (keep that plugin enabled) |
| Off (local only) | Progress stays on this device |

> Book and progress sources are independent slots: e.g. "WebDAV books + kosync progress" or "OPDS books + local-only progress" both work.

## Highlights

- **Startup & return flow**: Opens directly into the InkStack shelf on KOReader launch (optional) and returns to your previous shelf spot after closing a book.
- **SimpleUI coexistence**: Only intervenes when SimpleUI is configured as KOReader's startup home screen, showing a compatibility prompt.
- **Shelf & series UX**: Grid/list toggle with consistent multi-select, grid progress bars on covers, and series progress shown by volume/chapter count rather than single-book percentage alone.
- **Offline mode**: Never prompts to turn on Wi-Fi when offline; restores from cache and falls back to downloaded books when a page needs network.
- **UI language**: Choose Auto / 简体中文 / English in plugin settings. Auto follows KOReader's `language` setting (Simplified Chinese for Chinese locales, English fallback otherwise).
- **Cloud import**: For WebDAV sources, browse `kavita-books-sync/books/` and download EPUB/PDF/CBZ files uploaded by other clients (read-only import into InkStack).

<details>
<summary>Expand: data contracts and legacy identifiers</summary>

- **Cloud sync folder**: Fixed at `<WebDAV root>/kavita-books-sync/`. Books live in `books/<docHash>.<ext>` with sidecar metadata `books/<docHash>.json` (schema 1), and WebDAV progress in `progress/<docHash>.json`. Keep these paths unchanged.
- **Legacy identifiers kept for upgrades**: Plugin folder `kavitabooks.koplugin`, zip name `kavitabooks-koreader-plugin.zip`, manifest field `app: "KavitaBooks"`, and settings file `settings/kavitabooks.lua`. The manifest display name `name` becomes "墨栈 InkStack" from the next build onward.
- **Scope of cloud sync**: The WebDAV sync folder exchanges local files between clients; it is separate from Kavita's server-side media library. Removing a local file deletes only local files and its `.sdr` sidecar data.

</details>

## Compatibility & Known Limitations

- **Platforms**: Designed for KOReader on desktop (macOS / Windows / Linux), Android, and jailbroken Kindle. iOS and Kobo KOReader builds are not verified on every device; check scaling and fonts on your hardware.
- Generic OPDS behavior depends on server implementation.
- When Kavita REST is unavailable, sorting falls back to local OPDS sorting (slower on large libraries first load); Chinese A→Z sorting uses UTF-8 byte order, not Pinyin.
- Reading statistics only count books opened through InkStack and are stored locally.
- Self-update replaces listed files only and does not delete leftover legacy files; a full zip overwrite resolves most stale-file issues.

## Updates & Legacy Migration

### Channels

- **Stable (default)**: `koreader/latest.json` on the public Pages site.
- **Nightly**: `koreader-nightly/latest.json`, built automatically from `main`. May contain unfinished work.
- **Prompt-only updates**: Auto-check at most once per 24 hours when opening the shelf, or check manually in Settings. You always confirm downloads/installs.

**`version_code` rules**: Both channels compare integer `version_code`. Nightly already uses monotonic time-based codes, and **from the next stable release (`v0.1.7`) onward stable builds use the same monotonic time-based sequence** (higher than all published versions), so Nightly users can move back to Stable via normal update prompts once a new Stable is released. Currently published `v0.1.6` still carries the older small `version_code=9`.

Switching channels never downgrades or auto-installs silently. To install an older Stable zip immediately over a higher-coded Nightly, download and overwrite the plugin folder manually and restart KOReader; settings and books are kept.

### Version line reset (1.x → 0.x)

Early builds used `1.x`; after rebranding to InkStack the version line reset to `0.x`, and `0.1.x < 1.6.x` under plain three-part version comparison. `v1.6.1` is a dedicated **bridge release** that includes `version_code` and updates automatically into `0.1.x`.

Clients **without** the bridge fix still point to retired manifest URLs (now 404) or lack `version_code`, and must be manually upgraded once with the latest Stable zip:

- `v1.6.0` and earlier; or
- early `0.x` builds including `0.1.0` and `0.1.1`–`0.1.3`.

Overwriting the plugin folder preserves your configured sources and progress.

## Privacy & Security

- No telemetry or bundled server addresses. Requests only go to your configured servers and the fixed HTTPS update URL.
- API keys and passwords are stored **in plaintext** in `settings/kavitabooks.lua` — protect device access. They are sent only in request headers (or masked Kavita OPDS URL segments) and are not written to logs. Local logs may contain book names or download paths; redact before sharing.
- Credentialed requests do not follow cross-origin/cross-port redirects; responses have size caps. Self-update is HTTPS-only and verifies path, size and SHA-256 per file before atomic replacement with rollback.

## Development & Release

```bash
# Build into docs/koreader (Stable auto-generates a monotonic time version_code and updates main.lua)
python3 kavitabooks.koplugin/scripts/release_koreader.py

# Verify zip, loose files and client path whitelist
python3 kavitabooks.koplugin/scripts/verify_release_assets.py   --manifest docs/koreader/latest.json   --zip docs/koreader/kavitabooks-koreader-plugin.zip   --tag v<version>   --client kavitabooks.koplugin/kbupdate.lua

# Unit tests for the release script
python3 kavitabooks.koplugin/scripts/test_release_koreader.py
```

- **Stable release**: update the version section in `CHANGELOG.md`, run the build script and commit `main.lua` plus `docs/koreader/`, then push an annotated `v*` tag. GitHub Release body uses the tag annotation or falls back to the CHANGELOG section summary.
- **Nightly**: pushes to `main` run `Pages (stable + nightly)`, building Nightly artifacts and overlaying them onto the public distribution repo's `gh-pages` branch without publishing a Stable release.
- See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md) for details.

## License

Licensed under [AGPL-3.0-or-later](LICENSE). Third-party components retain their own licenses; this repository contains no Kavita or KOReader server source code.
