<p align="center">
  <img src="docs/icon.png" width="100" height="100" alt="墨栈 InkStack">
</p>
<h1 align="center">墨栈 InkStack — KOReader 插件</h1>
<p align="center"><a href="README.md">中文</a> | <a href="README.en.md">English</a></p>
<p align="center"><strong>把自建书库变成 KOReader 里一块真正的书架。</strong> 支持 Kavita、通用 OPDS、WebDAV 三种书源，封面网格 / 列表浏览、一键下载即读、跨设备进度同步，适用于桌面、Android、iOS 与越狱 Kindle 上的 KOReader。</p>

> 非 Kavita / KOReader 官方项目。自用性质的开源项目，代码与文档主要由 AI 辅助生成，维护不定期；使用前请自行审阅代码。

## 为什么做这个项目

- **原生 OPDS 像文件目录**：KOReader 自带的 OPDS 浏览器只有文字列表，看不到封面、进度和已下载状态，找一本书要层层点进去。
- **自建书库缺一块顺手的墨水屏前端**：Kavita 网页端适合管理书库，但在 Kindle / 电纸书上浏览、下载、阅读并不轻松。
- **进度被设备割裂**：Kavita 的 kosync、KOReader 的 Progress sync、WebDAV 各有一套协议，换台设备就找不到上次读到哪。
- **不想被单一后端绑死**：除了 Kavita，还有人用通用 OPDS（OPDS 1.2）或自己的 WebDAV 目录。

墨栈 InkStack 把「浏览 → 下载 → 阅读 → 接着读」装进一个 KOReader 插件，并内置与手机端互通的云同步目录，让手机导入的书在 Kindle 上也能一键续读。

## 亮点

- **界面中英双语**：默认跟随 KOReader 界面语言（Android 上随系统语言）——中文显示中文文案，其它语言显示英文；也可在 设置 → 界面语言 手动选 简体中文 / English（重启 KOReader 生效）。
- **三种书源**：Kavita 预设、通用 OPDS、WebDAV，任意一种都能直接变成封面书架。
- **三种进度源**：跟随书源、标准 kosync、关闭（仅本地）；WebDAV 书源内置 WebDAV 进度文件协议 v1。
- **点开即读**：点卷册自动下载并打开；有下载进度、取消、完整性校验与失败清理；退出书籍后回到书架并恢复上次的页面与滚动位置。
- **离线优先打开**：没有网络时打开插件不会强制联网、也不弹阻塞式错误，直接列出本机已下载书籍；页面显示离线提示与「重试连接」，网络恢复后自动或点重试切回在线书架；远端浏览、搜索、云端导入、进度同步、检查更新等在线专属功能离线时给出提示，本地阅读、设置、统计与本机书籍管理不受影响。
- **启动即入书架**：KOReader 启动后的首个文件管理器自动进入墨栈书架（每个进程一次，直接打开书籍不抢层）；根页 `×` / 返回键弹出「离开墨栈」选择（返回 KOReader / 退出 KOReader / 取消），可在 设置 → 阅读与书架 →「启动时进入墨栈书架」关闭。检测到 SimpleUI 也设为启动主页时，会自动把墨栈置顶并提示一键关闭 SimpleUI 启动主页（选「暂不处理」则每次启动自动协调）。
- **书架体验**：网格 / 列表视图，首页「最近阅读 / 最近添加」，资料库可自定义顺序，首页 / 资料库 / 卷册页各自记住排序，支持搜索与筛选；工具栏的搜索与本地过滤按钮在首页、资料库、搜索、OPDS、WebDAV 等所有书架页统一由设置「工具栏显示搜索与过滤」控制（默认开）。
- **省内存 / 流畅两档**：网格与列表按视口虚拟化挂载单元格，封面按预算保留并预取，上下小幅滑动不再释放后重新加载；设置 → 阅读性能 可切换「省内存」（墨水屏默认，严格封面预算）与「流畅」（桌面默认，更大挂载 / 预取窗口与封面预算，内存占用更高），首次运行按设备类型与总内存自动选档；设置页只读显示设备可用 / 总内存与 KOReader 进程占用（支持 `/proc` 的平台）。
- **状态一目了然**：封面与列表展示阅读进度（系列会附带当前读到第几话 / 第几卷）和云端状态徽标（未下载 / 已下载 / 多卷已下载本数）。
- **读完接着看**：读到本话末尾弹出「接着看下一话 / 退出」，下一话按系列顺序定位，未下载会先下载再打开。
- **云同步目录**：在 KOReader 里浏览 `kavita-books-sync/books/` 中的云端书籍，按 docHash 校验本机状态，未下载的一键下载并打开（与 Android 客户端互通）。
- **阅读统计**：今日阅读、连续天数、本周打卡、今年读完封面墙；每日 / 年度目标可选，不设置就不显示目标进度。
- **自更新**：24 小时内最多自动提示一次，逐文件校验大小与 SHA-256，替换失败会回滚。
- **只走官方插件接口**：不修改 KOReader 内核，安装、卸载都不伤及其它插件。

