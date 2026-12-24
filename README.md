<p align="center">
  <img src="docs/icon.png" width="100" height="100" alt="墨栈 InkStack 图标">
</p>
<h1 align="center">墨栈 InkStack — KOReader 插件</h1>
<p align="center"><strong>简体中文</strong> | <a href="README.en.md">English</a></p>
<p align="center">在 KOReader 里把 <strong>Kavita、通用 OPDS 书库和 WebDAV 目录</strong>变成统一书架，并与 InkStack Android 客户端共享云端导入目录和阅读进度契约。纯插件形态，不改服务端，不装第三方后端扩展。</p>
<p align="center">
  <a href="https://github.com/imyounge/inkstack-koreader-plugin/releases/latest"><img src="https://img.shields.io/github/v/release/imyounge/inkstack-koreader-plugin?label=%E7%A8%B3%E5%AE%9A%E7%89%88" alt="稳定版"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0--or--later-blue.svg" alt="License: AGPL-3.0-or-later"></a>
</p>

- **下载分发站**：[inkstack-koreader-releases Pages](https://imyounge.github.io/inkstack-koreader-releases/)（稳定版与 Nightly 安装包、在线更新清单）
- **源码与历史版本**：[GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) / [CHANGELOG](CHANGELOG.md)
- **最低版本**：标称 KOReader `v2020.01`；建议在近期 KOReader 版本上使用（旧版图标/布局可能回退）

## 项目定位

墨栈 InkStack 是 KOReader 的书库前端插件：把 Kavita、通用 OPDS 1.x 和 WebDAV 目录统一成带封面的书架，在 KOReader 内完成「浏览 → 下载 → 阅读 → 接着读」，并与 InkStack Android 客户端共享云端导入目录和阅读进度。

- **统一书架**：三类书源都以封面网格或列表呈现，显示阅读进度与下载状态；书源、进度源可独立配置。
- **为墨水屏设计**：启动直达书架、离线可读、省内存和流畅两档性能模式、界面中英双语。
- **多端续读**：内置 `kavita-books-sync/` 云同步目录，手机上传的书可在 KOReader 中下载续读。

## 界面截图

| 首页 · 网格 | 首页 · 列表 | 系列页 | 设置页 |
| --- | --- | --- | --- |
| ![首页 · 网格](docs/screenshots/home-grid.png) | ![首页 · 列表](docs/screenshots/home-list.png) | ![系列页](docs/screenshots/series.png) | ![设置页](docs/screenshots/settings.png) |

> 截图为当前版本界面；书名、作者、封面与统计数据均为合成演示数据，不涉及任何真实书库。

## 功能

### 书源与同步

- **书源**：Kavita（REST + OPDS，支持书库 / 系列 / 合集 / 作者视图）、通用 OPDS 1.x、WebDAV 目录浏览。配置方式见下文「书源与进度源怎么配」。
- **进度源**（与书源解耦）：跟随书源 / 标准 kosync（经 KOReader 自带 Progress sync） / 关闭（仅本地）。
- **多端协同与云端导入**：内置 WebDAV 云同步目录 `kavita-books-sync/`。在 WebDAV 书源下可浏览 `kavita-books-sync/books/`，下载其它端（如 InkStack Android）上传到该目录的 EPUB / PDF / CBZ 文件（只读导入，不会改动源目录）。Apple（iOS / iPadOS / macOS）客户端处于内部开发阶段、尚未公开发布，数据契约保持一致。

### 书架与阅读

- **阅读格式**：跟随 KOReader 本机阅读能力（EPUB、PDF、CBZ、CBR、DjVu、TXT 等）；具体取决于本机 KOReader 引擎。
- **书架与系列**：封面网格 / 列表切换；封面底部显示阅读进度条，系列进度按已读话数 / 卷数展示；支持多选操作、封面大小（小 / 中 / 大）与智能排序。
- **启动直达与回归**：启动 KOReader 后直达墨栈书架（默认开启，可关闭）；退出书籍后回到原书架位置，也可继续使用 KOReader 原有的文件管理器。
- **SimpleUI 兼容**：仅当 SimpleUI 被设为 KOReader 的启动主页时进入协调流程并显示兼容提示；未使用 SimpleUI 启动主页时不做特殊干预。
- **离线模式**：无网时不弹「是否开启 Wi-Fi」，直接用本地缓存恢复页面；离线无法渲染的页面退回本机已下载列表。
- **界面语言与排序**：设置中可选「自动 / 简体中文 / English」；「自动」跟随 KOReader 的界面语言（中文显示简体中文，其它语言显示英文）。中文标题排序按 UTF-8 字节序（非拼音）。
- **阅读统计**：首页阅读概览（今日阅读、连续阅读天数、本周打卡、年度读完目标）；只统计通过本插件打开的书，数据仅保存在本机。
- **省内存**：阅读性能可选「省内存 / 流畅」两档（墨水屏默认省内存，桌面等非墨水屏默认流畅）；两档都保留单元格虚拟化、列表缓存与封面懒加载，省内存档进一步收紧挂载窗口和封面缓存预算。

<details>
<summary>展开查看：数据契约与兼容标识说明</summary>

- **云端同步目录**：固定为 `<WebDAV 根>/kavita-books-sync/`。云端文件位于 `books/<docHash>.<ext>`（元数据侧车 `books/<docHash>.json`，schema 1），WebDAV 进度位于 `progress/<docHash>.json`。路径与哈希命名是三端协议常量，请勿改名。
- **协议标识与历史名称**：插件目录 `kavitabooks.koplugin`、压缩包名 `kavitabooks-koreader-plugin.zip`、清单字段 `app: "KavitaBooks"`、设置文件 `settings/kavitabooks.lua` 都是为保证老用户原地升级保留的固定标识。更新清单中的展示名 `name` 自下一次打包起显示为「墨栈 InkStack」。
- **云同步范围**：WebDAV 云同步目录用于客户端之间的本机文件交换，不等同于 Kavita 服务端媒体库；在墨栈里删除本机文件只删本机副本，并清理对应的 `.sdr` 进度/书签文件。

</details>

## 安装

### 方式 A：手动安装（推荐新手）

1. 下载稳定版 zip：[kavitabooks-koreader-plugin.zip](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip)（也可从 [GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) 下载）。
2. 解压后得到 `kavitabooks.koplugin` 目录，整个放进 KOReader 的 `plugins/` 目录（覆盖同名旧目录；macOS 通常在 `~/Library/Application Support/koreader/plugins/`，Android 通常在 `/sdcard/koreader/plugins/`，其它设备为 KOReader 数据目录下的 `plugins/`）。
3. 重启 KOReader，在文件管理器顶部菜单点**书架图标**（三本错落叠书 + 右下朱砂小方印，位于「搜索」与「主菜单」之间；旧版 KOReader 回退为「搜索」标签页里的书架入口，名称为当前书架名）。首次打开且尚未配置书源时会进入连接设置页，按提示填好书源即可进入书架；之后默认启动直达墨栈书架。

> 覆盖安装只替换插件程序文件，不会删除 `settings/kavitabooks.lua` 设置、阅读进度或已下载书籍；若手动整理目录，建议先备份旧插件目录。

### 方式 B：交给 AI 一键安装（Skill）

把下面这段提示词发给你电脑或设备上的 AI 助手：

```text
请读取并严格按这份安装说明帮我安装 KOReader 插件：
https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md
先只读检查环境，向我展示将写入的目录和计划后再执行，不要改动我现有的 KOReader 配置。
```

Skill 源文件：[skills/install-kavita-books-koreader/SKILL.md](skills/install-kavita-books-koreader/SKILL.md)（目录名 `install-kavita-books-koreader` 为历史保留名）。Skill 只从官方更新清单下载并逐个校验 SHA-256，会备份旧版插件目录并验证安装结果，不改动你的设置、书籍或其他插件。

## 使用与设置

入口：KOReader 文件管理器顶部的书架图标，或书架左上 `≡` → **设置**。插件不内置任何服务器地址，首次使用需按页面提示填写书源。

### 基本流程

1. **配置书源**：首次打开进入连接设置页；之后可在 设置 → 编辑连接… 修改书源与进度源。
2. **浏览书架**：封面网格 / 列表切换；顶部可筛选资料库、智能排序、搜索与本地过滤；点系列进入卷册列表。
3. **点开即读**：点卷册自动下载并用 KOReader 打开；退出书籍后回到原书架位置。
4. **多端续读**：在 WebDAV 书源下浏览 `kavita-books-sync/books/`，下载其它端上传的 EPUB / PDF / CBZ；进度按所选进度源同步。

### 可用后端

| 后端 | 书源怎么选 | 进度怎么办 | 支持情况 |
| --- | --- | --- | --- |
| **Kavita** | Kavita 预设 | 跟随书源即可（Kavita 内置 kosync） | 主力支持 |
| **Grimmory** | 通用 OPDS：`http://<主机>:3012/api/v1/opds` | 标准 kosync：`http://<主机>:3012/api/koreader` | v3.6.0 端到端实测 |
| **任意 WebDAV**（NAS / SFTPGo / rclone / WsgiDAV 等） | WebDAV | 跟随书源走 WebDAV 进度文件 v1，或另配标准 kosync | WsgiDAV / rclone 实测 |
| **独立 kosync 服务** | — | 标准 kosync（与 KOReader 自带 Progress sync 同协议） | 以 Grimmory `/api/koreader` 实测 |
| **其它 OPDS 1.2 服务**（calibre-web、Komga 等） | 通用 OPDS | 多数无内置 kosync，可另配标准 kosync 服务 | 理论可用、未逐一实测；不支持 OPDS 2.0（JSON） |

### 1. 书源（三选一）

| 书源 | 适合谁 | 需要填写 | 能得到什么 |
| --- | --- | --- | --- |
| **Kavita**（默认） | 书库在 Kavita 上 | 服务地址 + **API Key**（Kavita 界面称 Auth Key / 认证密钥） | 系列、书库、合集、作者视图；REST API 提供阅读进度字段与更丰富的排序 / 筛选；关闭 Kavita API 时退回纯 OPDS 本地排序 |
| **通用 OPDS** | 书库是任意 OPDS 1.2 服务 | OPDS 根 URL（可选 Basic 用户名 / 密码） | 不依赖 Kavita 接口；自动读取导航与分类；支持 OpenSearch 搜索；**不支持 OPDS 2.0（JSON Catalog）** |
| **WebDAV** | 书只放在网盘 / NAS 目录 | WebDAV 根 URL + 用户名 / 密码 | 目录即系列；过滤系统与隐藏文件；自然序；可配合云同步目录和 WebDAV 进度 |

切换书源不会影响已下载到本机的书籍。

### 2. 进度源（三选一）

| 进度源 | 适合谁 | 行为 |
| --- | --- | --- |
| **跟随书源**（默认） | 只想少配置 | Kavita 书源经 KOReader 自带 Progress sync 走 kosync；WebDAV 书源走内置 WebDAV 进度文件 v1（`kavita-books-sync/progress/<docHash>.json`）；纯 OPDS 退化为仅本地 |
| **标准 kosync** | 有独立 kosync 服务、需与其它客户端互通 | 填写 base URL、用户名、密码（与 KOReader 自带 Progress sync 插件同协议，需确保该插件已启用） |
| **关闭（仅本地）** | 单机阅读 | 进度只存本机，不主动上传 |

> 书源和进度源互相独立：例如可以用「WebDAV 书源 + kosync 进度」，也可以用「OPDS 书源 + 仅本地」。

### 3. 其它设置

- 下载目录、书架名称（默认「我的书架」）
- 视图（网格 / 列表）、排序方式、资料库顺序
- 封面大小（小 / 中 / 大）；阅读性能：省内存 / 流畅两档（首次运行按设备自动默认，可手动切换，下方只读显示设备内存）
- 界面语言：自动 / 简体中文 / English（重启 KOReader 生效）
- 阅读统计与目标（每日 / 年度目标留空或填 0 即关闭）、首页阅读概览开关
- 启动时进入墨栈书架、退出书籍后返回书架、工具栏显示搜索与过滤
- 本机存储：清理下载、封面缓存与残留临时文件
- Kavita REST API 开关与连接状态（仅 Kavita 书源，位于「高级设置」）
- 检查更新与更新通道

## 更新通道

### 稳定版与 Nightly

| 通道 | 来源 | 适合人群 |
| --- | --- | --- |
| 稳定（默认） | `koreader/latest.json` | 日常阅读与正式使用 |
| Nightly（尝鲜） | `koreader-nightly/latest.json`（由 `main` 分支自动构建到分发仓 `gh-pages` 的 `koreader-nightly/` 目录） | 想提前体验最新功能、能接受偶发不稳定的用户 |

- **只提示、不静默安装**：打开书架时自动检查（同设备 24 小时内最多一次）或在设置里手动「检查更新」，发现新版本后由你确认下载安装。
- **版本码（`version_code`）规则**：稳定版与 Nightly 的比较以整数 `version_code` 为准。Nightly 使用单调递增的时间码；**自下一个稳定版（`v0.1.7` 起）起，稳定版打包脚本同样生成高于线上所有版本的时间码**，因此 Nightly 用户之后可以直接收到新稳定版提示并就地升级回稳定版。当前已发布的 `v0.1.6` 稳定版仍是旧版小整数 `version_code=9`。
- **不会自动切回**：把通道从 Nightly 切回稳定后，插件不会后台自动降级或自动替换文件。若目标稳定版的 `version_code` 低于当前 Nightly，需手动覆盖安装稳定版 zip；重启 KOReader 后设置与书籍不受影响。

> 更早的 `1.x` 客户端与早期 `0.x`（`0.1.0` 以及 `0.1.1`–`0.1.3`）缺少 `version_code` 或更新地址已失效，需要手动覆盖安装一次最新稳定版 zip 后才能继续自动更新；`v1.6.1` 是为该过渡保留的桥接版。完整说明见 [CHANGELOG](CHANGELOG.md)。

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
