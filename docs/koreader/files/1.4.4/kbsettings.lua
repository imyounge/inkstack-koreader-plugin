--[[--
Kavita Books 设置存储（settings/kavitabooks.lua）
--]]--

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")
local logger = require("logger")

local kbsettings = {}

-- 不内置任何服务器地址：首次使用由用户在设置页填写（示例见 README）

local settings
local function get()
    if not settings then
        settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/kavitabooks.lua")
    end
    return settings
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function kbsettings.getServer()
    local s = trim(get():readSetting("server"))
    if s == "" then return "" end
    s = s:gsub("/+$", "")
    -- 用户可能只填了主机，不含协议；协议名统一小写
    if not s:match("^[Hh][Tt][Tt][Pp][Ss]?://") then
        s = "https://" .. s
    else
        s = s:gsub("^(%a+)://", function(scheme) return scheme:lower() .. "://" end, 1)
    end
    return s
end

function kbsettings.setServer(url)
    get():saveSetting("server", trim(url))
    get():flush()
end

function kbsettings.getApiKey()
    return trim(get():readSetting("api_key"))
end

function kbsettings.setApiKey(key)
    get():saveSetting("api_key", trim(key))
    get():flush()
end

-- 下载目录合法性：绝对路径、不能是根目录、不能包含 NUL 或 "." / ".." 路径段
function kbsettings.isValidDownloadDir(dir)
    if type(dir) ~= "string" or dir == "" then return false end
    if dir:sub(1, 1) ~= "/" or dir == "/" then return false end
    if dir:find("%z") then return false end
    for seg in dir:gmatch("[^/]+") do
        if seg == "." or seg == ".." then return false end
    end
    return true
end

function kbsettings.getDownloadDir()
    local default_dir = DataStorage:getDataDir() .. "/kavita"
    local d = trim(get():readSetting("download_dir"))
    if d == "" then return default_dir end
    d = d:gsub("/+$", "")
    -- 空串、相对路径、根目录或含 .. 的路径都回退默认目录，避免删除/清理越界
    if not kbsettings.isValidDownloadDir(d) then return default_dir end
    return d
end

function kbsettings.setDownloadDir(dir)
    get():saveSetting("download_dir", trim(dir))
    get():flush()
end

function kbsettings.isConfigured()
    return kbsettings.getServer() ~= "" and kbsettings.getApiKey() ~= ""
end

-- 可选 Kavita REST API 增强（默认开启：自动探测，失败静默回退 OPDS）
function kbsettings.getApiEnhanced()
    local v = get():readSetting("api_enhanced")
    if v == nil then return true end
    return v and true or false
end

function kbsettings.setApiEnhanced(on)
    get():saveSetting("api_enhanced", on and true or false)
    get():flush()
end

-- 视图模式：grid（封面网格）/ list（列表）
function kbsettings.getViewMode()
    local v = trim(get():readSetting("view_mode"))
    if v == "list" then return "list" end
    return "grid"
end

function kbsettings.setViewMode(v)
    get():saveSetting("view_mode", v == "list" and "list" or "grid")
    get():flush()
end

-- 排序模式：按界面上下文分别保存（home / library / series），默认 "default"
function kbsettings.getSortMode(context)
    local v = trim(get():readSetting("sort_" .. tostring(context or "home")))
    if v == "" then return "default" end
    return v
end

function kbsettings.setSortMode(context, v)
    get():saveSetting("sort_" .. tostring(context or "home"), trim(v) ~= "" and trim(v) or "default")
    get():flush()
end

