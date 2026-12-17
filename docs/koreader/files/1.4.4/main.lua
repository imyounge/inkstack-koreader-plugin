--[[--
Kavita Books — 在 KOReader 里浏览 Kavita OPDS 书架（封面网格），点开自动下载并打开阅读。
路线 A：只用官方插件入口（addToMainMenu / Dispatcher / ReaderUI），不改 KOReader 内核。
--]]--

local ButtonDialog = require("ui/widget/buttondialog")
local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local Device = require("device")
local Dispatcher = require("dispatcher")
local InfoMessage = require("ui/widget/infomessage")
local MultiInputDialog = require("ui/widget/multiinputdialog")
local NetworkMgr = require("ui/network/manager")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local socket = require("socket")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local kbapi = require("kbapi")
local kbcover = require("kbcover")
local kbopds = require("kbopds")
local kbpages = require("kbpages")
local kbsettings = require("kbsettings")
local kbstats = require("kbstats")
local kbupdate = require("kbupdate")

local PLUGIN_VERSION = "1.4.4"

local TAB_ICON_NAME = "kavita_bookshelf"

-- 将自定义顶栏图标复制到 KOReader 数据目录的 icons/ 下（IconWidget 只从该目录和内置图标目录加载）
local function installTabIcon(plugin_path)
    if not plugin_path or plugin_path == "" then return false end
    local ok, res = pcall(function()
        local icons_dir = DataStorage:getDataDir() .. "/icons"
        local src_path = plugin_path .. "/icons/" .. TAB_ICON_NAME .. ".svg"
        local dst_path = icons_dir .. "/" .. TAB_ICON_NAME .. ".svg"
        local src = io.open(src_path, "rb")
        if not src then return false end
        local content = src:read("*a")
        src:close()
        if not content or #content == 0 then return false end
        local existing = io.open(dst_path, "rb")
        if existing then
            local old = existing:read("*a")
            existing:close()
            if old == content then return true end
        end
        if lfs.attributes(icons_dir, "mode") ~= "directory" then lfs.mkdir(icons_dir) end
        -- 先写临时文件再原子替换，避免更新/断电时留下半截 SVG
        local tmp_path = dst_path .. ".tmp"
        local dst = io.open(tmp_path, "wb")
        if not dst then return false end
        local wok = dst:write(content)
        dst:close()
        if not wok then util.removeFile(tmp_path); return false end
        local renamed = os.rename(tmp_path, dst_path)
        if not renamed then
            os.remove(dst_path)
            renamed = os.rename(tmp_path, dst_path)
        end
        if not renamed then util.removeFile(tmp_path); return false end
        return true
    end)
    return ok and res and true or false
end

local KavitaBooks = WidgetContainer:extend{
    name = "kavitabooks",
    is_doc_only = false,
}

function KavitaBooks:getPluginVersion()
    return PLUGIN_VERSION
end

function KavitaBooks:onDispatcherRegisterActions()
    Dispatcher:registerAction("kavitabooks_show", {
        category = "none",
        event = "ShowKavitaBookshelf",
        title = _("Kavita bookshelf"),
        filemanager = true,
    })
end

function KavitaBooks:init()
    logger.info("KavitaBooks: init", self.ui and self.ui.document and "reader" or "filemanager")
    -- 记录 ReaderUI 打开的书文件：用于区分「从 Kavita 打开的书」与用户从别处打开的另一本书
    if self.ui and self.ui.document then
        local ok_file, doc_file = pcall(function() return self.ui.document.file end)
        if ok_file and doc_file then
            pcall(function() kbpages.noteReaderDocumentOpened(doc_file) end)
        end
        self:installEndOfBookHook()
    end
    -- 启动时清理上次中断下载/封面缓存残留的 .part/.tmp（只删临时文件，不影响已下载书籍）
    pcall(function() kbpages.cleanupStaleTempFiles() end)
    -- 清理上次自更新中断留下的 .update 临时目录（只动插件目录内固定隐藏目录）
    pcall(function() kbupdate.cleanup() end)
    if installTabIcon(self.path) then
        self._tab_icon_ready = true
    end
    self:onDispatcherRegisterActions()
    if self.ui.menu and self.ui.menu.registerToMainMenu then
        self.ui.menu:registerToMainMenu(self)
    end
    -- 开发/自动化测试用：设置 KAVITA_DEV_AUTOSHOW=1 启动后自动打开书架（每个进程只触发一次，
    -- 避免打开书籍退出后 FileManager 重新初始化时再次触发测试序列）
    if os.getenv("KAVITA_DEV_AUTOSHOW") == "1" and not self.ui.document
            and not package.loaded["kavitabooks_dev_autoshow_started"] then
        package.loaded["kavitabooks_dev_autoshow_started"] = true
        UIManager:scheduleIn(1.5, function()
            self:showBookshelf()
        end)
        local dev_auto = os.getenv("KAVITA_DEV_AUTO")
        if dev_auto and dev_auto ~= "" then
            UIManager:scheduleIn(4.5, function()
                kbpages.devAuto(self, dev_auto)
            end)
        end
    end
