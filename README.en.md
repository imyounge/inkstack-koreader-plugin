# InkStack (墨栈) — KOReader Plugin

[中文](README.md) | [English](README.en.md)

Browse your library inside KOReader: cover grid / list views, search and filters, sorting, volume downloads, reading-progress display, multi-backend progress sync, and plugin self-updates.

> **Project status**
> - Unofficial project.
> - Personal, experimental open-source project. The code and documentation were written largely with AI assistance; maintenance may be irregular.
> - Please review the code before use.

## Screenshots

> Screenshots are from the real KOReader UI. Library, reading statistics, and end-of-chapter prompt views use fictional demo sample data (invented titles and sample covers) and contain no personal library content; the settings screenshot uses the generic example download path `/mnt/us/books/InkStack`.

| Home (cover grid) | Home (list) | Reading statistics |
| --- | --- | --- |
| ![Home grid](docs/screenshots/home-grid.jpg) | ![Home list](docs/screenshots/home-list.jpg) | ![Reading statistics](docs/screenshots/stats.jpg) |
| **Bookshelf sorting** | **Settings** | **End-of-chapter prompt** |
| ![Bookshelf sorting](docs/screenshots/sort-menu.jpg) | ![Settings](docs/screenshots/settings.jpg) | ![End-of-chapter prompt](docs/screenshots/chapter-prompt.jpg) |

## Features

### Sources and progress