-- 资料库自定义顺序：只保存稳定 key（"id:<id>" 或 "title:<库名>"），不保存 href / api key
function kbsettings.getLibraryOrder()
    local v = get():readSetting("library_order")
    local out = {}
    if type(v) == "table" then
        for _, k in ipairs(v) do
            if type(k) == "string" and k ~= "" and #k <= 256 then
                out[#out + 1] = k
            end
        end
    end
    return out
end

function kbsettings.setLibraryOrder(list)
    local clean = {}
    for _, k in ipairs(list or {}) do
        if type(k) == "string" and k ~= "" and #k <= 256 then
            clean[#clean + 1] = k
        end
    end
    get():saveSetting("library_order", clean)
    get():flush()
end

-- 退出书籍后自动返回 Kavita 书架（默认开；关闭后恢复 KOReader/SimpleUI 原有返回行为）
function kbsettings.getReturnToBookshelf()
    local v = get():readSetting("return_to_bookshelf")
    if v == nil then return true end
    return v and true or false
end

function kbsettings.setReturnToBookshelf(on)
    get():saveSetting("return_to_bookshelf", on and true or false)
    get():flush()
end

-- 插件更新：打开书架时自动检查（默认开；仅提示，不自动覆盖文件）
function kbsettings.getUpdateAutoCheck()
    local v = get():readSetting("update_auto_check")
    if v == nil then return true end
    return v and true or false
end

function kbsettings.setUpdateAutoCheck(on)
    get():saveSetting("update_auto_check", on and true or false)
    get():flush()
end

function kbsettings.getUpdateLastCheck()
    local v = tonumber(get():readSetting("update_last_check"))
    if not v or v < 0 then return 0 end
    return v
end

function kbsettings.setUpdateLastCheck(ts)
    get():saveSetting("update_last_check", tonumber(ts) or 0)
    get():flush()
end

-- 用户选择「稍后」的版本号：同一版本不重复弹提示（手动检查仍会显示）
function kbsettings.getUpdateSkippedVersion()
    return trim(get():readSetting("update_skipped_version"))
end

function kbsettings.setUpdateSkippedVersion(v)
    get():saveSetting("update_skipped_version", trim(v))
    get():flush()
end

-- 更新源清单地址覆盖（默认使用插件内置 HTTPS 地址；测试/自托管时可覆盖）
function kbsettings.getUpdateUrl()
    return trim(get():readSetting("update_url"))
end

function kbsettings.setUpdateUrl(url)
    get():saveSetting("update_url", trim(url))
    get():flush()
end

-- OPDS 根地址（含 api key）
function kbsettings.getOpdsBase()
    local key = kbsettings.getApiKey()
    if key == "" then return nil end
    return kbsettings.getServer() .. "/api/opds/" .. key
end

-- 书架显示名称（空或超长时回退默认；仅用于界面显示）
local DEFAULT_SHELF_NAME = "我的书架"
function kbsettings.getDefaultShelfName()
    return DEFAULT_SHELF_NAME
end

function kbsettings.getShelfName()
    local s = trim(get():readSetting("shelf_name"))
    if s == "" then return DEFAULT_SHELF_NAME end
    if #s > 96 then s = s:sub(1, 96) end
    return s
end

function kbsettings.setShelfName(name)
    local s = trim(name)
    if #s > 48 then s = s:sub(1, 48) end
    get():saveSetting("shelf_name", s)
    get():flush()
end

-- 首页顶部是否显示阅读概览（默认开）
function kbsettings.getShowStatsHome()
    local v = get():readSetting("show_stats_home")
    if v == nil then return true end
    return v and true or false
end

function kbsettings.setShowStatsHome(on)
    get():saveSetting("show_stats_home", on and true or false)
    get():flush()
end

-- 从 Kavita 系列打开的阅读上下文，用于 KOReader 重启后仍能识别「下一话」。
-- 只持久化安全字段：绝不保存 download_url / cover / href / api key。
local function clean_book_for_disk(b)
    if type(b) ~= "table" then return nil end
    local out = {}
    if type(b.text) == "string" then out.text = b.text:sub(1, 512) end
    if type(b.filename) == "string" then out.filename = b.filename:sub(1, 512) end
    if type(b.format) == "string" then out.format = b.format:sub(1, 16) end
    if type(b.mime) == "string" then out.mime = b.mime:sub(1, 128) end
    if type(b.size) == "number" then out.size = b.size end
    if type(b.pages) == "number" then out.pages = b.pages end
    if type(b.progress) == "number" then out.progress = b.progress end
    if type(b.is_continue) == "boolean" then out.is_continue = b.is_continue end
    return out
end

function kbsettings.setReadingSession(sess)
    if type(sess) ~= "table" or type(sess.path) ~= "string" or sess.path == "" then
        get():saveSetting("reading_session", nil)
        get():flush()
        return
    end
    local books = {}
    for _, b in ipairs(sess.books or {}) do
        local cb = clean_book_for_disk(b)
        if cb and (cb.filename or cb.text) then
            books[#books + 1] = cb
        end
    end
    if #books == 0 then
        get():saveSetting("reading_session", nil)
        get():flush()
        return
    end
    local clean = {
        path = sess.path:sub(1, 1024),
        series_title = type(sess.series_title) == "string" and sess.series_title:sub(1, 512) or "",
        series_id = (type(sess.series_id) == "string" or type(sess.series_id) == "number")
            and tostring(sess.series_id):sub(1, 64) or nil,
        index = tonumber(sess.index) or 1,
        label = type(sess.label) == "string" and sess.label:sub(1, 512) or "",
        books = books,
    }
    get():saveSetting("reading_session", clean)
    get():flush()
end

function kbsettings.getReadingSession()
    local v = get():readSetting("reading_session")
    if type(v) ~= "table" then return nil end
    if type(v.path) ~= "string" or v.path == "" then return nil end
    if type(v.books) ~= "table" or #v.books == 0 then return nil end
    return v
end

function kbsettings.clearReadingSession()
    get():saveSetting("reading_session", nil)
    get():flush()
end

-- 重置缓存（设置改变后调用）
function kbsettings.reload()
    settings = nil
end

function kbsettings.flush()
    if settings then settings:flush() end
end

logger.info("KavitaBooks: settings module loaded")
return kbsettings