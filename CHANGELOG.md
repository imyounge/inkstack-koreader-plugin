# Changelog

## v1.4.4 — 2026-12-17

- Security hardening: API-key requests now only follow safe same-origin redirects (or same-host HTTP→HTTPS upgrades), cookies ignore `Domain` and stay host-only, and OPDS/REST responses are capped in size to prevent memory exhaustion.
- Hardened local file operations: download directories reject `.` / `..` segments, delete operations enforce strict path boundaries, and deleting a local book now recursively removes its KOReader `.sdr` sidecar (progress, bookmarks, highlights).
- Hardened self-update: manifests are re-validated before installation, icon files are replaced atomically, and update notes are truncated safely on UTF-8 boundaries.
- Release pipeline: GitHub Actions are pinned to commit SHAs with `persist-credentials: false`, tags are passed safely via environment variables, Dependabot tracks Actions updates, and in-app update notes are read from the matching CHANGELOG section.
- Documentation: refreshed screenshots using fictional demo books and sample covers (home summary, grid/list views, statistics page, settings, sort menu, end-of-chapter prompt) and aligned the Chinese/English README and in-app security notes with actual behavior.
- Added built-in regression checks for path validation, cookie isolation, cover cache keys and recursive sidecar cleanup.

## v1.4.3 — 2026-12-17

- Redesigned the home-screen reading summary into a compact full-width card: three evenly spaced columns (today's reading / reading streak / books finished this year) with subtle dividers, bold values, and small labels; goal hints appear only when a daily or yearly goal is set.

## v1.4.2 — 2026-12-17

- Replaced the top-bar entry icon with a custom bookshelf icon (three books on a shelf) so the Kavita Bookshelf entry is easier to recognize; the icon is installed automatically into KOReader's user icons directory and pre-staged during plugin updates.
- Redesigned the reading statistics page: a full-width summary card with today's reading, three-column stats (streak / weekly check-ins / books finished this year), a centered weekly check-in row, and a cleaner empty-state card.
- Removed the duplicate item-count footer from the statistics page and updated the subtitle / section heading for clarity.

## v1.4.1 — 2026-12-17

- Reading goals are now optional and unset by default. Without goals, the home summary and stats page show today's reading, streak, and books finished this year only.
- When a daily or yearly goal is set, goal progress and the progress bar are displayed; leaving the goal blank or entering 0 clears it.
- Stats/settings labels updated to「阅读统计与目标 / 阅读统计」.

## v1.4.0 — 2026-12-17

- Opening a book now keeps the bookshelf underneath until the reader is ready, avoiding a flash back to the file manager / SimpleUI on Kindle.
- Failed opens stay on the bookshelf with a message instead of falling back to the file manager.
- End-of-volume prompt now finds the next volume by Kavita series order; reading sessions are persisted and can be restored from disk after a restart.
- Customizable bookshelf title (default 「我的书架」).
- Added local reading goals and statistics: daily goal progress, reading streak, weekly check-ins, books finished this year, and a home-screen summary.

## v1.3.2 — 2026-12-17

- 新增系列读完一话后的提示：可「接着看下一话 / 退出」；最后一话可「退出到书架 / 留在此页」。
- 下一话未下载时先下载再打开；切换章节沿用原书架返回位置。
- 更新源迁移到 GitHub Pages；发布脚本生成 `docs/koreader/` 静态更新文件。
- 仓库更名为 `kavita-koreader-plugin`，默认更新清单切换到新 Pages 地址；新增推送 tag 自动创建 Release 的 GitHub Actions 工作流。
- 公开仓库初始化（脱敏快照、中文 / 英文 README、脱敏界面截图、许可证、更新记录）。

## v1.3.1

- 从 Kavita 书架打开书籍并关闭后，自动返回原页面并恢复滚动 / 页码位置。
- 设置页新增「退出书籍后返回书架」开关。
- 在 Kindle 真机验证插件自更新流程。

## v1.3.0

- 新增检查更新与自更新：清单校验、文件大小与 SHA-256 校验、失败回滚。
- 设置页新增手动检查与自动检查开关。