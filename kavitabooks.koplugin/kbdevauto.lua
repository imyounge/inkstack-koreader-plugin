--[[--
Kavita 书架页面流程：开发/自动化测试入口（从 kbpages.lua 拆出的独立模块）
仅由 KAVITA_DEV_AUTO 环境变量触发的 kbpages.devAuto 薄包装按需 require；
生产发布包通过 scripts/release_koreader.py 的 DEV_ONLY_FILES 排除本文件。
--]]--

local kbdevauto = {}

function kbdevauto.run(kbpages, plugin, action, helpers)
    helpers = helpers or {}
    local Blitbuffer = require("ffi/blitbuffer")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local InfoMessage = require("ui/widget/infomessage")
    local NetworkMgr = require("ui/network/manager")
    local UIManager = require("ui/uimanager")
    local lfs = require("libs/libkoreader-lfs")
    local logger = require("logger")
    local util = require("util")
    local i18n = require("kbi18n")
    local _ = i18n._
    local T = i18n.T
    local KBClient = require("kbclient")
    local kbapi = require("kbapi")
    local kbcover = require("kbcover")
    local kbopds = require("kbopds")
    local kbsettings = require("kbsettings")
    local kbstats = require("kbstats")
    local kbupdate = require("kbupdate")
    local kbwebdavsync = require("kbwebdavsync")
    local show_error = helpers.show_error
    local show_progress_toast = helpers.show_progress_toast
    local showWebdavHome = helpers.showWebdavHome
    local showCloudImport = helpers.showCloudImport
    local wait_epdc = helpers.wait_epdc
    local end_prompt_action = helpers.end_prompt_action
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
        elseif kind == "webdavhome" then
            showWebdavHome(plugin, {})
            next_step(1.6)
            return
        elseif kind == "cloudhome" then
            kbpages.closeAll()
            showCloudImport(plugin, {})
            next_step(1.6)
            return
        elseif kind == "cloudtap" then
            local g = kbpages._dev_last_grid
            local n = tonumber(arg) or 1
            if g and g.items and g.items[n] and g.item_select_cb then
                g.item_select_cb(g, g.items[n])
            end
            next_step(1.6)
            return
        elseif kind == "cloudok" then
            local dlg = kbpages._dev_last_cloud_confirm
            if dlg then
                if dlg.ok_callback then dlg.ok_callback() end
                if not dlg._closing then UIManager:close(dlg) end
            end
            next_step(1.6)
            return
        elseif kind == "cloudstate" then
            local g = kbpages._dev_last_grid
            local total, local_n = 0, 0
            local names = {}
            if g and g.items then
                for _, it in ipairs(g.items) do
                    total = total + 1
                    if it.is_local then local_n = local_n + 1 end
                    names[#names + 1] = tostring(it.title) .. "[" .. tostring(it.doc_hash and it.doc_hash:sub(1, 8) or "?") .. "]"
                end
            end
            logger.info("KavitaBooks: devAuto cloudstate", "total=" .. total, "local=" .. local_n, table.concat(names, ", "))
            next_step(0.3)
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
        elseif kind == "dlselected" then
            local g = kbpages._dev_last_grid
            if g and not g._closing then g:downloadSelected() end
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
        elseif kind == "batchcancel" then
            kbpages._dev_batch_cancel_after = tonumber(arg) or 0.15
            next_step(0.2)
            return
        elseif kind == "listdownload" then
            local m = kbpages._dev_last_menu
            if m and m.sel_download_cb then m.sel_download_cb(m) end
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
            logger.info("KavitaBooks: devAuto updateurl", arg == "" and "(default)" or KBClient.sanitizeUrl(arg))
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
            -- 旧客户端（无 version_code）三段比较：0.1.0 不高于 1.6.0（不会静默降级）；1.6.1 高于 1.6.0
            expect(not kbupdate.isNewer("0.1.0", "1.6.0"), "code_absent_010_not_newer_than_160")
            expect(kbupdate.isNewer("1.6.1", "1.6.0"), "code_absent_161_newer_than_160")
            -- 双方都带合法 version_code：优先按整数数值比较（过渡版 1.6.1 code=1 看 0.1.0 code=2 → 更新）
            expect(kbupdate.isNewer("0.1.0", "1.6.1", 2, 1), "code_numeric_2_newer_than_1")
            expect(not kbupdate.isNewer("1.6.0", "1.6.1", 1, 2), "code_numeric_1_not_newer_than_2")
            expect(not kbupdate.isNewer("0.1.0", "0.1.0", 2, 2), "code_numeric_equal_not_newer")
            -- 仅一方带 code：回退三段比较，不按数值单边判定
            expect(kbupdate.isNewer("1.6.1", "1.6.0", 1, nil), "code_one_sided_fallback_segment")
            -- validateManifest：合法 version_code 透传；缺失兼容旧清单；非法值拒绝
            local m_with_code = kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = 2, files = files })
            expect(m_with_code ~= nil and m_with_code.version_code == 2, "manifest_version_code_kept")
            local m_no_code = kbupdate.validateManifest({ schema = 1, version = "1.6.0", files = files })
            expect(m_no_code ~= nil and m_no_code.version_code == nil, "manifest_version_code_absent_compat")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = "2", files = files }) == nil, "reject_code_string")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = 0, files = files }) == nil, "reject_code_zero")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = -1, files = files }) == nil, "reject_code_negative")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = 1.5, files = files }) == nil, "reject_code_fraction")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = true, files = files }) == nil, "reject_code_boolean")
            -- Nightly 通道与 version_name：展示/跳过标识、清单校验、通道选择与跨渠道比较
            local m_nightly = kbupdate.validateManifest({
                schema = 1, version = "0.1.0", version_code = 506520,
                version_name = "0.1.0-nightly.20261219", channel = "nightly", files = files,
            })
            expect(m_nightly ~= nil and m_nightly.version == "0.1.0" and m_nightly.version_code == 506520
                and m_nightly.version_name == "0.1.0-nightly.20261219" and m_nightly.channel == "nightly",
                "manifest_nightly_ok")
            expect(kbupdate.displayName(m_nightly) == "0.1.0-nightly.20261219", "display_prefers_version_name")
            local m_old = kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_code = 2, files = files })
            expect(m_old ~= nil and m_old.version_name == nil and kbupdate.displayName(m_old) == "0.1.0",
                "display_fallback_version")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_name = "", files = files }) == nil,
                "reject_version_name_empty")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_name = 123, files = files }) == nil,
                "reject_version_name_number")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", version_name = "0.1.0 nightly", files = files }) == nil,
                "reject_version_name_space")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", channel = 1, files = files }) == nil,
                "reject_channel_number")
            expect(kbupdate.validateManifest({ schema = 1, version = "0.1.0", channel = "nightly", files = files }) ~= nil,
                "accept_channel_string")
            -- 跨渠道：Nightly code 506520 高于稳定 0.1.0(2) / 过渡版 1.6.1(1)
            expect(kbupdate.isNewer("0.1.0", "0.1.0", 506520, 2), "nightly_code_newer_than_stable_010")
            expect(kbupdate.isNewer("0.1.0", "1.6.1", 506520, 1), "nightly_code_newer_than_bridge_161")
            expect(not kbupdate.isNewer("0.1.0", "1.6.1", 2, 506520), "stable_code_not_newer_than_nightly")
            expect(not kbupdate.isNewer("0.1.0", "0.1.0", 506520, 506520), "nightly_same_code_not_newer")
            -- 切回稳定版：稳定 code 更小 → 不降级；下一稳定版 code 更大 → 自动切回
            expect(not kbupdate.isNewer("0.1.0", "0.1.0", 2, 506520), "switch_back_no_downgrade")
            expect(kbupdate.isNewer("0.2.0", "0.1.0", 520000, 506520), "next_stable_newer_than_nightly")
            -- 通道选择：内部构建无 NIGHTLY_MANIFEST_URL → 请求 nightly 回退稳定清单；公开快照有值 → 指向夜间地址
            expect(kbupdate.normalizeChannel("bogus") == "stable", "channel_normalize_bogus")
            if kbupdate.supportsNightly() then
                expect(kbupdate.normalizeChannel("nightly") == "nightly", "channel_nightly_supported")
                expect(kbupdate.manifestUrlFor("nightly") == kbupdate.NIGHTLY_MANIFEST_URL, "manifest_url_nightly")
                expect(kbupdate.NIGHTLY_MANIFEST_URL ~= kbupdate.DEFAULT_MANIFEST_URL, "nightly_url_differs")
            else
                expect(kbupdate.normalizeChannel("nightly") == "stable", "channel_nightly_fallback")
                expect(kbupdate.manifestUrlFor("nightly") == kbupdate.DEFAULT_MANIFEST_URL, "manifest_url_nightly_fallback")
            end
            -- kbsettings 通道读写（白名单）与 update_url 覆盖优先级；测试后恢复现场
            local prev_channel = kbsettings.getUpdateChannel()
            local prev_url = kbsettings.getUpdateUrl()
            kbsettings.setUpdateChannel("nightly")
            expect(kbsettings.getUpdateChannel() == "nightly", "setting_channel_nightly")
            kbsettings.setUpdateChannel("bogus")
            expect(kbsettings.getUpdateChannel() == "stable", "setting_channel_whitelist")
            kbsettings.setUpdateUrl("https://example.com/custom/latest.json")
            kbsettings.setUpdateChannel("nightly")
            expect(kbupdate.manifestUrl() == "https://example.com/custom/latest.json", "update_url_override_first")
            kbsettings.setUpdateUrl(prev_url)
            kbsettings.setUpdateChannel(prev_channel)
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
            expect(lfs.attributes(book, "mode") == nil, "delete_book_removed")
            expect(lfs.attributes(sdr_meta, "mode") == "file", "delete_sidecar_preserved")
            expect(lfs.attributes(sdr2_file, "mode") == "file", "delete_sidecar2_preserved")
            -- 测试收尾清理临时测试目录
            os.remove(sdr_meta)
            lfs.rmdir(test_dir .. "/book.sdr/nested")
            lfs.rmdir(test_dir .. "/book.sdr")
            os.remove(sdr2_file)
            lfs.rmdir(test_dir .. "/book.epub.sdr")
            lfs.rmdir(test_dir)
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
            elseif end_prompt_action and end_prompt_action(arg) then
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
                next_step(1.2)
                return
            elseif kind == "opdshome" then
                kbpages.closeAll()
                kbpages.showGenericHome(plugin)
            elseif kind == "wdhome" then
                kbpages.closeAll()
                showWebdavHome(plugin)
            elseif kind == "wdsyncnow" then
                local res, err = kbwebdavsync.pushCurrent(plugin, { force = true })
                logger.info("KavitaBooks: devAuto wdsyncnow",
                    res and tostring(res.status) or "nil",
                    "puts=" .. tostring(res and res.put_attempts or -1),
                    "err=" .. tostring(err or ""))
                next_step(1.2)
                return
            elseif kind == "wdsyncstate" then
                local st = kbwebdavsync.debugState()
                logger.info("KavitaBooks: devAuto wdsyncstate",
                    "enabled=" .. tostring(st.enabled),
                    "inflight=" .. tostring(st.inflight),
                    "applying=" .. tostring(st.applying),
                    "pull_done=" .. tostring(st.pull_done),
                    "queued=" .. tostring(st.queued),
                    "doc=" .. tostring(st.doc_hash and st.doc_hash:sub(1, 8) or ""))
                next_step(0.6)
                return
            elseif kind == "wdstate" then
                local g = kbpages._dev_last_grid
                if g then
                    local st = g.status_label
                    local stext = type(st) == "table" and (st.text or "") or tostring(st or "")
                    logger.info("KavitaBooks: devAuto wdstate",
                        "title=" .. tostring(g.title),
                        "subtitle=" .. tostring(g.subtitle),
                        "items=" .. tostring(#(g.items or {})),
                        "cells=" .. tostring(#(g.cells or {})),
                        "status=" .. tostring(stext):gsub("\n", " "),
                        "load_failed=" .. tostring(g._load_failed == true))
                    local samples = {}
                    local count = 0
                    for cell_i, c in ipairs(g.cells or {}) do
                        local e = c.entry
                        if e and e.kind ~= "header" and e.kind ~= "custom" and count < 8 then
                            count = count + 1
                            samples[#samples + 1] = tostring(e.kind) .. ":" .. tostring(e.text or e.title)
                                .. ":" .. tostring(e.meta_text or "")
                                .. (e.webdav and ":webdav" or "")
                        end
                    end
                    logger.info("KavitaBooks: devAuto wdstate samples", table.concat(samples, " | "))
                end
                next_step(0.8)
                return
            elseif kind == "gtap" then
                local g = kbpages._dev_last_grid
                if g and not g._closing then
                    local cell
                    if arg:match("^%d+$") then
                        cell = g.cells[tonumber(arg)]
                    else
                        local kk, sub = arg:match("^(%a+):(.*)$")
                        if kk then
                            for _, c in ipairs(g.cells or {}) do
                                local e = c.entry
                                if e and e.kind == kk then
                                    local label = tostring(e.text or e.title or "")
                                    if sub == "" or label:find(sub, 1, true) then
                                        cell = c
                                        break
                                    end
                                end
                            end
                        end
                    end
                    if cell and cell.onTapSelect then
                        logger.info("KavitaBooks: devAuto gtap", tostring(cell.entry and (cell.entry.text or cell.entry.title)),
                            "kind=" .. tostring(cell.entry and cell.entry.kind))
                        cell:onTapSelect()
                    else
                        logger.info("KavitaBooks: devAuto gtap missing", arg)
                    end
                end
                next_step(1.8)
                return
            elseif kind == "gstate" then
                local g = kbpages._dev_last_grid
                if g then
                    local seen, dup, ncells, nbooks, nnav = {}, 0, 0, 0, 0
                    for _, c in ipairs(g.cells or {}) do
                        if c.entry and not c.is_header then
                            local e = c.entry
                            ncells = ncells + 1
                            if e.kind == "book" then nbooks = nbooks + 1 elseif e.kind == "nav" then nnav = nnav + 1 end
                            local k = e.key or e.id or e.download_url or e.text
                            if k then
                                if seen[k] then dup = dup + 1 else seen[k] = true end
                            end
                        end
                    end
                    local doc = plugin.ui and plugin.ui.document
                    local st = g.status_label
                    local stext = type(st) == "table" and (st.text or "") or tostring(st or "")
                    logger.info("KavitaBooks: devAuto gstate",
                        "title=" .. tostring(g.title),
                        "items=" .. tostring(#(g.items or {})),
                        "cells=" .. tostring(ncells),
                        "books=" .. tostring(nbooks),
                        "navs=" .. tostring(nnav),
                        "dup=" .. tostring(dup),
                        "has_more=" .. tostring(g.has_more == true),
                        "load_failed=" .. tostring(g._load_failed == true),
                        "status=" .. tostring(stext):gsub("\n", " "),
                        "doc=" .. tostring(doc ~= nil),
                        "docfile=" .. tostring(doc and doc.file and doc.file:match("([^/]+)$") or ""))
                    local covers, covered_books = 0, 0
                    for _, c in ipairs(g.cells or {}) do
                        if c.entry and c.entry.kind == "book" and c.entry.cover_url then
                            covered_books = covered_books + 1
                            if c.cover_loaded or c.cover_bb then covers = covers + 1 end
                        end
                    end
                    logger.info("KavitaBooks: devAuto gstate covers", "covered=" .. tostring(covers) .. "/" .. tostring(covered_books))
                end
                next_step(0.8)
                return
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

return kbdevauto
