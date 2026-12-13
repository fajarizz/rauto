-- Rojek AutoPilot loader
-- Tries the readable source first; if the executor cannot fetch/compile it
-- (typically the source-size limit), falls back to the generated minified build.
local REPO = "fajarizz/rauto"
local BRANCH = "main"
local FILES = { "rauto.lua", "rauto.min.lua" }
local HOSTS = {
    "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/%s",
    "https://cdn.jsdelivr.net/gh/" .. REPO .. "@" .. BRANCH .. "/%s",
    "https://cdn.statically.io/gh/" .. REPO .. "/" .. BRANCH .. "/%s",
}
local compile = loadstring or load
local function fetch(url)
    local ok, body = pcall(game.HttpGet, game, url .. "?v=" .. os.time())
    if ok and type(body) == "string" and #body > 1000 then
        return body
    end
    return nil
end

local function getChunk(file)
    for i = 1, #HOSTS do
        local url = string.format(HOSTS[i], file)
        local body = fetch(url)
        if body then
            local chunk, err = compile(body, file)
            if chunk then
                return chunk
            end
            warn("[rauto] compile failed for " .. file .. ": " .. tostring(err))
            return nil
        end
    end
    return nil
end

for i = 1, #FILES do
    local chunk = getChunk(FILES[i])
    if chunk then
        local ok, err = pcall(chunk)
        if not ok then
            warn("[rauto] runtime error: " .. tostring(err))
        end
        return
    end
end

warn("[rauto] could not fetch/compile rauto.lua or rauto.min.lua from any host")