- Multiple book sources: **Kavita preset** (OPDS browsing + optional REST API), **generic OPDS** (root URL + optional Basic auth, no Kavita dependency), and **WebDAV** (directory browsing, hidden/system file filtering, natural order, download and open).
- Progress sources: **follow source**, **standard kosync** (KOReader's built-in Progress sync plugin), **off (local only)**. With a WebDAV source and "follow" progress, the plugin's built-in WebDAV progress file protocol v1 (`kavita-books-sync/progress/<docHash>.json`) syncs progress automatically.
- **Cloud import**: on a WebDAV source, browse the remote `kavita-books-sync/books/` list; local availability is checked by docHash, and undownloaded items can be downloaded and opened in one tap.

### Bookshelf and reading

- Library browsing: Recent reading / Recently added on the home screen, plus library, series, and volume pages; supports both grid and list views.
- Smart sorting: defaults to "downloaded + recently read", with multiple sort modes on the home screen, library pages, and volume pages. Choices are remembered; library order is customizable.
- Reading progress is shown on covers and in lists (based on local KOReader sidecars and optional Kavita REST progress fields).
- Cloud status badges: undownloaded items show a cloud icon, downloaded items show a cloud with a check mark, and multi-volume series show how many volumes are downloaded.
- Tap a volume to download and open it automatically. The bookshelf stays visible during opening (no flash back to the file manager), and failures keep you on the bookshelf with a message. Download progress, cancellation, integrity checks, and failure cleanup are included.
- Long-press to enter multi-select and batch-delete local downloads; settings can clear local storage, cover cache, and leftover temporary files.
- Returns to the bookshelf after closing a book and restores the previous page and scroll / page position.
- When you reach the end of a volume, a prompt offers "Read next volume / Exit". The next volume follows series order rather than other files on disk; if it is not downloaded, it is downloaded first and then opened.
- Customizable bookshelf title (default: "我的书架" / My Bookshelf).
- Reading statistics with optional goals: the home screen shows a compact summary (today's reading, streak, books finished this year); the stats page shows today's reading, reading streak, weekly check-ins, and a cover wall of books finished this year. Daily and yearly goals are optional: when unset, only reading records are shown; when set, goal progress is displayed. Leave a goal blank or enter 0 to clear it.
- Settings include manual update checks and self-updates; automatic checks run at most once every 24 hours and only notify, never install silently.
- Uses only official KOReader plugin APIs; does not modify the KOReader core. Works with KOReader on desktop, Android, iOS, and jailbroken Kindle devices.

## Installation

1. Download `kavitabooks-koreader-plugin.zip` from the [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) assets, or from `docs/koreader/` in this repository.
2. Extract it and place the entire `kavitabooks.koplugin` folder in KOReader's `plugins` directory.
3. Restart KOReader.

On first launch, the plugin opens its settings page. Fill in the server / root URL, credentials for your source, and (for the Kavita preset) the API key. No server address is bundled with the plugin.

### Install with an AI assistant (Agent Skill)

This repository ships an install skill: [`skills/install-kavita-books-koreader/SKILL.md`](skills/install-kavita-books-koreader/SKILL.md). Send this prompt to an AI assistant that can access your KOReader data directory (USB mount / SSH / adb / local folder):

> Read and follow `https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md` to install or update the InkStack (墨栈) plugin in KOReader. My KOReader data directory is: <path, or ask the assistant to detect it>.

Assistants that support Agent Skills can also copy `skills/install-kavita-books-koreader/` into their skills directory. The skill downloads from the official update manifest, verifies SHA-256 for every file, backs up the previous plugin folder, verifies the result, and never touches your settings, books, or other plugins.

## Usage

- Entry point: the **bookshelf icon** (three books on a shelf) in the KOReader file manager top bar (between Search and the main menu). On older KOReader versions, the plugin automatically falls back to a bookshelf entry inside the Search tab (labeled with the current shelf name).
- Settings: source type and server / root URL / credentials, download folder, bookshelf title, reading statistics and goals, home summary toggle, Kavita REST API toggle and status, plugin updates, return-to-bookshelf behavior after closing a book, local storage, and reading-progress sync information.
- Progress sync is handled by the configured progress source (standard kosync via KOReader's built-in Progress sync plugin; WebDAV follow via the plugin's built-in protocol); the plugin itself performs no telemetry upload.
- Detailed UI and interaction notes are available in the plugin's "Security notes / About" page.

## Plugin Updates

- Manual check: tap `≡` at the top-left of the bookshelf → **Settings** → **Check for updates**.
- Automatic check: runs when the bookshelf is opened, at most once every 24 hours per device. New versions are only announced, never installed automatically.
- Before updating, the plugin validates each file's size and SHA-256 against `latest.json`. Files are replaced only after all checks pass; failures are rolled back where possible. Restart KOReader after the update completes.
- Default update manifest:

  `https://imyounge.github.io/inkstack-koreader-plugin/koreader/latest.json`

- The update source must use HTTPS (HTTP is allowed only for loopback addresses in local tests); update requests never include the source API key or cookies. Advanced users can override the default address with `update_url` in KOReader's `kavitabooks.lua` settings file.

> Self-update downloads and replaces local plugin code. Only use an update source you trust, and make sure its HTTPS certificate is valid.

## Security and Privacy

- No telemetry, analytics, or bundled server address. Library data is never sent anywhere other than the book / progress source you have configured.
- The API key and OPDS / WebDAV / kosync passwords are stored only in the local KOReader file `settings/kavitabooks.lua` (plain text — protect your device). They are sent only via the appropriate request header to the configured same-origin source, and are never written to logs, URL query strings, cover cache filenames, or update requests. Remote URLs in logs are masked: host and path are kept, query and the key segment in the path are removed.
- Requests carrying credentials do not follow cross-origin, cross-port, or HTTPS→HTTP redirects. Cookies ignore the `Domain` attribute and remain host-bound to avoid cross-subdomain leakage. OPDS / REST / WebDAV responses are capped in size; book downloads are capped at 2 GB and covers at 20 MB, after which the transfer aborts and temporary files are cleaned up.
- REST series / library IDs are validated as numbers before being interpolated into URL paths; non-numeric values are dropped. The built-in XML parser enforces a 64-level nesting depth and rejects pathologically deep input.
- Cover cache filenames use only library / series / chapter IDs or key-free hashes; the cover cache can be cleared and rebuilt at any time.
- Local deletion only removes files on this device and never calls a server-side delete API. Deletion enforces strict download-directory boundaries (rejecting `.` / `..` path segments) and recursively cleans up the book's KOReader `.sdr` sidecar (progress, bookmarks, highlights).
- Self-update validates a file path allowlist, file sizes, and SHA-256 for every file before atomically replacing anything, with rollback on failure. Icons and plugin files are written via temp files first; failures and cancellations clean up temp files.
- The release workflow pins GitHub Actions to commit SHAs, uses minimal permissions with `persist-credentials: false`, and tracks Actions updates with Dependabot. Release notes are read from the matching `CHANGELOG.md` section.
- The public repository's working tree and full Git history have been scanned: no personal paths, internal IPs, real server domains, API keys, or other credentials. Screenshots come from the real KOReader UI with library content blurred, the settings path replaced by a generic example, and no EXIF metadata in exported images.

## Compatibility and Known Limitations

- The minimum KOReader version listed in `latest.json` is `v2020.01`. Testing has been done on newer KOReader versions; please verify UI scaling and font rendering on other devices.
- When REST is unavailable, the plugin uses pure OPDS. Some sort modes require fetching all pages before sorting locally, which may be slow on very large libraries the first time.
- Title A→Z / Z→A sorting compares UTF-8 byte order; pinyin sorting is not currently supported for Chinese titles.
- The return position after closing a book is kept only in KOReader process memory and is lost after a restart. The next-volume reading session and local statistics are stored in the local settings directory.
- Reading statistics only count books opened through this plugin and stay on the local device; the home/stats overview refreshes the next time the bookshelf is opened.
- Self-update replaces only the files listed in the manifest and does not remove obsolete files from older versions. In case of severe interruption, reinstall from the latest zip.
- Reading progress comes from KOReader sidecars and optional REST fields; book files themselves are not modified.

## Release Process (GitHub Pages / Releases)

This repository serves `main`'s `/docs` directory as a GitHub Pages static site and automatically creates a GitHub Release when a `v*` tag is pushed.

1. Update `PLUGIN_VERSION` in `kavitabooks.koplugin/main.lua`.
2. Run the release script:

   ```bash
   python3 kavitabooks.koplugin/scripts/release_koreader.py
   ```

   It generates:

   - `docs/koreader/latest.json`
   - `docs/koreader/files/<version>/...`
   - `docs/koreader/kavitabooks-koreader-plugin.zip`

3. Commit and push to `main`, and push the matching version tag (for example `v1.5.0`). Pushing the tag triggers `.github/workflows/release.yml`, which rebuilds the artifacts and creates a GitHub Release with the manifest and installation zip attached; the in-app update notes in the manifest default to the matching section in `CHANGELOG.md`; the GitHub Release body is generated automatically by GitHub.
4. In **Settings → Pages**, select **Deploy from a branch**, branch `main`, folder `/docs`.
5. For a manual release, upload `docs/koreader/kavitabooks-koreader-plugin.zip` and `docs/koreader/latest.json` directly in GitHub Releases.

If the repository is renamed later, the default GitHub Pages URL changes as well. Update `DEFAULT_MANIFEST_URL` in `kavitabooks.koplugin/kbupdate.lua`, rerun the release script, and push a new version. Existing installations must install the new package manually once to switch to the new update URL.

## License

Licensed under [GNU AGPL v3.0 or later](LICENSE).

Third-party components and reference implementations retain their respective licenses. This project does not include the source code of Kavita or KOReader.
