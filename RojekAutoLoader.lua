local REPO = "fajarizz/rauto"   -- e.g. "aharen/rojek-autopilot"
local BRANCH = "master"                -- "main" or "master"
local FILE = "rauto.lua"

local URLS = {
    string.format("https://raw.githubusercontent.com/%s/%s/%s", REPO, BRANCH, FILE),
    -- Fallbacks if GitHub raw is blocked by the executor:
    string.format("https://cdn.jsdelivr.net/gh/%s@%s/%s", REPO, BRANCH, FILE),
    string.format("https://cdn.statically.io/gh/%s/%s/%s", REPO, BRANCH, FILE),
}

local function httpGet(url)
    if game and game.HttpGet then
        local ok, res = pcall(function()
            return game:HttpGet(url)
        end)
        if ok and type(res) == "string" and #res > 0 then
            return res
        end
    end
    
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
        local ok, res = pcall(req, { Url = url, Method = "GET" })
        if ok and res and type(res.Body) == "string" and #res.Body > 0 then
            return res.Body
        end
    end

    return nil
end

local code, lastErr
local bust = "?v=" .. tostring(os.time())
for i = 1, #URLS do
    code = httpGet(URLS[i] .. bust)
    if code and #code > 100 then
        break
    end
    lastErr = "fetch failed: " .. URLS[i]
    code = nil
end

if not code then
    warn("[RojekAuto] " .. tostring(lastErr) .. " (check repo visibility/URL/branch)")
    return
end

local compile = loadstring or load
if type(compile) ~= "function" then
    warn("[RojekAuto] executor has no loadstring")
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
    return
end
