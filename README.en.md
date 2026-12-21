<p align="center">
  <img src="docs/icon.png" width="100" height="100" alt="墨栈 InkStack">
</p>
<h1 align="center">墨栈 InkStack — KOReader Plugin</h1>
<p align="center"><a href="README.md">中文</a> | <a href="README.en.md">English</a></p>
<p align="center"><strong>Turn your self-hosted library into a real bookshelf inside KOReader.</strong> Kavita, generic OPDS and WebDAV sources; cover grid / list browsing; tap to download and read; cross-device progress sync. Works in KOReader on desktop, Android, iOS and jailbroken Kindle.</p>

> Unofficial project, not affiliated with Kavita or KOReader. Personal open-source project; the code and documentation were written largely with AI assistance and maintenance may be irregular. Please review the code before use.

## Why this project

- **Built-in OPDS feels like a file browser**: KOReader's OPDS browser is text-only — no covers, no progress, no downloaded state, and a lot of drilling down to find a book.
- **Self-hosted libraries lack a good e-ink front end**: Kavita's web UI is great for managing a library, but not for browsing, downloading and reading on a Kindle.
- **Progress gets split across devices**: Kavita's kosync, KOReader's Progress sync and WebDAV each speak a different protocol, so you keep losing your place when switching devices.
- **No lock-in to a single backend**: besides Kavita, many people run generic OPDS 1.2 servers or plain WebDAV folders.

InkStack puts browse → download → read → continue into one KOReader plugin, and adds a shared cloud-sync folder so books imported on your phone can be picked up on the Kindle in one tap.

## Highlights

- **Bilingual UI**: follows the KOReader UI language by default (on Android it follows the system language) — Chinese for Chinese, English otherwise; you can also pick 简体中文 / English manually in Settings → Interface language (restart KOReader to apply).
- **Three book sources**: Kavita preset, generic OPDS, WebDAV — each becomes a cover bookshelf out of the box.
- **Three progress sources**: follow source, standard kosync, off (local only); WebDAV sources get the built-in WebDAV progress file protocol v1.
- **Tap to read**: tap a volume to download and open it; download progress, cancel, integrity checks and failure cleanup included; leaving a book returns to the shelf at the same page and scroll position.
- **Offline-first opening**: without a network, opening the plugin neither forces connectivity nor shows a blocking error; it lists books already downloaded on the device, with an offline notice and “Retry connection”. Once the network is back it returns to the online shelf automatically or on retry; online-only features (remote browsing, search, cloud import, progress sync, update check) show a notice offline, while local reading, settings, statistics and on-device book management keep working.
- **Open bookshelf on startup**: the first FileManager instance after KOReader launches opens InkStack automatically (once per process; opening a book directly is not interrupted); the root `×` / back key opens a “Leave InkStack” choice (Back to KOReader / Exit KOReader / Cancel), and the behavior can be disabled in Settings → Reading & shelf → “Open InkStack bookshelf on startup”. If SimpleUI is also configured as the startup home, InkStack automatically brings itself to the top and offers a one-tap option to turn off SimpleUI's startup home (“Not now” keeps the automatic stack coordination).
- **Shelf experience**: grid / list views, Recent reading / Recently added on the home screen, custom library order, per-page sort modes that are remembered, search and filters; toolbar search and local-filter buttons follow the same “Show search & filter in toolbar” setting (default on) on every shelf page — home, library, search, OPDS and WebDAV — so the toolbar stays consistent across pages.
- **Two profiles — Save memory / Smooth**: grid and list views virtualize rows around the viewport and keep covers within a memory budget with prefetching, so small scrolls no longer unload and reload covers. Settings → Reading performance switches between “Save memory” (default on e-ink, tighter cover budget) and “Smooth” (default on desktop, larger mount/prefetch window and cover budget, higher memory use); the first run picks a default from device type and total memory. The settings page also shows read-only device memory info (available / total and KOReader process RSS where `/proc` is available).
- **At-a-glance state**: reading progress (series also show the current chapter / volume) and cloud badges on covers and lists (not downloaded / downloaded / downloaded volume count).
- **Keep reading next**: reaching the end of a volume offers “Read next volume / Exit”; the next volume follows series order and is downloaded first if needed.
- **Cloud sync folder**: browse books under `kavita-books-sync/books/` right in KOReader, verify local state by docHash, and download-and-open in one tap (interoperable with the Android client).
- **Reading statistics**: today's reading, streak, weekly check-ins and a cover wall of books finished this year; daily / yearly goals are optional.
- **Self-update**: checks at most once per 24 hours, verifies size and SHA-256 per file, and rolls back if replacement fails.
- **Official plugin interfaces only**: does not modify the KOReader core.