## 界面截图

> 截图来自真实 KOReader 界面；书架、阅读统计与读完一话提示使用演示样例数据（虚构书名与示例封面），不包含任何个人书库内容；设置页下载目录使用通用示例路径 `/mnt/us/books/InkStack`。

| 首页（网格封面） | 首页（列表） | 阅读统计 |
| --- | --- | --- |
| ![首页网格](docs/screenshots/home-grid.jpg) | ![首页列表](docs/screenshots/home-list.jpg) | ![阅读统计](docs/screenshots/stats.jpg) |
| **书架排序** | **设置页** | **读完一话提示** |
| ![书架排序](docs/screenshots/sort-menu.jpg) | ![设置页](docs/screenshots/settings.jpg) | ![读完一话提示](docs/screenshots/chapter-prompt.jpg) |

## 安装

1. 下载 `kavitabooks-koreader-plugin.zip`（[稳定版直链](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip)，或仓库内 `docs/koreader/`；公开分发站只放构建产物与更新清单，源码在本仓库）。
2. 解压后把整个 `kavitabooks.koplugin` 文件夹放到 KOReader 的 `plugins` 目录。
3. 重启 KOReader，在文件管理器顶部菜单点 **三本错落叠书 + 右下朱砂小方印的书架图标**（位于「搜索」和「主菜单」之间；旧版 KOReader 会回退为「搜索」标签页里的书架入口，名称为当前书架名）。首次打开会进入设置页。

### 用 AI 助手安装（Agent Skill）

仓库内置安装 Skill：[`skills/install-kavita-books-koreader/SKILL.md`](skills/install-kavita-books-koreader/SKILL.md)。把下面的提示词发给能访问 KOReader 数据目录（USB 挂载 / SSH / adb / 本机目录）的 AI 助手即可自动完成下载、校验与安装：

> 请读取并严格按 `https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md` 的步骤，帮我安装/更新 KOReader 上的墨栈 InkStack 插件。KOReader 数据目录：<填写路径，或让助手探测>。

支持 Agent Skills 的助手也可以直接把 `skills/install-kavita-books-koreader/` 复制到自己的 skills 目录。Skill 只从官方更新清单下载并逐个校验 SHA-256，会备份旧版插件目录并验证安装结果，不会改动你的设置、书籍或其他插件。

## 设置指南：选对书源和进度源

入口：书架左上 `≡` → **设置**。插件不内置任何服务器地址。

### 兼容后端

| 后端 | 书源怎么选 | 进度怎么办 | 实测情况 |
| --- | --- | --- | --- |
| **Kavita** | Kavita 预设 | 跟随书源即可（Kavita 内置 kosync） | 主力支持 |
| **Grimmory** | 通用 OPDS：`http://<主机>:3012/api/v1/opds` | 标准 kosync：`http://<主机>:3012/api/koreader` | v3.6.0 端到端实测 |
| **任意 WebDAV**（NAS / SFTPGo / rclone / WsgiDAV 等） | WebDAV | 跟随书源走 WebDAV 进度文件 v1，或另配标准 kosync | WsgiDAV / rclone 实测 |
| **独立 kosync 服务** | — | 标准 kosync（与 KOReader 自带 Progress sync 同协议） | 以 Grimmory `/api/koreader` 实测 |
| **其它 OPDS 1.2 服务**（calibre-web、Komga 等） | 通用 OPDS | 多数无内置 kosync，可另配标准 kosync 服务 | 理论可用，未实测；不支持 OPDS 2.0（JSON） |

### 1. 书源（三选一）

| 书源 | 适合谁 | 需要填写 | 能得到什么 |
| --- | --- | --- | --- |
| **Kavita 预设**（默认） | 书库在 Kavita 上 | 服务器地址 + API Key | OPDS 浏览；可选开启 REST API，获得阅读进度字段与更丰富的排序 / 筛选 |
| **通用 OPDS** | 书库是任意 OPDS 1.2 服务 | OPDS 根 URL（可选 Basic 用户名 / 密码） | 不依赖 Kavita 接口；自动读取导航与分类；支持 OpenSearch 搜索 |
| **WebDAV** | 书只放在网盘 / NAS 目录 | WebDAV 根 URL + 用户名 / 密码 | 目录即系列；过滤系统与隐藏文件；自然序；可配合云同步目录和 WebDAV 进度 |

切换书源不会影响已下载到本机的书籍。

### 2. 进度源（三选一）

| 进度源 | 适合谁 | 行为 |
| --- | --- | --- |
| **跟随书源**（默认） | 只想少配置 | Kavita 书源走 Kavita 的 kosync；WebDAV 书源走内置的 WebDAV 进度文件 v1（`kavita-books-sync/progress/<docHash>.json`） |
| **标准 kosync** | 有独立 kosync 服务、需与其它客户端互通 | 填写 base URL、用户名、密码（KOReader 自带 Progress sync 插件兼容） |
| **关闭（仅本地）** | 单机阅读 | 只使用 KOReader 本地 sidecar |

