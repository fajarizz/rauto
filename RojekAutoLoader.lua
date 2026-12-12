local repo = "fajarizz/rauto"
local ok, body = pcall(game.HttpGet, game, "https://api.github.com/repos/" .. repo .. "/commits/main")
local sha = ok and type(body) == "string" and body:match('"sha"%s*:%s*"(%x+)"')
loadstring(game:HttpGet("https://raw.githack.com/" .. repo .. "/" .. (sha or "main") .. "/rauto.lua?v=" .. os.time()))()
