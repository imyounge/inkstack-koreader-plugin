--[[--
Kavita 书架页面流程：首页（最近阅读 + 资料库）→ 库内系列网格 → 系列卷册列表 → 下载并打开
--]]--

local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local ButtonDialog = require("ui/widget/buttondialog")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox = require("ui/widget/confirmbox")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InfoMessage = require("ui/widget/infomessage")
local LineWidget = require("ui/widget/linewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local NetworkMgr = require("ui/network/manager")
local ProgressWidget = require("ui/widget/progresswidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TextViewer = require("ui/widget/textviewer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local socket = require("socket")
local util = require("util")
local _ = require("gettext")
local T = require("ffi/util").template

local KbGrid = require("kbgrid")
local kbapi = require("kbapi")
local kbcover = require("kbcover")
local kbdownload = require("kbdownload")
local kbopds = require("kbopds")
local kbsettings = require("kbsettings")
local kbstats = require("kbstats")
local kbupdate = require("kbupdate")

local kbpages = {}

local Screen = Device.screen
local function px(n) return Screen:scaleBySize(n) end
local function text_height_px(fs, bold)
    local tw = TextWidget:new{ text = "测Ag", face = Font:getFace("cfont", fs), bold = bold and true or false }
    local sz = tw:getSize()
    local h = sz.h
    if tw.free then tw:free() end
    return h
end
-- 与 kbgrid 相同的 EPDC 串行化保护：修改 Screen.bb 或立即 forceRePaint 前，等上一次墨水屏刷新扫描完成。
local function wait_epdc()
    if Device:hasEinkScreen() and Screen and Screen.refreshWaitForLast then
        Screen:refreshWaitForLast()
    end
end
kbpages.waitEpdc = wait_epdc

-- 记录本模块显示过的窗口，打开书前统一关闭
local open_widgets = {}
-- 记录当前打开过的 Kavita 页面栈（首页 → 资料库 → 卷册），用于退出书籍后恢复原页面/位置
local view_stack = {}
-- 从 Kavita 打开书籍后的返回上下文（仅内存态；重启 KOReader 自动失效）
local return_state = nil
local return_seq = 0
-- 当前从 Kavita 系列打开的阅读上下文（系列、卷册顺序、当前卷册）；用于读完一话后判断下一话
local reading_session = nil
-- 读完一话弹窗（仅内存态，避免重复弹出）
local end_prompt_widget = nil
local end_prompt_actions = nil
-- 打开书籍的过渡状态：ReaderUI 真正显示前保留书架页面，避免露出底层 SimpleUI/FileManager
local pending_open = nil
local pending_open_seq = 0
local persist_reading_session
local restore_reading_session_for_file
local refresh_session_books

-- 从 series_item 中提取可安全持久化的数字系列 id（绝不保存带 API Key 的 href）
local function extract_series_id(series_item)
    if type(series_item) ~= "table" then return nil end
    local href = series_item.href
    if type(href) == "string" then
        local tail = href:match("/(%d+)/?$")
        if tail then return tail end
    end
    local id = series_item.id
    if type(id) == "number" then return tostring(id) end
    if type(id) == "string" then
        if id:match("^%d+$") then return id end
        local tail = id:match("(%d+)$")
        if tail then return tail end
    end
    return nil
end

local function remember(widget)
    table.insert(open_widgets, widget)
    return widget
end

local function show_busy(text)
    local info = InfoMessage:new{ text = text, timeout = nil }
    UIManager:show(info)
    wait_epdc()
    UIManager:forceRePaint()
    return info
end

local function close_busy(info)
    if info then UIManager:close(info) end
end

local function show_error(err, prefix)
    UIManager:show(InfoMessage:new{
        text = (prefix or _("操作失败")) .. "\n" .. tostring(err or _("未知错误")),
        timeout = 5,
    })
end

function kbpages.closeAll()
    -- 后开的先关
    for i = #open_widgets, 1, -1 do
        local w = open_widgets[i]
        open_widgets[i] = nil
        if w then
            pcall(function()
                if UIManager.isWidgetExisted and UIManager:isWidgetExisted(w) then
                    UIManager:close(w)
                else
                    UIManager:close(w)
                end
            end)
        end
    end
    view_stack = {}
end

local function forget(widget)
    for i = #open_widgets, 1, -1 do
        if open_widgets[i] == widget then
            table.remove(open_widgets, i)
            break
        end
    end
    for i = #view_stack, 1, -1 do
        if view_stack[i].widget == widget then
            table.remove(view_stack, i)
        end
    end
end

local function push_view(entry)
    table.insert(view_stack, entry)
end

local function grid_scroll_ratio(widget)
    local sc = widget and widget.scroll
    local max = sc and sc._max_scroll_offset_y or 0
    if max and max > 0 then
        local ratio = (sc._scroll_offset_y or 0) / max
        if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
        return ratio
    end
    return 0
end

local function widget_alive(widget)
    if not widget or widget._closing then return false end
    if UIManager.isWidgetShown then
        local ok, shown = pcall(UIManager.isWidgetShown, UIManager, widget)
        if ok and not shown then return false end
    end
    return true
end

-- 捕获当前 Kavita 页面栈（只保留数据，不保留窗口引用；窗口在打开书前会被 closeAll 关闭）
local function capture_view_snapshot()
    local snapshot = {}
    for _, v in ipairs(view_stack) do
        local w = v.widget
        if widget_alive(w) then
            if v.kind == "home" then
                snapshot[#snapshot + 1] = {
                    kind = "home",
                    scroll = grid_scroll_ratio(w),
                }
            elseif v.kind == "library" and v.library then
                snapshot[#snapshot + 1] = {
                    kind = "library",
                    library = v.library,
                    libraries = v.libraries,
                    scroll = grid_scroll_ratio(w),
                }
            elseif v.kind == "series" and v.series_item and v.books then
                local is_menu = w.onGotoPage ~= nil
                snapshot[#snapshot + 1] = {
                    kind = "series",
                    title = v.title,
                    series_item = v.series_item,
                    books = v.books,
                    page = is_menu and w.page or nil,
                    scroll = (not is_menu) and grid_scroll_ratio(w) or 0,
                }
            end
        end
    end
    return snapshot
end
kbpages.captureViewSnapshot = capture_view_snapshot

-- 在 openLocalFile 前调用：记住来源页面与文件，等 CloseDocument 后恢复
local function describe_snapshot(snapshot)
    local parts = {}
    for _, v in ipairs(snapshot or {}) do
        local s = tostring(v.kind)
        if v.scroll and v.scroll > 0 then s = s .. string.format("@%.2f", v.scroll) end
        if v.page and v.page > 1 then s = s .. "#p" .. tostring(v.page) end
        parts[#parts + 1] = s
    end
    return table.concat(parts, ">")
end

function kbpages.beginOpeningBook(plugin, path)
    if not kbsettings.getReturnToBookshelf() then
        return_state = nil
        return
    end
    return_seq = return_seq + 1
    local snapshot = capture_view_snapshot()
    return_state = {
        seq = return_seq,
        file = path,
        snapshot = snapshot,
        opened = false,
        closed_seq = 0,
    }
    logger.info("KavitaBooks: prepared return snapshot", tostring(#snapshot), describe_snapshot(snapshot), tostring(path))
end

function kbpages.clearReturnState()
    return_state = nil
end

function kbpages.getReturnStateDebug()
    if not return_state then return "none" end
    return "file=" .. tostring(return_state.file)
        .. " opened=" .. tostring(return_state.opened)
        .. " views=" .. tostring(#(return_state.snapshot or {}))
        .. " closed=" .. tostring(return_state.closed_seq or 0)
end

-- ReaderUI 插件实例 init 时调用：忽略内部重载（同一文件），但用户在别处换了另一本书则清掉返回状态
function kbpages.noteReaderDocumentOpened(file)
    -- 即使不是从书架直接打开（例如 KOReader 重启后从历史记录进入），也恢复上次的系列上下文
    if file and file ~= "" then
        restore_reading_session_for_file(file)
    end
    local st = return_state
    if not st then return end
    if file and st.file and file ~= st.file then
        logger.info("KavitaBooks: return state cleared (other document opened)")
        return_state = nil
        return
    end
    st.opened = true
end

function kbpages.noteReaderReady(plugin)
    local ui = plugin and plugin.ui
    if not (ui and ui.document) then return end
    local okf, file = pcall(function() return ui.document.file end)
    if not okf or not file then return end
    local sess = restore_reading_session_for_file(file)
    if sess then
        kbstats.startReading(file, {
            series = sess.series_title,
            series_id = sess.series_id,
            title = sess.label or (sess.book and sess.book.text) or "",
        })
    end
end

function kbpages.noteReaderActivity()
    kbstats.touchReading()
end

-- 关闭阅读器时停止计时；如果进度已到 99% 也记入今年读完
function kbpages.noteReaderClosed(closed_file, progress)
    kbstats.stopReading(closed_file)
    if closed_file and progress and tonumber(progress) and tonumber(progress) >= 0.99 then
        local sess = reading_session
        if sess and sess.path == closed_file then
            kbstats.recordFinished(closed_file, {
                title = sess.label or (sess.book and sess.book.text) or "",
                series = sess.series_title,
                series_id = sess.series_id,
            })
        end
    end
end

-- 按快照依次重建页面栈：首页→资料库→卷册；上层关闭后自然露出下层
local function restore_view_stack(plugin, snapshot, idx, parent_grid)
    snapshot = snapshot or {}
    idx = idx or 1
    local snap = snapshot[idx]
    if not snap then return end
    local function proceed(widget)
        restore_view_stack(plugin, snapshot, idx + 1, widget or parent_grid)
    end
    if snap.kind == "home" then
        kbpages.showHome(plugin, {
            use_cache = true,
            initial_scroll = snap.scroll,
            on_shown = proceed,
        })
    elseif snap.kind == "library" and snap.library then
        kbpages.showLibrary(plugin, parent_grid, snap.library, snap.libraries or { snap.library }, snap.scroll, {
            use_cache = true,
            on_shown = proceed,
        })
    elseif snap.kind == "series" and snap.series_item and snap.books then
        kbpages.showSeriesMenu(plugin, snap.title or snap.series_item.text or _("系列"), snap.series_item, snap.books, {
            grid = parent_grid,
            initial_page = snap.page,
            initial_scroll = snap.scroll,
            on_shown = proceed,
        })
    else
        proceed(parent_grid)
    end
end

local function chapter_display_title(series_title, raw)
    local s = tostring(raw or "")
    local prefix = series_title and (series_title .. " - ") or nil
    if prefix and s:sub(1, #prefix) == prefix then
        s = s:sub(#prefix + 1):gsub("^%s+", "")
    end
    return s
end

local function shorten_chars(text, max_chars)
    local s = tostring(text or "")
    local chars = util.splitToChars(s)
    if #chars <= max_chars then return s end
    return table.concat(chars, "", 1, math.max(1, max_chars - 1)) .. "…"
end

persist_reading_session = function()
    local sess = reading_session
    if not sess or not sess.path or not sess.books or #sess.books == 0 then
        return
    end
    local sid = sess.series_id or extract_series_id(sess.series_item)
    sess.series_id = sid
    kbsettings.setReadingSession({
        path = sess.path,
        series_title = sess.series_title,
        series_id = sid,
        index = sess.index,
        label = sess.label,
        books = sess.books,
    })
end

restore_reading_session_for_file = function(file)
    if not file or file == "" then return nil end
    if reading_session and reading_session.path == file then
        return reading_session
    end
    local raw = kbsettings.getReadingSession()
    if not raw or raw.path ~= file then return nil end
    local sid = raw.series_id and tostring(raw.series_id) or nil
    local books = raw.books or {}
    local idx = tonumber(raw.index) or 1
    if idx < 1 then idx = 1 elseif idx > #books then idx = #books end
    local sess = {
        series_title = raw.series_title or "",
        series_id = sid,
        series_item = { id = sid, text = raw.series_title or "" },
        books = books,
        index = idx,
        book = books[idx],
        label = raw.label or "",
        path = file,
        _restored = true,
    }
    reading_session = sess
    logger.info("KavitaBooks: reading session restored from disk", tostring(raw.series_title), tostring(idx))
    return sess
end

-- 从磁盘恢复的会话不包含 download_url：需要下载下一话时重新拉一次系列 OPDS
refresh_session_books = function(sess, cb)
    local sid = sess and (sess.series_id or extract_series_id(sess.series_item))
    if not sid then
        cb(false, _("缺少系列信息，无法读取下一话"))
        return
    end
    sess.series_id = tostring(sid)
    NetworkMgr:runWhenConnected(function()
        local url = kbopds.series_url(tonumber(sid) or sid)
        local feed, err = kbopds.fetchFeed(url)
        if not feed then
            cb(false, err or _("无法读取系列"))
            return
        end
        local list = kbopds.parse_feed(feed, "book")
        local valid = {}
        for _, b in ipairs(list or {}) do
            if b.download_url then valid[#valid + 1] = b end
        end
        if #valid == 0 then
            cb(false, _("系列中没有可下载的卷册"))
            return
        end
        local target = sess.book or {}
        local found_idx
        for i, b in ipairs(valid) do
            if target.filename and b.filename and b.filename == target.filename then
                found_idx = i
                break
            end
        end
        if not found_idx then
            for i, b in ipairs(valid) do
                if target.text and b.text and b.text == target.text then
                    found_idx = i
                    break
                end
            end
        end
        if not found_idx and #valid == #(sess.books or {}) then
            found_idx = math.max(1, math.min(#valid, tonumber(sess.index) or 1))
        end
        if not found_idx then
            cb(false, _("系列内容已变化，无法定位当前卷册"))
            return
        end
        sess.books = valid
        sess.index = found_idx
        sess.book = valid[found_idx]
        sess.series_item = sess.series_item or { id = sess.series_id, text = sess.series_title }
        persist_reading_session()
        cb(true)
    end)
end

-- 延迟清理阅读上下文：文档内部重载不动，真正关闭阅读器才清
local function schedule_reading_session_cleanup(closed_file)
    if not closed_file or not reading_session or reading_session.path ~= closed_file then return end
    UIManager:scheduleIn(0.4, function()
        local ok_rui, RUI = pcall(require, "apps/reader/readerui")
        local rui = ok_rui and RUI and RUI.instance
        if rui and rui.document then
            local okf, active_file = pcall(function() return rui.document.file end)
            if okf and active_file == closed_file then
                return -- 同一文档内部重载（字号/排版）：保留上下文
            end
        end
        if reading_session and reading_session.path == closed_file then
            reading_session = nil
            logger.info("KavitaBooks: reading session cleared on close")
        end
    end)
end

-- CloseDocument 标准事件回调：延迟确认没有新 ReaderUI（过滤字号/排版重载），等 FileManager 就绪后恢复书架
function kbpages.handleDocumentClosed(closed_file)
    local st = return_state
    if not st or not st.opened then
        schedule_reading_session_cleanup(closed_file)
        return
    end
    st.closed_seq = (st.closed_seq or 0) + 1
    local token = st.closed_seq
    logger.info("KavitaBooks: close document seen, schedule return")
    local function check(tries)
        if return_state ~= st or st.closed_seq ~= token then return end
        local ok_rui, RUI = pcall(require, "apps/reader/readerui")
        if ok_rui and RUI and RUI.instance then
            -- 文档内部重载/切换文档：新 ReaderUI 已出现，保留返回状态等待真正退出
            logger.dbg("KavitaBooks: return skipped, reader active")
            return
        end
        local ok_fm, FM = pcall(require, "apps/filemanager/filemanager")
        local fm = ok_fm and FM and FM.instance
        local fm_plugin = fm and fm.kavitabooks
        if fm_plugin and fm_plugin.ui and not fm_plugin.ui.tearing_down then
            return_state = nil
            if not closed_file or (reading_session and reading_session.path == closed_file) then
                reading_session = nil
            end
            local snap = st.snapshot or {}
            logger.info("KavitaBooks: restoring bookshelf after closing book, views=" .. tostring(#snap), describe_snapshot(snap))
            local ok, err = pcall(function()
                if #snap == 0 then
                    kbpages.showHome(fm_plugin, { use_cache = true })
                else
                    restore_view_stack(fm_plugin, snap, 1)
                end
            end)
            if not ok then
                logger.warn("KavitaBooks: restore bookshelf failed", tostring(err))
            end
            return
        end
        if tries <= 0 then
            logger.dbg("KavitaBooks: return postponed (no filemanager ready)")
            schedule_reading_session_cleanup(closed_file)
            return
        end
        UIManager:scheduleIn(0.15, function() check(tries - 1) end)
    end
    UIManager:scheduleIn(0.4, function() check(20) end)
end

local function next_chapter_info(session)
    local books = session and session.books or {}
    local idx = tonumber(session and session.index) or 0
    for i = idx + 1, #books do
        local b = books[i]
        if b and (b.filename or b.text) then
            return i, b
        end
    end
end

local function close_builtin_end_dialog()
    local stack = UIManager._window_stack
    if type(stack) == "table" then
        for i = #stack, 1, -1 do
            local w = stack[i] and stack[i].widget
            if w and w.name == "end_document" and not w._closing then
                pcall(UIManager.close, UIManager, w)
                return true
            end
        end
    end
    if UIManager.getTopmostVisibleWidget then
        local ok, top = pcall(UIManager.getTopmostVisibleWidget, UIManager)
        if ok and top and top.name == "end_document" then
            pcall(UIManager.close, UIManager, top)
            return true
        end
    end
    return false
end

local function dismiss_end_prompt()
    local w = end_prompt_widget
    end_prompt_widget = nil
    end_prompt_actions = nil
    if w and not w._closing then
        pcall(UIManager.close, UIManager, w)
    end
end

function kbpages.getReadingSessionDebug()
    if not reading_session then return "none" end
    local ni, nb = next_chapter_info(reading_session)
    return "series=" .. tostring(reading_session.series_title)
        .. " idx=" .. tostring(reading_session.index)
        .. " book=" .. tostring(reading_session.book and reading_session.book.text)
        .. " next=" .. (ni and (tostring(ni) .. ":" .. tostring(nb.text)) or "none")
        .. " path=" .. tostring(reading_session.path)
end

function kbpages.getEndPromptDebug()
    if not end_prompt_widget or end_prompt_widget._closing then return "none" end
    local names = {}
    for k in pairs(end_prompt_actions or {}) do names[#names + 1] = tostring(k) end
    table.sort(names)
    return "shown actions=" .. table.concat(names, ",")
end

-- EndOfBook 标准事件：仅对从 Kavita 系列打开的书籍生效，弹窗提供「退出 / 接着下一话」
function kbpages.handleEndOfBook(plugin)
    local ui = plugin and plugin.ui
    if not (ui and ui.document) then return false end
    local okf, doc_file = pcall(function() return ui.document.file end)
    if not okf then return false end
    local sess = restore_reading_session_for_file(doc_file) or reading_session
    if not sess or not sess.path or doc_file ~= sess.path then return false end
    if end_prompt_widget and not end_prompt_widget._closing then return true end

    -- 先记录读完（本地统计按年份/路径去重），再弹窗
    pcall(function()
        kbstats.recordFinished(doc_file, {
            title = sess.label or (sess.book and sess.book.text) or "",
            series = sess.series_title,
            series_id = sess.series_id,
        })
    end)

    -- 先移除 KOReader 内置文末弹窗，避免出现两个对话框
    close_builtin_end_dialog()

    local next_idx, next_book = next_chapter_info(sess)
    local next_title = next_book and chapter_display_title(sess.series_title, next_book.text or _("下一话")) or nil
    local current_title = sess.label or chapter_display_title(sess.series_title, sess.book and sess.book.text)
    local next_path = next_book and select(2, kbpages.bookPath(sess.series_title, next_book)) or nil
    local next_is_local = next_path and kbpages.isValidLocalFile(next_path) or false
    local title
    if next_book then
        title = T(_("本话已读完\n下一话：%1"), shorten_chars(next_title, 24))
    else
        title = T(_("本话已读完\n已读到《%1》的最后一话"), shorten_chars(sess.series_title or current_title or "", 20))
    end

    local dialog
    local function exit_reader()
        if end_prompt_widget == dialog then
            end_prompt_widget = nil
            end_prompt_actions = nil
        end
        if dialog and not dialog._closing then pcall(UIManager.close, UIManager, dialog) end
        UIManager:nextTick(function()
            local ok_rui, RUI = pcall(require, "apps/reader/readerui")
            local rui = ok_rui and RUI and RUI.instance
            if rui then
                -- onHome 会关闭阅读器并重新打开文件管理器（onClose 会直接退出整个 KOReader）
                rui:onHome()
            end
        end)
    end
    local function open_next()
        if end_prompt_widget == dialog then
            end_prompt_widget = nil
            end_prompt_actions = nil
        end
        if dialog and not dialog._closing then pcall(UIManager.close, UIManager, dialog) end
        local function proceed(book)
            local ctx = {
                series_title = sess.series_title,
                series_item = sess.series_item,
                series_id = sess.series_id,
                books = sess.books,
                index = next_idx,
                book = book,
                label = next_title,
            }
            UIManager:nextTick(function()
                local ok_rui, RUI = pcall(require, "apps/reader/readerui")
                local rui = ok_rui and RUI and RUI.instance
                local p = (rui and rui.kavitabooks) or plugin
                if not p or not p.ui then return end
                kbpages.downloadAndOpen(p, sess.series_title, book, {
                    preserve_return = true,
                    chapter_context = ctx,
                })
            end)
        end
        local next_path_local = select(2, kbpages.bookPath(sess.series_title, next_book))
        if next_book.download_url or kbpages.isValidLocalFile(next_path_local) then
            proceed(next_book)
        else
            -- 重启后恢复的会话没有带下载地址：联网刷新系列列表后再下载下一话
            local busy = show_busy(_("正在读取下一话…"))
            refresh_session_books(sess, function(ok, err)
                close_busy(busy)
                if not ok then
                    show_error(err, _("无法打开下一话"))
                    return
                end
                local _, nb = next_chapter_info(sess)
                if not nb then
                    show_error(_("已经没有下一话"), _("无法打开下一话"))
                    return
                end
                next_idx = sess.index + 1
                next_book = sess.books[next_idx] or nb
                next_title = chapter_display_title(sess.series_title, next_book.text or _("下一话"))
                proceed(next_book)
            end)
        end
    end

    local buttons
    if next_book then
        buttons = {
            {
                {
                    text = next_is_local and _("接着看下一话") or _("下载并看下一话"),
                    callback = open_next,
                },
                {
                    text = _("退出"),
                    callback = exit_reader,
                },
            },
        }
        end_prompt_actions = { next = open_next, exit = exit_reader }
    else
        buttons = {
            {
                {
                    text = _("退出到书架"),
                    callback = exit_reader,
                },
                {
                    text = _("留在此页"),
                    callback = dismiss_end_prompt,
                },
            },
        }
        end_prompt_actions = { exit = exit_reader }
    end

    dialog = ButtonDialog:new{
        name = "kavita_chapter_end",
        title = title,
        title_align = "center",
        buttons = buttons,
        tap_close_callback = function()
            if end_prompt_widget == dialog then
                end_prompt_widget = nil
                end_prompt_actions = nil
            end
        end,
    }
    end_prompt_widget = dialog
    logger.info("KavitaBooks: chapter end prompt", "idx=" .. tostring(sess.index),
        "next=" .. tostring(next_title or "none"), "local_next=" .. tostring(next_is_local))
    UIManager:show(dialog)
    return true
end

kbpages.clearEndPrompt = dismiss_end_prompt

------------------------------------------------------------------------
-- 本地下载管理（下载状态徽标 / 批量删除 / 下载进度条）
------------------------------------------------------------------------
-- 文件名/目录名安全化：在 util.getSafeFilename 之上再处理 "." / ".." / 首尾点号，
-- 避免系列名恰好是 ".." 时 seriesDir() 变成下载根目录、批量删除误删整个下载目录。
local function safe_component(text, fallback, limit)
    local root = kbsettings.getDownloadDir()
    local s = util.getSafeFilename(tostring(text or ""), root, limit or 100) or ""
    s = s:gsub("^%s+", ""):gsub("[%s%.]+$", "")
    if s == "" or s == "." or s == ".." then return fallback end
    if s:sub(1, 1) == "." then s = "_" .. s:sub(2) end
    return s
end

local function hasDotSegment(path)
    for seg in tostring(path or ""):gmatch("[^/]+") do
        if seg == "." or seg == ".." then return true end
    end
    return false
end

-- 真正的目录边界校验：拒绝 NUL、"." / ".." 路径段，并要求 path 严格位于 root 之下
local function isPathInside(root, path)
    if type(root) ~= "string" or type(path) ~= "string" then return false end
    if root == "" or path == "" or root:sub(1, 1) ~= "/" or path:sub(1, 1) ~= "/" then return false end
    if root:find("%z") or path:find("%z") then return false end
    if hasDotSegment(root) or hasDotSegment(path) then return false end
    local prefix = root:sub(-1) == "/" and root or (root .. "/")
    return #path > #prefix and path:sub(1, #prefix) == prefix
end

function kbpages.seriesDir(title)
    local root = kbsettings.getDownloadDir()
    return root .. "/" .. safe_component(title, "Kavita", 100)
end

-- 文件完整性缓存：{size, modification, ok}；用于过滤旧版下载 bug 留下的截断/损坏文件
local valid_cache = {}
function kbpages.isValidLocalFile(path)
    if not path or path == "" then return false end
    local mode = lfs.attributes(path, "mode")
    if mode ~= "file" then return false end
    local size = lfs.attributes(path, "size") or -1
    local mtime = lfs.attributes(path, "modification") or 0
    local c = valid_cache[path]
    if c and c.size == size and c.modification == mtime then
        return c.ok
    end
    local ok, why = kbdownload.is_valid_file(path)
    valid_cache[path] = { size = size, modification = mtime, ok = ok }
    if not ok then
        logger.info("KavitaBooks: local file invalid", path, why)
    end
    return ok
end

function kbpages.localCount(title)
    local dir = kbpages.seriesDir(title)
    if lfs.attributes(dir, "mode") ~= "directory" then return 0 end
    local n = 0
    local ok, iter, state = pcall(lfs.dir, dir)
    if not ok then return 0 end
    for name in iter, state do
        -- 忽略隐藏文件（.DS_Store 等）与临时文件（.part/.tmp），只统计真正可读的本地书
        if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "."
            and not name:match("%.part$") and not name:match("%.tmp$") then
            local full = dir .. "/" .. name
            if lfs.attributes(full, "mode") == "file" and kbpages.isValidLocalFile(full) then
                n = n + 1
            end
        end
    end
    return n
end

function kbpages.deleteLocalSeries(title)
    local dir = kbpages.seriesDir(title)
    local root = kbsettings.getDownloadDir()
    -- 双重边界校验：只允许删除下载根目录下一级的系列目录，绝不允许删到根目录或根目录之外
    if not isPathInside(root, dir) then return 0 end
    local rel = dir:sub(#root + 2)
    if rel == "" or rel:find("/", 1, true) then return 0 end
    if lfs.attributes(dir, "mode") ~= "directory" then return 0 end
    local names = {}
    local ok, iter, state = pcall(lfs.dir, dir)
    if not ok then return 0 end
    for name in iter, state do
        if name ~= "." and name ~= ".." then
            names[#names + 1] = name
        end
    end
    local removed = 0
    for _, name in ipairs(names) do
        local p = dir .. "/" .. name
        local mode = lfs.attributes(p, "mode")
        if mode == "file" then
            if os.remove(p) then removed = removed + 1 end
        elseif mode == "directory" then
            local sub = {}
            local sok, siter, sstate = pcall(lfs.dir, p)
            if sok then
                for sname in siter, sstate do
                    if sname ~= "." and sname ~= ".." then sub[#sub + 1] = sname end
                end
            end
            for _, sname in ipairs(sub) do os.remove(p .. "/" .. sname) end
            lfs.rmdir(p)
        end
    end
    lfs.rmdir(dir)
    return removed
end

-- 清理下载目录（最多两层：<root>/<系列>/<文件>）与封面缓存里的 .part/.tmp 残留
-- 仅删除临时后缀文件，不碰真正下载完成的书；启动时调用一次。返回删除数量。
function kbpages.cleanupStaleTempFiles()
    local removed = 0
    local root = kbsettings.getDownloadDir()
    local function scan_dir(dir, depth)
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        local names = {}
        for name in iter, state do
            if name ~= "." and name ~= ".." then names[#names + 1] = name end
        end
        for _, name in ipairs(names) do
            local p = dir .. "/" .. name
            local mode = lfs.attributes(p, "mode")
            if mode == "file" then
                if name:match("%.part$") or name:match("%.tmp$") then
                    if os.remove(p) then removed = removed + 1 end
                end
            elseif mode == "directory" and depth < 1 and name:sub(1, 1) ~= "." then
                scan_dir(p, depth + 1)
            end
        end
    end
    if lfs.attributes(root, "mode") == "directory" then
        scan_dir(root, 0)
    end
    removed = removed + (kbcover.cleanupTemp() or 0)
    if removed > 0 then
        logger.info("KavitaBooks: cleaned stale temp files", removed)
    end
    return removed
end

-- 本机下载统计：下载目录（两层结构）内通过完整性校验的文件数量与总大小
function kbpages.downloadStats()
    local files, bytes = 0, 0
    local root = kbsettings.getDownloadDir()
    local function scan_dir(dir, depth)
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        local names = {}
        for name in iter, state do
            if name ~= "." and name ~= ".." then names[#names + 1] = name end
        end
        for _, name in ipairs(names) do
            local p = dir .. "/" .. name
            local attr = lfs.attributes(p)
            if attr and attr.mode == "file" then
                if name:sub(1, 1) ~= "." and not name:match("%.part$") and not name:match("%.tmp$")
                    and kbpages.isValidLocalFile(p) then
                    files = files + 1
                    bytes = bytes + (attr.size or 0)
                end
            elseif attr and attr.mode == "directory" and depth < 1 and name:sub(1, 1) ~= "." then
                scan_dir(p, depth + 1)
            end
        end
    end
    if lfs.attributes(root, "mode") == "directory" then scan_dir(root, 0) end
    return { files = files, bytes = bytes, temp = kbpages.countStaleTempFiles(), dir = root }
end

local function remove_dir_recursive(dir)
    local ok, iter, state = pcall(lfs.dir, dir)
    if not ok then return end
    local names = {}
    for name in iter, state do
        if name ~= "." and name ~= ".." then names[#names + 1] = name end
    end
    for _, name in ipairs(names) do
        local p = dir .. "/" .. name
        local mode = lfs.attributes(p, "mode")
        if mode == "directory" then
            remove_dir_recursive(p)
            lfs.rmdir(p)
        elseif mode == "file" then
            os.remove(p)
        end
    end
    lfs.rmdir(dir)
end

-- 删除某本书对应的 KOReader sidecar 目录（<书名>.sdr，含阅读进度/书签/高亮），清理下载时一并移除
local function remove_sidecar_for(path, root)
    root = root or kbsettings.getDownloadDir()
    local base = path:gsub("%.[^%.%/]+$", "")
    local candidates = { base .. ".sdr", path .. ".sdr" }
    for _, sdir in ipairs(candidates) do
        if isPathInside(root, sdir) and lfs.attributes(sdir, "mode") == "directory" then
            remove_dir_recursive(sdir)
        end
    end
end

-- 删除单本已下载书籍（含对应的 KOReader 阅读进度 sidecar <书名>.sdr 与空系列目录）
-- 只允许删除下载根目录内的普通文件；返回 true/false
function kbpages.deleteLocalBook(path)
    if not path or path == "" then return false end
    local root = kbsettings.getDownloadDir()
    if not isPathInside(root, path) then return false end
    if lfs.attributes(path, "mode") ~= "file" then return false end
    if not os.remove(path) then return false end
    remove_sidecar_for(path, root)
    valid_cache[path] = nil
    local parent = util.splitFilePathName(path)
    if parent and parent ~= "" and parent ~= root then pcall(lfs.rmdir, parent) end
    return true
end

-- 清除全部本地下载：只删除下载目录内通过校验的书籍文件及其阅读 sidecar（不影响 Kavita 服务端），并移除空的系列目录
function kbpages.clearAllLocalDownloads()
    local removed, bytes = 0, 0
    local root = kbsettings.getDownloadDir()
    if lfs.attributes(root, "mode") ~= "directory" then return 0, 0 end
    local targets, dirs = {}, {}
    local function scan_dir(dir, depth)
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        local names = {}
        for name in iter, state do
            if name ~= "." and name ~= ".." then names[#names + 1] = name end
        end
        for _, name in ipairs(names) do
            local p = dir .. "/" .. name
            local attr = lfs.attributes(p)
            if attr and attr.mode == "file" then
                if name:sub(1, 1) ~= "." and not name:match("%.part$") and not name:match("%.tmp$")
                    and kbpages.isValidLocalFile(p) then
                    targets[#targets + 1] = { path = p, size = attr.size or 0 }
                end
            elseif attr and attr.mode == "directory" and depth < 1 and name:sub(1, 1) ~= "." then
                dirs[#dirs + 1] = p
                scan_dir(p, depth + 1)
            end
        end
    end
    scan_dir(root, 0)
    for _, t in ipairs(targets) do
        if os.remove(t.path) then
            removed = removed + 1
            bytes = bytes + (t.size or 0)
            remove_sidecar_for(t.path, root)
        end
    end
    for _, d in ipairs(dirs) do pcall(lfs.rmdir, d) end
    if removed > 0 then
        logger.info("KavitaBooks: cleared local downloads", removed)
    end
    return removed, bytes
end

-- 统计下载目录中的临时残留数量（不删除）
function kbpages.countStaleTempFiles()
    local n = 0
    local root = kbsettings.getDownloadDir()
    local function scan_dir(dir, depth)
        local ok, iter, state = pcall(lfs.dir, dir)
        if not ok then return end
        local names = {}
        for name in iter, state do
            if name ~= "." and name ~= ".." then names[#names + 1] = name end
        end
        for _, name in ipairs(names) do
            local p = dir .. "/" .. name
            local mode = lfs.attributes(p, "mode")
            if mode == "file" and (name:match("%.part$") or name:match("%.tmp$")) then
                n = n + 1
            elseif mode == "directory" and depth < 1 and name:sub(1, 1) ~= "." then
                scan_dir(p, depth + 1)
            end
        end
    end
    if lfs.attributes(root, "mode") == "directory" then scan_dir(root, 0) end
    local cdir = kbcover.cacheDir()
    if lfs.attributes(cdir, "mode") == "directory" then
        local ok, iter, state = pcall(lfs.dir, cdir)
        if ok then
            for name in iter, state do
                if name ~= "." and name ~= ".." and name:match("%.tmp$") then n = n + 1 end
            end
        end
    end
    return n
end

function kbpages.confirmDeleteLocal(grid, entries)
    -- 只统计实际有本地文件的系列：选了 5 本但只有 1 本已下载时，确认框写 1（与 Android 一致）
    local actual = {}
    for _, e in ipairs(entries or {}) do
        if kbpages.localCount(e.text) > 0 then
            actual[#actual + 1] = e
        end
    end
    local n = #actual
    if n == 0 then
        UIManager:show(InfoMessage:new{ text = _("所选没有已下载文件"), timeout = 3 })
        return
    end
    local dlg
    dlg = ConfirmBox:new{
        text = T(_("将删除 %1 个系列的本地文件（不影响 Kavita 服务器），确定？"), n),
        ok_text = _("删除"),
        ok_callback = function()
            UIManager:close(dlg)
            kbpages._dev_last_confirm = nil
            local total_files, total_series = 0, 0
            for _, e in ipairs(actual) do
                local c = kbpages.deleteLocalSeries(e.text)
                if c > 0 then
                    total_series = total_series + 1
                    total_files = total_files + c
                end
                e.local_count = 0
            end
            grid:setSelectionMode(false)
            grid:refreshLocalStatus()
            UIManager:show(InfoMessage:new{
                text = T(_("已删除 %1 个系列的本地下载（%2 个文件）"), total_series, total_files),
                timeout = 3,
            })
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

-- 卷册列表（多卷系列）的批量删除本地文件：只删本地，不碰服务端；只统计实际已下载的卷册
function kbpages.confirmDeleteVolumes(menu, entries, on_done)
    local actual = {}
    for _, e in ipairs(entries or {}) do
        if e.local_path and kbpages.isValidLocalFile(e.local_path) then
            actual[#actual + 1] = e
        end
    end
    local n = #actual
    if n == 0 then
        UIManager:show(InfoMessage:new{ text = _("所选没有已下载文件"), timeout = 3 })
        return
    end
    local dlg
    dlg = ConfirmBox:new{
        text = T(_("将删除 %1 个卷册的本地文件（不影响 Kavita 服务器），确定？"), n),
        ok_text = _("删除"),
        ok_callback = function()
            UIManager:close(dlg)
            kbpages._dev_last_confirm = nil
            local removed = 0
            for _, e in ipairs(actual) do
                if e.local_path and kbpages.deleteLocalBook(e.local_path) then
                    removed = removed + 1
                end
                e.local_count = 0
                e._read_ratio = nil
            end
            -- 先刷新行状态（已下载标记），退出选择模式时会重建列表
            if on_done then on_done(removed) end
            menu:setSelectionMode(false)
            UIManager:show(InfoMessage:new{
                text = T(_("已删除 %1 个本地文件"), removed),
                timeout = 3,
            })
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

local function parse_size_bytes(s)
    if not s then return nil end
    local num, unit = tostring(s):match("([%d%.]+)%s*(%a+)")
    num = tonumber(num)
    if not num then return nil end
    unit = unit:upper()
    if unit == "KB" then return num * 1024 end
    if unit == "MB" then return num * 1024 * 1024 end
    if unit == "GB" then return num * 1024 * 1024 * 1024 end
    if unit == "B" then return num end
    return nil
end
kbpages.parseSizeBytes = parse_size_bytes

function kbpages.humanSize(bytes)
    bytes = bytes or 0
    if bytes >= 1024 * 1024 * 1024 then
        return string.format("%.2f GB", bytes / 1024 / 1024 / 1024)
    elseif bytes >= 1024 * 1024 then
        return string.format("%.1f MB", bytes / 1024 / 1024)
    elseif bytes >= 1024 then
        return string.format("%d KB", math.floor(bytes / 1024))
    end
    return string.format("%d B", math.floor(bytes))
end

-- 下载进度弹窗：圆角卡片 + 标题 + 百分比 + 进度条 + 取消按钮（FR-06）
-- 尺寸用 dp（scaleBySize）换算，Kindle（167ppi / 300ppi）上都不会显得过小或过宽。
-- 下载是同步阻塞调用，进度回调里通过 UIManager:drainInput() 让取消按钮的点击能被处理
local function show_progress_toast(title_text, expected, initial_text)
    local Screen = Device.screen
    local function px(dp) return Screen:scaleBySize(dp) end
    local screen_w, screen_h = Screen:getWidth(), Screen:getHeight()
    local screen_dimen = Geom:new{ x = 0, y = 0, w = screen_w, h = screen_h }
    local card_w = math.min(math.floor(screen_w * 0.64), px(270))
    local pad = px(14)
    local inner_w = card_w - pad * 2

    local title_fs = 16
    -- 兼容旧版 KOReader：TextWidget 无静态 getTextHeight，用临时实例实测行高
    local title_lh
    do
        local tw = TextWidget:new{ text = "测Ag", face = Font:getFace("cfont", title_fs), bold = true }
        title_lh = tw:getSize().h
        if tw.free then tw:free() end
    end
    local title = TextBoxWidget:new{
        text = title_text or "",
        face = Font:getFace("cfont", title_fs),
        bold = true,
        width = inner_w,
        height = math.ceil(title_lh * 2),
        alignment = "center",
        height_overflow_show_ellipsis = true,
    }
    local pct = TextWidget:new{
        text = initial_text or _("准备下载…"),
        face = Font:getFace("cfont", 14),
        bold = false,
    }
    local bar_h = math.max(5, px(6))
    local bar = ProgressWidget:new{
        width = inner_w, height = bar_h,
        margin_h = 1, margin_v = 1, radius = math.floor(bar_h / 2), bordersize = 1,
        bordercolor = Blitbuffer.COLOR_BLACK,
        bgcolor = Blitbuffer.COLOR_GRAY_E,
        fillcolor = Blitbuffer.COLOR_BLACK,
        percentage = 0,
    }
    local toast = { cancelled = false }

    local cancel_btn = Button:new{
        text = _("取消"),
        text_font_size = 15,
        text_font_bold = false,
        bordersize = 1,
        radius = px(17),
        padding_h = px(18),
        padding_v = px(6),
        margin = 0,
        callback = function() toast:cancel() end,
    }

    local vg = VerticalGroup:new{
        align = "center",
        title,
        VerticalSpan:new{ width = px(6) },
        pct,
        VerticalSpan:new{ width = px(8) },
        bar,
        VerticalSpan:new{ width = px(10) },
        cancel_btn,
    }
    local frame = FrameContainer:new{
        bordersize = 2,
        color = Blitbuffer.COLOR_BLACK,
        margin = 0,
        padding_top = pad, padding_bottom = pad,
        padding_left = pad, padding_right = pad,
        background = Blitbuffer.COLOR_WHITE,
        radius = px(10),
        vg,
    }
    local root = InputContainer:new{
        dimen = screen_dimen:copy(),
        ges_events = {
            -- 吞掉弹窗外的点击，避免穿透到底下书架
            TapBlock = { GestureRange:new{ ges = "tap", range = function() return root.dimen end } },
        },
    }
    function root:onTapBlock() return true end
    cancel_btn.show_parent = root
    root.cancel_btn = cancel_btn
    root[1] = CenterContainer:new{
        dimen = screen_dimen:copy(),
        frame,
    }
    UIManager:show(root)
    wait_epdc()
    UIManager:forceRePaint()

    function toast:setProgress(written, expected_total)
        if toast.cancelled then return end
        wait_epdc()
        local ratio, text
        if expected_total and expected_total > 0 then
            ratio = math.min(0.995, written / expected_total)
            text = string.format("%d%% · %s / %s", math.floor(ratio * 100), kbpages.humanSize(written), kbpages.humanSize(expected_total))
        else
            ratio = 0
            text = T(_("已下载 %1"), kbpages.humanSize(written))
        end
        bar.percentage = ratio
        pct:setText(text)
        vg:resetLayout()
        UIManager:setDirty(root, "ui", frame.dimen or screen_dimen)
    end
    function toast:cancel()
        if toast.cancelled then return end
        toast.cancelled = true
        wait_epdc()
        cancel_btn:setText(_("正在取消…"))
        cancel_btn:disableWithoutDimming()
        vg:resetLayout()
        UIManager:setDirty(root, "ui", frame.dimen or screen_dimen)
        UIManager:forceRePaint()
    end
    function toast:close()
        UIManager:close(root)
    end
    return toast
end

kbpages.showProgressToast = show_progress_toast

------------------------------------------------------------------------
-- 资料库选择器（顶部筛选胶囊 → ButtonDialog；默认“全部”）
------------------------------------------------------------------------
-- 资料库稳定 key：优先 "id:<id>"（仅字母数字/_/-），否则 "title:<库名>"；绝不包含 href / apiKey
local function library_key(lib)
    local id = lib and lib.id ~= nil and tostring(lib.id) or ""
    if id ~= "" and #id <= 64 and id:match("^[%w_%-]+$") then
        return "id:" .. id
    end
    local text = tostring((lib and lib.text) or "?")
    if #text > 200 then text = text:sub(1, 200) end
    return "title:" .. text
end

-- 按已保存顺序重排资料库；未记录的新资料库保持原顺序追加在末尾
function kbpages.orderLibraries(libraries)
    local list = {}
    for i, lib in ipairs(libraries or {}) do list[i] = lib end
    local saved = kbsettings.getLibraryOrder()
    if #saved == 0 then return list end
    local rank = {}
    for i, k in ipairs(saved) do rank[k] = i end
    local keyed = {}
    for i, lib in ipairs(list) do
        keyed[i] = { lib = lib, rank = rank[library_key(lib)] or (100000 + i), idx = i }
    end
    table.sort(keyed, function(a, b)
        if a.rank == b.rank then return a.idx < b.idx end
        return a.rank < b.rank
    end)
    local out = {}
    for i, k in ipairs(keyed) do out[i] = k.lib end
    return out
end

function kbpages.saveLibraryOrder(libraries)
    local keys = {}
    for i, lib in ipairs(libraries or {}) do keys[i] = library_key(lib) end
    kbsettings.setLibraryOrder(keys)
end

function kbpages.moveLibraryInOrder(libraries, idx, dir)
    local j = idx + dir
    if not libraries or not libraries[idx] or not libraries[j] then return false end
    libraries[idx], libraries[j] = libraries[j], libraries[idx]
    kbpages.saveLibraryOrder(libraries)
    return true
end

-- 资料库顺序管理（墨水屏友好：每行 ↑ / 库名 / ↓，点按即保存；不依赖手机式长按拖动）
function kbpages.showLibraryOrderDialog(plugin, libraries, on_done)
    local orig = {}
    for i, lib in ipairs(libraries or {}) do orig[i] = lib end
    local ordered = kbpages.orderLibraries(orig)
    kbpages.saveLibraryOrder(ordered)
    local dialog
    local function show()
        local screen_min = math.min(Screen:getWidth(), Screen:getHeight())
        local dialog_w = math.floor(screen_min * 0.9)
        local arrow_w = math.max(px(44), math.floor(dialog_w * 0.16))
        local buttons = {}
        for i, lib in ipairs(ordered) do
            local label = lib.text or "?"
            table.insert(buttons, {
                {
                    text = "↑",
                    width = arrow_w,
                    enabled = i > 1,
                    callback = function()
                        if kbpages.moveLibraryInOrder(ordered, i, -1) then
                            UIManager:close(dialog)
                            show()
                        end
                    end,
                },
                {
                    text = T(_("%1. %2"), i, label),
                    callback = function() end,
                },
                {
                    text = "↓",
                    width = arrow_w,
                    enabled = i < #ordered,
                    callback = function()
                        if kbpages.moveLibraryInOrder(ordered, i, 1) then
                            UIManager:close(dialog)
                            show()
                        end
                    end,
                },
            })
        end
        table.insert(buttons, {
            {
                text = _("重置默认顺序"),
                callback = function()
                    UIManager:close(dialog)
                    ordered = {}
                    for i, lib in ipairs(orig) do ordered[i] = lib end
                    kbpages.saveLibraryOrder(ordered)
                    show()
                end,
            },
            {
                text = _("完成"),
                callback = function()
                    UIManager:close(dialog)
                    kbpages.saveLibraryOrder(ordered)
                    if on_done then on_done(ordered) end
                end,
            },
        })
        dialog = ButtonDialog:new{
            title = _("资料库顺序（点 ↑ ↓ 调整，自动保存）"),
            buttons = buttons,
        }
        kbpages._dev_order_dialog = dialog
        kbpages._dev_order_libs = ordered
        UIManager:show(dialog)
    end
    show()
end

function kbpages.showLibraryPicker(plugin, current_id, libraries, on_select)
    local dialog
    local buttons = {}
    local ordered = kbpages.orderLibraries(libraries or {})
    local function add_choice(text, fn)
        table.insert(buttons, {
            {
                text = text,
                callback = function()
                    UIManager:close(dialog)
                    fn()
                end,
            },
        })
    end
    local all_text = _("全部（最近阅读 + 最近添加）")
    if current_id == nil then all_text = "✓ " .. all_text end
    add_choice(all_text, function() on_select(nil) end)
    for _, lib in ipairs(ordered) do
        if lib.href then
            local text = lib.text or "?"
            if current_id ~= nil and tostring(lib.id) == tostring(current_id) then
                text = "✓ " .. text
            end
            add_choice(text, function() on_select(lib) end)
        end
    end
    if #ordered >= 2 then
        add_choice(_("管理资料库顺序…"), function()
            kbpages.showLibraryOrderDialog(plugin, libraries, function()
                kbpages.showLibraryPicker(plugin, current_id, libraries, on_select)
            end)
        end)
    end
    add_choice(_("取消"), function() end)
    dialog = ButtonDialog:new{
        title = _("选择资料库"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

------------------------------------------------------------------------
-- 首页：最近阅读 + 资料库
------------------------------------------------------------------------
function kbpages.openBookshelf(plugin)
    if not kbsettings.isConfigured() then
        UIManager:show(InfoMessage:new{
            text = _("请先填写 Kavita 服务器地址和 API Key"),
            timeout = 3,
        })
        plugin:showSettingsDialog(function()
            kbpages.showHome(plugin)
        end)
        return
    end
    kbpages.showHome(plugin)
end

------------------------------------------------------------------------
-- 排序 / 视图 / 排序弹窗 公共工具
------------------------------------------------------------------------
local HOME_SORTS = {
    { value = "default",          label = _("智能排序") },
    { value = "read_desc",        label = _("最近阅读") },
    { value = "added_desc",       label = _("最近添加") },
    { value = "updated_desc",     label = _("最近更新") },
    { value = "downloaded_first", label = _("已下载优先") },
    { value = "progress_desc",    label = _("阅读进度优先") },
    { value = "title_asc",        label = _("书名 A → Z") },
    { value = "title_desc",       label = _("书名 Z → A") },
}
local LIBRARY_SORTS = {
    { value = "default",          label = _("智能排序") },
    { value = "read_desc",        label = _("最近阅读") },
    { value = "added_desc",       label = _("最近添加") },
    { value = "updated_desc",     label = _("最近更新") },
    { value = "downloaded_first", label = _("已下载优先") },
    { value = "progress_desc",    label = _("阅读进度优先") },
    { value = "title_asc",        label = _("书名 A → Z") },
    { value = "title_desc",       label = _("书名 Z → A") },
    { value = "original",         label = _("原始顺序") },
}
local SERIES_SORTS = {
    { value = "default",          label = _("智能排序") },
    { value = "read_desc",        label = _("最近阅读") },
    { value = "downloaded_first", label = _("已下载优先") },
    { value = "progress_desc",    label = _("阅读进度优先") },
    { value = "title_asc",        label = _("书名 A → Z") },
    { value = "title_desc",       label = _("书名 Z → A") },
    { value = "original",         label = _("原始顺序") },
}
kbpages._SORTS = { home = HOME_SORTS, library = LIBRARY_SORTS, series = SERIES_SORTS }

-- 智能排序 / 阅读进度所需的本地状态与阅读进度读取（只读 DocSettings，不修改书）
local function parse_iso_time(s)
    if type(s) ~= "string" then return 0 end
    local y, mo, d, h, mi, sec = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d):(%d%d)")
    if not y then return 0 end
    y, mo, d, h, mi, sec = tonumber(y), tonumber(mo), tonumber(d), tonumber(h), tonumber(mi), tonumber(sec)
    if not y or y <= 1 or not mo or not d then return 0 end
    local t = os.time{ year = y, month = mo, day = d, hour = h or 0, min = mi or 0, sec = sec or 0, isdst = false }
    return tonumber(t) or 0
end
kbpages.parseIsoTime = parse_iso_time

function kbpages.progressLabel(ratio)
    if not ratio or ratio <= 0.004 then return nil end
    if ratio >= 0.995 then return _("已读完") end
    return T(_("已读 %1%"), math.floor(ratio * 100 + 0.5))
end

-- 读取本地书籍的 KOReader 阅读进度（sidecar metadata 的 percent_finished / summary.status）
-- 返回 ratio（0..1 或 nil）, read_at（sidecar 文件修改时间）
function kbpages.localBookProgress(path)
    if not path or path == "" then return nil, 0 end
    local ok_ds, DocSettings = pcall(require, "docsettings")
    if not ok_ds or not DocSettings then return nil, 0 end
    local read_at = 0
    local ratio
    local ok, ds = pcall(DocSettings.open, DocSettings, path)
    if not ok or not ds then return nil, 0 end
    local src = ds.source_candidate or ds.sidecar_file
    if src then
        local attr = lfs.attributes(src)
        if attr and attr.modification then read_at = attr.modification end
    end
    local okr, r = pcall(function() return tonumber(ds:readSetting("percent_finished")) end)
    if okr and r then ratio = r end
    local oks, summary = pcall(function() return ds:readSetting("summary") end)
    if oks and type(summary) == "table" and summary.status == "complete" then
        ratio = math.max(ratio or 0, 1)
    end
    if ratio then
        if ratio < 0 then ratio = 0 end
        if ratio > 1 then ratio = 1 end
        if ratio <= 0.004 then ratio = nil end
    end
    return ratio, read_at
end

-- 扫描某个系列目录：有效本地书数量 / 大小 / 下载时间 / 最近阅读时间 / 最大阅读进度
function kbpages.localSeriesStats(title)
    local st = { count = 0, bytes = 0, downloaded_at = 0, read_at = 0, progress = nil }
    local dir = kbpages.seriesDir(title or "")
    if lfs.attributes(dir, "mode") ~= "directory" then return st end
    local ok, iter, state = pcall(lfs.dir, dir)
    if not ok then return st end
    for name in iter, state do
        if name ~= "." and name ~= ".." and name:sub(1, 1) ~= "."
            and not name:match("%.part$") and not name:match("%.tmp$") then
            local full = dir .. "/" .. name
            local attr = lfs.attributes(full)
            if attr and attr.mode == "file" and kbpages.isValidLocalFile(full) then
                st.count = st.count + 1
                st.bytes = st.bytes + (attr.size or 0)
                if (attr.modification or 0) > st.downloaded_at then st.downloaded_at = attr.modification or 0 end
                local ratio, read_at = kbpages.localBookProgress(full)
                if ratio and (not st.progress or ratio > st.progress) then st.progress = ratio end
                if (read_at or 0) > st.read_at then st.read_at = read_at end
            end
        end
    end
    return st
end

function kbpages.bookLocalStats(path)
    local st = { count = 0, bytes = 0, downloaded_at = 0, read_at = 0, progress = nil }
    if not path or not kbpages.isValidLocalFile(path) then return st end
    local attr = lfs.attributes(path)
    if not attr then return st end
    st.count = 1
    st.bytes = attr.size or 0
    st.downloaded_at = attr.modification or 0
    st.progress, st.read_at = kbpages.localBookProgress(path)
    return st
end

local function remote_series_ratio(e)
    local pages = tonumber(e and e.pages)
    local read = tonumber(e and e.pages_read)
    if pages and pages > 0 and read and read > 0 then
        return math.min(1, read / pages)
    end
    return nil
end

-- 给系列条目补充排序/进度展示所需的派生字段（同时刷新 local_count）
function kbpages.decorateSeriesEntry(e)
    if not e or e.kind ~= "series" then return e end
    local st = kbpages.localSeriesStats(e.text)
    e.local_count = st.count
    e.local_bytes = st.bytes
    e._downloaded = st.count > 0
    e._downloaded_at = st.downloaded_at or 0
    local p = remote_series_ratio(e)
    if st.progress and (not p or st.progress > p) then p = st.progress end
    e._read_ratio = (p and p > 0.004) and p or nil
    e._progress = p or 0
    e._read_ts = math.max(parse_iso_time(e.latest_read), st.read_at or 0)
    e._added_ts = parse_iso_time(e.created)
    if e._added_ts == 0 then e._added_ts = parse_iso_time(e.last_added or e.updated) end
    e._updated_ts = parse_iso_time(e.last_added or e.updated)
    if e._updated_ts == 0 then e._updated_ts = e._added_ts end
    e._has_read = (e._read_ratio ~= nil) or (e._read_ts > 0)
    e._sort_title = tostring(e.text or ""):lower()
    return e
end

function kbpages.decorateBookEntry(e)
    if not e or e.kind ~= "book" then return e end
    local st = kbpages.bookLocalStats(e.local_path)
    e.local_count = st.count
    e._downloaded = st.count > 0
    e._downloaded_at = st.downloaded_at or 0
    local p = st.progress
    local b = e.book or {}
    if b.progress == "done" then
        p = math.max(p or 0, 1)
    end
    e._read_ratio = (p and p > 0.004) and p or nil
    e._progress = p or 0
    e._has_read = (e._read_ratio ~= nil) or (st.read_at or 0) > 0
        or b.is_continue or b.progress == "reading" or b.progress == "done"
    if not p and (b.is_continue or b.progress == "reading") then e._progress = 0.001 end
    e._read_ts = st.read_at or 0
    e._sort_title = tostring(e.text or ""):lower()
    return e
end

-- 供网格/列表刷新时按需读取最新进度（只计算比例）
function kbpages.seriesReadRatio(e)
    if not e then return nil end
    local p = remote_series_ratio(e)
    local st = kbpages.localSeriesStats(e.text)
    if st.progress and (not p or st.progress > p) then p = st.progress end
    return (p and p > 0.004) and p or nil
end

function kbpages.bookReadRatio(e)
    if not e then return nil end
    local p = kbpages.bookLocalStats(e.local_path).progress
    if e.book and e.book.progress == "done" then p = math.max(p or 0, 1) end
    return (p and p > 0.004) and p or nil
end

local function cmp_num(a, b, desc)
    a, b = a or 0, b or 0
    if a == b then return 0 end
    if desc then return a > b and -1 or 1 end
    return a < b and -1 or 1
end

local function cmp_str(a, b, desc)
    a, b = a or "", b or ""
    if a == b then return 0 end
    if desc then return a > b and -1 or 1 end
    return a < b and -1 or 1
end

local function smart_tier(e)
    if e._downloaded and e._has_read then return 0 end
    if e._downloaded then return 1 end
    if e._has_read then return 2 end
    return 3
end

local function compare_entries(a, b, mode)
    if mode == "original" then return 0 end
    if mode == "title_asc" then return cmp_str(a._sort_title, b._sort_title, false) end
    if mode == "title_desc" then return cmp_str(a._sort_title, b._sort_title, true) end
    if mode == "added_desc" then
        local r = cmp_num(a._added_ts, b._added_ts, true)
        if r ~= 0 then return r end
        return cmp_num(a._updated_ts, b._updated_ts, true)
    end
    if mode == "updated_desc" then
        local r = cmp_num(a._updated_ts, b._updated_ts, true)
        if r ~= 0 then return r end
        return cmp_num(a._added_ts, b._added_ts, true)
    end
    if mode == "downloaded_first" then
        if a._downloaded ~= b._downloaded then
            return a._downloaded and -1 or 1
        end
        return cmp_str(a._sort_title, b._sort_title, false)
    end
    if mode == "progress_desc" then
        local r = cmp_num(a._progress, b._progress, true)
        if r ~= 0 then return r end
        return cmp_num(a._read_ts, b._read_ts, true)
    end
    if mode == "read_desc" then
        local r = cmp_num(a._read_ts, b._read_ts, true)
        if r ~= 0 then return r end
        if a._has_read ~= b._has_read then return a._has_read and -1 or 1 end
        return cmp_num(a._progress, b._progress, true)
    end
    -- 默认：智能排序（已下载 + 最近阅读优先，其次按对应时间/书名）
    local ta, tb = smart_tier(a), smart_tier(b)
    if ta ~= tb then return ta < tb and -1 or 1 end
    local r
    if ta == 0 then
        r = cmp_num(a._read_ts, b._read_ts, true); if r ~= 0 then return r end
        r = cmp_num(a._progress, b._progress, true); if r ~= 0 then return r end
        return cmp_num(a._downloaded_at, b._downloaded_at, true)
    elseif ta == 1 then
        r = cmp_num(a._downloaded_at, b._downloaded_at, true); if r ~= 0 then return r end
        return cmp_num(a._progress, b._progress, true)
    elseif ta == 2 then
        r = cmp_num(a._read_ts, b._read_ts, true); if r ~= 0 then return r end
        r = cmp_num(a._progress, b._progress, true); if r ~= 0 then return r end
        return cmp_num(a._added_ts, b._added_ts, true)
    else
        r = cmp_num(a._added_ts, b._added_ts, true); if r ~= 0 then return r end
        return cmp_num(a._updated_ts, b._updated_ts, true)
    end
end

-- 稳定排序已 decorate 的条目；保持同键时原有顺序
function kbpages.sortDecorated(list, mode)
    local keyed = {}
    for i, it in ipairs(list or {}) do
        keyed[i] = { it = it, idx = it._orig_idx or i }
    end
    table.sort(keyed, function(a, b)
        local r = compare_entries(a.it, b.it, mode or "default")
        if r ~= 0 then return r < 0 end
        return a.idx < b.idx
    end)
    local out = {}
    for i, k in ipairs(keyed) do out[i] = k.it end
    return out
end

-- 统一入口：先 decorate 再排序；kind 为 "series" 或 "book"
function kbpages.sortEntries(list, mode, kind)
    local out = {}
    for i, it in ipairs(list or {}) do
        it._orig_idx = i
        if kind == "book" or it.kind == "book" then
            kbpages.decorateBookEntry(it)
        else
            kbpages.decorateSeriesEntry(it)
        end
        out[i] = it
    end
    return kbpages.sortDecorated(out, mode)
end

local function find_sort_option(options, value)
    for _, opt in ipairs(options) do
        if opt.value == value then return opt end
    end
    return options[1]
end

function kbpages.sort_label(options, value)
    return find_sort_option(options, value).label
end

function kbpages.view_label()
    return kbsettings.getViewMode() == "list" and _("列表") or _("网格")
end

function kbpages.showSortDialog(title, options, current, on_select)
    local dialog
    local buttons = {}
    for _, opt in ipairs(options) do
        local text = opt.label
        if opt.value == current then text = "✓ " .. text end
        table.insert(buttons, { {
            text = text,
            callback = function()
                UIManager:close(dialog)
                on_select(opt.value)
            end,
        } })
    end
    table.insert(buttons, { {
        text = _("取消"),
        callback = function() UIManager:close(dialog) end,
    } })
    dialog = ButtonDialog:new{
        title = title or _("排序方式"),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

-- 按标题排序（中英文统一用 UTF-8 字节序比较，稳定且与服务端标题排序方向一致）
function kbpages.sortByTitle(list, desc)
    local keyed = {}
    for i, it in ipairs(list) do
        local key = tostring(it.text or ""):gsub("^%s+", ""):lower()
        keyed[i] = { it = it, key = key, idx = i }
    end
    table.sort(keyed, function(a, b)
        if a.key == b.key then
            if a.idx == b.idx then return false end
            return a.idx < b.idx
        end
        if desc then return a.key > b.key end
        return a.key < b.key
    end)
    local out = {}
    for i, k in ipairs(keyed) do out[i] = k.it end
    return out
end

-- 拉取「最近添加」全部（最多 max_items 条）：优先 REST，失败/关闭时回退 OPDS 分页
local function fetch_recently_added(max_items)
    max_items = max_items or 120
    local items, total, source = {}, nil, "OPDS"
    if kbapi.ready() then
        local page, per, ok_all = 1, 100, true
        while #items < max_items do
            local list, t = kbapi.recently_added(page, per)
            if not list then ok_all = false break end
            total = t or total
            for _, it in ipairs(list) do items[#items + 1] = it end
            if not t or #items >= t or #list == 0 then break end
            page = page + 1
        end
        if ok_all and #items > 0 then
            source = "Kavita API"
            if #items > max_items then
                for i = #items, max_items + 1, -1 do items[i] = nil end
            end
            return items, total or #items, source
        end
        items = {}
    end
    -- OPDS 分页
    local page = 1
    while #items < max_items and page <= 6 do
        local feed = kbopds.fetchFeed(kbopds.recently_added_url(page))
        if not feed then break end
        local list, meta = kbopds.parse_feed(feed, "series")
        if not list or #list == 0 then break end
        for _, it in ipairs(list) do
            if it.href then items[#items + 1] = it end
        end
        total = meta and meta.total or total
        if total and #items >= total then break end
        if meta and #list < (meta.perpage or 20) then break end
        page = page + 1
    end
    if #items > max_items then
        for i = #items, max_items + 1, -1 do items[i] = nil end
    end
    return items, total or #items, source
end

-- 拉取「最近阅读」（on-deck）：优先 REST，失败回退 OPDS
local function fetch_on_deck(limit)
    limit = limit or 20
    if kbapi.ready() then
        local list = kbapi.on_deck(limit)
        if list then return list, #list, "Kavita API" end
    end
    local feed = kbopds.fetchFeed(kbopds.ondeck_url(1))
    local list = feed and kbopds.parse_feed(feed, "series") or {}
    local out = {}
    for _, it in ipairs(list) do
        if it.href then out[#out + 1] = it end
    end
    return out, #out, "OPDS"
end

local function build_home_items(base, sort_mode)
    local items = {}
    local on = {}
    for i, it in ipairs(base.on_deck or {}) do on[i] = it end
    local recent = {}
    for i, it in ipairs(base.recent or {}) do recent[i] = it end
    -- 默认智能排序：已下载 + 最近阅读优先（在两个分区内分别按最新本地/REST 状态重排）
    on = kbpages.sortEntries(on, sort_mode, "series")
    recent = kbpages.sortEntries(recent, sort_mode, "series")
    if #on > 0 then
        items[#items + 1] = { kind = "header", text = T(_("最近阅读 · %1 本"), #on) }
        for _, it in ipairs(on) do items[#items + 1] = it end
    end
    if #recent > 0 then
        items[#items + 1] = { kind = "header", text = T(_("最近添加 · %1 本"), #recent) }
        for _, it in ipairs(recent) do items[#items + 1] = it end
    end
    return items, #on, #recent
end

function kbpages.showHome(plugin, opts)
    opts = opts or {}
    NetworkMgr:runWhenConnected(function()
        local base = opts.use_cache and kbpages._home_cache or nil
        if not base then
            kbpages._lib_cache = {}
            local busy = show_busy(T(_("正在加载%1…"), kbsettings.getShelfName()))
            local lib_feed, err = kbopds.fetchFeed(kbopds.libraries_url())
            if not lib_feed then
                close_busy(busy)
                show_error(err, _("无法读取 Kavita 资料库"))
                return
            end
            local lib_items = kbopds.parse_feed(lib_feed, "library")
            local libraries = {}
            for _, it in ipairs(lib_items) do
                if it.href then table.insert(libraries, it) end
            end

            -- 数据源：REST（可用时）/ OPDS 回退
            local on_deck, _, source1 = fetch_on_deck(20)
            local recent, _, source2 = fetch_recently_added(120)
            close_busy(busy)

            -- 去重：最近添加里排除已在最近阅读中的系列
            local seen = {}
            for _, it in ipairs(on_deck) do
                if it.id then seen[tostring(it.id)] = true end
            end
            local dedup = {}
            for _, it in ipairs(recent) do
                local key = it.id and tostring(it.id)
                if not (key and seen[key]) then
                    if key then seen[key] = true end
                    dedup[#dedup + 1] = it
                end
            end
            if #on_deck == 0 and #dedup == 0 then
                UIManager:show(InfoMessage:new{ text = _("Kavita 中还没有可显示的系列"), timeout = 3 })
                return
            end
            base = {
                on_deck = on_deck,
                recent = dedup,
                libraries = libraries,
                source = (source1 == "Kavita API" or source2 == "Kavita API") and "Kavita API" or "OPDS",
            }
            kbpages._home_cache = base
        end

        local sort_context = "home"
        local sort_options = HOME_SORTS
        local sort_mode = kbsettings.getSortMode(sort_context)
        local items, n_on, n_recent = build_home_items(base, sort_mode)
        if kbsettings.getShowStatsHome() then
            table.insert(items, 1, {
                kind = "custom",
                build = function(menu) return kbpages.buildStatsHomeWidget(menu) end,
            })
        end
        local libraries = base.libraries or {}
        local subtitle = T(_("最近阅读 %1 · 最近添加 %2"), n_on, n_recent)
        if base.source then
            subtitle = subtitle .. " · " .. base.source
        end

        local grid
        local function reopen()
            if grid and not grid._closing then
                forget(grid)
                UIManager:close(grid)
            end
            kbpages.showHome(plugin, { use_cache = true })
        end
        grid = KbGrid:new{
            title = kbsettings.getShelfName(),
            subtitle = subtitle,
            item_table = items,
            library_list = libraries,
            view_mode = kbsettings.getViewMode(),
            filter_text = _("全部资料库"),
            filter_cb = function()
                kbpages.showLibraryPicker(plugin, nil, libraries, function(lib)
                    if lib then
                        kbpages.showLibrary(plugin, grid, lib, libraries)
                    end
                end)
            end,
            sort_text = kbpages.sort_label(sort_options, sort_mode),
            sort_cb = function()
                kbpages.showSortDialog(_("书架排序"), sort_options, sort_mode, function(v)
                    kbsettings.setSortMode(sort_context, v)
                    reopen()
                end)
            end,
            view_text = kbpages.view_label(),
            view_cb = function()
                kbsettings.setViewMode(kbsettings.getViewMode() == "list" and "grid" or "list")
                reopen()
            end,
            meta_text_cb = function(e)
                if e and e.kind == "series" then
                    if e.author and e.author ~= "" then return e.author end
                    if e.pages then return T(_("%1 页"), tostring(e.pages)) end
                end
                return ""
            end,
            local_count_cb = function(entry) return kbpages.localCount(entry.text) end,
            read_progress_cb = function(entry) return kbpages.seriesReadRatio(entry) end,
            is_selectable_cb = function(entry) return entry and entry.kind == "series" end,
            delete_local_cb = function(g, entries) kbpages.confirmDeleteLocal(g, entries) end,
            item_select_cb = function(g, item, cell)
                kbpages.onHomeSelect(plugin, g, item, cell)
            end,
            item_hold_cb = function(g, item)
                kbpages.showSeriesSummary(item, function()
                    if g and not g._closing then g:selectEntry(item) end
                end)
            end,
            left_button_cb = function(g)
                kbpages.showHomeMenu(plugin, g)
            end,
            close_cb = function(g) forget(g) end,
        }
        remember(grid)
        push_view({ kind = "home", widget = grid })
        UIManager:show(grid)
        kbpages._dev_last_grid = grid
        if opts.initial_scroll and opts.initial_scroll > 0 then
            UIManager:nextTick(function()
                if not grid._closing and grid.scroll then
                    grid.scroll:scrollToRatio(nil, opts.initial_scroll)
                end
            end)
        end
        if opts.on_shown then pcall(opts.on_shown, grid) end
    end)
end

function kbpages.onHomeSelect(plugin, grid, item, cell)
    if item.kind == "library" then
        kbpages.showLibrary(plugin, grid, item, grid.library_list)
    elseif item.kind == "series" then
        kbpages.openSeries(plugin, item, { grid = grid, cell = cell, entry = item })
    end
end

local function safe_series_cover_url(series_id)
    if not series_id or series_id == "" then return nil end
    local server = kbsettings.getServer()
    if server == "" then return nil end
    return string.format("%s/api/image/series-cover?seriesId=%s", server, tostring(series_id))
end

local function make_divider(w, color)
    return LineWidget:new{
        dimen = Geom:new{ x = 0, y = 0, w = math.max(1, math.floor(w)), h = 1 },
        background = color or Blitbuffer.COLOR_GRAY_D,
    }
end

function kbpages.buildStatsSummaryWidget(menu, summary)
    summary = summary or kbstats.summary()
    local w = (menu and menu.layout_w or Screen:getWidth()) - px(28)
    if w < px(160) then w = px(160) end
    local pad_lr = px(14)
    local inner_w = w - pad_lr * 2 - 2

    local group = VerticalGroup:new{ align = "left" }

    -- 今日阅读
    group[#group + 1] = TextWidget:new{
        text = _("今日阅读"),
        face = Font:getFace("cfont", 13),
        bold = true,
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
    }
    group[#group + 1] = VerticalSpan:new{ width = px(2) }
    local today_row = HorizontalGroup:new{ align = "bottom" }
    today_row[#today_row + 1] = TextWidget:new{
        text = kbstats.formatMinutes(summary.today_seconds),
        face = Font:getFace("cfont", 26),
        bold = true,
    }
    if summary.daily_goal_minutes then
        today_row[#today_row + 1] = HorizontalSpan:new{ width = px(6) }
        today_row[#today_row + 1] = TextWidget:new{
            text = T(_("/ 目标 %1 分钟"), summary.daily_goal_minutes),
            face = Font:getFace("cfont", 12),
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        }
    end
    group[#group + 1] = today_row
    if summary.daily_goal_minutes then
        group[#group + 1] = VerticalSpan:new{ width = px(8) }
        group[#group + 1] = ProgressWidget:new{
            width = inner_w, height = px(8),
            margin_h = 1, margin_v = 1, radius = px(4), bordersize = 1,
            bordercolor = Blitbuffer.COLOR_BLACK,
            bgcolor = Blitbuffer.COLOR_GRAY_E,
            fillcolor = Blitbuffer.COLOR_BLACK,
            percentage = (summary.today_pct or 0) / 100,
        }
    end

    -- 分隔线
    group[#group + 1] = VerticalSpan:new{ width = px(11) }
    group[#group + 1] = make_divider(inner_w, Blitbuffer.COLOR_GRAY_D)
    group[#group + 1] = VerticalSpan:new{ width = px(10) }

    -- 三列统计：连续阅读 / 本周打卡 / 今年读完
    local col_w = math.floor(inner_w / 3)
    local col_h = text_height_px(19, true) + px(3) + text_height_px(11)
    local function stat_col(value, label)
        return CenterContainer:new{
            dimen = Geom:new{ w = col_w, h = col_h },
            VerticalGroup:new{
                align = "center",
                TextWidget:new{
                    text = value,
                    face = Font:getFace("cfont", 19),
                    bold = true,
                },
                VerticalSpan:new{ width = px(3) },
                TextWidget:new{
                    text = label,
                    face = Font:getFace("cfont", 11),
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                },
            },
        }
    end
    local year_value
    if summary.yearly_goal then
        year_value = T(_("%1/%2 本"), summary.year_count or 0, summary.yearly_goal)
    else
        year_value = T(_("%1 本"), summary.year_count or 0)
    end
    local stats_row = HorizontalGroup:new{
        align = "center",
        stat_col(T(_("%1 天"), summary.streak or 0), _("连续阅读")),
        stat_col(T(_("%1 天"), summary.week_active or 0), _("本周打卡")),
        stat_col(year_value, _("今年读完")),
    }
    group[#group + 1] = CenterContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = inner_w, h = col_h },
        stats_row,
    }

    -- 本周打卡圆点
    local dots = {}
    for _, d in ipairs(summary.week or {}) do
        dots[#dots + 1] = tostring(d.label or "") .. (d.done and " ●" or " ○")
    end
    if #dots > 0 then
        group[#group + 1] = VerticalSpan:new{ width = px(8) }
        group[#group + 1] = make_divider(inner_w, Blitbuffer.COLOR_GRAY_E)
        group[#group + 1] = VerticalSpan:new{ width = px(6) }
        group[#group + 1] = TextBoxWidget:new{
            text = table.concat(dots, "   "),
            face = Font:getFace("cfont", 13),
            width = inner_w,
            height = math.ceil(text_height_px(13) * 1.25),
            alignment = "center",
            fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        }
    end
    group[#group + 1] = HorizontalSpan:new{ width = inner_w }

    local card = FrameContainer:new{
        bordersize = 1, margin = 0, radius = px(8),
        padding_top = px(13), padding_bottom = px(12),
        padding_left = pad_lr, padding_right = pad_lr,
        color = Blitbuffer.COLOR_GRAY_B,
        background = Blitbuffer.COLOR_WHITE,
        group,
    }
    return VerticalGroup:new{
        align = "center",
        VerticalSpan:new{ width = px(10) },
        card,
    }
end

function kbpages.buildStatsHomeWidget(menu)
    local summary = kbstats.summary()
    local w = (menu and menu.layout_w or Screen:getWidth()) - px(24)
    if w < px(160) then w = px(160) end
    local pad_lr = px(12)
    local inner_w = w - pad_lr * 2 - 2

    local today_label = summary.daily_goal_minutes
        and T(_("今日阅读 · 目标 %1 分钟"), summary.daily_goal_minutes)
        or _("今日阅读")
    local year_value
    if summary.yearly_goal then
        year_value = T(_("%1/%2 本"), summary.year_count or 0, summary.yearly_goal)
    else
        year_value = T(_("%1 本"), summary.year_count or 0)
    end

    local col_w = math.floor((inner_w - 2) / 3)
    local col_h = text_height_px(18, true) + px(3) + text_height_px(11)
    local function stat_col(value, label)
        return CenterContainer:new{
            dimen = Geom:new{ w = col_w, h = col_h },
            VerticalGroup:new{
                align = "center",
                TextWidget:new{
                    text = value,
                    face = Font:getFace("cfont", 18),
                    bold = true,
                },
                VerticalSpan:new{ width = px(3) },
                TextWidget:new{
                    text = label,
                    face = Font:getFace("cfont", 11),
                    fgcolor = Blitbuffer.COLOR_DARK_GRAY,
                },
            },
        }
    end
    local function vdiv()
        return LineWidget:new{
            dimen = Geom:new{ x = 0, y = 0, w = 1, h = math.max(1, col_h - px(2)) },
            background = Blitbuffer.COLOR_GRAY_D,
        }
    end
    local row = HorizontalGroup:new{
        align = "center",
        stat_col(kbstats.formatMinutes(summary.today_seconds), today_label),
        vdiv(),
        stat_col(T(_("%1 天"), summary.streak or 0), _("连续阅读")),
        vdiv(),
        stat_col(year_value, _("今年读完")),
    }
    local body = CenterContainer:new{
        dimen = Geom:new{ x = 0, y = 0, w = inner_w, h = col_h },
        row,
    }
    local card = FrameContainer:new{
        bordersize = 1, margin = 0, radius = px(8),
        padding_top = px(10), padding_bottom = px(9),
        padding_left = pad_lr, padding_right = pad_lr,
        color = Blitbuffer.COLOR_GRAY_B,
        background = Blitbuffer.COLOR_WHITE,
        body,
    }
    return VerticalGroup:new{
        align = "center",
        VerticalSpan:new{ width = px(8) },
        card,
        VerticalSpan:new{ width = px(2) },
    }
end

function kbpages.buildStatsEmptyWidget(menu)
    local w = (menu and menu.layout_w or Screen:getWidth()) - px(28)
    if w < px(160) then w = px(160) end
    local pad_lr = px(14)
    local inner_w = w - pad_lr * 2 - 2
    local group = VerticalGroup:new{ align = "center" }
    group[#group + 1] = TextWidget:new{
        text = _("今年还没有读完的书"),
        face = Font:getFace("cfont", 15),
        bold = true,
    }
    group[#group + 1] = VerticalSpan:new{ width = px(5) }
    group[#group + 1] = TextBoxWidget:new{
        text = _("从书架打开一本书读到结尾，就会记录在这里。"),
        face = Font:getFace("cfont", 12),
        width = inner_w,
        height = math.ceil(text_height_px(12) * 1.35),
        alignment = "center",
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
        bgcolor = Blitbuffer.COLOR_GRAY_E,
    }
    group[#group + 1] = HorizontalSpan:new{ width = inner_w }
    local card = FrameContainer:new{
        bordersize = 1, margin = 0, radius = px(8),
        padding_top = px(14), padding_bottom = px(12),
        padding_left = pad_lr, padding_right = pad_lr,
        color = Blitbuffer.COLOR_GRAY_D,
        background = Blitbuffer.COLOR_GRAY_E,
        group,
    }
    return VerticalGroup:new{
        align = "center",
        VerticalSpan:new{ width = px(2) },
        card,
    }
end

function kbpages.showStats(plugin)
    local old = kbpages._stats_grid
    if old and not old._closing then
        forget(old)
        UIManager:close(old)
    end
    local summary = kbstats.summary()
    local entries = {}
    entries[#entries + 1] = {
        kind = "custom",
        build = function(menu) return kbpages.buildStatsSummaryWidget(menu, summary) end,
    }
    entries[#entries + 1] = {
        kind = "header",
        text = summary.yearly_goal
            and T(_("今年读完的图书 · %1/%2 本"), summary.year_count, summary.yearly_goal)
            or T(_("今年读完的图书 · %1 本"), summary.year_count),
    }
    if summary.year_count == 0 then
        entries[#entries + 1] = {
            kind = "custom",
            build = function(menu) return kbpages.buildStatsEmptyWidget(menu) end,
        }
    else
        for i, b in ipairs(summary.year_books) do
            entries[#entries + 1] = {
                kind = "statbook",
                text = b.title or _("未命名"),
                cover = safe_series_cover_url(b.series_id),
                _stat_index = i,
            }
        end
    end
    local grid
    grid = KbGrid:new{
        title = T(_("%1 · 阅读统计"), kbsettings.getShelfName()),
        subtitle = _("仅统计通过本插件打开的书籍"),
        item_table = entries,
        view_mode = "grid",
        hide_bottom_status = true,
        left_button_cb = function(g)
            kbpages.showStatsMenu(plugin, g)
        end,
        close_cb = function(g)
            forget(g)
            if kbpages._stats_grid == g then kbpages._stats_grid = nil end
        end,
    }
    remember(grid)
    kbpages._stats_grid = grid
    kbpages._dev_last_grid = grid
    UIManager:show(grid)
    return grid
end

function kbpages.showStatsMenu(plugin, grid)
    local summary = kbstats.summary()
    local dialog
    dialog = ButtonDialog:new{
        title = T(_("%1 · 阅读统计与目标"), kbsettings.getShelfName()),
        buttons = {
            {
                {
                    text = summary.daily_goal_minutes
                        and T(_("每日目标：%1 分钟…"), summary.daily_goal_minutes)
                        or _("每日目标：未设置…"),
                    callback = function()
                        UIManager:close(dialog)
                        if plugin and plugin.showStatsGoalDialog then
                            plugin:showStatsGoalDialog("daily", function()
                                kbpages.showStats(plugin)
                            end)
                        end
                    end,
                },
            },
            {
                {
                    text = summary.yearly_goal
                        and T(_("年度目标：%1 本…"), summary.yearly_goal)
                        or _("年度目标：未设置…"),
                    callback = function()
                        UIManager:close(dialog)
                        if plugin and plugin.showStatsGoalDialog then
                            plugin:showStatsGoalDialog("yearly", function()
                                kbpages.showStats(plugin)
                            end)
                        end
                    end,
                },
            },
            {
                {
                    text = T(_("首页显示阅读概览：%1"), kbsettings.getShowStatsHome() and _("开") or _("关")),
                    callback = function()
                        kbsettings.setShowStatsHome(not kbsettings.getShowStatsHome())
                        UIManager:close(dialog)
                        UIManager:show(InfoMessage:new{
                            text = kbsettings.getShowStatsHome() and _("首页阅读概览已开启（下次打开书架生效）") or _("首页阅读概览已关闭（下次打开书架生效）"),
                            timeout = 3,
                        })
                    end,
                },
            },
            {
                {
                    text = _("清空阅读统计"),
                    callback = function()
                        UIManager:close(dialog)
                        local confirm
                        confirm = ConfirmBox:new{
                            text = _("将清空阅读时长、连续天数和今年读完的图书记录，确定？"),
                            ok_text = _("清空"),
                            ok_callback = function()
                                UIManager:close(confirm)
                                kbstats.clearAll()
                                kbpages.showStats(plugin)
                            end,
                            cancel_text = _("取消"),
                            cancel_callback = function() UIManager:close(confirm) end,
                        }
                        UIManager:show(confirm)
                    end,
                },
            },
            {
                {
                    text = _("关闭"),
                    callback = function() UIManager:close(dialog) end,
                },
            },
        },
    }
    UIManager:show(dialog)
end

function kbpages.showHomeMenu(plugin, grid)
    local dialog
    local src = kbpages._home_cache and kbpages._home_cache.source or kbapi.mode_name()
    dialog = ButtonDialog:new{
        title = T(_("%1 · 数据源：%2"), kbsettings.getShelfName(), src),
        buttons = {
            {
                {
                    text = _("刷新书架"),
                    callback = function()
                        UIManager:close(dialog)
                        kbpages.closeAll()
                        kbpages.showHome(plugin)
                    end,
                },
            },
            {
                {
                    text = _("阅读统计与目标…"),
                    callback = function()
                        UIManager:close(dialog)
                        kbpages.showStats(plugin)
                    end,
                },
            },
            {
                {
                    text = _("设置"),
                    callback = function()
                        UIManager:close(dialog)
                        plugin:showSettingsDialog(function()
                            kbpages.closeAll()
                            kbpages.showHome(plugin)
                        end)
                    end,
                },
            },
            {
                {
                    text = _("阅读进度同步（kosync）说明"),
                    callback = function()
                        UIManager:close(dialog)
                        plugin:showKosyncHelp()
                    end,
                },
            },
            {
                {
                    text = _("关闭"),
                    callback = function() UIManager:close(dialog) end,
                },
            },
        },
    }
    UIManager:show(dialog)
end

------------------------------------------------------------------------
-- 库内系列网格（服务端每页 20 个系列，按需拉取）
------------------------------------------------------------------------
function kbpages.showLibrary(plugin, parent_grid, library_item, libraries, initial_scroll, opts)
    opts = opts or {}
    logger.dbg("KavitaBooks: showLibrary", library_item.text)
    local first_url = library_item.href
    if not first_url then
        show_error("缺少资料库地址")
        return
    end
    local function page_url(sp)
        local base = first_url:gsub("([?&])pageNumber=%d+&?", "%1"):gsub("[?&]$", "")
        if base:find("?", 1, true) then
            return string.format("%s&pageNumber=%d", base, sp)
        end
        return string.format("%s?pageNumber=%d", base, sp)
    end

    local cache_key = "lib_" .. tostring(library_item.id)
    local sort_context = "library"
    local sort_options = LIBRARY_SORTS

    NetworkMgr:runWhenConnected(function()
        local sort_mode = kbsettings.getSortMode(sort_context)
        -- 缓存只存原始列表（与排序无关），切换排序时在本地重排，不再重新请求网络
        local cache = (opts.use_cache and kbpages._lib_cache and kbpages._lib_cache[cache_key]) or nil

        if not cache then
            local busy = show_busy(T(_("正在加载「%1」…"), library_item.text or ""))
            local lid = tostring(library_item.id)
            -- 智能排序需要全量数据 + 本地下载/阅读信号；只有 OPDS 且选择「原始顺序」时保留按需分页
            if sort_mode == "original" and not kbapi.ready() then
                local feed, err = kbopds.fetchFeed(page_url(1))
                if not feed then
                    close_busy(busy)
                    show_error(err, _("无法读取资料库"))
                    return
                end
                local list, meta = kbopds.parse_feed(feed, "series")
                local per = (meta and meta.perpage) or 20
                local first = {}
                for i, it in ipairs(list) do
                    if it.href then first[#first + 1] = it end
                end
                cache = {
                    mode = "lazy", first = first,
                    total = (meta and meta.total) or #first,
                    per = per, source = "OPDS",
                }
            else
                local raw, source
                if kbapi.ready() then
                    local all = kbapi.all_series(nil)
                    if all then
                        local filtered = {}
                        for _, it in ipairs(all) do
                            if tostring(it.library_id) == lid then filtered[#filtered + 1] = it end
                        end
                        if #filtered > 0 then
                            raw, source = filtered, "Kavita API"
                        end
                    end
                end
                if not raw then
                    -- OPDS 拉全库（每页 20），随后本地排序（REST 关闭/不可用/全量失败时的回退）
                    local all_items = {}
                    local total = 0
                    for sp = 1, 20 do
                        local feed = kbopds.fetchFeed(page_url(sp))
                        if not feed then break end
                        local list, meta = kbopds.parse_feed(feed, "series")
                        if not list or #list == 0 then break end
                        for _, it in ipairs(list) do
                            if it.href then all_items[#all_items + 1] = it end
                        end
                        total = (meta and meta.total) or total
                        if total > 0 and #all_items >= total then break end
                        if meta and #list < (meta.perpage or 20) then break end
                    end
                    if #all_items == 0 then
                        close_busy(busy)
                        show_error(_("无法读取资料库"))
                        return
                    end
                    raw, source = all_items, "OPDS"
                end
                cache = { mode = "static", items = raw, total = #raw, source = source }
            end
            close_busy(busy)
            kbpages._lib_cache = kbpages._lib_cache or {}
            kbpages._lib_cache[cache_key] = cache
        end
        logger.dbg("KavitaBooks: library feed", cache.mode, cache.source, tostring(cache.total))

        local items, count, fetch_page, api_perpage, loaded_pages
        if cache.mode == "lazy" then
            items = {}
            for i, it in ipairs(cache.first or {}) do items[i] = it end
            count = cache.total
            api_perpage = cache.per
            loaded_pages = { [1] = true }
            fetch_page = function(sp)
                local f, e = kbopds.fetchFeed(page_url(sp))
                if not f then
                    UIManager:show(InfoMessage:new{
                        text = T(_("加载失败：%1"), e or _("未知错误")),
                        timeout = 4,
                    })
                    return nil
                end
                local l, m = kbopds.parse_feed(f, "series")
                return l, m.total, m.perpage
            end
        else
            items = kbpages.sortEntries(cache.items, sort_mode, "series")
            count = #items
        end

        local subtitle = T(_("共 %1 个系列"), cache.total or count)
        if cache.source then subtitle = subtitle .. " · " .. cache.source end

        local grid
        local function reopen(use_cache)
            if grid and not grid._closing then
                forget(grid)
                UIManager:close(grid)
            end
            kbpages.showLibrary(plugin, parent_grid, library_item, libraries, nil, { use_cache = use_cache })
        end
        grid = KbGrid:new{
            title = library_item.text,
            subtitle = subtitle,
            items = items,
            count = count,
            api_perpage = api_perpage,
            loaded_pages = loaded_pages,
            fetch_page = fetch_page,
            view_mode = kbsettings.getViewMode(),
            filter_text = library_item.text or _("资料库"),
            filter_cb = function()
                kbpages.showLibraryPicker(plugin, library_item.id, libraries, function(lib)
                    if lib and tostring(lib.id) == tostring(library_item.id) then
                        return
                    end
                    forget(grid)
                    UIManager:close(grid)
                    if lib then
                        kbpages.showLibrary(plugin, parent_grid, lib, libraries)
                    elseif not parent_grid then
                        kbpages.showHome(plugin)
                    end
                end)
            end,
            sort_text = kbpages.sort_label(sort_options, sort_mode),
            sort_cb = function()
                kbpages.showSortDialog(_("资料库排序"), sort_options, sort_mode, function(v)
                    kbsettings.setSortMode(sort_context, v)
                    reopen(true)
                end)
            end,
            view_text = kbpages.view_label(),
            view_cb = function()
                kbsettings.setViewMode(kbsettings.getViewMode() == "list" and "grid" or "list")
                reopen(true)
            end,
            title_bar_left_icon = "back.top",
            left_button_cb = function(g)
                forget(grid)
                UIManager:close(g or grid)
            end,
            close_cb = function(g) forget(g) end,
            local_count_cb = function(entry) return kbpages.localCount(entry.text) end,
            read_progress_cb = function(entry) return kbpages.seriesReadRatio(entry) end,
            meta_text_cb = function(e)
                if e.author and e.author ~= "" then return e.author end
                if e.pages then return T(_("%1 页"), tostring(e.pages)) end
                return ""
            end,
            is_selectable_cb = function(entry) return entry and entry.kind == "series" end,
            delete_local_cb = function(g, entries) kbpages.confirmDeleteLocal(g, entries) end,
            item_select_cb = function(g, item, cell)
                kbpages.openSeries(plugin, item, { grid = g, cell = cell, entry = item })
            end,
            item_hold_cb = function(g, item)
                kbpages.showSeriesSummary(item, function()
                    if g and not g._closing then g:selectEntry(item) end
                end)
            end,
        }
        kbpages._dev_last_grid = grid
        remember(grid)
        push_view({ kind = "library", widget = grid, library = library_item, libraries = libraries })
        UIManager:show(grid)
        if initial_scroll and initial_scroll > 0 then
            UIManager:nextTick(function()
                if not grid._closing then
                    grid.scroll:scrollToRatio(nil, initial_scroll)
                end
            end)
        end
        if plugin._dev_select_n then
            local n = plugin._dev_select_n
            plugin._dev_select_n = nil
            UIManager:nextTick(function()
                if grid and not grid._closing then
                    grid:setSelectionMode(true)
                    grid:selectFirstN(n)
                end
            end)
        end
        if opts.on_shown then pcall(opts.on_shown, grid) end
    end)
end

function kbpages.showSeriesSummary(item, on_multi_select)
    local lines = {}
    if item.author and item.author ~= "" then
        table.insert(lines, _("作者：") .. item.author)
    end
    if item.labels and #item.labels > 0 then
        table.insert(lines, _("分类：") .. table.concat(item.labels, " / "))
    end
    if item.summary and item.summary ~= "" then
        table.insert(lines, "")
        table.insert(lines, item.summary)
    end
    if #lines == 0 then
        lines = { _("暂无简介") }
    end
    local viewer
    local buttons_table
    if on_multi_select then
        buttons_table = {
            {
                {
                    text = _("多选"),
                    callback = function()
                        viewer:onClose()
                        on_multi_select()
                    end,
                },
                {
                    text = _("关闭"),
                    callback = function()
                        viewer:onClose()
                    end,
                },
            },
        }
    end
    viewer = TextViewer:new{
        title = item.text or _("系列简介"),
        text = table.concat(lines, "\n"),
        buttons_table = buttons_table,
    }
    UIManager:show(viewer)
end

------------------------------------------------------------------------
-- 系列卷册
------------------------------------------------------------------------
function kbpages.openSeries(plugin, series_item, opts)
    local url = series_item.href or kbopds.series_url(series_item.id)
    if not url then
        show_error("缺少系列地址")
        return
    end
    NetworkMgr:runWhenConnected(function()
        local busy = show_busy(T(_("正在加载「%1」…"), series_item.text or ""))
        local feed, err = kbopds.fetchFeed(url)
        close_busy(busy)
        if not feed then
            show_error(err, _("无法读取系列"))
            return
        end
        local books = kbopds.parse_feed(feed, "book")
        local valid = {}
        for _, b in ipairs(books) do
            if b.download_url then
                table.insert(valid, b)
            end
        end
        if #valid == 0 then
            UIManager:show(InfoMessage:new{
                text = _("这个系列里没有可下载的文件"),
                timeout = 3,
            })
            return
        end
        local title = series_item.text or _("系列")
        if #valid == 1 then
            -- 单本系列：点封面直接下载并打开
            local nav_opts = {}
            for k, v in pairs(opts or {}) do nav_opts[k] = v end
            nav_opts.chapter_context = {
                series_title = title,
                series_item = series_item,
                books = valid,
                index = 1,
                book = valid[1],
                label = chapter_display_title(title, valid[1].text),
            }
            kbpages.downloadAndOpen(plugin, title, valid[1], nav_opts)
            return
        end
        kbpages.showSeriesMenu(plugin, title, series_item, valid, opts)
    end)
end

-- 卷册列表/网格副信息。列表模式下信息挤在同一行，过长会把卷号标题挤成省略号：
-- 当「状态 + 格式 + 大小 + 进度 + 已下载」超过 3 段或 28 字符时，列表用精简版（去掉格式/大小），
-- 网格与其它场景仍用完整版（meta_text）。
local function series_entry_meta(e)
    local b = e.book or {}
    local status
    if b.is_continue then
        status = _("继续阅读")
    elseif b.progress == "reading" then
        status = _("阅读中")
    elseif b.progress == "done" then
        status = _("已读完")
    end
    local plabel
    local ratio = e._read_ratio
    if ratio and ratio > 0.004 then
        plabel = kbpages.progressLabel(ratio)
        if plabel and ratio >= 0.995 and status == _("已读完") then
            plabel = nil
        end
    end
    local downloaded = kbpages.isValidLocalFile(e.local_path)
    local function build(with_details)
        local parts = {}
        if status then parts[#parts + 1] = status end
        if with_details then
            if b.format then parts[#parts + 1] = b.format end
            if b.size then parts[#parts + 1] = b.size end
        end
        if plabel then parts[#parts + 1] = plabel end
        if downloaded then parts[#parts + 1] = _("已下载") end
        return table.concat(parts, " · ")
    end
    local full = build(true)
    local parts_count = (status and 1 or 0) + (b.format and 1 or 0) + (b.size and 1 or 0)
        + (plabel and 1 or 0) + (downloaded and 1 or 0)
    local compact = full
    if parts_count > 3 or #util.splitToChars(full) > 28 then
        compact = build(false)
    end
    return full, compact
end

function kbpages.showSeriesMenu(plugin, title, series_item, books, opts)
    opts = opts or {}
    local sort_context = "series"
    local sort_options = SERIES_SORTS
    local sort_mode = kbsettings.getSortMode(sort_context)
    local view_mode = kbsettings.getViewMode()

    -- 卷册显示名：去掉与系列名重复的前缀（如 "citrus～柑橘味香气～ - 1 话" → "1 话"），避免网格标题被截断后分不清卷号
    local function display_title(raw)
        local rest = chapter_display_title(title, raw)
        if rest ~= "" then return rest end
        return raw
    end

    -- 先构造条目（含本地路径），再按统一排序器排序（默认智能排序：继续阅读置顶 + 已下载/已读优先）
    local entries = {}
    for i, b in ipairs(books) do
        local _, bpath = kbpages.bookPath(title, b)
        local entry = {
            kind = "book",
            text = display_title(b.text),
            book = b,
            series_index = i,
            bold = b.is_continue or nil,
            local_path = bpath,
            cover = b.cover,
            cover_url = b.cover,
        }
        entries[i] = entry
    end
    entries = kbpages.sortEntries(entries, sort_mode, "book")

    -- 阅读顺序始终按 Kavita 系列返回的卷册顺序，不受当前展示排序影响
    local function chapter_context_for(entry)
        if not (entry and entry.kind == "book" and entry.book) then return nil end
        return {
            series_title = title,
            series_item = series_item,
            series_id = extract_series_id(series_item),
            books = books,
            index = entry.series_index,
            book = entry.book,
            label = entry.text,
        }
    end

    local function refresh_entry(entry)
        local is_local = kbpages.isValidLocalFile(entry.local_path)
        entry.book._is_local = is_local
        entry.local_count = is_local and 1 or 0
        entry._read_ratio = kbpages.bookReadRatio(entry)
        if entry.kind == "book" and entry.book and entry.book.is_continue then
            entry.bold = true
        else
            entry.bold = nil
        end
        local m, compact_m = series_entry_meta(entry)
        entry.meta_text = m
        entry.mandatory = compact_m
    end

    for _, e in ipairs(entries) do
        refresh_entry(e)
        e.callback = function()
            kbpages.downloadAndOpen(plugin, title, e.book, {
                grid = opts.grid, cell = opts.cell, entry = opts.entry,
                book_entry = e,
                chapter_context = chapter_context_for(e),
            })
        end
    end

    local function refresh_parent_grid()
        if opts.grid and opts.grid.refreshLocalStatus then
            opts.grid:refreshLocalStatus()
        end
    end

    local page
    local function reopen()
        if page and not page._closing then
            forget(page)
            UIManager:close(page)
        end
        kbpages.showSeriesMenu(plugin, title, series_item, books, opts)
    end
    local function sort_cb()
        kbpages.showSortDialog(_("卷册排序"), sort_options, sort_mode, function(v)
            kbsettings.setSortMode(sort_context, v)
            reopen()
        end)
    end
    local function view_cb()
        kbsettings.setViewMode(kbsettings.getViewMode() == "list" and "grid" or "list")
        reopen()
    end

    if view_mode == "list" then
        local menu
        menu = KbGrid.KbListMenu:new{
            title = title,
            subtitle = T(_("共 %1 本"), #books),
            item_table = entries,
            is_popout = false,
            is_borderless = true,
            title_bar_fm_style = true,
            title_bar_left_icon = "back.top",
            cover_mode = true,
            sort_text = kbpages.sort_label(sort_options, sort_mode),
            sort_cb = sort_cb,
            view_text = kbpages.view_label(),
            view_cb = view_cb,
        }
        menu.sel_delete_cb = function(m)
            local sel = {}
            for _, e in ipairs(m.item_table) do
                if m.sel_selected and m.sel_selected[e] then
                    sel[#sel + 1] = e
                end
            end
            kbpages.confirmDeleteVolumes(m, sel, function(removed)
                for _, e in ipairs(m.item_table) do refresh_entry(e) end
                m:refreshRows()
                refresh_parent_grid()
            end)
        end
        if plugin._dev_list_page then
            local p = plugin._dev_list_page
            plugin._dev_list_page = nil
            UIManager:nextTick(function() menu:onGotoPage(p) end)
        end
        menu.onLeftButtonTap = function()
            if menu.selection_mode then
                menu:setSelectionMode(false)
                return
            end
            forget(menu)
            UIManager:close(menu)
        end
        menu.onMenuHold = function(m, item)
            if m.selection_mode or not (item and item.book) then
                return true
            end
            local local_path = item.local_path
            local dialog
            local buttons = {
                {
                    {
                        text = _("多选"),
                        callback = function()
                            UIManager:close(dialog)
                            m:setSelectionMode(true, item)
                        end,
                    },
                },
                {
                    {
                        text = _("下载并打开") ,
                        callback = function()
                            UIManager:close(dialog)
                            kbpages.downloadAndOpen(plugin, title, item.book, {
                                grid = opts.grid, cell = opts.cell, entry = opts.entry,
                                book_entry = item, chapter_context = chapter_context_for(item),
                            })
                        end,
                    },
                },
                {
                    {
                        text = _("重新下载并打开"),
                        callback = function()
                            UIManager:close(dialog)
                            kbpages.downloadAndOpen(plugin, title, item.book, {
                                force = true, grid = opts.grid, cell = opts.cell, entry = opts.entry,
                                book_entry = item, chapter_context = chapter_context_for(item),
                            })
                        end,
                    },
                },
            }
            if local_path and util.pathExists(local_path) then
                table.insert(buttons, {
                    {
                        text = _("删除本地文件"),
                        callback = function()
                            UIManager:close(dialog)
                            local ok_rm = kbpages.deleteLocalBook(local_path)
                            refresh_entry(item)
                            m:refreshRows()
                            refresh_parent_grid()
                            UIManager:show(InfoMessage:new{
                                text = ok_rm and _("已删除本地文件") or _("删除失败"),
                                timeout = 2,
                            })
                        end,
                    },
                })
            end
            table.insert(buttons, {
                {
                    text = _("取消"),
                    callback = function() UIManager:close(dialog) end,
                },
            })
            dialog = ButtonDialog:new{
                title = item.text,
                buttons = buttons,
            }
            UIManager:show(dialog)
            return true
        end
        menu.close_callback = function() forget(menu) end
        page = menu
        remember(menu)
        push_view({ kind = "series", widget = menu, title = title, series_item = series_item, books = books })
        kbpages._dev_last_menu = menu
        UIManager:show(menu)
        if opts.initial_page and tonumber(opts.initial_page) and tonumber(opts.initial_page) > 1 then
            local target_page = tonumber(opts.initial_page)
            UIManager:nextTick(function()
                if not menu._closing and menu.onGotoPage then
                    menu:onGotoPage(target_page)
                end
            end)
        end
        if opts.on_shown then pcall(opts.on_shown, menu) end
        return
    end

    -- 封面网格视图（卷册封面懒加载）
    local grid
    grid = KbGrid:new{
        title = title,
        subtitle = T(_("共 %1 本"), #books),
        item_table = entries,
        view_mode = "grid",
        sort_text = kbpages.sort_label(sort_options, sort_mode),
        sort_cb = sort_cb,
        view_text = kbpages.view_label(),
        view_cb = view_cb,
        is_selectable_cb = function(e) return e and e.kind == "book" end,
        local_count_cb = function(e)
            if e.kind == "book" then
                return kbpages.isValidLocalFile(e.local_path) and 1 or 0
            end
            return 0
        end,
        read_progress_cb = function(e)
            if e.kind == "book" then
                return kbpages.bookReadRatio(e)
            end
            return nil
        end,
        meta_text_cb = function(e) return e.meta_text or series_entry_meta(e) end,
        delete_local_cb = function(g, sel)
            kbpages.confirmDeleteVolumes(g, sel, function(removed)
                for _, e in ipairs(entries) do refresh_entry(e) end
                if g and g.refreshLocalStatus then g:refreshLocalStatus() end
                refresh_parent_grid()
            end)
        end,
        item_select_cb = function(g, item, cell)
            kbpages.downloadAndOpen(plugin, title, item.book, {
                grid = opts.grid, cell = opts.cell, entry = opts.entry,
                book_entry = item, book_cell = cell, book_grid = g,
                chapter_context = chapter_context_for(item),
            })
        end,
        item_hold_cb = function(g, item)
            if not g.selection_mode then
                g:setSelectionMode(true)
                g:selectEntry(item)
            end
        end,
        left_button_cb = function(g)
            forget(g)
            UIManager:close(g)
        end,
        close_cb = function(g) forget(g) end,
    }
    page = grid
    remember(grid)
    push_view({ kind = "series", widget = grid, title = title, series_item = series_item, books = books })
    if plugin._dev_list_page then
        plugin._dev_list_page = nil
    end
    kbpages._dev_last_grid = grid
    UIManager:show(grid)
    if opts.initial_scroll and opts.initial_scroll > 0 then
        UIManager:nextTick(function()
            if not grid._closing and grid.scroll then
                grid.scroll:scrollToRatio(nil, opts.initial_scroll)
            end
        end)
    end
    if opts.on_shown then pcall(opts.on_shown, grid) end
end

------------------------------------------------------------------------
-- 下载并打开
------------------------------------------------------------------------
function kbpages.bookPath(series_title, book)
    local root = kbsettings.getDownloadDir()
    local safe_series = safe_component(series_title, "Kavita", 100)
    local fname = book and book.filename
    if not fname or fname == "" then
        local ext = (book and book.format or "epub"):lower()
        fname = (book and book.text or "book") .. "." .. ext
    end
    local fallback_ext = (book and book.format or "epub"):lower():gsub("[^%w]", "")
    if fallback_ext == "" then fallback_ext = "epub" end
    local safe_fname = safe_component(fname, "book." .. fallback_ext, 200)
    -- 避免书名恰好以 .part/.tmp 结尾时被下载/清理逻辑当成临时文件（localCount 会忽略它们）
    if safe_fname:match("%.part$") or safe_fname:match("%.tmp$") then
        safe_fname = safe_fname .. "_"
    end
    local dir = root .. "/" .. safe_series
    return dir, dir .. "/" .. safe_fname
end

function kbpages.downloadAndOpen(plugin, series_title, book, opts)
    opts = opts or {}
    local dir, path = kbpages.bookPath(series_title, book)

    if util.pathExists(path) and not opts.force then
        if kbpages.isValidLocalFile(path) then
            logger.info("KavitaBooks: already downloaded, open directly", path)
            kbpages.openLocalFile(plugin, path, opts)
            return
        end
        -- 旧版本下载收尾 bug 留下的截断文件：删掉重新下载
        logger.warn("KavitaBooks: local file invalid, re-download", path)
        os.remove(path)
    end

    NetworkMgr:runWhenConnected(function()
        local expected = parse_size_bytes(book.size)
        local toast = show_progress_toast(T(_("正在下载：%1"), book.text or ""), expected)
        local grid = opts.grid
        local cell = opts.book_cell or opts.cell
        if not cell and grid and opts.entry and grid.cell_by_entry then
            cell = grid.cell_by_entry[opts.entry]
        end
        -- 仅测试钩子（devAuto）使用：下载开始若干秒后自动触发同一取消路径
        local cancel_after = opts.cancel_after
        local started = socket.gettime()
        local last_ui = -1
        local dev_dumped = false
        local on_progress = function(written)
            if cancel_after and not toast.cancelled and (socket.gettime() - started) >= cancel_after then
                toast:cancel()
            end
            -- 进度 UI 最多每 0.5 秒刷新一次：每次刷新都要等 EPDC 扫描完成，回调过频会拖慢下载。
            local now = socket.gettime()
            local need_dump = opts.dev_dump_at and not dev_dumped and expected and expected > 0
                and written / expected >= opts.dev_dump_at
            if (last_ui < 0 or now - last_ui >= 0.5 or need_dump) and not toast.cancelled then
                last_ui = now
                toast:setProgress(written, expected)
                if cell then
                    local ratio, pct_text
                    if expected and expected > 0 then
                        ratio = math.min(0.99, written / expected)
                        pct_text = string.format("%d%%", math.min(99, math.floor(written / expected * 100)))
                    else
                        pct_text = kbpages.humanSize(written)
                    end
                    cell:setProgress(ratio, pct_text)
                end
                UIManager:forceRePaint()
            end
            -- 测试钩子：真实下载到指定进度时截一帧
            if need_dump then
                dev_dumped = true
                wait_epdc()
                UIManager:setDirty("all", "full")
                UIManager:forceRePaint()
                pcall(function() Device.screen.bb:writePNG(opts.dev_dump_path) end)
                logger.info("KavitaBooks: devAuto dldump", opts.dev_dump_path)
            end
            -- 下载是同步阻塞调用：主动抽取并处理输入队列，让「取消」按钮点击生效
            if UIManager.drainInput then
                UIManager:drainInput()
            end
            if toast.cancelled then
                return false
            end
        end
        local ok, err = kbdownload.to_file(book.download_url, path, dir, on_progress)
        toast:close()
        if cell then cell:clearProgress() end
        if not ok then
            -- 取消/失败后如系列目录是本次新建且为空则顺手移除，不在下载目录里留空壳
            if dir and dir ~= kbsettings.getDownloadDir() then pcall(lfs.rmdir, dir) end
            if err == "cancelled" or toast.cancelled then
                logger.info("KavitaBooks: download cancelled", path)
                UIManager:show(InfoMessage:new{
                    text = _("已取消下载"),
                    timeout = 3,
                })
                if opts.dev_dump_after then
                    UIManager:scheduleIn(0.4, function()
                        local okpng, perr = pcall(function() Device.screen.bb:writePNG(opts.dev_dump_after) end)
                        logger.info("KavitaBooks: devAuto dump", opts.dev_dump_after, tostring(okpng), tostring(perr))
                    end)
                end
                return
            end
            logger.warn("KavitaBooks: download failed", err)
            show_error(err, _("下载失败"))
            return
        end
        logger.info("KavitaBooks: downloaded", path)
        if opts.book_entry then
            if cell then cell:setLocalCount(1) end
            opts.book_entry._is_local = true
            if opts.book_grid and opts.book_grid.refreshLocalStatus then
                opts.book_grid:refreshLocalStatus()
            end
            if grid and grid.refreshLocalStatus then
                grid:refreshLocalStatus()
            end
        elseif cell then
            cell:setLocalCount(kbpages.localCount(series_title))
        elseif grid and grid.refreshLocalStatus then
            grid:refreshLocalStatus()
        end
        kbpages.openLocalFile(plugin, path, opts)
    end)
end

function kbpages.openLocalFile(plugin, path, opts)
    opts = opts or {}
    local old_session = reading_session
    local ctx = opts.chapter_context
    if ctx and ctx.book then
        reading_session = {
            series_title = ctx.series_title,
            series_item = ctx.series_item,
            series_id = ctx.series_id or extract_series_id(ctx.series_item),
            books = ctx.books or {},
            index = tonumber(ctx.index),
            book = ctx.book,
            label = ctx.label or chapter_display_title(ctx.series_title, ctx.book.text),
            path = path,
        }
        persist_reading_session()
    else
        reading_session = nil
    end
    local ui = plugin and plugin.ui
    if not ui then
        logger.warn("KavitaBooks: no ui to open file")
        kbpages.clearReturnState()
        reading_session = nil
        return
    end
    if opts.preserve_return and return_state then
        -- 同一本书内切换到下一话：沿用最初的书架页面栈，只更新当前文档路径
        return_state.file = path
        return_state.opened = false
        logger.info("KavitaBooks: chapter switch keeps return snapshot", tostring(path))
        local ok, err = pcall(function()
            if ui.document then
                ui:switchDocument(path)
            else
                ui:openFile(path)
            end
        end)
        if not ok then
            reading_session = old_session
            logger.warn("KavitaBooks: switch chapter failed", tostring(err))
            show_error(err, _("无法打开下一话"))
        end
        return
    end

    kbpages.beginOpeningBook(plugin, path)

    -- 若上一次打开还在等待结果，作废它的 watcher
    if pending_open then
        pending_open.token = -1
    end
    pending_open_seq = pending_open_seq + 1
    local token = pending_open_seq
    pending_open = { token = token, path = path }

    local function abort_open(reason)
        if pending_open and pending_open.token == token then
            pending_open = nil
        end
        kbpages.clearReturnState()
        if reading_session and reading_session.path == path then
            reading_session = old_session
        end
        logger.warn("KavitaBooks: open failed, stay on bookshelf", tostring(reason))
    end

    local function close_pages_when_reader_ready(tries)
        if not pending_open or pending_open.token ~= token then return end
        local ok_rui, RUI = pcall(require, "apps/reader/readerui")
        local rui = ok_rui and RUI and RUI.instance
        if rui and rui.document then
            local okf, df = pcall(function() return rui.document.file end)
            if okf and df == path then
                pending_open = nil
                -- 此时 ReaderUI 已全屏显示在书架之上，再关闭下面的页面就不会露出 SimpleUI
                logger.info("KavitaBooks: reader ready, closing bookshelf behind reader", tostring(path))
                kbpages.closeAll()
                return
            end
        end
        if tries <= 0 then
            abort_open("reader did not appear")
            return
        end
        UIManager:scheduleIn(0.1, function() close_pages_when_reader_ready(tries - 1) end)
    end

    UIManager:nextTick(function()
        if not pending_open or pending_open.token ~= token then return end
        local ok, err = pcall(function()
            if ui.document then
                ui:switchDocument(path)
            else
                ui:openFile(path)
            end
        end)
        if not ok then
            abort_open(err)
            show_error(err, _("无法打开书籍"))
            return
        end
        close_pages_when_reader_ready(60)
    end)
end

-- 开发/自动化测试用：按分号分隔的动作序列直接进入某页 / 截图 / 操作
-- （生产使用无影响：KAVITA_DEV_AUTOSHOW 环境变量不设即不触发）
-- 支持：home / lib:<id>[:<滚动百分比>] / libsel:<id>:<n> / series:<id>[:<页>] / dl:<sid>:<idx>[:<取消秒>]
--       settings / picker / wait:<秒> / dump:<名字> / scroll:<百分比> / selmode:<0|1> / gleft
--       select:<n> / selectall / delselected / confirmdel / confirmok / cancelconfirm / pathtest
--       fakecellprogress / clearcellprogress / localcount / faketoast / closetoast
--       key:<pgup|pgdn> / listselmode / listselect:<n> / listselectall / listdelete
--       openbook:<path> / closebook / reloadbook / returntoggle:<0|1> / returnstate
--       chaptertest / endbook / endaction:<next|exit|stay> / sessionstate
function kbpages.devAuto(plugin, action)
    logger.dbg("KavitaBooks: devAuto", action)
    local list = {}
    for part in tostring(action):gmatch("[^;]+") do
        list[#list + 1] = part
    end
    local idx = 1
    local function step()
        local act = list[idx]
        idx = idx + 1
        if not act then return end
        local kind, arg = act:match("^(%w+):(.*)$")
        if not kind then kind = act; arg = "" end
        local function next_step(d)
            UIManager:scheduleIn(d or 1.6, function() step() end)
        end
        if kind == "wait" then
            next_step(tonumber(arg) or 1)
            return
        elseif kind == "view" then
            kbsettings.setViewMode(arg == "list" and "list" or "grid")
            kbpages.closeAll()
            kbpages.showHome(plugin, { use_cache = true })
            next_step(1.2)
            return
        elseif kind == "sort" then
            local ctx, mode = arg:match("^(%w+):(.+)$")
            if ctx then
                kbsettings.setSortMode(ctx, mode)
                kbpages.closeAll()
                kbpages.showHome(plugin, { use_cache = true })
            end
            next_step(1.2)
            return
        elseif kind == "gtaction" then
            local g = kbpages._dev_last_grid
            if g then
                if arg == "sort" and g.sort_cb then g.sort_cb(g)
                elseif arg == "filter" and g.filter_cb then g.filter_cb(g)
                elseif arg == "view" and g.view_cb then g.view_cb(g)
                end
            end
            next_step(1.0)
            return
        elseif kind == "apitest" then
            -- 移到 NetworkMgr 之外也可直接测（已联网时）
            next_step(0.2)
            return
        elseif kind == "f1menu" then
            local fm = plugin and plugin.ui
            if fm and fm.menu and fm.menu.onShowMenu then
                fm.menu:onShowMenu(1)
            end
            if fm and fm.menu and fm.menu.tab_item_table then
                local ids = {}
                for i, t in ipairs(fm.menu.tab_item_table) do
                    ids[#ids+1] = tostring(t.id or t.text) .. ":" .. tostring(t.icon)
                    if arg == "open" and t.id == "kavitabooks_tab" and t.callback then
                        t.callback()
                    end
                end
                logger.info("KavitaBooks: devAuto f1 tabs", table.concat(ids, ", "))
            end
            next_step(2.5)
            return
        elseif kind == "dump" then
            wait_epdc()
            UIManager:setDirty("all", "full")
            UIManager:forceRePaint()
            local Screen = Device.screen
            local path = "/tmp/kavitabooks-dev/" .. ((arg ~= "" and arg) or "dump") .. ".png"
            local okpng, perr = pcall(function() Screen.bb:writePNG(path) end)
            logger.info("KavitaBooks: devAuto dump", path, tostring(okpng), tostring(perr))
            next_step(0.3)
            return
        elseif kind == "scroll" then
            local g = kbpages._dev_last_grid
            if g and not g._closing and g.scroll then g.scroll:scrollToRatio(nil, (tonumber(arg) or 0) / 100) end
            next_step(1.2)
            return
        elseif kind == "gleft" then
            local g = kbpages._dev_last_grid
            if g and not g._closing then g:onLeftButtonTap() end
            next_step(0.8)
            return
        elseif kind == "pathtest" then
            local root = kbsettings.getDownloadDir()
            local _, p_dot = kbpages.bookPath("..", { filename = "..", text = "x", format = "epub" })
            local _, p_evil = kbpages.bookPath("S", { filename = "../evil.epub", text = "x", format = "epub" })
            local _, p_part = kbpages.bookPath("S", { filename = "evil.part", text = "x", format = "pdf" })
            logger.info("KavitaBooks: devAuto pathtest",
                "root=" .. tostring(root),
                "seriesDotDot=" .. tostring(kbpages.seriesDir("..")),
                "seriesHidden=" .. tostring(kbpages.seriesDir(".hidden")),
                "bookDotDot=" .. tostring(p_dot),
                "bookEvil=" .. tostring(p_evil),
                "bookPart=" .. tostring(p_part))
            next_step(0.5)
            return
        elseif kind == "selmode" then
            local g = kbpages._dev_last_grid
            if g and not g._closing then g:setSelectionMode(arg ~= "0") end
            next_step(0.6)
            return
        elseif kind == "select" then
            local g = kbpages._dev_last_grid
            if g and not g._closing and g.selection_mode then g:selectFirstN(tonumber(arg) or 1) end
            next_step(0.6)
            return
        elseif kind == "selectall" then
            local g = kbpages._dev_last_grid
            if g and not g._closing and g.selection_mode then g:toggleSelectAll(false) end
            next_step(0.6)
            return
        elseif kind == "delselected" then
            local g = kbpages._dev_last_grid
            if g and not g._closing then g:deleteSelected() end
            next_step(1.0)
            return
        elseif kind == "confirmdel" then
            local g = kbpages._dev_last_grid
            if g and not g._closing then
                local entries = {}
                for i = 1, #g.cells do
                    local e = g.cells[i].entry
                    if g.selected[e] then entries[#entries + 1] = e end
                end
                local total_files, total_series = 0, 0
                for _, e in ipairs(entries) do
                    local c = kbpages.deleteLocalSeries(e.text)
                    if c > 0 then
                        total_series = total_series + 1
                        total_files = total_files + c
                    end
                end
                g:setSelectionMode(false)
                g:refreshLocalStatus()
                logger.info("KavitaBooks: devAuto confirmdel", total_series, total_files)
                UIManager:show(InfoMessage:new{
                    text = T(_("已删除 %1 个系列的本地下载（%2 个文件）"), total_series, total_files),
                    timeout = 3,
                })
            end
            next_step(1.2)
            return
        elseif kind == "fakecellprogress" then
            local g = kbpages._dev_last_grid
            if g and g.cells[1] then g.cells[1]:setProgress(0.64, "64%") end
            next_step(0.5)
            return
        elseif kind == "clearcellprogress" then
            local g = kbpages._dev_last_grid
            if g and g.cells[1] then g.cells[1]:clearProgress() end
            next_step(0.5)
            return
        elseif kind == "localcount" then
            local g = kbpages._dev_last_grid
            if g and g.refreshLocalStatus then g:refreshLocalStatus() end
            next_step(0.6)
            return
        elseif kind == "faketoast" then
            local expected = 100 * 1024 * 1024
            kbpages._dev_toast = show_progress_toast(_("正在下载：测试文件.epub"), expected)
            kbpages._dev_toast:setProgress(expected * 0.42, expected)
            UIManager:forceRePaint()
            next_step(0.5)
            return
        elseif kind == "closetoast" then
            if kbpages._dev_toast then
                kbpages._dev_toast:close()
                kbpages._dev_toast = nil
            end
            next_step(0.5)
            return
        elseif kind == "confirmok" then
            local dlg = kbpages._dev_last_confirm
            if dlg then dlg.ok_callback() end
            next_step(1.2)
            return
        elseif kind == "cancelconfirm" then
            local dlg = kbpages._dev_last_confirm
            if dlg then dlg.cancel_callback() end
            next_step(0.8)
            return
        elseif kind == "key" then
            local Event = require("ui/event")
            local Key = require("device/key")
            local keyname = arg
            if arg == "pgdn" then keyname = "RPgFwd" elseif arg == "pgup" then keyname = "RPgBack" end
            UIManager:sendEvent(Event:new("KeyPress", Key:new(keyname, {})))
            local g = kbpages._dev_last_grid
            if g and g.scroll then
                logger.info("KavitaBooks: devAuto key", keyname,
                    "hasKeys=" .. tostring(Device:hasKeys()),
                    "offset=" .. tostring(g.scroll._scroll_offset_y),
                    "max=" .. tostring(g.scroll._max_scroll_offset_y))
            end
            next_step(0.8)
            return
        elseif kind == "listselmode" then
            local m = kbpages._dev_last_menu
            if m then m:setSelectionMode(true) end
            next_step(0.8)
            return
        elseif kind == "listselect" then
            local m = kbpages._dev_last_menu
            if m and m.selection_mode then
                local n = tonumber(arg) or 1
                local start = ((m.page or 1) - 1) * (m.perpage or 20)
                for i = 1, n do
                    local it = m.item_table[start + i]
                    if it then m:toggleSelectItem(it) end
                end
            end
            next_step(0.8)
            return
        elseif kind == "listselectall" then
            local m = kbpages._dev_last_menu
            if m and m.selection_mode then m:selectAllToggle() end
            next_step(0.8)
            return
        elseif kind == "listdelete" then
            local m = kbpages._dev_last_menu
            if m and m.sel_delete_cb then m.sel_delete_cb(m) end
            next_step(1.0)
            return
        elseif kind == "listdebug" then
            local m = kbpages._dev_last_menu
            if m then
                local it = m.item_table[1]
                local st = it and it.state
                local ss = st and st:getSize()
                local sel1 = m.sel_selected and m.sel_selected[it] and true or false
                local ck_bg = st and st[2] and tostring(st[2].background == Blitbuffer.COLOR_BLACK)
                logger.info("KavitaBooks: devAuto listdebug",
                    "fs=" .. tostring(m.font_size),
                    "sel=" .. tostring(m.selection_mode),
                    "state_w=" .. tostring(m.state_w),
                    "has_state=" .. tostring(st ~= nil),
                    "state_sz=" .. tostring(ss and ss.w) .. "x" .. tostring(ss and ss.h),
                    "sel1=" .. tostring(sel1),
                    "ck_black=" .. tostring(ck_bg))
            end
            next_step(0.5)
            return
        elseif kind == "hold" then
            local g = kbpages._dev_last_grid
            local n = tonumber(arg) or 1
            if g and not g._closing and g.cells[n] then g.cells[n]:onHoldSelect() end
            next_step(1.0)
            return
        elseif kind == "cleanup" then
            local n = kbpages.cleanupStaleTempFiles()
            logger.info("KavitaBooks: devAuto cleanup", n)
            next_step(0.6)
            return
        elseif kind == "storagestats" then
            local st = kbpages.downloadStats()
            logger.info("KavitaBooks: devAuto storagestats", "files=" .. tostring(st.files),
                "bytes=" .. tostring(st.bytes), "temp=" .. tostring(st.temp), "dir=" .. tostring(st.dir))
            next_step(0.6)
            return
        elseif kind == "storageclear" then
            plugin:confirmClearLocalDownloads(function(n)
                logger.info("KavitaBooks: devAuto storageclear", n)
            end)
            next_step(0.8)
            return
        elseif kind == "resttoggle" then
            local newv = not kbsettings.getApiEnhanced()
            kbsettings.setApiEnhanced(newv)
            plugin:resetDataClients()
            logger.info("KavitaBooks: devAuto resttoggle", tostring(newv))
            next_step(0.8)
            return
        elseif kind == "restprobe" then
            local ok, err = kbapi.probe(true)
            logger.info("KavitaBooks: devAuto restprobe", tostring(ok), tostring(err))
            next_step(1.0)
            return
        elseif kind == "settings" then
            local sub = arg
            if sub == "storage" then
                plugin:showStorageDialog(function() end)
            elseif sub == "about" then
                plugin:showAboutDialog()
            elseif sub == "kosync" then
                plugin:showKosyncHelp()
            elseif sub == "conn" then
                plugin:showConnectionDialog(function() logger.info("KavitaBooks: devAuto conn closed") end)
            elseif sub == "dir" then
                plugin:showDownloadDirDialog(function() logger.info("KavitaBooks: devAuto dir closed") end)
            elseif sub == "clear" then
                plugin:confirmClearLocalDownloads(function(n) logger.info("KavitaBooks: devAuto clear done", n) end)
            else
                plugin:showSettingsDialog(function() logger.info("KavitaBooks: settings saved") end)
            end
            next_step(1.2)
            return
        elseif kind == "readprog" then
            local g = kbpages._dev_last_grid
            local r = tonumber(arg) or 0.42
            if g then
                for i = 1, #g.cells do
                    local c = g.cells[i]
                    if c and not c.is_header then
                        c.entry._read_ratio = r
                        if c.updateReadRow then c:updateReadRow() end
                        c:refreshOverlays()
                        break
                    end
                end
                UIManager:setDirty(g, "ui")
            end
            next_step(0.8)
            return
        elseif kind == "liborderdebug" then
            local keys = kbsettings.getLibraryOrder()
            logger.info("KavitaBooks: devAuto library_order", tostring(#keys), table.concat(keys, " | "))
            next_step(0.5)
            return
        elseif kind == "order" then
            local idx, dir = arg:match("^(%d+):(up)$")
            if not idx then idx, dir = arg:match("^(%d+):(down)$") end
            local libs = kbpages._dev_order_libs
            if libs and idx then
                if kbpages.moveLibraryInOrder(libs, tonumber(idx), dir == "up" and -1 or 1) then
                    local names = {}
                    for _, l in ipairs(libs) do names[#names + 1] = tostring(l.text) end
                    logger.info("KavitaBooks: devAuto order", table.concat(names, " > "))
                end
            end
            next_step(0.8)
            return
        elseif kind == "updateurl" then
            kbsettings.setUpdateUrl(arg)
            logger.info("KavitaBooks: devAuto updateurl", arg == "" and "(default)" or arg)
            next_step(0.5)
            return
        elseif kind == "updatefetch" then
            local target = arg ~= "" and arg or nil
            local res, err = kbupdate.check(plugin:getPluginVersion(), target)
            plugin._dev_update_res = res
            logger.info("KavitaBooks: devAuto updatefetch",
                "ok=" .. tostring(res ~= nil),
                "newer=" .. tostring(res and res.newer),
                "latest=" .. tostring(res and res.manifest and res.manifest.version),
                "files=" .. tostring(res and res.manifest and #res.manifest.files),
                "bytes=" .. tostring(res and res.manifest and res.manifest.total_size),
                "err=" .. tostring(err))
            next_step(1.0)
            return
        elseif kind == "updatecheck" then
            plugin:showUpdateDialog()
            next_step(2.4)
            return
        elseif kind == "updateaccept" then
            local d = plugin._dev_update_dialog
            if d then
                UIManager:close(d)
                plugin._dev_update_dialog = nil
                d.ok_callback()
            end
            next_step(2.4)
            return
        elseif kind == "updatedismiss" then
            local d = plugin._dev_update_dialog
            if d then
                UIManager:close(d)
                plugin._dev_update_dialog = nil
                if d.cancel_callback then d.cancel_callback() end
            end
            next_step(1.0)
            return
        elseif kind == "updateapply" then
            local res = plugin._dev_update_res
            if res then
                plugin:runUpdate(res, nil)
            else
                logger.info("KavitaBooks: devAuto updateapply no fetched result")
            end
            next_step(1.6)
            return
        elseif kind == "updatestate" then
            logger.info("KavitaBooks: devAuto updatestate",
                "url=" .. tostring(kbupdate.manifestUrl()),
                "auto=" .. tostring(kbsettings.getUpdateAutoCheck()),
                "last=" .. tostring(kbsettings.getUpdateLastCheck()),
                "skipped=" .. tostring(kbsettings.getUpdateSkippedVersion()),
                "res=" .. tostring(plugin._dev_update_res ~= nil))
            next_step(0.5)
            return
        elseif kind == "updateunittest" then
            local function expect(cond, name)
                logger.info("KavitaBooks: devAuto updateunittest", name, cond and "OK" or "FAIL")
            end
            local good_sha = string.rep("a", 64)
            local files = {{ path = "main.lua", size = 1, sha256 = good_sha }}
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = files }) ~= nil, "valid_min")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = {{ path = "../evil.lua", size = 1, sha256 = good_sha }} }) == nil, "reject_traversal")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = {{ path = "/abs.lua", size = 1, sha256 = good_sha }} }) == nil, "reject_abs")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = {{ path = "icons/../x.svg", size = 1, sha256 = good_sha }} }) == nil, "reject_icon_traversal")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4", files = files }) == nil, "reject_bad_version")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files_base = "files/../x", files = files }) == nil, "reject_bad_base")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = {{ path = "main.lua", size = 1, sha256 = "xyz" }} }) == nil, "reject_bad_sha")
            expect(kbupdate.validateManifest({ schema = 1, version = "1.4.0", files = {{ path = "other.lua", size = 1, sha256 = good_sha }} }) == nil, "reject_missing_main")
            expect(kbupdate.isNewer("1.4.0", "1.3.0") and not kbupdate.isNewer("1.3.0", "1.3.0") and not kbupdate.isNewer("1.2.9", "1.3.0"), "version_compare")
            expect(not kbupdate.isAllowedUrl("http://example.com/latest.json"), "reject_http_remote")
            expect(kbupdate.isAllowedUrl("https://example.com/latest.json"), "allow_https")
            expect(kbupdate.isAllowedUrl("http://127.0.0.1:18766/latest.json"), "allow_loopback")
            next_step(0.6)
            return
        elseif kind == "auditunittest" then
            local function expect(cond, name)
                logger.info("KavitaBooks: devAuto auditunittest", name, cond and "OK" or "FAIL")
            end
            expect(kbsettings.isValidDownloadDir("/mnt/us/kavita"), "dir_valid")
            expect(not kbsettings.isValidDownloadDir("/"), "dir_reject_root")
            expect(not kbsettings.isValidDownloadDir("relative/path"), "dir_reject_relative")
            expect(not kbsettings.isValidDownloadDir("/mnt/us/../etc"), "dir_reject_dotdot")
            expect(not kbsettings.isValidDownloadDir("/mnt/us/./kavita"), "dir_reject_dot")
            expect(not kbsettings.isValidDownloadDir("/mnt/us/kavita\0x"), "dir_reject_nul")
            local KBCookieJar = require("kbcookie")
            local jar = KBCookieJar:new()
            jar:store("https://a.example.com/x", {
                ["Set-Cookie"] = {
                    "sid=1; Domain=.example.com; Path=/",
                    "sec=2; Secure; Path=/",
                },
            })
            local same_hdr = jar:headerFor("https://a.example.com/x") or ""
            expect(same_hdr:find("sid=1", 1, true) and same_hdr:find("sec=2", 1, true), "cookie_same_host")
            expect(jar:headerFor("https://b.example.com/x") == nil, "cookie_domain_ignored")
            local http_hdr = jar:headerFor("http://a.example.com/x") or ""
            expect(http_hdr:find("sid=1", 1, true) and not http_hdr:find("sec=2", 1, true), "cookie_secure_only_https")
            expect(kbcover.keyFor("https://x/api/image/series-cover?seriesId=5&apiKey=DUMMY") == "series_5", "cover_key_no_apikey")
            local root = kbsettings.getDownloadDir()
            expect(kbpages.seriesDir(".."):sub(1, #root + 1) == root .. "/", "series_dotdot_contained")
            expect(not kbpages.deleteLocalBook(root .. "/../escape.epub"), "delete_reject_dotdot")
            local test_dir = kbpages.seriesDir("AuditSecurityTest")
            util.makePath(test_dir)
            local book = test_dir .. "/book.epub"
            local f = io.open(book, "wb"); if f then f:write("PK\5\6"); f:close() end
            local sdr_meta = test_dir .. "/book.sdr/nested/meta.lua"
            util.makePath(util.splitFilePathName(sdr_meta))
            local mf = io.open(sdr_meta, "wb"); if mf then mf:write("x"); mf:close() end
            local sdr2_file = test_dir .. "/book.epub.sdr/state.lua"
            local f2 = io.open(sdr2_file, "wb"); if f2 then f2:write("x"); f2:close() end
            local removed = kbpages.deleteLocalBook(book)
            expect(removed == true, "delete_book_ok")
            expect(lfs.attributes(test_dir, "mode") == nil, "delete_sidecar_recursive")
            next_step(0.6)
            return
        elseif kind == "returntoggle" then
            kbsettings.setReturnToBookshelf(arg ~= "0")
            if arg == "0" then kbpages.clearReturnState() end
            logger.info("KavitaBooks: devAuto returntoggle", tostring(kbsettings.getReturnToBookshelf()))
            next_step(0.5)
            return
        elseif kind == "returnstate" then
            logger.info("KavitaBooks: devAuto returnstate", kbpages.getReturnStateDebug())
            next_step(0.5)
            return
        elseif kind == "stats" then
            kbpages.showStats(plugin)
            next_step(1.4)
            return
        elseif kind == "statsdump" then
            local s = kbstats.summary()
            local names = {}
            for _, b in ipairs(s.year_books or {}) do
                names[#names + 1] = tostring(b.title)
            end
            logger.info("KavitaBooks: devAuto statsdump",
                "today=" .. tostring(s.today_seconds),
                "goal=" .. tostring(s.daily_goal_minutes),
                "pct=" .. tostring(s.today_pct),
                "streak=" .. tostring(s.streak),
                "week_active=" .. tostring(s.week_active),
                "year_count=" .. tostring(s.year_count),
                "yearly_goal=" .. tostring(s.yearly_goal),
                "books=" .. table.concat(names, " | "))
            next_step(0.6)
            return
        elseif kind == "goal" then
            local gk, gv = tostring(arg):match("^(%w+):(.*)$")
            local n = tonumber(gv)
            if n and n <= 0 then n = nil end
            if gk == "daily" then
                kbstats.setDailyGoalMinutes(n)
            elseif gk == "yearly" then
                kbstats.setYearlyGoalBooks(n)
            end
            logger.info("KavitaBooks: devAuto goal", tostring(gk), "daily=" .. tostring(kbstats.getDailyGoalMinutes()), "yearly=" .. tostring(kbstats.getYearlyGoalBooks()))
            next_step(0.4)
            return
        elseif kind == "goaldlg" then
            if plugin and plugin.showStatsGoalDialog then
                plugin:showStatsGoalDialog(arg == "yearly" and "yearly" or "daily")
            end
            next_step(1.0)
            return
        elseif kind == "shelfname" then
            kbsettings.setShelfName(arg)
            logger.info("KavitaBooks: devAuto shelfname", kbsettings.getShelfName())
            next_step(0.6)
            return
        elseif kind == "openbook" then
            logger.info("KavitaBooks: devAuto openbook", arg)
            kbpages.openLocalFile(plugin, arg)
            next_step(2.4)
            return
        elseif kind == "chaptertest" then
            local books = {
                { text = "第1话 测试", filename = "01.pdf", format = "pdf", download_url = "dev://1" },
                { text = "第2话 测试", filename = "02.pdf", format = "pdf", download_url = "dev://2" },
            }
            local _, p1 = kbpages.bookPath("DevChapter", books[1])
            logger.info("KavitaBooks: devAuto chaptertest", p1)
            kbpages.openLocalFile(plugin, p1, {
                chapter_context = {
                    series_title = "DevChapter",
                    books = books,
                    index = 1,
                    book = books[1],
                    label = "第1话 测试",
                },
            })
            next_step(2.6)
            return
        elseif kind == "endbook" then
            local ok_ev, Event = pcall(require, "ui/event")
            local ok_rui, RUI = pcall(require, "apps/reader/readerui")
            local rui = ok_rui and RUI and RUI.instance
            if rui and ok_ev then
                rui:handleEvent(Event:new("EndOfBook"))
                logger.info("KavitaBooks: devAuto endbook sent, session=" .. kbpages.getReadingSessionDebug(),
                    "prompt=" .. kbpages.getEndPromptDebug())
            else
                logger.info("KavitaBooks: devAuto endbook no reader")
            end
            next_step(1.0)
            return
        elseif kind == "endaction" then
            logger.info("KavitaBooks: devAuto endaction", arg, "prompt=" .. kbpages.getEndPromptDebug())
            if arg == "stay" then
                kbpages.clearEndPrompt()
            elseif end_prompt_actions and end_prompt_actions[arg] then
                end_prompt_actions[arg]()
            else
                logger.info("KavitaBooks: devAuto endaction missing", arg)
            end
            next_step(2.2)
            return
        elseif kind == "sessionstate" then
            logger.info("KavitaBooks: devAuto sessionstate", "session=" .. kbpages.getReadingSessionDebug(),
                "prompt=" .. kbpages.getEndPromptDebug(), "return=" .. kbpages.getReturnStateDebug())
            next_step(0.5)
            return
        elseif kind == "reloadbook" then
            local ok_rui, RUI = pcall(require, "apps/reader/readerui")
            local rui = ok_rui and RUI and RUI.instance
            if rui then
                logger.info("KavitaBooks: devAuto reloadbook")
                rui:reloadDocument()
            else
                logger.info("KavitaBooks: devAuto reloadbook no reader")
            end
            next_step(3.0)
            return
        elseif kind == "closebook" then
            local ok_rui, RUI = pcall(require, "apps/reader/readerui")
            local rui = ok_rui and RUI and RUI.instance
            if rui then
                logger.info("KavitaBooks: devAuto closebook")
                rui:onHome()
            else
                logger.info("KavitaBooks: devAuto closebook no reader")
            end
            next_step(2.2)
            return
        elseif kind == "updatecleanup" then
            kbupdate.cleanup()
            local dir = kbupdate.updateDir()
            logger.info("KavitaBooks: devAuto updatecleanup", tostring(dir),
                "exists=" .. tostring(dir and lfs.attributes(dir, "mode") ~= nil))
            next_step(0.6)
            return
        elseif kind == "hitcheck" then
            local g = kbpages._dev_last_grid
            if g and g.filter_chip then
                local chip = g.filter_chip
                local ev = chip.ges_events and chip.ges_events.TapSelect
                local gr = ev and ev[1]
                if not gr then
                    logger.info("KavitaBooks: devAuto hitcheck no gesturerange")
                    next_step(0.5)
                    return
                end
                local function test(px, py)
                    local ges = { ges = "tap", pos = Geom:new{ x = px, y = py }, time = 0 }
                    return gr:match(ges) and true or false
                end
                local cx = chip.dimen.x + math.floor(chip.dimen.w / 2)
                local cy = chip.dimen.y + math.floor(chip.dimen.h / 2)
                local cell = g.cells[1]
                local x2 = cell.dimen.x + math.floor(cell.dimen.w / 2)
                local y2 = cell.dimen.y + math.floor(cell.dimen.h / 2)
                logger.info("KavitaBooks: devAuto hitcheck",
                    "chip=" .. tostring(chip.dimen.x) .. "," .. tostring(chip.dimen.y) .. "," .. tostring(chip.dimen.w) .. "," .. tostring(chip.dimen.h),
                    "onChip=" .. tostring(test(cx, cy)), "onCell=" .. tostring(test(x2, y2)))
            end
            next_step(0.5)
            return
        end

        NetworkMgr:runWhenConnected(function()
            if kind == "lib" or kind == "libsel" then
                -- lib:<id>[:<滚动百分比>]；libsel:<id>:<自动选中前 N 项>
                local lib_id, a2 = arg:match("^(%d+):?(%d*)$")
                if not lib_id then lib_id = arg end
                local scroll_ratio, select_n
                if kind == "lib" and a2 and a2 ~= "" then
                    scroll_ratio = tonumber(a2) / 100
                elseif kind == "libsel" then
                    select_n = tonumber(a2 or "1")
                end
                local feed = kbopds.fetchFeed(kbopds.libraries_url())
                local libs = feed and kbopds.parse_feed(feed, "library")
                for _, it in ipairs(libs or {}) do
                    if tostring(it.id) == tostring(lib_id) then
                        plugin._dev_select_n = select_n
                        kbpages.showLibrary(plugin, nil, it, libs, scroll_ratio)
                        return
                    end
                end
                show_error("devAuto: lib not found " .. tostring(lib_id))
            elseif kind == "series" then
                local sid, spage = arg:match("^(%d+):(%d+)$")
                sid = sid or arg
                plugin._dev_list_page = spage and tonumber(spage) or nil
                kbpages.openSeries(plugin, { id = tonumber(sid), href = kbopds.series_url(tonumber(sid)), text = "DevSeries" .. sid })
            elseif kind == "home" then
                kbpages.showHome(plugin)
            elseif kind == "apitest" then
                local av, aerr = kbapi.probe(true)
                logger.info("KavitaBooks: devAuto apitest probe", tostring(av), tostring(aerr))
                if av then
                    local od = kbapi.on_deck(20)
                    local ra, rt = kbapi.recently_added(1, 100)
                    local all, at = kbapi.all_series(true)
                    logger.info("KavitaBooks: devAuto apitest", "ondeck=" .. tostring(od and #od),
                        "recent=" .. tostring(ra and #ra), "rtotal=" .. tostring(rt),
                        "all=" .. tostring(all and #all), "atotal=" .. tostring(at))
                    if od and od[1] then
                        logger.info("KavitaBooks: devAuto apitest sample", "ondeck1=" .. tostring(od[1].text),
                            "recent1=" .. tostring(ra and ra[1] and ra[1].text),
                            "all1=" .. tostring(all and all[1] and all[1].text))
                    end
                end
                next_step(1.0)
                return
            elseif kind == "dl" then
                local sid, didx, dcancel = arg:match("^(%d+):(%d+):?([%d%.]*)$")
                didx = tonumber(didx) or 1
                local feed = kbopds.fetchFeed(kbopds.series_url(tonumber(sid)))
                local books = feed and kbopds.parse_feed(feed, "book")
                local valid = {}
                for _, b in ipairs(books or {}) do
                    if b.download_url then valid[#valid + 1] = b end
                end
                if valid[didx] then
                    local dopts = {}
                    if dcancel and dcancel ~= "" then
                        dopts.cancel_after = tonumber(dcancel)
                        dopts.dev_dump_after = "/tmp/kavitabooks-dev/r2_cancel_toast.png"
                    end
                    kbpages.downloadAndOpen(plugin, "DevSeries" .. sid, valid[didx], dopts)
                else
                    show_error("devAuto: no book " .. act)
                end
            elseif kind == "dldump" then
            -- dldump:<sid>:<idx>:<比例(0-1)>:<名字>
            local sid, didx, dratio, dname = arg:match("^(%d+):(%d+):([%d%.]+):(.*)$")
            local feed = kbopds.fetchFeed(kbopds.series_url(tonumber(sid)))
            local books = feed and kbopds.parse_feed(feed, "book")
            local valid = {}
            for _, b in ipairs(books or {}) do
                if b.download_url then valid[#valid + 1] = b end
            end
            if valid[tonumber(didx) or 1] then
                kbpages.downloadAndOpen(plugin, "DevSeries" .. sid, valid[tonumber(didx) or 1], {
                    dev_dump_at = tonumber(dratio) or 0.1,
                    dev_dump_path = "/tmp/kavitabooks-dev/" .. ((dname ~= "" and dname) or "dldump") .. ".png",
                })
            else
                show_error("devAuto: no book " .. act)
            end
        elseif kind == "dlurl" then
            -- 用任意 URL 走一遍下载流程（测试失败/404 清理 .part 用）
            kbpages.downloadAndOpen(plugin, "DevUrlTest", {
                text = arg:match("([^/]+)$") or "test.bin",
                download_url = arg,
                size = "10 MB",
            })
        elseif kind == "settings" then
                plugin:showSettingsDialog(function() logger.info("KavitaBooks: settings saved") end)
            elseif kind == "liborder" then
                local feed = kbopds.fetchFeed(kbopds.libraries_url())
                local libs = feed and kbopds.parse_feed(feed, "library") or {}
                kbpages.showLibraryOrderDialog(plugin, libs, function(list)
                    local names = {}
                    for _, l in ipairs(list or {}) do names[#names + 1] = tostring(l.text) end
                    logger.info("KavitaBooks: devAuto liborder done", table.concat(names, " > "))
                end)
            elseif kind == "picker" then
                local feed = kbopds.fetchFeed(kbopds.libraries_url())
                local libs = feed and kbopds.parse_feed(feed, "library") or {}
                kbpages.showLibraryPicker(plugin, nil, libs, function(lib)
                    if lib then kbpages.showLibrary(plugin, nil, lib, libs) end
                end)
            end
        end)
        next_step(2.4)
    end
    step()
end

return kbpages