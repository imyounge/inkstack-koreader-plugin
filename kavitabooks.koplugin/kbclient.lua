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

local function isSameOrigin(left, right)
    return left.scheme == right.scheme
        and left.host == right.host
        and (left.port or default_ports[left.scheme]) == (right.port or default_ports[right.scheme])
end

local function isHttpsDowngrade(from_url, to_url)
    return url.parse(from_url).scheme == "https" and url.parse(to_url).scheme == "http"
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
        -- 带 API Key 的请求（OPDS / 图片 / x-api-key）只允许同主机重定向（例如 http→https 同主机升级）
        if sensitive then
            local from_host = request_origin.host
            local to_host = url.parse(redirected_url).host
            if from_host ~= to_host then
                return code, response_headers, status
            end
        end
        request_url = redirected_url
    end

    return nil, nil, "Too many redirects"
end

return KBClient