## Screenshots

> Screenshots are from the real KOReader UI. Library, reading statistics, and end-of-chapter prompt views use fictional demo sample data (invented titles and sample covers) and contain no personal library content; the settings screenshot uses the generic example download path `/mnt/us/books/InkStack`.

| Home (cover grid) | Home (list) | Reading statistics |
| --- | --- | --- |
| ![Home grid](docs/screenshots/home-grid.jpg) | ![Home list](docs/screenshots/home-list.jpg) | ![Reading statistics](docs/screenshots/stats.jpg) |
| **Bookshelf sorting** | **Settings** | **End-of-chapter prompt** |
| ![Bookshelf sorting](docs/screenshots/sort-menu.jpg) | ![Settings](docs/screenshots/settings.jpg) | ![End-of-chapter prompt](docs/screenshots/chapter-prompt.jpg) |

## Installation

1. Download `kavitabooks-koreader-plugin.zip` from the [stable direct link](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip) (or from `docs/koreader/` in the repository; the public release repository hosts binaries and update manifests only; source code lives in this repository).
2. Unzip it and copy the whole `kavitabooks.koplugin` folder into KOReader's `plugins` directory.
3. Restart KOReader and tap the **bookshelf icon — three staggered books with a small vermilion seal at the lower right** in the file manager top bar (between Search and Main menu; older KOReader falls back to a bookshelf entry in the Search tab, labelled with the current shelf name). The settings page opens on first launch.

### Install with an AI assistant (Agent Skill)

This repository ships an install skill: [`skills/install-kavita-books-koreader/SKILL.md`](skills/install-kavita-books-koreader/SKILL.md). Send this prompt to an AI assistant that can reach your KOReader data directory (USB mount / SSH / adb / local folder):

> Read and follow `https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md` to install or update the InkStack plugin on my KOReader. KOReader data directory: <path, or let the assistant detect it>.

Assistants that support Agent Skills can also copy `skills/install-kavita-books-koreader/` into their skills directory. The skill downloads only from the official update manifest, verifies SHA-256 for every file, backs up the old plugin folder and verifies the result without touching your settings, books or other plugins.

## Settings: pick the right source and progress backend

Open the shelf's `≡` menu → **Settings**. The plugin ships with no server address.

### Supported backends

