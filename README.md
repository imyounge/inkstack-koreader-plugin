# 墨栈 InkStack — KOReader 插件

[中文](README.md) | [English](README.en.md)

在 KOReader 里浏览你的书库：封面网格 / 列表、搜索与筛选、排序、卷册下载、阅读进度展示、多后端进度同步，以及插件自更新。

> **项目状态**
> - 非 Kavita / KOReader 官方项目。
> - 自用性质的开源项目；代码与文档主要由 AI 辅助生成，后续可能不定期维护。
> - 使用前请自行审阅代码。

## 界面截图

> 截图来自真实 KOReader 界面；书架、阅读统计与读完一话提示使用演示样例数据（虚构书名与示例封面），不包含任何个人书库内容；设置页下载目录使用通用示例路径 `/mnt/us/books/InkStack`。

| 首页（网格封面） | 首页（列表） | 阅读统计 |
| --- | --- | --- |
| ![首页网格](docs/screenshots/home-grid.jpg) | ![首页列表](docs/screenshots/home-list.jpg) | ![阅读统计](docs/screenshots/stats.jpg) |
| **书架排序** | **设置页** | **读完一话提示** |
| ![书架排序](docs/screenshots/sort-menu.jpg) | ![设置页](docs/screenshots/settings.jpg) | ![读完一话提示](docs/screenshots/chapter-prompt.jpg) |

## 功能

### 书源与进度

- 多后端书源：**Kavita 预设**（OPDS 浏览 + 可选 REST API）、**通用 OPDS**（根 URL + 可选 Basic 认证，不依赖 Kavita 接口）、**WebDAV**（目录浏览、系统/隐藏文件过滤、自然序与下载打开）。
- 进度源：**跟随书源**、**标准 kosync**（KOReader 自带 Progress sync 插件）、**关闭（仅本地）**。WebDAV 书源 + 跟随进度时，由插件内置的 WebDAV 进度文件协议 v1（`kavita-books-sync/progress/<docHash>.json`）自动同步。
- **云端导入**：WebDAV 书源下可浏览 `kavita-books-sync/books/` 中的云端书籍列表，下载前按 docHash 校验本机状态，未下载条目一键下载并打开。

### 书架与阅读

- 书架浏览：首页「最近阅读 / 最近添加」、资料库、系列与卷册页；支持网格和列表视图。
- 智能排序：默认优先「已下载 + 最近阅读」，首页 / 资料库 / 卷册页分别提供多种排序并记住选择；资料库可自定义顺序。
- 书籍封面与列表展示阅读进度（本地 KOReader sidecar，以及可选的 Kavita REST 进度字段）。
- 云端状态徽标：未下载为云端图标，已下载为云端 + 勾，多卷系列显示已下载本数。
- 点击卷册自动下载并打开；打开过程中保持书架界面不闪回，打开失败仍停留在书架并提示；支持下载进度、取消、完整性校验与失败清理。
- 长按多选并批量删除本地下载；设置页可清理本机存储、封面缓存和残留临时文件。
- 退出书籍后返回书架并恢复原页面与滚动 / 页码位置。
- 系列读到本话末尾时弹出「接着看下一话 / 退出」，下一话按系列顺序定位（不依赖磁盘上的其他文件）；下一话未下载会先下载再打开。
- 顶部书架名称可自定义（默认「我的书架」）。
- 阅读统计与可选目标：首页显示今日阅读 / 连续天数 / 今年读完概览；统计页展示今日阅读、连续阅读天数、本周打卡，以及今年读完图书封面墙。每日 / 年度目标均为可选：未设置时只展示阅读记录，设置后才显示目标进度；目标留空或填 0 可关闭。
- 设置页支持手动检查更新与自更新；默认每 24 小时最多自动检查一次，只提示、不静默安装。
- 只使用 KOReader 官方插件接口，不修改 KOReader 内核；桌面、Android、iOS 与越狱 Kindle 的 KOReader 均可使用。

## 安装

