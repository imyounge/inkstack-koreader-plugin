# Contributing / 参与贡献

欢迎提 Issue 反馈问题或建议；提交前请先搜索是否已有相同话题，并附上版本号（设置页 / 插件信息可见）、
平台（Kindle / Kobo / Android / 桌面）、复现步骤和脱敏后的日志。**请勿包含服务器地址、API Key、密码或个人书库信息。**

Welcome to open issues for bugs and ideas. Please search existing issues first and include the plugin
version, platform, reproduction steps and redacted logs. Never include server addresses, API keys,
passwords or personal library data.

## Pull requests / 提交代码

- Keep changes focused; describe what changed and how it was tested.
- Do not include real credentials, server addresses or personal library data in code, tests, screenshots or fixtures.
- Update `CHANGELOG.md` only when asked or when the change is user-facing and release-ready.
- By contributing, you agree that your contribution is licensed under the repository's
  [AGPL-3.0-or-later](LICENSE).

Notes: this is a self-maintained project with irregular maintenance; code and documents are largely
AI-assisted and reviewed by the maintainer before release. Reviews may take time.

## Data contract & legacy identifiers / 数据契约与兼容标识

- **Cloud sync folder**: fixed at `<WebDAV root>/kavita-books-sync/`. Books live in `books/<docHash>.<ext>` with sidecar metadata `books/<docHash>.json` (schema 1); WebDAV progress lives in `progress/<docHash>.json`. These paths and hash names are protocol constants shared across clients — do not rename them. / **云端同步目录**：固定为 `<WebDAV 根>/kavita-books-sync/`，书籍在 `books/<docHash>.<ext>`（元数据侧车 `books/<docHash>.json`，schema 1），WebDAV 进度在 `progress/<docHash>.json`；路径与哈希命名是三端协议常量，请勿改名。
- **Legacy identifiers**: plugin folder `kavitabooks.koplugin`, zip name `kavitabooks-koreader-plugin.zip`, manifest field `app: "KavitaBooks"` and settings file `settings/kavitabooks.lua` are kept so existing users can upgrade in place. / **历史标识**：插件目录 `kavitabooks.koplugin`、压缩包名 `kavitabooks-koreader-plugin.zip`、清单字段 `app: "KavitaBooks"`、设置文件 `settings/kavitabooks.lua` 都是为保证老用户原地升级保留的固定标识。
- **Scope of cloud sync**: the WebDAV sync folder exchanges local files between clients and is separate from Kavita's server-side library. Removing a local file deletes only the local copy and its `.sdr` sidecar data. / **云同步范围**：WebDAV 云同步目录用于客户端之间的本机文件交换，不等同于 Kavita 服务端媒体库；删除本机文件只删本机副本并清理对应的 `.sdr` 进度/书签文件。