end

-- 文末事件优先接管：ReaderStatus 在 ReaderUI 中排在插件之前，
-- 如果不先拦截，当 KOReader 设置为「文末打开下一个文件」时会直接按文件夹相邻文件跳转，
-- 抢在 Kavita 的「下一话」判断之前执行。这里只包装当前 ReaderUI 实例，不改内核文件。
function KavitaBooks:installEndOfBookHook()
    local ui = self.ui
    if not (ui and ui.document) then return end
    local rs = ui.status or (ui.readerstatus)
    if not rs or rs._kavitabooks_end_hooked then return end
    local orig = rs.onEndOfBook
    rs.onEndOfBook = function(rs_self, ...)
        local ok, handled = pcall(function() return kbpages.handleEndOfBook(self) end)
        if ok and handled then return true end
        if orig then return orig(rs_self, ...) end
    end
    rs._kavitabooks_end_hooked = true
    logger.dbg("KavitaBooks: EndOfBook hook installed")
end

-- 在 F1 菜单顶栏注册独立的 Kavita 图标 tab（类似内置的文件/历史/搜索图标）。
-- 只通过官方菜单构建流程（menu_items + 菜单顺序表）注入，不改 KOReader 任何文件；
-- 若当前 KOReader 版本的菜单顺序表结构不符合预期，则回退到旧行为：在「搜索」标签里放一个菜单项。
local function register_kavita_menu_tab(menu_items)
    local ok, order = pcall(require, "ui/elements/filemanager_menu_order")
    if not ok or type(order) ~= "table" then return false end
    local tabs = order["KOMenu:menu_buttons"]
    if type(tabs) ~= "table" then return false end
    -- 防止重复插入（菜单重建时会再次调用 addToMainMenu）
    local already = false
    for _, id in ipairs(tabs) do
        if id == "kavitabooks_tab" then already = true break end
    end
    if not already then
        -- 插在「主菜单」图标之前（文件 / 设置 / 工具 / 搜索 / Kavita / 主菜单）
        local pos = #tabs + 1
        for i, id in ipairs(tabs) do
            if id == "main" then pos = i break end
        end
        table.insert(tabs, pos, "kavitabooks_tab")
    end
    -- 空子菜单表：让菜单构建器把这个 id 视为一级标签页（与内置「最近打开的书」标签同样的结构）
    if type(order["kavitabooks_tab"]) ~= "table" then
        order["kavitabooks_tab"] = {}
    end
    return true
end

function KavitaBooks:addToMainMenu(menu_items)
    logger.dbg("KavitaBooks: addToMainMenu", self.ui.document and "reader" or "filemanager")
    if self.ui.document then return end
    local close_then_show = function()
        if self.ui.menu and self.ui.menu.onCloseFileManagerMenu then
            self.ui.menu:onCloseFileManagerMenu()
        end
        self:showBookshelf()
    end
    if register_kavita_menu_tab(menu_items) then
        -- 独立顶栏图标入口：点击图标直接打开 Kavita 书架（与「最近打开的书」图标同样的行为）
        if not self._tab_icon_ready and installTabIcon(self.path) then
            self._tab_icon_ready = true
        end
        menu_items.kavitabooks_tab = {
            icon = self._tab_icon_ready and TAB_ICON_NAME or "bookmark",
            remember = false,
            callback = close_then_show,
        }
    else
        -- 回退：顶栏注入不可用时，只在「搜索」标签下提供文字入口
        menu_items.kavitabooks = {
            text = kbsettings.getShelfName(),
            sorting_hint = "search",
            callback = close_then_show,
        }
    end
end

function KavitaBooks:onShowKavitaBookshelf()
    self:showBookshelf()
    return true
end