1. 下载 `kavitabooks-koreader-plugin.zip`（[GitHub Releases](https://github.com/imyounge/inkstack-koreader-plugin/releases) 附件，或仓库内 `docs/koreader/`）。
2. 解压后把整个 `kavitabooks.koplugin` 文件夹放到 KOReader 的 `plugins` 目录。
3. 重启 KOReader。

首次打开插件会进入设置页，按你的书源填写服务器 / 根 URL、用户名密码与（如使用 Kavita 预设）API Key。插件不内置任何服务器地址。

### 用 AI 助手安装（Agent Skill）

仓库内置安装 Skill：[`skills/install-kavita-books-koreader/SKILL.md`](skills/install-kavita-books-koreader/SKILL.md)。把下面的提示词发给能访问 KOReader 数据目录（USB 挂载 / SSH / adb / 本机目录）的 AI 助手即可自动完成下载、校验与安装：

> 请读取并严格按 `https://raw.githubusercontent.com/imyounge/inkstack-koreader-plugin/main/skills/install-kavita-books-koreader/SKILL.md` 的步骤，帮我安装/更新 KOReader 上的墨栈 InkStack 插件。KOReader 数据目录：<填写路径，或让助手探测>。

支持 Agent Skills 的助手也可以直接把 `skills/install-kavita-books-koreader/` 复制到自己的 skills 目录。Skill 只从官方更新清单下载并逐个校验 SHA-256，会备份旧版插件目录并验证安装结果，不会改动你的设置、书籍或其他插件。

## 使用

- 入口：KOReader 文件管理器顶部菜单的 **三本书的书架图标**（位于「搜索」和「主菜单」之间）；旧版 KOReader 会自动回退为「搜索」标签页里的书架入口（名称为当前书架名）。
- 设置：书源类型与服务器 / 根 URL / 认证信息、下载目录、书架名称、阅读统计与目标、首页阅读概览开关、Kavita REST API 开关与状态、插件更新、退出书籍后返回书架、本机存储、阅读进度同步说明等。
- 阅读进度同步由配置的进度源完成（标准 kosync 走 KOReader 自带 Progress sync 插件；WebDAV 跟随由插件内置协议处理），插件本身不做遥测上报。
- 详细界面与交互说明可在插件内的「安全说明 / 关于」中查看。

## 插件更新

- 手动检查：书架左上 `≡` → **设置** → **检查更新**。
- 自动检查：打开书架时触发，同一设备 24 小时内最多检查一次；发现新版本只提示，不自动覆盖。
- 更新前会按 `latest.json` 逐个校验文件大小与 SHA-256，全部通过后替换插件文件；替换失败会尽量回滚，更新完成后重启 KOReader 生效。
- 默认更新清单：

  `https://imyounge.github.io/inkstack-koreader-plugin/koreader/latest.json`

- 更新源只允许 HTTPS（仅本机回环地址允许 HTTP，用于本地测试）；更新请求不携带书源 API Key 或 Cookie。高级用户可在 KOReader 设置文件 `kavitabooks.lua` 中用 `update_url` 覆盖默认地址。

> 自更新的本质是下载并替换本地插件代码。请只使用你信任的更新源，并注意保持更新源 HTTPS 证书有效。

## 安全与隐私

- 不包含遥测、统计上报或内置服务器地址；除你配置的书源 / 进度服务外，插件不向其他服务发送书架数据。
- API Key 与 OPDS / WebDAV / kosync 密码仅保存在本机 KOReader 的 `settings/kavitabooks.lua`（明文文件，请保护好设备）；请求时仅通过对应请求头发送给配置的同一来源，不会写入日志、URL 查询参数、封面缓存文件名或更新请求。日志中的远端地址统一掩码（保留主机与路径，去除 query 与路径中的 Key 段）。
- 带凭据的请求不会跟随跨域、跨端口或 HTTPS→HTTP 重定向；Cookie 忽略 `Domain` 属性并保持主机绑定，避免跨子域泄漏；OPDS / REST / WebDAV 响应带体积上限，书籍下载 2 GB、封面 20 MB 超限即中止并清理临时文件。
- REST 系列 / 资料库 id 在拼接 URL 前做数值校验，非数值丢弃；自研 XML 解析带 64 层嵌套深度上限，病态深嵌套直接拒绝解析。
- 封面缓存文件名只使用 library / series / chapter ID 或不含 Key 的哈希；封面缓存可随时清除并自动重建。
- 本地删除只删除本机文件，不调用服务端删除接口；删除操作有严格的下载目录边界校验（拒绝 `.` / `..` 路径段），并会递归清理对应书籍的 KOReader `.sdr` 阅读进度、书签与高亮。
- 自更新逐文件校验路径白名单、大小与 SHA-256，全部通过后才原子替换并支持回滚；替换图标与插件文件前会先写临时文件，失败/取消会清理临时文件。
- 发布工作流使用固定提交 SHA 的 GitHub Actions、最小权限与 `persist-credentials: false`，并通过 Dependabot 跟踪 Actions 更新；发布说明自动读取对应版本的 `CHANGELOG.md`。
- 公开仓库当前文件与 Git 历史已扫描，不含个人路径、内网地址、真实服务器域名、API Key 或其他凭据；界面截图来自真实 KOReader，书架内容已模糊，设置页路径已替换为示例路径，导出图片不含 EXIF 元数据。

## 兼容性与已知限制

- `latest.json` 标注的最低 KOReader 版本为 `v2020.01`；已在较新的 KOReader 版本上验证，其他设备请自行测试界面缩放与字体适配。
- REST 不可用时使用纯 OPDS：部分排序需要先拉取全部分页再在本地排序，大库首次可能较慢。
- 书名 A→Z / Z→A 按 UTF-8 字节序比较，中文暂不支持拼音排序。
- 退出书籍后的返回位置仅保存在当前 KOReader 进程内存中，重启后失效；下一话阅读会话与本地统计会保存在本机设置目录。
- 阅读统计只统计通过本插件打开的书籍，数据仅保存在本机；首页/统计概览在下次打开书架时更新。
- 自更新只替换清单中列出的文件，不删除旧版本多余文件；极端中断情况下可用新 zip 覆盖重装。
- 阅读进度来自 KOReader sidecar 与可选 REST 字段；不修改书籍文件本身。

## 发布（GitHub Pages / Releases）

仓库使用 `main` 分支的 `/docs` 目录作为 GitHub Pages 静态站点，并通过 GitHub Actions 在推送 `v*` tag 时自动创建 Release。

1. 修改 `kavitabooks.koplugin/main.lua` 中的 `PLUGIN_VERSION`。
2. 运行发布脚本：

   ```bash
   python3 kavitabooks.koplugin/scripts/release_koreader.py
   ```

   脚本会生成：

   - `docs/koreader/latest.json`
   - `docs/koreader/files/<version>/...`
   - `docs/koreader/kavitabooks-koreader-plugin.zip`

3. 提交并推送到 `main`，同时推送对应的版本 tag（如 `v1.5.0`）。tag 推送后，`.github/workflows/release.yml` 会重新构建并创建 GitHub Release，附上更新清单与安装 zip；更新清单里的更新说明（插件内弹窗展示）会从 `CHANGELOG.md` 中对应版本的小节读取；GitHub Release 页面正文由 GitHub 自动生成。
4. 在 GitHub 仓库 **Settings → Pages** 中选择 **Deploy from a branch**，分支选 `main`、目录选 `/docs`。
5. 如需手动发布，也可在 GitHub Releases 中直接上传 `docs/koreader/kavitabooks-koreader-plugin.zip` 和 `docs/koreader/latest.json`。

如果以后修改仓库名，GitHub Pages 的默认地址也会变化；需要同步修改 `kavitabooks.koplugin/kbupdate.lua` 中的 `DEFAULT_MANIFEST_URL`，重新运行发布脚本并推送新版本，旧版本客户端需要手动安装一次新包才能切换到新更新地址。

## 许可

本项目采用 [GNU AGPL v3.0 or later](LICENSE) 许可。

第三方组件与参考实现保留其各自许可；本项目不包含 Kavita 或 KOReader 的源代码。
