# Changelog

## 未发布（Nightly）

- 修复网格书架「封面被阅读进度块压住 + 进度条下方露出一条封面底边」：阅读进度（`已读 34% · 读到 …` + 进度条）从封面底部的叠层移到封面下方的固定槽位（书名上方），封面完整显示；没有进度的书保留同高空槽位，同一行进度条与书名保持对齐；网格模式的下载进度也放进该槽位，列表模式不变。
- 设置总览页保持滚动位置：在设置页点击开关、进入二级页或选择器后返回时，不再自动跳回第一页，而是停留在原来的滚动位置；SimpleUI 将设置弹窗接管为横向分页时也保持当前页码；从书架菜单重新打开设置仍从顶部开始。
- 启动直达墨栈不再闪现 KOReader 文件管理器：按「是否真的存在 SimpleUI 启动主页冲突」区分，而不是按 SimpleUI 是否安装。没有启动主页冲突（包括未安装 SimpleUI，或已安装但未把 SimpleUI 设为启动主页）时，启动自动进入墨栈在首个 UI tick（首帧绘制之前）直接执行，首屏即墨栈书架；仅当 SimpleUI 启动主页实际生效时，才等待其主页入栈后把墨栈置顶并弹出兼容提示。
- 启动首屏改为墨栈加载占位页：首次在线加载书架数据前先显示「正在加载我的书架…」占位根页，数据就绪后替换为真实首页，避免先露出 FileManager/SimpleUI 或长时间白屏；Kavita / OPDS / WebDAV 请求失败或空库时正确收起占位页并显示错误提示，顺带修复空库分支中 `_` 局部变量遮蔽翻译函数导致报错的问题。
- 书架工具栏统一：移除首页 / 资料库页 / 搜索结果页 / 本机兜底页 / OPDS / WebDAV 页面的「强制显示」差异，所有书架页统一遵循「工具栏显示搜索与过滤」开关，并将该开关默认改为开启（已手动关闭的用户保持不变）；各页在同一屏宽下按钮集合与紧凑图标模式一致，不再出现首页与资料库页按钮数量不同。
- 与 SimpleUI 3.2.0 的启动主页冲突兼容：检测到 SimpleUI 也把 `start_with` 设为启动主页且本插件自动进入书架时，自动等待 SimpleUI 主页入栈后再把墨栈置顶（不依赖用户先改设置）；同时弹出「检测到 SimpleUI 也设置为启动主页」确认框，可一键把 SimpleUI 启动主页关闭（写入 `start_with=filemanager`，下次启动只进入墨栈），也可选「暂不处理」保留本次已完成的栈协调；每个进程只提示一次。
- 系列阅读进度补充「当前读到第几话 / 第几卷」：系列网格与列表在百分比后显示 `· 读到 <当前话/卷>`（优先取当前阅读会话的卷标签，纯数字标签格式化为「第 N 话」；无会话时用本机最近阅读卷册文件名兜底；不匹配的系列不会串显示）；i18n 新增 4 条中英词条；README 中英文同步更新。
- 书架内存与滚动体验优化：网格 / 列表单元格按视口虚拟化挂载，远离视口只保留等高占位；封面改为按内存预算保留与预取，小幅上下滑动不再释放后重新加载（大幅滚动仍有确定内存上界）。无头基准下省内存档大库（600 条）网格峰值约为基线 17%，流畅档约 23%。
- 设置 → 阅读与书架 新增「阅读性能」两档：「省内存」（墨水屏设备首次运行自动默认，窗口 ±0.2/0.3 屏、封面预算 1400KB）与「流畅」（桌面设备首次运行自动默认，窗口 ±0.5/0.75 屏、封面预算 2400KB、上下对称预取、停稳 0.12s、单批 9 张；内存占用高于省内存档）；切换立即生效并持久化。
- 自动默认规则：墨水屏设备默认「省内存」；非墨水屏且总内存 ≥700MB 默认「流畅」，总内存 <700MB 回退「省内存」。
- 设置页新增只读设备内存信息行：显示设备可用 / 总内存与当前 KOReader 进程占用（Linux `/proc` 平台可读，其他平台提示不可读取）。
- i18n 新增 7 条中英词条；README 中英文与 CHANGELOG 同步更新。
- 子页标题栏导航统一：搜索、资料库、系列卷册（网格 / 列表）、OPDS / WebDAV 子目录、云同步与统计页左上统一为 `☰` 打开当前书源功能菜单，右上统一为返回箭头回上一级；首页保留 `☰` 菜单 + `×` 关闭插件。当前视图不支持本地过滤时自动隐藏「过滤当前列表…」，避免点击无响应。
- 启动自动进入墨栈书架：KOReader 启动后的首个 FileManager 自动打开墨栈书架（每个进程一次；直接打开书籍走 ReaderUI 不抢层，从根页返回 KOReader 后本进程不再自动弹回）；根页右上 `×` 与设备返回键统一弹出「离开墨栈」选择框（返回 KOReader / 退出 KOReader / 取消），点弹窗外取消，退出使用 KOReader 标准 `Exit` 事件；设置 → 阅读与书架新增「启动时进入墨栈书架：开 / 关」开关（默认开，切换后下次启动生效）；i18n 新增 5 条中英词条。

