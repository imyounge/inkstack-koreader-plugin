<p align="center">
  <img src="docs/icon.png" width="100" height="100" alt="InkStack icon">
</p>
<h1 align="center">InkStack — KOReader Plugin</h1>
<p align="center"><a href="README.md">简体中文</a> | <strong>English</strong></p>
<p align="center">Turn <strong>Kavita, standard OPDS libraries and WebDAV folders</strong> into one unified bookshelf inside KOReader, and share the cloud-sync folder and reading-progress conventions with InkStack for Android. Pure client-side plugin — no server modifications or extra plugins required on the server.</p>
<p align="center">
  <a href="https://github.com/imyounge/inkstack-koreader-plugin/releases/latest"><img src="https://img.shields.io/github/v/release/imyounge/inkstack-koreader-plugin?label=Stable" alt="Stable"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0--or--later-blue.svg" alt="License: AGPL-3.0-or-later"></a>
</p>

- **Download site (Pages)**: [inkstack-koreader-releases](https://imyounge.github.io/inkstack-koreader-releases/) (Stable & Nightly zips and update manifests)
- **Source & version history**: [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) / [CHANGELOG](CHANGELOG.md)
- **Minimum version**: nominally KOReader `v2020.01`; a recent KOReader build is recommended for best icon/layout rendering

## Overview

InkStack is the bookshelf front-end plugin for KOReader: it turns Kavita, generic OPDS 1.x and WebDAV folders into one cover-based shelf, so you can browse, download, read and resume right inside KOReader. It also shares the cloud import folder and reading-progress conventions with InkStack for Android.

- **One shelf**: All three source types render as a cover grid or list with reading progress and download status; book source and progress source are configured independently.
- **Built for e-ink**: Opens straight to the shelf, works offline, memory-saving and smooth performance modes, bilingual UI (Simplified Chinese / English).
- **Resume across devices**: A built-in `kavita-books-sync/` cloud folder lets you download and continue books uploaded from the mobile app.

## Screenshots

| Home · Grid | Home · List | Series page | Settings |
| --- | --- | --- | --- |
| ![Home · Grid](docs/screenshots/home-grid.png) | ![Home · List](docs/screenshots/home-list.png) | ![Series page](docs/screenshots/series.png) | ![Settings](docs/screenshots/settings.png) |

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

## Installation

### Option A: Manual (recommended)

1. Download the Stable zip: [kavitabooks-koreader-plugin.zip](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip) (or grab it from [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases)).
2. Extract `kavitabooks.koplugin` and copy the whole folder into KOReader's `plugins/` directory (overwriting any older copy). Common paths: macOS `~/Library/Application Support/koreader/plugins/`, Android `/sdcard/koreader/plugins/`; on other devices use `plugins/` inside KOReader's data directory.
3. Restart KOReader and tap the **bookshelf icon** in the file manager top bar (three staggered books with a small vermilion seal, between Search and Main menu; older KOReader shows a bookshelf entry in the Search tab labelled with the current shelf name). On first launch without a configured source, the connection settings page opens; add a source to reach the shelf. Afterwards InkStack opens directly at startup by default.

> Overwriting the plugin folder only replaces program files. It does not delete `settings/kavitabooks.lua`, reading progress, or downloaded books. Back up the old folder if you prefer.

### Option B: Let an AI assistant install it (Skill)

Paste this prompt into an AI assistant with file/terminal access to your device:

```text
Please read and strictly follow this installation guide to install the KOReader plugin:
https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md
Inspect the environment read-only first and show me the target directory and plan before changing anything. Do not modify my existing KOReader settings.
```

Skill file: [skills/install-kavita-books-koreader/SKILL.md](skills/install-kavita-books-koreader/SKILL.md) (folder name is a legacy identifier). The skill downloads only from the official update manifest, verifies SHA-256 for every file, backs up the old plugin folder and verifies the result without touching your settings, books or other plugins.

## Usage & Settings

Open the bookshelf icon in KOReader's file manager top bar, or the shelf's `≡` menu → **Settings**. The plugin ships with no server address; the first launch walks you through adding one.

### Basic flow

1. **Configure a source**: the first launch opens the connection page; later use Settings → Edit connection… to change the book source and progress source.
2. **Browse the shelf**: cover grid / list toggle; filter by library, smart sorting, search and local filter in the top bar; tap a series to open its volumes.
3. **Tap to read**: tapping a volume downloads it and opens it in KOReader; closing the book returns you to the same shelf spot.
4. **Resume across devices**: with a WebDAV source, browse `kavita-books-sync/books/` to download EPUB / PDF / CBZ files uploaded by other clients; progress follows the selected progress source.

### Supported backends

| Backend | Book source | Progress | Status |
| --- | --- | --- | --- |
| **Kavita** | Kavita preset | Follow source (Kavita's built-in kosync) | Primary target |
| **Grimmory** | Generic OPDS: `http://<host>:3012/api/v1/opds` | Standard kosync: `http://<host>:3012/api/koreader` | End-to-end on v3.6.0 |
| **Any WebDAV** (NAS / SFTPGo / rclone / WsgiDAV…) | WebDAV | Follow source uses WebDAV progress file v1, or configure standard kosync | WsgiDAV / rclone tested |
| **Standalone kosync server** | — | Standard kosync (same protocol as KOReader's Progress sync) | Tested against Grimmory `/api/koreader` |
| **Other OPDS 1.2 servers** (calibre-web, Komga…) | Generic OPDS | Most have no built-in kosync; point to a standalone kosync server | Should work, not individually tested; OPDS 2.0 (JSON) not supported |

### 1. Book source (pick one)

| Source | Best for | What you fill in | What you get |
| --- | --- | --- | --- |
| **Kavita** (default) | A library hosted on Kavita | Server URL + **API Key** (called Auth Key / 认证密钥 in Kavita's UI) | Series, library, collection and author views; REST API adds progress fields and richer sorting / filtering; falls back to local OPDS sorting if Kavita API is disabled |
| **Generic OPDS** | Any OPDS 1.2 server | OPDS root URL (optional Basic username / password) | No Kavita dependency; reads navigation and categories automatically; OpenSearch search; **OPDS 2.0 (JSON Catalog) is not supported** |
| **WebDAV** | Books in a cloud drive / NAS folder | WebDAV root URL + username / password | Folders become series; hidden and system files filtered; natural order; works with the cloud sync folder and WebDAV progress |

Switching sources does not affect books already downloaded on the device.

### 2. Progress source (pick one)

| Progress source | Best for | Behaviour |
| --- | --- | --- |
| **Follow source** (default) | Minimal setup | Kavita source uses kosync via KOReader's built-in Progress sync; WebDAV source uses the built-in WebDAV progress file v1 (`kavita-books-sync/progress/<docHash>.json`); plain OPDS falls back to local only |
| **Standard kosync** | A standalone kosync server shared with other clients | Base URL, username, password (same protocol as KOReader's Progress sync plugin; keep that plugin enabled) |
| **Off (local only)** | Single-device reading | Progress stays on this device |

> Book and progress sources are independent slots: e.g. "WebDAV books + kosync progress" or "OPDS books + local-only progress" both work.

### 3. Other settings

- Download folder, shelf name (default "我的书架" / My Bookshelf)
- View mode (grid / list), sorting, library order
- Cover size (small / medium / large); reading performance: Memory-saving / Smooth profiles (auto default on first run, switchable manually; read-only device memory info shown below)
- UI language: Auto / 简体中文 / English (takes effect after restarting KOReader)
- Reading statistics and optional goals (leave blank or 0 to disable), home overview toggle
- Open InkStack at startup, return to shelf after closing a book, show search and filter in the toolbar
- Local storage: clear downloads, cover cache and leftover temp files
- Kavita REST API toggle and status (Kavita source only, under "Advanced settings")
- Check for updates and update channel

## Updates

### Channels

- **Stable (default)**: `koreader/latest.json` on the public Pages site.
- **Nightly**: `koreader-nightly/latest.json`, built automatically from `main`. May contain unfinished work.
- **Prompt-only updates**: Auto-check at most once per 24 hours when opening the shelf, or check manually in Settings. You always confirm downloads/installs.

**`version_code` rules**: Both channels compare integer `version_code`. Nightly already uses monotonic time-based codes, and **from the next stable release (`v0.1.7`) onward stable builds use the same monotonic time-based sequence** (higher than all published versions), so Nightly users can move back to Stable via normal update prompts once a new Stable is released. Currently published `v0.1.6` still carries the older small `version_code=9`.

Switching channels never downgrades or auto-installs silently. To install an older Stable zip immediately over a higher-coded Nightly, download and overwrite the plugin folder manually and restart KOReader; settings and books are kept.

> Older `1.x` clients and early `0.x` builds (`0.1.0`, `0.1.1`–`0.1.3`) lack `version_code` or point to retired update URLs, so they need a one-time manual overwrite with the latest Stable zip before auto-updates work; `v1.6.1` is the bridge release kept for that transition. See [CHANGELOG](CHANGELOG.md) for details.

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