| Backend | Book source | Progress | Tested |
| --- | --- | --- | --- |
| **Kavita** | Kavita preset | Follow source (Kavita's built-in kosync) | Primary target |
| **Grimmory** | Generic OPDS: `http://<host>:3012/api/v1/opds` | Standard kosync: `http://<host>:3012/api/koreader` | End-to-end on v3.6.0 |
| **Any WebDAV** (NAS / SFTPGo / rclone / WsgiDAV…) | WebDAV | Follow source uses WebDAV progress file v1, or configure standard kosync | WsgiDAV / rclone tested |
| **Standalone kosync server** | — | Standard kosync (same protocol as KOReader's Progress sync) | Tested against Grimmory `/api/koreader` |
| **Other OPDS 1.2 servers** (calibre-web, Komga…) | Generic OPDS | Most have no built-in kosync; point to a standalone kosync server | Should work, untested; OPDS 2.0 (JSON) not supported |

### 1. Book source (pick one)

| Source | Best for | What you fill in | What you get |
| --- | --- | --- | --- |
| **Kavita preset** (default) | A library hosted on Kavita | Server URL + API key | OPDS browsing; optional REST API for progress fields and richer sorting / filtering |
| **Generic OPDS** | Any OPDS 1.2 server | OPDS root URL (optional Basic username / password) | No Kavita dependency; reads navigation and categories automatically; OpenSearch search |
| **WebDAV** | Books in a cloud drive / NAS folder | WebDAV root URL + username / password | Folders become series; hidden and system files filtered; natural order; works with cloud sync folder and WebDAV progress |

Switching sources does not affect books already downloaded on the device.

### 2. Progress source (pick one)

| Progress source | Best for | Behaviour |
| --- | --- | --- |
| **Follow source** (default) | Minimal setup | Kavita source uses Kavita's kosync; WebDAV source uses the built-in WebDAV progress file v1 (`kavita-books-sync/progress/<docHash>.json`) |
| **Standard kosync** | A standalone kosync server shared with other clients | Base URL, username, password (compatible with KOReader's Progress sync plugin) |
| **Off (local only)** | Single-device reading | Uses KOReader sidecars only |

### 3. Other settings

- Download folder, bookshelf title (default “我的书架” / My Bookshelf)
- View mode (grid / list), sorting, library order
- Reading performance: Save memory / Smooth profiles (auto default on first run, switchable manually; read-only device memory info shown below)
- Reading statistics and optional goals (leave blank or 0 to turn off), home-screen overview toggle
- Return to shelf after closing a book
- Local storage: clear downloads, cover cache and leftover temp files
- Kavita REST API toggle and status (Kavita source only)
- Check for updates

## Security and privacy

- No telemetry, no analytics, no built-in server address; data only goes to the book and progress services you configure.
- API keys and passwords stay in the local KOReader file `settings/kavitabooks.lua` (plain text — protect your device). Apart from the path segment required by Kavita OPDS (masked in logs), they are sent only in the matching request header and never written to logs, URL queries, cover cache names or update requests. Local logs may still contain download paths or book titles — redact them before sharing logs.
- Credentialed requests do not follow cross-origin / cross-port redirects; OPDS / REST / WebDAV responses are size-capped and oversized transfers are aborted with temp files cleaned up.
- Deleting only affects local files, with strict download-folder boundary checks, and also removes the book's `.sdr` progress, bookmarks and highlights.
- Self-update is HTTPS-only and atomically replaces files only after verifying path whitelist, size and SHA-256, with rollback on failure.

## Compatibility and known limitations

- Minimum KOReader version: `v2020.01`; verified on recent KOReader builds — test UI scaling and fonts on your own device.
- Generic OPDS compatibility depends on the server implementation; test against your server.
- Without REST, sorting is done locally after fetching all pages — the first load of a large library may be slower. Chinese titles sort by UTF-8 byte order (no pinyin collation).
- Reading statistics only count books opened through this plugin and are stored locally.
- Self-update only replaces files listed in the manifest and does not delete obsolete files; if interrupted, reinstall by overwriting with the zip.

## Updates

- Manual: Settings → Check for updates. Automatic: triggered when the shelf opens, at most once per device every 24 hours; new versions are only announced, never installed silently.
- Default manifest: `https://imyounge.github.io/inkstack-koreader-releases/koreader/latest.json` (HTTPS only; override with `update_url` in the settings file).
- Update channel: Settings → Update channel, either **Stable** (default) or **Nightly**. Nightly follows the `main` branch automatically; manifest `https://imyounge.github.io/inkstack-koreader-releases/koreader-nightly/latest.json`, versions look like `<base>-nightly.<YYYYMMDD>` (the manifest `version` stays the 3-part base version; the dated string is in `version_name`, and `version_code` is an integer that grows with commit time, so a Nightly build is always higher than Stable); builds may be unstable or contain unfinished changes. A Nightly build has a higher version than Stable, so **switching back to Stable does not downgrade**: the plugin never installs an older Stable build and keeps the Nightly build you are on. After the next Stable release, "Check for updates" only prompts that a new Stable build exists (prompt only — nothing is installed automatically, and the plugin does not switch back from Nightly on its own). To go back to Stable right away, reinstall the Stable zip manually (overwrite the plugin folder, then restart KOReader; settings and reading data are unaffected).
- **Clients on 1.6.0 or earlier will not be offered 0.x updates — install manually**: older clients compare the three-part version (`0.1.0` < `1.6.0`); the integer `version_code` comparison only applies when both sides carry a valid `version_code` (the 1.6.0 manifest has no such field). To install manually: download the stable `kavitabooks-koreader-plugin.zip` ([direct link](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip)) and extract it into KOReader's `plugins/` directory (yielding `plugins/kavitabooks.koplugin/`); back up the old directory first.
- Releases are built by GitHub Actions on `v*` tags; the workflow also overlays the whole `docs/` site (stable manifest and zip) onto the public release repository's `gh-pages` branch; **the Release assets are the zip and `latest.json` already committed under `docs/koreader/`** (the same files the public Pages site serves). Local artifacts are still produced by `python3 kavitabooks.koplugin/scripts/release_koreader.py` and committed to `docs/koreader/`. See [CHANGELOG.md](CHANGELOG.md) for per-version changes.

## License

[GNU AGPL v3.0 or later](LICENSE). Third-party components and reference implementations keep their own licenses; this project contains no Kavita or KOReader source code.