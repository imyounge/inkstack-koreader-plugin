<p align="center">
  <img src="docs/icon.png" width="88" alt="墨栈 InkStack 图标">
</p>

# 墨栈 InkStack — KOReader 插件

简体中文 | [English](README.en.md)

在 KOReader 里把 **Kavita、通用 OPDS 书库和 WebDAV 目录**变成统一书架，并与 InkStack Android 客户端共享云端导入目录和阅读进度契约。纯插件形态，不改服务端，不装第三方后端扩展。

[![GitHub Releases](https://img.shields.io/github/v/release/imyounge/inkstack-koreader-plugin?label=稳定版)](https://github.com/imyounge/inkstack-koreader-plugin/releases/latest)
[![License: AGPL-3.0-or-later](https://img.shields.io/badge/License-AGPL--3.0--or--later-blue.svg)](LICENSE)

- **下载分发站**：[inkstack-koreader-releases Pages](https://imyounge.github.io/inkstack-koreader-releases/)（稳定版与 Nightly 安装包、在线更新清单）
- **源码与历史版本**：[GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) / [CHANGELOG](CHANGELOG.md)
- **最低版本**：标称 KOReader `v2020.01`；建议在近期 KOReader 版本上使用（旧版图标/布局可能回退）

## 30 秒了解

- **书源**：Kavita（REST + OPDS，支持书库/系列/合集/作者视图）、通用 OPDS 1.x、WebDAV 目录浏览。
- **进度源**（与书源解耦）：跟随书源 / 标准 kosync（经 KOReader 自带 Progress sync） / 关闭（仅本地）。
- **阅读格式**：跟随 KOReader 本机阅读能力（EPUB、PDF、CBZ、CBR、DjVu、TXT 等）；具体取决于本机 KOReader 引擎。
- **多设备协同**：内置云端同步目录 `kavita-books-sync/books/`，与 Android 客户端互通；Apple（iOS / iPadOS / macOS）客户端处于内部开发阶段，尚未公开发布，数据契约保持一致。

## 安装

### 方式 A：手动安装（推荐新手）

1. 下载稳定版 zip：[kavitabooks-koreader-plugin.zip](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip)（也可从 [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) 下载）。
2. 解压后得到 `kavitabooks.koplugin` 目录，整个放进 KOReader 的 `plugins/` 目录（覆盖同名旧目录；macOS 通常在 `~/Library/Application Support/koreader/plugins/`，Android 通常在 `/sdcard/koreader/plugins/`，其它设备为 KOReader 数据目录下的 `plugins/`）。
3. 重启 KOReader。首次使用未配置书源时会进入连接设置页；按页面提示填好书源后即可进入书架，之后默认启动直达墨栈书架。

> 覆盖安装只替换插件程序文件，不会删除 `settings/kavitabooks.lua` 设置、阅读进度或已下载书籍；若手动整理目录，建议先备份旧插件目录。

### 方式 B：交给 AI 一键安装（Skill）

把下面这段提示词发给你电脑或设备上的 AI 助手：

```text
请读取并严格按这份安装说明帮我安装 KOReader 插件：
https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md
先只读检查环境，向我展示将写入的目录和计划后再执行，不要改动我现有的 KOReader 配置。
```

Skill 源文件：[skills/install-kavita-books-koreader/SKILL.md](skills/install-kavita-books-koreader/SKILL.md)（目录名 `install-kavita-books-koreader` 为历史保留名）。

## 书源与进度源怎么配

在墨栈设置页添加「书源」，再单独选择「进度源」：

| 书源类型 | 填写内容 | 说明 |
| --- | --- | --- |
| Kavita | 服务地址 + **API Key**（Kavita 界面称 Auth Key / 认证密钥） | 支持 Kavita 系列、书库、合集、作者元数据；关闭 Kavita API 时退回纯 OPDS 本地排序 |
| 通用 OPDS | OPDS 根地址 + 账号密码（可选） | 支持 OPDS 1.x；**不支持 OPDS 2.0**（JSON Catalog） |
| WebDAV | WebDAV 根地址 + 账号密码 | 直接浏览目录与下载；无服务端系列/封面元数据时用文件名与本地缓存 |

| 进度源 | 适用场景 |
| --- | --- |
| 跟随书源（默认） | Kavita 经 KOReader 自带 Progress sync 走 kosync；WebDAV 书源走 WebDAV 进度文件 v1（`kavita-books-sync/progress/<docHash>.json`，< 8 KB，不含书名）；纯 OPDS 无进度写入，退化为仅本地 |
| 标准 kosync | 经 KOReader 自带 Progress sync 插件对接标准 kosync 服务器（需确保该插件已启用） |
| 关闭（仅本地） | 进度只存本机，不主动上传 |

> 书源和进度源互相独立：例如可以用「WebDAV 书源 + kosync 进度」，也可以用「OPDS 书源 + 仅本地」。

## 核心功能

- **启动直达与回归**：启动 KOReader 后直达墨栈书架（可关闭），关闭书籍后回到原书架位置；也可在 KOReader 内保留原文件管理器使用习惯。
- **SimpleUI 兼容**：仅在 SimpleUI 被设为 KOReader 的启动主页时才进入协调流程并给出兼容提示；未使用 SimpleUI 启动主页时不做特殊干预。
- **书架与系列**：网格 / 列表切换、视图状态图标、多选与退出多选统一；网格模式保留封面底部进度条，系列进度按当前话数/卷数展示。
- **离线模式**：无网时不弹「是否开启 Wi-Fi」，直接用本地缓存恢复页面；离线不可渲染的书退回本机已下载列表。
- **界面语言与排序**：界面语言可在插件设置选「自动 / 简体中文 / English」；「自动」跟随 KOReader 的 `language` 设置（中文语言显示简体中文，其它回退英文）。中文标题排序按 UTF-8 字节序（非拼音）。
- **云端导入**：在 WebDAV 书源下可浏览 `kavita-books-sync/books/` 并下载其它端上传到该目录的 EPUB/PDF/CBZ 文件（只读导入，不会误改源目录）；目录与进度契约见下方「数据契约」。
- **省内存**：为墨水屏和大书库做了列表缓存与封面懒加载控制。

<details>
<summary>展开查看：数据契约与兼容标识说明</summary>

- **云端同步目录**：固定为 `<WebDAV 根>/kavita-books-sync/`。云端文件位于 `books/<docHash>.<ext>`（元数据侧车 `books/<docHash>.json`，schema 1），WebDAV 进度位于 `progress/<docHash>.json`。路径与哈希命名是三端协议常量，请勿改名。
- **协议标识与历史名称**：插件目录 `kavitabooks.koplugin`、压缩包名 `kavitabooks-koreader-plugin.zip`、清单字段 `app: "KavitaBooks"`、设置文件 `settings/kavitabooks.lua` 都是为保证老用户原地升级保留的固定标识。更新清单中的展示名 `name` 自下一次打包起显示为「墨栈 InkStack」。
- **云同步范围**：WebDAV 云同步目录用于客户端之间的本机文件交换，不等同于 Kavita 服务端媒体库；在墨栈里删除本机文件只删本机副本，并清理对应的 `.sdr` 进度/书签文件。

</details>

## 兼容性与已知限制

- **平台**：面向桌面（macOS / Windows / Linux）、Android 与越狱 Kindle 上的 KOReader 设计；KOReader 的 iOS / Kobo 版本未在全部真机上逐一验证，界面缩放与字体以实机为准。
- 通用 OPDS 的兼容程度取决于服务端实现，请按自己的服务测试。
- Kavita REST 不可用时退回纯 OPDS 本地排序，大库首次加载较慢；中文标题 A→Z 按 UTF-8 字节序排序，不支持拼音。
- 阅读统计只统计通过本插件打开的书籍，数据仅保存在本机，不与其它端自动同步。
- 自更新只替换清单中列出的文件，不删除旧版残留的多余文件；若更新后异常，用最新稳定版 zip 覆盖插件目录即可。

## 更新通道与旧版本迁移

### 稳定版与 Nightly

| 通道 | 来源 | 适合人群 |
| --- | --- | --- |
| 稳定（默认） | `koreader/latest.json` | 日常阅读与正式使用 |
| Nightly（尝鲜） | `koreader-nightly/latest.json`（由 `main` 分支自动构建到分发仓 `gh-pages` 的 `koreader-nightly/` 目录） | 想提前体验最新功能、能接受偶发不稳定的用户 |

- **只提示、不静默安装**：打开书架时自动检查（同设备 24 小时内最多一次）或在设置里手动「检查更新」，发现新版本后由你确认下载安装。
- **版本码（`version_code`）规则**：稳定版与 Nightly 的比较以整数 `version_code` 为准。Nightly 使用单调递增的时间码；**自下一个稳定版（`v0.1.7` 起）起，稳定版打包脚本同样生成高于线上所有版本的时间码**，因此 Nightly 用户之后可以直接收到新稳定版提示并就地升级回稳定版。当前已发布的 `v0.1.6` 稳定版仍是旧版小整数 `version_code=9`。
- **不会自动切回**：把通道从 Nightly 切回稳定后，插件不会后台自动降级或自动替换文件。若目标稳定版的 `version_code` 低于当前 Nightly，需手动覆盖安装稳定版 zip；重启 KOReader 后设置与书籍不受影响。

### 旧版本为什么需要手动装一次（版本线重置说明）

早期版本使用 `1.x` 版本号；更名墨栈后主线重置为 `0.x`（`0.1.0` < `1.6.0`，按旧三段版本号比较不会触发升级）。`v1.6.1` 是专门补入 `version_code` 的**桥接过渡版**，能自动升级到后续 `0.1.x`。

除 `v1.6.1` 及之后已带版本码的版本外，以下旧客户端仍指向已失效的旧更新地址（返回 404）或缺少版本码，需要手动下载最新稳定版 zip 覆盖一次：

- `1.6.0` 及更早的客户端；
- `0.1.1`–`0.1.3` 以及早期 `0.1.0` 客户端（更新源切换前版本）。

手动覆盖后无需重新填写书源，之后自动更新即可正常使用。

## 安全与隐私

- 无遥测、无统计上报、无内置服务器地址；网络请求只发往你配置的书源、进度服务和固定更新地址。
- API Key 与密码保存在本机 `settings/kavitabooks.lua`（**明文文件**，请保管好设备）；仅随对应请求头发送，日志中敏感路径段会掩码。本地日志可能含书名或下载路径，公开求助前请先脱敏。
- 带凭据的请求不跟随跨域 / 跨端口重定向；网络响应有大小上限；自更新强制 HTTPS，逐文件核对路径、大小和 SHA-256 后原子替换，失败回滚。

## 开发与发布

```bash
# 本地打包到 docs/koreader（稳定版自动生成单调时间 version_code 并写回 main.lua）
python3 kavitabooks.koplugin/scripts/release_koreader.py

# 校验 zip、散文件、客户端路径白名单一致性
python3 kavitabooks.koplugin/scripts/verify_release_assets.py   --manifest docs/koreader/latest.json   --zip docs/koreader/kavitabooks-koreader-plugin.zip   --tag v<版本号>   --client kavitabooks.koplugin/kbupdate.lua

# 打包脚本单元测试与发布门禁负例自测
python3 kavitabooks.koplugin/scripts/test_release_koreader.py
```

- 正式发版：更新 `CHANGELOG.md` 对应版本段 → 运行打包脚本并提交 `main.lua` 与 `docs/koreader/` → 推送 annotated tag `v*`。GitHub Release 正文优先取 tag 正文，无 tag 正文时回退 CHANGELOG 该版本摘要。
- 日常提交：推送到 `main` 后由 `Pages (stable + nightly)` 工作流自动构建 Nightly 并叠加发布到分发仓 `gh-pages`（不会触发稳定版发布）。
- 更多约定见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [SECURITY.md](SECURITY.md)。

## 许可

本项目采用 [GNU AGPL-3.0-or-later](LICENSE) 许可。第三方组件保留其各自许可；本仓库不包含 Kavita 或 KOReader 服务端源代码。