## v0.1.5 — 2026-12-19

- 多选模式新增「**下载本地 (N)**」批量下载：系列网格 / 资料库系列网格 / 卷册列表 / 卷册网格 4 个入口；确认后只下载本机还没有的卷册，已下载的自动跳过；系列多选按钮上的 N 为**选中系列数**（不预取 feed，实际缺失卷册在确认后读取时确定）。
- 批量下载支持取消（保留已完成本数）、失败继续并汇总结果、哈希去重、窄屏底栏自动折两行、离线提示与拦截。
- 修 2 处上一版内测问题：底栏「所选没有已下载文件」误提示（无候选时改为「所选已全部下载」或按实际选择判断）、卷册多选汇总「跳过已下载 M 本」（`skipped_initial` 正确传入）。
- 版本：`version` 由 `0.1.4` 升为 `0.1.5`，`PLUGIN_VERSION_CODE` 由 7 递增为 8；清单 schema、路径白名单与更新机制均不变。

## v0.1.4 — 2026-12-19

- 更新源迁移：默认更新清单与 Nightly 清单改指公开只读分发仓 `imyounge/inkstack-koreader-releases` 的 GitHub Pages（`https://imyounge.github.io/inkstack-koreader-releases/koreader/latest.json`、`https://imyounge.github.io/inkstack-koreader-releases/koreader-nightly/latest.json`）。源码仓已转为私有，公开分发仓只放构建产物与更新清单；旧版（≤ 0.1.3）仍指向旧地址，需手动用稳定版 zip 重装一次。
- `pages.yml`：不再使用仓库自身 Pages（移除 `configure-pages` / `upload-pages-artifact` / `deploy-pages` 与 `pages: write`、`id-token: write`）；改为把 `docs/` 全站（含 `koreader/` 稳定产物）与 `koreader-nightly/` 叠加推送到公开分发仓 `gh-pages` 分支（clone → 覆盖同名文件、不删已有文件 → push，冲突重试一次），发布后在线校验稳定 / Nightly 清单与 zip 的 SHA-256。
- 版本：`version` 由 `0.1.3` 升为 `0.1.4`，`PLUGIN_VERSION_CODE` 由 6 递增为 7；清单 schema、路径白名单与更新机制均不变。

## v0.1.3 — 2026-12-19

- 推送路径不再静默采纳远端：同一端点、时间戳相同而内容不同的冲突（`equal_no_retry`），`drainQueue` / `pushCurrent` 由「把远端记录写进本机」改为**保持本机、不覆盖、不重试**，冲突保持待决，与拉取路径口径一致；端点切换后首次同步仍按既有契约弹窗选择，同端点不弹窗。此前该分支会把本机待推送的进度静默回退成远端值。
- OPDS feed 的 Content-Type 放宽：`application/atom+xml` / `application/xml` / `text/xml`（忽略 charset 参数）均接受，结构校验（根节点为 `feed`）不变；此前只认 `application/atom+xml` 前缀，合法的 `application/xml` / `text/xml` feed 会被误拒。
- 推送队列不再无限重试、也不再阻塞界面：终态失败（`400/404/405/409/410/412/413/414/415/422/451`、`401/403`、编码失败 / 记录非法 / docHash 非法、错误文本含「认证失败」「无权限」）不再回队重试；队列执行移出 UI 回调线程（有界面时分片异步、每条之间交还事件循环），网络不可用 / `5xx` / `429` / 写后回读失败仍回队首延迟重试。
- README 中英文更新通道口径改为如实描述：插件不降级安装、会继续保留当前 Nightly；下一个稳定版发布后「检查更新」只提示、不自动安装，也不会自动切回稳定版；想立即回到稳定版需手动用稳定版 zip 重装。
- 下载目录扫描忽略名单新增 `%.bak$`（`kbdownload.scanDirHashes`、`kboffline` 本机书列表、`kbcloud` 云端导入扫描，以及 `kbpages` 的计数 / 统计 / 最近阅读只读扫描）：`replaceFile` 的备份残留不再被当作一本书、也不参与 docHash 去重。已验收的 `replaceFile` 备份 / 还原逻辑与 `<dest>.bak` 命名不变，`.bak` 也不会被当作过期临时文件清理。
- 版本：`version` 由 `0.1.2` 升为 `0.1.3`，`PLUGIN_VERSION_CODE` 由 5 递增为 6；清单 schema、路径白名单与更新机制均不变。

