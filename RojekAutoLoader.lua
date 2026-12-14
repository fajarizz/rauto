-- Rojek AutoPilot loader
-- Tries the smaller minified build first (executors often have a source-size
-- limit), then the readable source. Multiple hosts are tried because some
-- executors block raw.githubusercontent.com or githack.
local REPO = "fajarizz/rauto"
local BRANCH = "main"

local function latestRef()
    local ok, body = pcall(game.HttpGet, game,
        "https://api.github.com/repos/" .. REPO .. "/commits/main?x=" .. os.time())
    if ok and type(body) == "string" then
        local sha = body:match('"sha"%s*:%s*"(%x+)"')
        if sha then
            return sha
        end
    end
    return BRANCH
end

local REF = latestRef()
local FILES = { "rauto.min.lua", "rauto.lua" }
local HOSTS = {
    "https://raw.githack.com/" .. REPO .. "/" .. REF .. "/%s",
    "https://cdn.jsdelivr.net/gh/" .. REPO .. "@" .. REF .. "/%s",
    "https://raw.githubusercontent.com/" .. REPO .. "/" .. REF .. "/%s",
    "https://cdn.statically.io/gh/" .. REPO .. "/" .. REF .. "/%s",
}
local compile = loadstring or load

local function httpGet(url)
    local ok, body = pcall(game.HttpGet, game, url)
    if ok and type(body) == "string" and #body > 1000 then
        return body
    end
    local req = (syn and syn.request) or (http and http.request)
        or http_request or request
    if req then
        local ok2, res = pcall(req, { Url = url, Method = "GET" })
        if ok2 and type(res) == "table" then
            local body2 = res.Body or res.body
            if type(body2) == "string" and #body2 > 1000 then
                return body2
            end
        end
    end
    return nil
end

local function fetch(url)
    return httpGet(url .. "?v=" .. os.time())
end

local function tryCompile(body, name)
    local ok, chunk, err = pcall(compile, body, name)
    if ok and type(chunk) == "function" then
        return chunk
    end
    warn("[rauto] compile failed " .. name .. ": " .. tostring(ok and err or chunk))
    return nil
end

for fi = 1, #FILES do
    for hi = 1, #HOSTS do
        local url = string.format(HOSTS[hi], FILES[fi])
        local body = fetch(url)
        if body then
            local chunk = tryCompile(body, FILES[fi])
            if chunk then
                return chunk()
            end
        end
    end
end

warn("[rauto] could not fetch/compile rauto.min.lua or rauto.lua from any host")