### 3. 其它设置

- 下载目录、书架名称（默认「我的书架」）
- 视图（网格 / 列表）、排序、资料库顺序
- 阅读性能：省内存 / 流畅两档（首次运行按设备自动默认，可手动切换；下方只读显示设备内存信息）
- 阅读统计与目标（每日 / 年度目标留空或填 0 即关闭）、首页阅读概览开关
- 退出书籍后返回书架
- 本机存储：清理下载、封面缓存与残留临时文件
- Kavita REST API 开关与连接状态（仅 Kavita 书源）
- 检查更新

## 安全与隐私

- 无遥测、无统计上报、无内置服务器地址；数据只发往你配置的书源与进度服务。
- API Key 与密码只保存在本机 KOReader 的 `settings/kavitabooks.lua`（明文文件，请保护好设备）；除 Kavita OPDS 必需的路径段（日志已掩码）外，仅通过对应请求头发送，不会写入日志、URL 查询参数、封面缓存文件名或更新请求。本地日志可能包含下载路径或书名，贴日志求助前请先自行脱敏。
- 带凭据的请求不跟随跨域 / 跨端口重定向；OPDS / REST / WebDAV 响应有体积上限，超限即中止并清理临时文件。
- 本地删除只删本机文件，有严格的下载目录边界校验，并会一并清理对应书籍的 `.sdr` 进度、书签与高亮。
- 自更新只允许 HTTPS，逐文件校验路径、大小与 SHA-256 后才原子替换，失败会回滚。

## 兼容性与已知限制

- 最低 KOReader 版本 `v2020.01`；已在较新的 KOReader 上验证，其它设备请自行测试界面缩放与字体适配。
- 通用 OPDS 的兼容程度取决于服务实现，请按自己的服务测试。
- REST 不可用时会退回纯 OPDS 本地排序，大库首次加载稍慢；中文标题 A→Z 按 UTF-8 字节序排序，不支持拼音。
- 阅读统计只统计通过本插件打开的书籍，数据仅保存在本机。
- 自更新只替换清单中列出的文件，不删除旧版本多余文件；极端中断时用新 zip 覆盖重装即可。

## 更新

- 手动检查：设置 → 检查更新；自动检查：打开书架时触发，同一设备 24 小时内最多一次，发现新版本只提示、不静默安装。
- 默认更新清单：`https://imyounge.github.io/inkstack-koreader-releases/koreader/latest.json`（只允许 HTTPS，可用设置文件中的 `update_url` 覆盖）。
- 更新通道：设置 → 更新通道，可选「稳定」（默认）或「Nightly（尝鲜）」。Nightly 跟随 `main` 分支自动构建，清单 `https://imyounge.github.io/inkstack-koreader-releases/koreader-nightly/latest.json`，版本形如 `<基版本>-nightly.<YYYYMMDD>`（清单 `version` 仍是三段基版本，带日期后缀的完整版本写在 `version_name`；`version_code` 是随提交时间递增的整数，Nightly 恒高于稳定版）；可能不稳定或包含未完成改动。Nightly 版本号高于稳定版，**切回稳定通道不会降级**：插件不会安装更旧的稳定版，而是继续保留当前的 Nightly 版本；下一个稳定版发布后，「检查更新」只会提示有新稳定版（只提示，不会自动安装，也不会自动从 Nightly 切回）。想立即回到稳定版，需要手动用稳定版 zip 重装插件（覆盖插件目录后重启 KOReader，设置与阅读数据不受影响）。
- **1.6.0 及更早的客户端不会收到 0.x 更新提示，需手动安装**：旧客户端按三段版本号比较（`0.1.0` < `1.6.0`），`version_code` 整数比较只在双方都带合法 `version_code` 时生效（1.6.0 的清单没有该字段）。手动安装：下载稳定版 `kavitabooks-koreader-plugin.zip`（[直链](https://imyounge.github.io/inkstack-koreader-releases/koreader/kavitabooks-koreader-plugin.zip)），解压到 KOReader 的 `plugins/` 目录（得到 `plugins/kavitabooks.koplugin/`），覆盖旧目录前建议先备份。
- 发布由 GitHub Actions 完成：推送 `v*` tag 后自动生成 Release，并把 `docs/` 全站（稳定清单与 zip）叠加发布到公开分发仓的 `gh-pages`；**Release 资产直接取仓库 `docs/koreader/` 中已提交的 zip 与 `latest.json`**（与公开 Pages 更新清单同源、同一文件）；本地产物仍由 `python3 kavitabooks.koplugin/scripts/release_koreader.py` 生成并提交到 `docs/koreader/`。各版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 许可

本项目采用 [GNU AGPL v3.0 or later](LICENSE) 许可。第三方组件与参考实现保留其各自许可；本项目不包含 Kavita 或 KOReader 的源代码。