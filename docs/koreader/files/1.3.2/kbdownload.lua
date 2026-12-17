--[[--
文件下载：流式写入 .part 临时文件，成功后再改名，避免半截文件
--]]--

local ltn12 = require("ltn12")
local socket = require("socket")
local socketutil = require("socketutil")
local util = require("util")
local logger = require("logger")

local KBClient = require("kbclient")
local KBCookieJar = require("kbcookie")

local kbdownload = {}

local client
local function getClient()
    if not client then
        client = KBClient:new{ cookie_jar = KBCookieJar:new() }
    end
    return client
end

-- 校验本地书籍文件是否完整（只做廉价的尾部/头部结构检查，防截断文件）
--   PDF：末尾须有 %%EOF；EPUB/CBZ/ZIP：末尾须有 zip 目录结束符（或 RAR 头）
--   未知格式：只要非空即视为有效
-- 返回 true/false（可选第二返回值：原因）
function kbdownload.is_valid_file(path, ext)
    local f = io.open(path, "rb")
    if not f then return false, "cannot open" end
    local size = f:seek("end") or 0
    if size <= 0 then
        f:close()
        return false, "empty"
    end
    if not ext or ext == "" then
        ext = path:match("%.([^./]+)$") or ""
    end
    ext = ext:lower()
    local ok, why = true, nil
    if ext == "pdf" then
        local n = math.min(size, 2048)
        f:seek("set", size - n)
        local tail = f:read(n) or ""
        if not tail:find("%%EOF", 1, true) then
            ok, why = false, "missing %%EOF"
        end
    elseif ext == "epub" or ext == "cbz" or ext == "zip" then
        f:seek("set", 0)
        local head = f:read(4) or ""
        if ext ~= "zip" and head == "Rar!" then
            ok = true -- 少数 .cbz 实为 RAR 包，交由阅读器识别
        else
            local n = math.min(size, 65557)
            f:seek("set", size - n)
            local tail = f:read(n) or ""
            if not tail:find("PK" .. string.char(5, 6), 1, true) then
                ok, why = false, "missing zip EOCD"
            end
        end
    end
    f:close()
    return ok, why
end

local function close_file(f)
    if not f then return true end
    local fok, ferr = f:flush()
    local cok, cerr = f:close()
    if not fok then return nil, ferr or "flush failed" end
    if not cok then return nil, cerr or "close failed" end
    return true
end

-- 下载 remote_url 到 dest_path（dir_path 可省略，用于确保目录存在）
-- on_progress（可选）：节流回调 on_progress(written_bytes)；
--   若回调返回 false 表示用户取消 → 中断传输、删除 .part、返回 nil, "cancelled"
-- 返回 true 或 nil, err（失败/取消都会清理 .part 临时文件）
function kbdownload.to_file(remote_url, dest_path, dir_path, on_progress)
    if not remote_url or remote_url == "" then
        return nil, "下载地址为空"
    end
    local dir = dir_path or util.splitFilePathName(dest_path)
    util.makePath(dir)
    local tmp = dest_path .. ".part"
    local f, ferr = io.open(tmp, "wb")
    if not f then
        return nil, "无法写入文件：" .. tostring(ferr)
    end

    -- 漫画 PDF 常有几百 MB，总超时放宽到 6 小时；单次阻塞 30 秒
    local block_timeout, total_timeout = socketutil:set_timeout(30, 6 * 3600)
    logger.info("KavitaBooks: download start", dest_path)
    local written = 0
    local last_report = 0
    local last_time = 0
    local cancelled = false
    local sink = function(chunk, err)
        if cancelled then
            return nil, "cancelled"
        end
        if chunk then
            local wok, werr = f:write(chunk)
            if not wok then
                return nil, werr or "write failed"
            end
            written = written + #chunk
            if on_progress then
                local now = socket.gettime and socket.gettime() or os.time()
                if written - last_report >= 131072 or (now - last_time) >= 0.2 then
                    last_report = written
                    last_time = now
                    local okp, res = pcall(on_progress, written)
                    if not okp then
                        logger.warn("KavitaBooks: progress callback error", res)
                    elseif res == false then
                        cancelled = true
                    end
                end
            end
            if cancelled then
                return nil, "cancelled"
            end
            return 1
        end
        return 1
    end
    local ok, code, headers, status = pcall(getClient().request, getClient(), {
        url = remote_url,
        method = "GET",
        headers = { ["Accept-Encoding"] = "identity" },
        sink = sink,
    })
    socketutil:reset_timeout()
    if ok and on_progress and written > 0 and not cancelled then
        local okp, res = pcall(on_progress, written)
        if okp and res == false then
            cancelled = true
        end
    end

    -- 关键：先 flush + close 把文件缓冲落盘，再 rename / 校验。
    -- 否则末尾的缓冲（约几 KB）没写入磁盘，刚下载的 PDF 会缺 startxref、
    -- CBZ/EPUB 会缺 zip 目录结尾，KOReader 打开时直接报格式错误。
    local closed, close_err = close_file(f)
    f = nil
    if not closed then
        logger.warn("KavitaBooks: download close failed", dest_path, close_err)
        ok = false
        code = close_err
        status = nil
    end

    if ok and code == 200 and not cancelled then
        local ext = dest_path:match("%.([^./]+)$")
        local valid, why = kbdownload.is_valid_file(tmp, ext)
        if not valid then
            logger.warn("KavitaBooks: download invalid after transfer", dest_path, why, written)
            util.removeFile(tmp)
            return nil, "下载文件不完整（" .. tostring(why or "invalid") .. "）"
        end
        -- POSIX 上 os.rename 直接原子覆盖旧文件（重下失败时旧的有效文件仍保留）；
        -- 若平台不支持覆盖已存在文件，再删除旧文件后重试一次。
        local renamed, rerr = os.rename(tmp, dest_path)
        if not renamed then
            if util.pathExists(dest_path) then
                os.remove(dest_path)
                renamed, rerr = os.rename(tmp, dest_path)
            end
        end
        if renamed then
            return true
        end
        util.removeFile(tmp)
        return nil, "保存文件失败：" .. tostring(rerr)
    end

    util.removeFile(tmp)
    if cancelled then
        logger.info("KavitaBooks: download cancelled", dest_path)
        return nil, "cancelled"
    end
    if ok then
        local err = socketutil.describe_error(code, block_timeout, total_timeout)
            or (type(code) == "number" and ("HTTP " .. tostring(code)))
            or tostring(code)
        if status then
            err = tostring(err) .. " " .. tostring(status)
        end
        logger.warn("KavitaBooks: download failed", code, status)
        return nil, err
    else
        logger.warn("KavitaBooks: download pcall error", code)
        return nil, tostring(code)
    end
end

return kbdownload