## v0.1.2 — 2026-12-19

- 英文界面文案修正：英文表 10 条键与运行时字符串对齐（换行转义、长字符串前导换行、补 1 条缺失键），修复英文界面下这些文案取不到词而回退中文的问题。
- 下载覆盖同名旧文件不再先删后改名：新增 `kbdownload.replaceFile(tmp, dest_path)`——先直接改名；平台不支持覆盖已存在文件时把旧文件改名为 `<dest>.bak` 备份，改名成功即删备份、仍失败则把备份改回原名，任何分支都不再先删除旧文件，避免中途失败丢掉原有书籍。
- OPDS 解析加固：`kbparser` 数字实体反转义增加码点守卫（非法、空、超范围码点返回原串），修复异常码点导致整个 feed 报「解析服务器响应失败」的问题。
- 发布校验加固（不影响客户端）：`verify_release_assets.py` 新增 `files_base` 散文件逐条 size / sha256 校验，自测负例由 4 条扩到 10 条并加正向对照。
- CI 供应链加固（不影响客户端）：`pages.yml` 全部 8 处 `uses:` 固定到 commit SHA 并注明版本。
- README 中英文的 Nightly 版本示例按线上真实口径改写（示例改为 `<基版本>-nightly.<YYYYMMDD>`，去掉会过时的 `version_code` 具体数字）。
- 版本：`version` 由 `0.1.1` 升为 `0.1.2`，`PLUGIN_VERSION_CODE` 由 4 递增为 5；清单 schema、路径白名单与更新机制均不变。

## v0.1.1 — 2026-12-19

- 客户端通道文案修正（不改更新机制）：「切换到 Nightly 尝鲜通道」确认框原文写「可随时切回稳定版」，与真实机制不符。真实机制：切回稳定通道不会降级——当前 Nightly 的 `version_code` 高于稳定版，插件不会安装更旧的稳定版，会继续保留当前 Nightly 版本；下一个稳定版发布后由「检查更新」提示升级（只提示，不会自动安装）；想立即回到当前稳定版需手动用稳定版 zip 重装插件（覆盖插件目录后重启 KOReader）。
- 「切回稳定后检查更新」提示同步改写：原文「下一个稳定版发布后会自动切换回稳定版」改为「插件不会降级安装；下一个稳定版发布后，检查更新会提示升级到稳定版（只提示，不会自动安装）」，并补上立即回退的做法；插件设置、阅读进度与已下载书籍保存在插件目录之外，重装不受影响。
- 英文文案同步（`kblocale.lua` 中英取词一致，键随中文原文更新）。
- 版本：`version` 由 `0.1.0` 升为 `0.1.1`，`PLUGIN_VERSION_CODE` 由 3 递增为 4；已装 0.1.0（code 3）的客户端会收到更新提示，停留在 ≤1.6.0 的旧客户端三段比较仍不提示、需手动安装。
- 无功能与协议变更：仅文案与版本号；清单 schema、路径白名单与更新机制均不变。

## v0.1.0 — 2026-12-18

- 版本线重置：1.x 为历史版本线（既有 tag / Release 保留、不改、不删），0.x 为新主线；本版起始 `0.1.0`，版本规则 `0.MINOR.PATCH`。
- 清单新增可选整数字段 `version_code`（schema 仍为 1）：客户端双方都带合法数值时按整数比较升级，否则回退 `major.minor.patch` 三段数值比较；字段缺失兼容旧清单不报错，非法值（0、负数、小数、字符串、布尔）拒绝该清单。本版 `PLUGIN_VERSION_CODE = 3`。
- 含 FR-26：云同步根与书源解绑、三源首页接入云端导入；进度单权威、端点记录与端点切换冲突选择；下载按 docHash 去重复用；通用协议与地址模板填表辅助文案及中英 i18n。
- 升级过渡：1.x 旧客户端先由三段比较识别过渡版 `v1.6.1`（`version_code = 1`），再由 `version_code 3 > 1` 提示升级到本版；一直停留 ≤1.6.0 的旧客户端三段比较 `0.1.0 < 1.6.0`，不会收到 0.x 提示也不会被降级，需手动安装本版 zip。

## v1.6.1 — 2026-12-18