function KavitaBooks:showBookshelf()
    logger.info("KavitaBooks: showBookshelf")
    kbpages.openBookshelf(self)
    self:scheduleAutoUpdateCheck()
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- 设置页按钮单行展示用：过长的路径从中间省略，避免把按钮文字挤出屏幕（只影响显示，不改设置值）
local function shorten_middle(text, max_chars)
    text = tostring(text or "")
    local chars = util.splitToChars(text)
    max_chars = max_chars or 44
    if #chars <= max_chars then return text end
    local keep = math.max(4, max_chars - 1)
    local head = math.floor(keep * 0.45)
    local tail = keep - head
    return table.concat(chars, "", 1, head) .. "…" .. table.concat(chars, "", #chars - tail + 1, #chars)
end

local function validate_connection(server, key)
    if server == "" then return _("请填写服务器地址") end
    if #server > 2048 or server:find("[%s\"'<>]") then
        return _("服务器地址格式不正确")
    end
    local scheme = server:match("^(%a[%w+.-]*)://")
    if scheme and scheme:lower() ~= "http" and scheme:lower() ~= "https" then
        return _("服务器地址仅支持 http:// 或 https://")
    end
    if key == "" then return _("请填写 API Key") end
    if #key > 512 or key:find("%s") then return _("API Key 格式不正确（不能包含空格）") end
    return nil
end

local function validate_download_dir(dir)
    if dir ~= "" then
        if #dir > 1024 then return _("下载目录路径过长（最多 1024 字节）") end
        if dir:sub(1, 1) ~= "/" then
            return _("下载目录需为绝对路径（以 / 开头）；留空则使用默认目录")
        end
        if dir == "/" then return _("下载目录不能是根目录 /") end
        if not kbsettings.isValidDownloadDir(dir) then
            return _("下载目录不能包含 . 或 .. 路径段")
        end
    end
    return nil
end

function KavitaBooks:resetDataClients()
    kbopds.resetClient()
    kbapi.resetClient()
    kbpages._home_cache = nil
    kbpages._lib_cache = {}
end

function KavitaBooks:clearViewCaches()
    kbpages._home_cache = nil
    kbpages._lib_cache = {}
end

-- 设置页：REST 状态文案（不触发自动探测；未探测时显示“未检测”，由“重新检测”触发）
local function rest_status_text()
    if not kbsettings.getApiEnhanced() then
        return _("仅 OPDS")
    end
    if kbapi._probed == nil then
        return _("未检测")
    end
    local st = kbapi.status_info(false)
    if st.state == "available" then
        return _("可用")
    end
    return T(_("不可用：%1"), (st.err and st.err ~= "") and st.err or _("未知错误"))
end

-- 服务器与 API Key 编辑
function KavitaBooks:showConnectionDialog(on_saved)
    local dialog
    dialog = MultiInputDialog:new{
        title = _("服务器与 API Key"),
        fields = {
            {
                description = _("服务器地址"),
                text = kbsettings.getServer(),
                hint = "https://kavita.example.com",
            },
            {
                description = _("API Key（Kavita 个人资料 → API Key）"),
                text = kbsettings.getApiKey(),
                text_type = "password",
            },
        },
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
                {
                    text = _("保存"),
                    callback = function()
                        local fields = dialog:getFields()
                        local server = trim(fields[1] or "")
                        local key = trim(fields[2] or "")
                        local verr = validate_connection(server, key)
                        if verr then
                            UIManager:show(InfoMessage:new{ text = verr, timeout = 4 })
                            return
                        end
                        kbsettings.setServer(server)
                        kbsettings.setApiKey(key)
                        self:resetDataClients()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- 下载目录编辑
function KavitaBooks:showDownloadDirDialog(on_saved)
    local dialog
    dialog = MultiInputDialog:new{
        title = _("下载目录"),
        fields = {
            {
                description = _("下载目录（留空使用默认：koreader/kavita）"),
                text = kbsettings.getDownloadDir(),
                hint = _("绝对路径，例如 /mnt/us/documents/Kavita"),
            },
        },
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
                {
                    text = _("保存"),
                    callback = function()
                        local fields = dialog:getFields()
                        local dir = trim(fields[1] or "")
                        local verr = validate_download_dir(dir)
                        if verr then
                            UIManager:show(InfoMessage:new{ text = verr, timeout = 4 })
                            return
                        end
                        if dir ~= "" then
                            util.makePath(dir)
                            if lfs.attributes(dir, "mode") ~= "directory" then
                                UIManager:show(InfoMessage:new{
                                    text = _("无法创建下载目录：") .. dir,
                                    timeout = 4,
                                })
                                return
                            end
                        end
                        kbsettings.setDownloadDir(dir)
                        self:clearViewCaches()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- 书架显示名称编辑（留空恢复默认）
function KavitaBooks:showShelfNameDialog(on_saved)
    local dialog
    dialog = MultiInputDialog:new{
        title = _("书架名称"),
        fields = {
            {
                description = T(_("显示在顶部，留空恢复默认「%1」"), kbsettings.getDefaultShelfName()),
                text = kbsettings.getShelfName(),
                hint = _("例如：我的书架"),
            },
        },
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
                {
                    text = _("保存"),
                    callback = function()
                        local fields = dialog:getFields()
                        local name = trim(fields[1] or "")
                        if #util.splitToChars(name) > 24 then
                            UIManager:show(InfoMessage:new{
                                text = _("书架名称最多 24 个字"),
                                timeout = 4,
                            })
                            return
                        end
                        kbsettings.setShelfName(name)
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- 阅读目标编辑（daily 分钟 / yearly 本）
function KavitaBooks:showStatsGoalDialog(kind, on_saved)
    local is_daily = kind == "daily"
    local current = is_daily and kbstats.getDailyGoalMinutes() or kbstats.getYearlyGoalBooks()
    local dialog
    dialog = MultiInputDialog:new{
        title = is_daily and _("每日阅读目标") or _("年度阅读目标"),
        fields = {
            {
                description = is_daily and _("每天阅读分钟（1–600，留空或 0 关闭）") or _("今年读完本数（1–999，留空或 0 关闭）"),
                text = current and tostring(current) or "",
                hint = _("留空表示不设目标"),
            },
        },
        buttons = {
            {
                {
                    text = _("取消"),
                    id = "close",
                    callback = function()
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
                {
                    text = _("保存"),
                    callback = function()
                        local fields = dialog:getFields()
                        local raw = trim(fields[1] or "")
                        local n = tonumber(raw)
                        if raw == "" or n == 0 then
                            if is_daily then
                                kbstats.setDailyGoalMinutes(nil)
                            else
                                kbstats.setYearlyGoalBooks(nil)
                            end
                        else
                            if not n or n < 1 or n > (is_daily and 600 or 999) or n ~= math.floor(n) then
                                UIManager:show(InfoMessage:new{
                                    text = is_daily and _("请输入 1–600 的整数，或留空不设目标") or _("请输入 1–999 的整数，或留空不设目标"),
                                    timeout = 4,
                                })
                                return
                            end
                            if is_daily then
                                kbstats.setDailyGoalMinutes(n)
                            else
                                kbstats.setYearlyGoalBooks(n)
                            end
                        end
                        UIManager:close(dialog)
                        if on_saved then UIManager:nextTick(on_saved) end
                    end,
                },
            },
        },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

-- 阅读进度同步（kosync）说明（设置页 & 书架菜单共用）
function KavitaBooks:showKosyncHelp(on_back)
    local server = kbsettings.getServer()
    if server == "" then server = "https://kavita.example.com" end
    local sync_url = server .. "/api/koreader/<API Key>"
    UIManager:show(TextViewer:new{
        title = _("阅读进度同步（kosync）"),
        text = T(_([[
Kavita 书架本身只负责下载与打开文件，阅读进度同步请使用 KOReader 自带的 kosync 插件（Progress sync）：

1. 打开任意一本书 → 顶部菜单（或 F1）→ 工具 → Progress sync（进度同步）
2. 打开「Custom sync server」并填写：
   %1
   （把 <API Key> 换成 Kavita 个人资料里的 API Key）
3. 用户名 / 密码：填任意非空内容即可（Kavita 用地址里的 API Key 识别账号）
4. 之后打开同一本书会自动拉取进度；阅读中会定时推送进度

说明：同一个 Kavita 账号在手机、Kindle、电脑上的 KOReader 都可共用进度。]]), sync_url),
        close_callback = function()
            if on_back then on_back() end
        end,
    })
end

function KavitaBooks:showAboutDialog(on_back)
    UIManager:show(TextViewer:new{
        title = _("安全说明 / 关于"),
        text = T(_([[
Kavita Books · KOReader 插件 v%1

数据源：Kavita OPDS + 可选 REST API（关闭或不可用时自动回退 OPDS）。
本地排序：智能排序会综合本地已下载文件、KOReader 阅读进度与最近阅读/添加时间；REST 可用时补充服务端阅读进度与时间。

安全说明：
• API Key 仅保存在本机 KOReader 的 settings/kavitabooks.lua（明文文件，请保护好设备），不会写入日志、封面缓存文件名或插件压缩包。
• 请求 API 与封面时 API Key 仅通过请求头发送给配置的同一个 Kavita 服务器；带 Key 的请求不会跟随跨域/跨端口重定向，也不会降级到明文 HTTP。
• 封面缓存文件名只使用 library / series / chapter ID 或不含 Key 的哈希，不包含 API Key。
• 删除本地下载只删除本机文件及其阅读 sidecar（进度/书签），不会调用 Kavita 服务端的删除接口。
• 清除封面缓存 / 清理临时文件只影响本机缓存，下次浏览会自动重新下载或生成。

插件更新：
• 设置页可手动「检查更新」；默认打开书架时每 24 小时最多自动检查一次（可在设置页关闭），只提示不自动覆盖。
• 更新包从 HTTPS 更新源下载到插件目录内临时目录，逐文件校验大小与 SHA-256，全部通过后才替换插件文件；取消/失败会清理临时文件且不改动现有插件。
• 更新只替换 kavitabooks.koplugin 自身文件，不发送 API Key，不影响 KOReader 设置、阅读进度与已下载书籍；更新后需要重启 KOReader 生效。

本插件不修改 KOReader 内核，不使用 SimpleUI 式接管，所有界面均通过官方 Widget 与入口实现。]]), PLUGIN_VERSION),
        close_callback = function()
            if on_back then on_back() end
        end,
    })
end

-- 确认清除全部本地下载
function KavitaBooks:confirmClearLocalDownloads(on_done)
    local stats = kbpages.downloadStats()
    if stats.files == 0 then
        UIManager:show(InfoMessage:new{ text = _("本机没有已下载的文件"), timeout = 3 })
        return
    end
    local dlg
    dlg = ConfirmBox:new{
        text = T(_("将删除本机已下载的 %1 个文件（共 %2，不影响 Kavita 服务器），确定？"),
            stats.files, kbpages.humanSize(stats.bytes)),
        ok_text = _("删除"),
        ok_callback = function()
            UIManager:close(dlg)
            kbpages._dev_last_confirm = nil
            local removed, freed = kbpages.clearAllLocalDownloads()
            self:clearViewCaches()
            UIManager:show(InfoMessage:new{
                text = T(_("已清除 %1 个本地文件（%2）"), removed, kbpages.humanSize(freed)),
                timeout = 3,
            })
            if on_done then on_done(removed) end
        end,
        cancel_text = _("取消"),
        cancel_callback = function()
            kbpages._dev_last_confirm = nil
            UIManager:close(dlg)
        end,
    }
    kbpages._dev_last_confirm = dlg
    UIManager:show(dlg)
end

-- 本机存储子页：下载统计 / 清除本地下载 / 清除封面缓存 / 清理残留临时文件
function KavitaBooks:showStorageDialog(on_back)
    local dialog
    local function show()
        local stats = kbpages.downloadStats()
        local buttons = {
            {
                {
                    text = T(_("已下载：%1 个文件 · %2"), stats.files, kbpages.humanSize(stats.bytes)),
                    enabled = false,
                    callback = function() end,
                },
            },
            {
                {
                    text = T(_("当前下载目录：%1"), shorten_middle(stats.dir, 44)),
                    enabled = false,
                    callback = function() end,
                },
            },
            {
                {
                    text = T(_("残留临时文件：%1 个（.part / .tmp）"), stats.temp),
                    enabled = false,
                    callback = function() end,
                },
            },
            {
                {
                    text = _("清除全部本地下载"),
                    enabled = stats.files > 0,
                    callback = function()
                        self:confirmClearLocalDownloads(function()
                            UIManager:close(dialog)
                            show()
                        end)
                    end,
                },
            },
            {
                {
                    text = _("清除封面缓存"),
                    callback = function()
                        local n = kbcover.clearCache()
                        UIManager:show(InfoMessage:new{
                            text = T(_("已清除 %1 个封面缓存文件"), n),
                            timeout = 3,
                        })
                    end,
                },
            },
            {
                {
                    text = _("清理残留临时文件"),
                    enabled = stats.temp > 0,
                    callback = function()
                        local n = kbpages.cleanupStaleTempFiles()
                        UIManager:close(dialog)
                        show()
                        UIManager:show(InfoMessage:new{
                            text = T(_("已清理 %1 个残留临时文件"), n),
                            timeout = 3,
                        })
                    end,
                },
            },
            {
                {
                    text = _("返回"),
                    callback = function()
                        UIManager:close(dialog)
                        if on_back then on_back() end
                    end,
                },
            },
        }
        dialog = ButtonDialog:new{
            title = _("本机存储"),
            buttons = buttons,
        }
        UIManager:show(dialog)
    end
    show()
end

-- 插件检查更新 / 自更新（只替换插件自身文件，不修改 KOReader 内核与用户数据）
function KavitaBooks:showUpdateResultDialog(res, on_back)
    local manifest = res.manifest
    local notes = manifest.notes ~= "" and manifest.notes or _("（无更新说明）")
    local note_chars = util.splitToChars(notes)
    if #note_chars > 220 then
        notes = table.concat(note_chars, "", 1, 220) .. "…"
    end
    local date_text = manifest.published_at ~= "" and manifest.published_at:gsub("T", " "):sub(1, 16) or ""
    local date_line = date_text ~= "" and T(_("发布时间：%1"), date_text) or ""
    local text = T(_("发现新版本 v%1（当前 v%2）\n\n%3\n更新包：%4 个文件，约 %5\n\n更新内容：\n%6\n\n更新完成后需要重启 KOReader 生效；设置与已下载书籍不受影响。"),
        manifest.version, PLUGIN_VERSION, date_line, #manifest.files,
        kbpages.humanSize(manifest.total_size), notes)
    local dlg
    dlg = ConfirmBox:new{
        text = text,
        dismissable = false,
        ok_text = _("立即更新"),
        cancel_text = _("稍后"),
        ok_callback = function()
            kbsettings.setUpdateSkippedVersion("")
            UIManager:nextTick(function()
                self:runUpdate(res, on_back)
            end)
        end,
        cancel_callback = function()
            -- 记录「稍后」的版本，自动检查不再对同一版本反复弹窗；手动检查仍会提示
            kbsettings.setUpdateSkippedVersion(manifest.version)
            if on_back then UIManager:nextTick(on_back) end
        end,
    }
    self._dev_update_dialog = dlg
    UIManager:show(dlg)
    if kbpages.waitEpdc then kbpages.waitEpdc() end
    UIManager:forceRePaint()
end

function KavitaBooks:showUpdateDialog(on_back)
    local function back()
        if on_back then UIManager:nextTick(on_back) end
    end
    NetworkMgr:runWhenConnected(function()
        local busy = InfoMessage:new{ text = _("正在检查更新…"), timeout = nil }
        UIManager:show(busy)
        if kbpages.waitEpdc then kbpages.waitEpdc() end
        UIManager:forceRePaint()
        local res, err = kbupdate.check(PLUGIN_VERSION)
        UIManager:close(busy)
        if kbpages.waitEpdc then kbpages.waitEpdc() end
        UIManager:forceRePaint()
        if not res then
            local dlg
            dlg = ConfirmBox:new{
                text = T(_("检查更新失败：%1"), tostring(err or _("未知错误"))),
                ok_text = _("重试"),
                cancel_text = _("关闭"),
                ok_callback = function()
                    UIManager:nextTick(function() self:showUpdateDialog(on_back) end)
                end,
                cancel_callback = back,
            }
            self._dev_update_dialog = dlg
            UIManager:show(dlg)
            return
        end
        kbsettings.setUpdateLastCheck(os.time())
        if not res.newer then
            local dlg
            dlg = ConfirmBox:new{
                text = T(_("已是最新版本（v%1）"), PLUGIN_VERSION),
                no_ok_button = true,
                cancel_text = _("关闭"),
                cancel_callback = back,
            }
            self._dev_update_dialog = dlg
            UIManager:show(dlg)
            return
        end
        self:showUpdateResultDialog(res, on_back)
    end)
end

-- 打开书架时按 24 小时节流自动检查一次（默认开启；只提示，不自动覆盖）
function KavitaBooks:scheduleAutoUpdateCheck()
    if self._auto_update_check_scheduled then return end
    if not kbsettings.getUpdateAutoCheck() then return end
    if not kbsettings.isConfigured() then return end
    local last = kbsettings.getUpdateLastCheck()
    local now = os.time()
    if last > 0 and now - last < 24 * 3600 then return end
    if not NetworkMgr:isConnected() then return end
    self._auto_update_check_scheduled = true
    UIManager:scheduleIn(1.5, function()
        self._auto_update_check_scheduled = false
        if self.ui and self.ui.document then return end
        if not NetworkMgr:isConnected() then return end
        local res, err = kbupdate.check(PLUGIN_VERSION)
        if not res then
            logger.info("KavitaBooks: auto update check failed", tostring(err))
            return
        end
        kbsettings.setUpdateLastCheck(os.time())
        if not res.newer then return end
        if kbsettings.getUpdateSkippedVersion() == res.manifest.version then return end
        self:showUpdateResultDialog(res, nil)
    end)
end

function KavitaBooks:runUpdate(res, on_back)
    if not res or not res.manifest then return end
    local manifest = res.manifest
    local total = manifest.total_size
    local toast = kbpages.showProgressToast(T(_("正在更新 v%1"), manifest.version), total, _("准备更新…"))
    local started = socket.gettime()
    local last_ui = -1
    local dumped = false
    local is_dev = os.getenv("KAVITA_DEV_AUTO") ~= nil
    local cancel_after = is_dev and tonumber(os.getenv("KAVITA_DEV_UPDATE_CANCEL_AFTER") or "") or nil
    local dump_at = is_dev and tonumber(os.getenv("KAVITA_DEV_UPDATE_DUMP_AT") or "") or nil
    local dump_path = is_dev and os.getenv("KAVITA_DEV_UPDATE_DUMP_PATH") or nil
    local on_progress = function(written, expected)
        if cancel_after and not toast.cancelled and (socket.gettime() - started) >= cancel_after then
            toast:cancel()
        end
        local now = socket.gettime()
        local need_dump = dump_at and dump_path and not dumped and expected > 0
            and written / expected >= dump_at
        if (last_ui < 0 or now - last_ui >= 0.3 or need_dump) and not toast.cancelled then
            last_ui = now
            toast:setProgress(written, expected)
            UIManager:forceRePaint()
        end
        if need_dump then
            dumped = true
            if kbpages.waitEpdc then kbpages.waitEpdc() end
            UIManager:setDirty("all", "full")
            UIManager:forceRePaint()
            pcall(function() Device.screen.bb:writePNG(dump_path) end)
            logger.info("KavitaBooks: devAuto update dump", dump_path)
        end
        if UIManager.drainInput then UIManager:drainInput() end
        if toast.cancelled then return false end
    end
    local ok, err = kbupdate.install(manifest, res.manifest_url, { on_progress = on_progress })
    toast:close()
    if kbpages.waitEpdc then kbpages.waitEpdc() end
    UIManager:forceRePaint()
    if not ok then
        if err == "cancelled" or toast.cancelled then
            logger.info("KavitaBooks: plugin update cancelled")
            UIManager:show(InfoMessage:new{ text = _("已取消更新，插件文件未改动"), timeout = 3 })
        else
            logger.warn("KavitaBooks: plugin update failed", err)
            UIManager:show(InfoMessage:new{
                text = T(_("更新失败：%1"), tostring(err or _("未知错误"))),
                timeout = 4,
            })
        end
        if on_back then UIManager:scheduleIn(3.2, function() on_back() end) end
        return
    end
    logger.info("KavitaBooks: plugin updated", manifest.version)
    UIManager:nextTick(function()
        local rok = pcall(function()
            if UIManager.askForRestart then
                UIManager:askForRestart(T(_("已更新到 v%1，重启 KOReader 后生效。"), manifest.version))
            else
                UIManager:show(ConfirmBox:new{
                    text = T(_("已更新到 v%1，请手动重启 KOReader 生效。"), manifest.version),
                    no_ok_button = true,
                    cancel_text = _("关闭"),
                })
            end
        end)
        if not rok then
            UIManager:show(ConfirmBox:new{
                text = T(_("已更新到 v%1，请手动重启 KOReader 生效。"), manifest.version),
                no_ok_button = true,
                cancel_text = _("关闭"),
            })
        end
    end)
end

-- 设置总览页
function KavitaBooks:showSettingsDialog(on_saved)
    local hub
    local function close_hub()
        if hub then UIManager:close(hub) end
    end
    local function reopen_hub()
        close_hub()
        self:showSettingsDialog(on_saved)
    end
    local function finish()
        close_hub()
        if on_saved then UIManager:nextTick(on_saved) end
    end
    local enabled = kbsettings.getApiEnhanced()
    local stats = kbpages.downloadStats()
    local buttons = {
        {
            {
                text = _("服务器与 API Key…"),
                callback = function()
                    close_hub()
                    self:showConnectionDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = T(_("下载目录：%1"), shorten_middle(stats.dir, 44)),
                callback = function()
                    close_hub()
                    self:showDownloadDirDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = T(_("书架名称：%1…"), kbsettings.getShelfName()),
                callback = function()
                    close_hub()
                    self:showShelfNameDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = _("阅读统计与目标…"),
                callback = function()
                    close_hub()
                    kbpages.showStats(self)
                end,
            },
        },
        {
            {
                text = T(_("首页显示阅读概览：%1"), kbsettings.getShowStatsHome() and _("开") or _("关")),
                callback = function()
                    kbsettings.setShowStatsHome(not kbsettings.getShowStatsHome())
                    reopen_hub()
                end,
            },
        },
        {
            {
                text = T(_("Kavita REST API（可选）：%1 · %2"),
                    enabled and _("开") or _("关"), rest_status_text()),
                callback = function()
                    kbsettings.setApiEnhanced(not enabled)
                    self:resetDataClients()
                    reopen_hub()
                end,
            },
        },
        {
            {
                text = _("重新检测 REST API"),
                enabled = enabled,
                callback = function()
                    close_hub()
                    NetworkMgr:runWhenConnected(function()
                        local busy = InfoMessage:new{ text = _("正在检测 Kavita REST API…"), timeout = nil }
                        UIManager:show(busy)
                        if kbpages.waitEpdc then kbpages.waitEpdc() end
                        UIManager:forceRePaint()
                        local ok, err = kbapi.probe(true)
                        UIManager:close(busy)
                        local msg
                        if ok then
                            msg = _("Kavita REST API 可用")
                        else
                            msg = T(_("Kavita REST API 不可用：%1"), tostring(err or _("未知错误")))
                        end
                        UIManager:show(InfoMessage:new{ text = msg, timeout = 3 })
                        self:showSettingsDialog(on_saved)
                    end)
                end,
            },
        },
        {
            {
                text = T(_("检查更新（当前 v%1）…"), PLUGIN_VERSION),
                callback = function()
                    close_hub()
                    self:showUpdateDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = T(_("自动检查更新：%1"), kbsettings.getUpdateAutoCheck() and _("开") or _("关")),
                callback = function()
                    kbsettings.setUpdateAutoCheck(not kbsettings.getUpdateAutoCheck())
                    reopen_hub()
                end,
            },
        },
        {
            {
                text = T(_("退出书籍后返回书架：%1"), kbsettings.getReturnToBookshelf() and _("开") or _("关")),
                callback = function()
                    kbsettings.setReturnToBookshelf(not kbsettings.getReturnToBookshelf())
                    if not kbsettings.getReturnToBookshelf() then
                        pcall(function() kbpages.clearReturnState() end)
                    end
                    reopen_hub()
                end,
            },
        },
        {
            {
                text = T(_("本机存储（已下载 %1 个文件 · %2）…"), stats.files, kbpages.humanSize(stats.bytes)),
                callback = function()
                    close_hub()
                    self:showStorageDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = _("阅读进度同步（kosync）说明"),
                callback = function()
                    close_hub()
                    self:showKosyncHelp(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = _("安全说明 / 关于"),
                callback = function()
                    close_hub()
                    self:showAboutDialog(function() self:showSettingsDialog(on_saved) end)
                end,
            },
        },
        {
            {
                text = _("关闭"),
                callback = function() finish() end,
            },
        },
    }
    hub = ButtonDialog:new{
        title = T(_("%1设置"), kbsettings.getShelfName()),
        buttons = buttons,
    }
    UIManager:show(hub)
end

-- 关闭书籍时触发：若这本书是从 Kavita 书架打开的，稍后回到书架并恢复上次页面/位置。
-- 只监听 KOReader 标准事件，不改内核也不依赖 SimpleUI 私有实现；内部重载由 kbpages 侧过滤。
function KavitaBooks:onCloseDocument()
    if self.ui and self.ui.document then
        local file, progress
        local ok_file, doc_file = pcall(function() return self.ui.document.file end)
        if ok_file then file = doc_file end
        pcall(function()
            if self.ui.doc_settings and self.ui.doc_settings.readSetting then
                progress = self.ui.doc_settings:readSetting("percent_finished")
            end
        end)
        pcall(function() kbpages.noteReaderClosed(file, progress) end)
        pcall(function() kbpages.handleDocumentClosed(file) end)
    end
end

function KavitaBooks:onReaderReady()
    if self.ui and self.ui.document then
        pcall(function() kbpages.noteReaderReady(self) end)
    end
end

function KavitaBooks:onPageUpdate()
    pcall(function() kbpages.noteReaderActivity() end)
end

-- 读完一话（翻到文末后再翻页）时触发：从 Kavita 系列打开的书弹出「退出 / 接着下一话」
function KavitaBooks:onEndOfBook()
    if self.ui and self.ui.document then
        local handled = false
        local ok, result = pcall(function() return kbpages.handleEndOfBook(self) end)
        if ok then handled = result and true or false end
        if handled then return true end
    end
end

function KavitaBooks:onFlushSettings()
    kbsettings.flush()
    kbstats.flush()
end

return KavitaBooks