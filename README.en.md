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

## Overview

InkStack is the bookshelf front-end plugin for KOReader: it turns Kavita, generic OPDS 1.x and WebDAV folders into one cover-based shelf, so you can browse, download, read and resume right inside KOReader. It also shares the cloud import folder and reading-progress conventions with InkStack for Android.

- **One shelf**: All three source types render as a cover grid or list with reading progress and download status; book source and progress source are configured independently.
- **Built for e-ink**: Opens straight to the shelf, works offline, memory-saving and smooth performance modes, bilingual UI (Simplified Chinese / English).
- **Resume across devices**: A built-in `kavita-books-sync/` cloud folder lets you download and continue books uploaded from the mobile app.

## Screenshots

| Home · Grid | Home · List |
| :---: | :---: |
| ![Home · Grid](docs/screenshots/home-grid.png) | ![Home · List](docs/screenshots/home-list.png) |
| **Series page** | **Settings** |
| ![Series page](docs/screenshots/series.png) | ![Settings](docs/screenshots/settings.png) |

> Screenshots are from the current version; titles, authors, covers and statistics are synthetic demo data, not a real library.

## Features

### Sources & sync

- **Book sources**: Kavita (REST + OPDS with library / series / collection / author views), generic OPDS 1.x, WebDAV directory browsing. See "Choosing Book & Progress Sources" below for setup.
- **Progress sources** (independent of the book source): Follow book source / Standard kosync (via KOReader's built-in Progress sync) / Off (local only).
- **Cross-device sync & cloud import**: Built-in WebDAV sync folder `kavita-books-sync/`. With a WebDAV source you can browse `kavita-books-sync/books/` and download EPUB / PDF / CBZ files uploaded there by other clients such as InkStack for Android (read-only import; the source folder is never modified). The Apple (iOS / iPadOS / macOS) client is under internal development, not publicly released, and shares the same data contract.

### Shelf & reading

- **Formats**: Uses KOReader's native engines (EPUB, PDF, CBZ, CBR, DjVu, TXT, etc.); actual support depends on your KOReader build.
- **Shelf & series**: Cover grid / list toggle; reading-progress bar on each cover; series progress shown by read chapters / volumes; multi-select actions, cover size (small / medium / large) and smart sorting.
- **Startup & return flow**: Opens directly into the InkStack shelf on KOReader launch (on by default, can be disabled) and returns to the previous shelf position after closing a book; KOReader's file manager remains available.
- **SimpleUI coexistence**: Only coordinates and shows a compatibility prompt when SimpleUI is set as KOReader's startup home screen; no intervention otherwise.
- **Offline mode**: Never prompts to enable Wi-Fi; restores cached pages and falls back to downloaded books when a page needs network.
- **UI language & sorting**: Auto / 简体中文 / English in settings. Auto follows KOReader's interface language (Simplified Chinese for Chinese, English otherwise). Chinese titles sort by UTF-8 byte order (not Pinyin).
- **Reading stats**: Home overview (today's reading, reading streak, weekly check-ins, yearly books goal); only books opened through InkStack are counted, and data stays on this device.
- **Memory-friendly**: Performance mode "Memory-saving / Smooth" (e-ink devices default to Memory-saving, desktops and other non-e-ink devices to Smooth). Both keep cell virtualization, list caching and lazy cover loading; Memory-saving tightens the mount window and cover cache budget further.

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
