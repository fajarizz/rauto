--[[
    RojekAuto loader (tiny - paste this into the executor)
    ---------------------------------------------------------
    1. Keep rauto.lua in the public repo below
    2. Edit REPO / BRANCH if needed
    3. Paste only this loader into the executor

    Sources are tried in order: jsDelivr first (fast CDN, usually not
    blocked), then GitHub raw and mirrors. Each failure is printed, so
    if it still does not load you can see which stage broke.
]]

local REPO = "fajarizz/rauto"   -- e.g. "aharen/rojek-autopilot"
local BRANCH = "main"           -- "main" or "master"
local FILE = "rauto.lua"

-- jsDelivr first: on some ISPs raw.githubusercontent.com hangs instead of
-- failing, which used to stop the loader before it reached a fallback.
local URLS = {
    string.format("https://cdn.jsdelivr.net/gh/%s@%s/%s", REPO, BRANCH, FILE),
    string.format("https://fastly.jsdelivr.net/gh/%s@%s/%s", REPO, BRANCH, FILE),
    string.format("https://gcore.jsdelivr.net/gh/%s@%s/%s", REPO, BRANCH, FILE),
    string.format("https://raw.githubusercontent.com/%s/%s/%s", REPO, BRANCH, FILE),
    string.format("https://raw.githack.com/%s/%s/%s", REPO, BRANCH, FILE),
}

local BUST = "?v=" .. tostring(os.time())

local function looksLikeScript(body)
    if type(body) ~= "string" or #body < 1000 then
        return false
    end
    if body:find("<html", 1, true) or body:find("<!DOCTYPE", 1, true) then
        return false
    end
    -- Sanity check so an error page is never fed to loadstring.
    return body:find("RojekAuto", 1, true) ~= nil
        or body:find("Rojek AutoPilot", 1, true) ~= nil
end

local function httpGet(url)
    -- 1) Roblox HTTP (works in most executors)
    if game and game.HttpGet then
        local ok, res = pcall(function()
            return game:HttpGet(url)
        end)
        if ok and type(res) == "string" and #res > 0 then
            return res
        end
    end

    -- 2) Executor backends
    local req
    if typeof(syn) == "table" then
        req = syn.request
    end
    if not req and typeof(http) == "table" then
        req = http.request or http.Request
    end
    if not req then
        req = http_request or request
    end
    if type(req) == "function" then
        local ok, res = pcall(req, {
            Url = url,
            Method = "GET",
            Headers = { ["User-Agent"] = "Mozilla/5.0" },
        })
        if ok and res and type(res.Body) == "string" and #res.Body > 0 then
            return res.Body
        end
    end

    return nil
end

local code, source, errors

-- HTTP sources
for i = 1, #URLS do
    local body = httpGet(URLS[i] .. BUST)
    if looksLikeScript(body) then
        code = body
        source = URLS[i]
        break
    end
    if not errors then
        errors = {}
    end
    errors[#errors + 1] = (body and ("bad response, " .. #body .. " bytes")
        or "request failed") .. " - " .. URLS[i]
end

-- Last resort: a workspace copy (executors with readfile)
if not code and type(readfile) == "function" then
    local ok, body = pcall(function()
        return readfile(FILE)
    end)
    if ok and looksLikeScript(body) then
        code = body
        source = "workspace:" .. FILE
    end
end

if not code then
    warn("[RojekAuto] could not download " .. FILE)
    if errors then
        for i = 1, #errors do
            warn("[RojekAuto]   " .. errors[i])
        end
    end
    warn("[RojekAuto] Open one of the URLs in a browser to check the repo, branch and file name. "
        .. "If HTTP is blocked, put " .. FILE .. " in the executor workspace and re-run.")
    return
end

print(string.format("[RojekAuto] downloaded %d bytes from %s", #code, source))

local compile = loadstring or load
if type(compile) ~= "function" then
    warn("[RojekAuto] executor has no loadstring/load - paste rauto.lua directly")
    return
end

local chunk, err = compile(code, "RojekAuto")
if not chunk then
    warn("[RojekAuto] compile error: " .. tostring(err))
    return
end

local ok, runErr = pcall(chunk)
if not ok then
    warn("[RojekAuto] runtime error: " .. tostring(runErr))
end