- 过渡版（为 0.x 版本线重置做兼容准备）：无功能变更，仅新增更新清单可选整数字段 `version_code`（schema 仍为 1）的兼容比较能力——双方都带合法数值时按整数比较升级，否则回退 `major.minor.patch` 三段数值比较；字段缺失兼容旧清单，非法值拒绝该清单。本版 `version_code = 1`。
- 用途：1.x 旧客户端先经三段比较识别本过渡版，之后再由 `version_code` 数值比较识别 0.x 新主线版本；本版不含其它功能改动，历史 1.x tag / Release 保留不改。

## v1.6.0 — 2026-12-18

- 离线优先 · 本地优先打开（FR-25）：无网络时打开插件不再强制联网、不弹阻塞式联网确认，直接显示本机已下载书籍；连接状态非阻塞探测，后台定时复检，恢复网络后自动或点「重试连接」切回在线书架。
- 本机已下载书籍视图：两层扫描下载目录，忽略临时文件、隐藏名与 `.sdr` sidecar；条目带本地路径、格式、大小、阅读进度与最近阅读时间，按阅读时间排序；无本地书时显示友好空态并保留重试入口。
- 离线提示与在线专属功能优雅禁用：离线时显示「离线 · 仅显示本地已下载书籍」副标题与「重试连接」；远端浏览、搜索、云端导入、远端刷新、进度同步、检查更新等在线专属动作离线时给出轻提示；本地阅读、设置、统计、改名、删除本机书籍与列表浏览不受影响。
- 新增离线协调模块 `kboffline.lua`；i18n 新增 9 条离线文案（英文表 459 → 468，中英取词同步）。
- 回归：LuaJIT 语法 22/22、旧配置迁移 28/28、云端导入单测 46/46、WebDAV 列表与进度协议 65/65、审计修复专项 56/56、图标解析渲染 8/8、i18n 取词 en/zh 各 26/26、离线专项 58/58 全部通过。

## v1.5.1 — 2026-12-18

- 界面中英双语（D-42）：跟随系统语言——中文系统保持中文文案，英文及其它非中文系统显示英文；新增插件内隔离双语解析器 `kbi18n.lua` 与英文资源表 `locale/en_US.lua`（459 条）；仅改显示文案与本地化资源，不改技术标识、协议与数据契约。
- 设置/菜单入口「…」省略号统一：进入二级页/对话框的菜单项末尾统一加注「…」；原地开关、即时动作、选择器项、信息行与提示/进度/错误/空态文案保持不加。
- 品牌书架图标更新为 C1「叠书 + 朱砂印」定稿（三本错落叠放纸白书 + 右下朱砂小方印）；安装时按内容字节比对自动刷新，老用户重启生效。
- 回归：LuaJIT 语法 21/21、旧配置迁移 28/28、云端导入单测 46/46、WebDAV 列表与进度协议 65/65、审计修复专项 56/56、i18n 取词 en/zh 各 26/26、图标解析渲染 8/8 全部通过。

## v1.5.0 — 2026-12-18

- 项目显示名更名为「墨栈 InkStack」（仅显示层；插件目录名、模块名、更新清单地址、WebDAV 同步目录常量与 Kavita 后端预设名保持不变）。
- 多后端书源：新增通用 OPDS（根 URL + 可选 Basic 认证，不依赖 Kavita 接口）与 WebDAV 书源（目录浏览、隐藏/系统文件过滤、自然序、下载打开）；Kavita 预设保留 OPDS 浏览 + 可选 REST API。
- 多后端进度：进度源支持跟随书源 / 标准 kosync（KOReader 自带 Progress sync）/ 关闭仅本地；WebDAV 书源跟随时由内置 WebDAV 进度文件协议 v1（`kavita-books-sync/progress/<docHash>.json`）自动同步。
- 云端导入入口：WebDAV 书源下浏览 `kavita-books-sync/books/` 云端书籍列表，按 docHash 校验本机状态，未下载条目一键下载并打开。
- 安全加固：下载 / 封面日志中的远端地址统一掩码（去 query 与路径 Key 段）；书籍下载 2 GB、封面 20 MB 响应体积上限，超限中止并清理临时文件；REST 系列 / 资料库 id 拼接前做数值校验；自研 XML 解析增加 64 层嵌套深度上限。
- 兼容修复：为旧版 KOReader（如 Kindle v2026.07.1）缺少的 `socketutil.describe_error` 提供兼容包装，修复无封面场景封面下载错误路径闪退。
- 回归：旧配置迁移 28 项、云端导入单测 46 项、WebDAV 列表与进度协议 65 项、审计修复专项 56 项全部通过。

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