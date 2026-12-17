local http = require("socket.http")
local socket = require("socket")
local socketutil = require("socketutil")
local url = require("socket.url")

local KBClient = {}
KBClient.__index = KBClient

local redirect_codes = {
    [301] = true,
    [302] = true,
    [303] = true,
    [307] = true,
    [308] = true,
}

local default_ports = {
    http = 80,
    https = 443,
}

local function isIdempotentRequest(method)
    return method == nil or method == "GET" or method == "HEAD"
end

local function schemeOf(parsed)
    return parsed and parsed.scheme and parsed.scheme:lower() or ""
end

local function hostOf(parsed)
    return parsed and parsed.host and parsed.host:lower() or ""
end

local function portOf(parsed)
    local port = parsed and tonumber(parsed.port)
    if port then return port end
    return default_ports[schemeOf(parsed)]
end

local function isSameOrigin(left, right)
    local ls, rs = schemeOf(left), schemeOf(right)
    return ls == rs
        and hostOf(left) ~= "" and hostOf(left) == hostOf(right)
        and portOf(left) == portOf(right)
end

local function isHttpsDowngrade(from_url, to_url)
    local from = url.parse(from_url)
    local to = url.parse(to_url)
    return schemeOf(from) == "https" and schemeOf(to) == "http"
end

-- 携带 API Key 的请求只允许安全的同主机重定向：
-- 同协议同主机同端口，或同主机的 http→https 升级（默认 80→443 或显式同端口）。
local function isSafeSensitiveRedirect(from_url, to_url)
    local from = url.parse(from_url)
    local to = url.parse(to_url)
    if not from or not to then return false end
    local from_scheme, to_scheme = schemeOf(from), schemeOf(to)
    if (from_scheme ~= "http" and from_scheme ~= "https")
        or (to_scheme ~= "http" and to_scheme ~= "https") then
        return false
    end
    if from_scheme == "https" and to_scheme == "http" then return false end
    local from_host, to_host = hostOf(from), hostOf(to)
    if from_host == "" or from_host ~= to_host then return false end
    local from_port, to_port = portOf(from), portOf(to)
    if from_scheme == to_scheme then
        return from_port == to_port
    end
    if from_scheme == "http" and to_scheme == "https" then
        if from.port and to.port and tonumber(from.port) == tonumber(to.port) then
            return true
        end
        return from_port == 80 and to_port == 443
    end
    return false
end

local function hasSensitiveKey(request_url, headers)
    if headers then
        for name in pairs(headers) do
            if name:lower() == "x-api-key" then return true end
        end
    end
    return request_url:find("/api/opds/", 1, true) ~= nil
        or request_url:find("apiKey=", 1, true) ~= nil
        or request_url:find("/api/image/", 1, true) ~= nil
end

function KBClient:new(options)
    return setmetatable(options, self)
end

function KBClient:request(request)
    local request_url = request.url
    local original_headers = request.headers or {}
    local original_origin = url.parse(request_url)

    local sensitive = hasSensitiveKey(request_url, original_headers)
    for _ = 1, 5 do
        local request_origin = url.parse(request_url)
        local same_origin = isSameOrigin(request_origin, original_origin)
        local headers = {}
        for name, value in pairs(original_headers) do
            local lname = name:lower()
            -- Cookie 由 cookie jar 按目标域重新生成；API Key 只发给同源请求，避免跨域重定向泄漏
            if lname ~= "cookie" and (same_origin or lname ~= "x-api-key") then
                headers[name] = value
            end
        end
        local cookies = self.cookie_jar:headerFor(request_url)
        if cookies then headers.Cookie = cookies end
        local function makeRequest()
            return socket.skip(1, http.request {
                url = request_url,
                method = request.method,
                headers = headers,
                source = request.source,
                sink = request.sink,
                user = same_origin and request.username or nil,
                password = same_origin and request.password or nil,
                redirect = false,
                response_headers = function(response_code)
                    return redirect_codes[response_code]
                end,
            })
        end

        local code, response_headers, status = makeRequest()
        if code == socketutil.SSL_HANDSHAKE_CODE and isIdempotentRequest(request.method) then
            code, response_headers, status = makeRequest()
        end
        self.cookie_jar:store(request_url, response_headers)

        if not redirect_codes[code] or not response_headers or not response_headers.location then
            return code, response_headers, status
        end

        local redirected_url = url.absolute(request_url, response_headers.location)
        if isHttpsDowngrade(request_url, redirected_url) then
            return code, response_headers, status
        end
        -- 带 API Key 的请求（OPDS / 图片 / x-api-key）只允许安全的同主机重定向
        if sensitive and not isSafeSensitiveRedirect(request_url, redirected_url) then
            return code, response_headers, status
        end
        request_url = redirected_url
    end

    return nil, nil, "Too many redirects"
end

return KBClient
