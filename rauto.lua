--[[
    Rojek AutoPilot  v0.4
    ---------------------------------------------------------------
    Built from Cobalt captures in this folder:
      * PlayerAction: AcceptOffer / DeclineOffer / CancelOrder /
        SetOnline / SpawnMotor / DismountMotor
      * Server-driven RouteUpdate + StateSync payloads
      * Dialogue prompts (customer boarding, cashier handover)
      * RewardFx popup on job completion

    Flow:
      1. Mount bike (SpawnMotor + sit)
      2. Accept offer
      3. Follow the server route for the current leg
      4. Rojek: pickup dialogue -> dropoff -> hold for reward
      5. Rofood/Rosend/Romart: merchant leg -> dismount -> walk to
         ShopStaff cashier -> dialogue "take" -> remount -> customer
      6. Hold at final target until RewardFx arrives

    Driving has an Auto mode that tries Seat -> Velocity -> CFrame and
    locks onto whichever actually moves the bike, logging its probe.

    SAFETY: Dry Run is ON by default. Remote actions are logged only.

    Undocumented game internals; use at your own risk.
]]

if _G.RojekAuto and type(_G.RojekAuto.Destroy) == "function" then
    pcall(_G.RojekAuto.Destroy)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local PathfindingService = game:GetService("PathfindingService")
local LocalPlayer = Players.LocalPlayer

-- ================================================================
-- Config
-- ================================================================
local CFG = {
    enabled = false,
    dryRun = true,
    autoOnline = true,
    autoAccept = true,
    autoMount = false,
    autoDialogue = true,
    autoDrive = true,
    autoShop = true,
    collectAirdrop = true,
    airdropDebug = false,
    freeBox = true,
    exchangeAuto = false,
    exchangeAutoDeposit = false,
    exchangeDepositRupiah = 0,
    exchangeSpend = 0,
    exchangeProfit = 0.04,
    exchangeStop = 0.05,
    exchangeDip = 8,
    exchangeSmart = true,
    exchangeLimitArmed = false,
    exchangeLimitSymbol = "",
    exchangeLimitPrice = 0,
    goldenOnly = false,
    debug = true,
    antiAfk = true,
    driverMode = "Teleport",  -- Auto | Keyboard | Velocity | Seat | CFrame | Teleport | Fly | Humanoid | None
    speed = 55,
    teleportSpeed = 170,
    warpHeight = 10,
    acceptDelay = 0.8,
    dialogueDelay = 0.9,
    promptHoldMin = 3.0,
    waypointRadius = 12,
    arriveRadius = 5,
    stabilize = true,
    steerInvert = false,
    maxLogEntries = 160,
}

local state = {
    dead = false,
    jobState = "Idle",
    availability = "-",
    order = nil,
    service = nil,
    twoLeg = false,
    route = nil,
    waypoints = {},
    wpIndex = 1,
    routeSig = nil,
    routeTargetName = nil,
    routeTargetId = nil,
    routeTargetPos = nil,
    routeDistance = nil,
    arrived = false,
    arrivedAt = nil,
    seated = false,
    mySeat = nil,
    nextMountAt = 0,
    spawnAttempts = 0,
    mountWarned = false,
    lastAcceptOrderId = nil,
    acceptedOrderId = nil,
    orderGolden = false,
    offerAt = 0,
    lastDialogueKey = nil,
    lastReward = nil,
    completed = 0,
    stuckSince = nil,
    reverseUntil = 0,
    onlineAttempts = 0,
    nextOnlineAt = 0,
    onlineGaveUp = false,
    onlineSent = false,
    onlineBusy = false,
    phoneOpened = false,
    dryHintShown = false,
    antiAfkCount = 0,
    lastAntiAfkAt = 0,
    lastKeyDriveAt = 0,
    flyActive = false,
    flyUnseatAt = nil,
    teleportNextAt = 0,
    warpPose = nil,
    warpCollide = nil,
    warpGroundAt = 0,
    warpGroundY = nil,
    warpGroundOffset = 3,
    warpLastCF = nil,
    arrivePos = nil,
    initialLoaded = false,
    pulling = false,
    full = nil,

    -- auto driver
    autoPick = nil,
    autoCandidate = nil,
    autoCheckAt = 0,
    autoSamplePos = nil,
    autoSampleWp = nil,
    probeOrderId = nil,
    debugAt = 0,
    driveReason = "idle",

    -- shop / merchant pickup
    shopPhase = nil,          -- Dismounting | Walking | Talking | nil
    shopStartedAt = 0,
    shopNpc = nil,
    shopTargetPos = nil,
    shopTakenFor = nil,
    shopTakenAt = 0,
    shopCloseTried = false,
    lastChoiceAt = 0,
    shopNpcScanAt = 0,
    shopPath = nil,
    shopPathGoal = nil,
    shopPathIndex = 1,
    shopPathAt = 0,
    shopPathBusy = false,
    shopPromptAt = 0,
    pickupPromptAt = 0,
    pickupNotReadyUntil = 0,
    promptHoldUntil = 0,
    lastPromptName = nil,
    airdropPending = false,
    airdropBusy = false,
    airdropPos = nil,
    airdropArea = nil,
    airdropAnnouncedAt = 0,
    airdropBaseline = nil,
    airdropStartAt = 0,
    airdropNextAt = 0,
    airdropReachedAt = nil,
    boxBusy = false,
    boxNextCheckAt = 0,
    exchangeBusy = false,
    exchangeNextAt = 0,
    depositPending = false,
    depositAttempts = 0,
    shopLastMove = nil,
    shopWarned = false,
    shopFinishAt = nil,
    shopRetryAt = 0,
    shopTalkAt = 0,
}

-- ================================================================
-- Forward declarations
-- ================================================================
local log, updateStatus, destroy, copyLogs
local setOnline, ensureOnline, getRig, stopMotion, clearAlign, pullInitialState
local exitFly
local applyState, scheduleAccept, setRoute, handleDialogue, handleReward
local tryMount, driveTick, updateShop
local exchangeStatus

-- ================================================================
-- Palette (game UITheme)
-- ================================================================
local C = {
    bg = Color3.fromRGB(17, 18, 20),
    card = Color3.fromRGB(27, 29, 32),
    card2 = Color3.fromRGB(35, 38, 42),
    line = Color3.fromRGB(55, 59, 64),
    text = Color3.fromRGB(240, 243, 246),
    muted = Color3.fromRGB(150, 155, 160),
    accent = Color3.fromRGB(32, 214, 107),
    accentDim = Color3.fromRGB(20, 110, 62),
    warn = Color3.fromRGB(245, 158, 11),
    danger = Color3.fromRGB(239, 68, 68),
    info = Color3.fromRGB(96, 165, 250),
    gold = Color3.fromRGB(222, 190, 112),
}

-- ================================================================
-- Helpers
-- ================================================================
local function make(class, props)
    local inst = Instance.new(class)
    if props then
        for k, v in pairs(props) do
            if k ~= "Parent" then
                inst[k] = v
            end
        end
    end
    return inst
end

local function corner(parent, radius)
    local c = make("UICorner", { CornerRadius = UDim.new(0, radius) })
    c.Parent = parent
    return c
end

local function stroke(parent, color, thickness)
    local s = make("UIStroke", {
        Color = color or C.line,
        Thickness = thickness or 1,
        Transparency = 0.25,
    })
    s.Parent = parent
    return s
end

local function esc(value)
    local s = tostring(value == nil and "-" or value)
    s = s:gsub("&", "&amp;")
    s = s:gsub("<", "&lt;")
    s = s:gsub(">", "&gt;")
    return s
end

local function commas(n)
    n = tonumber(n) or 0
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):gsub("^,", ""):gsub(",$", "")
    return out:reverse()
end

local function hex(color)
    return string.format("%02x%02x%02x",
        math.floor(color.R * 255 + 0.5),
        math.floor(color.G * 255 + 0.5),
        math.floor(color.B * 255 + 0.5))
end

local function kv(key, value)
    return "<font color='#" .. hex(C.muted) .. "'>" .. key .. "</font> " .. esc(value)
end

local function flatDist(a, b)
    local dx = b.X - a.X
    local dz = b.Z - a.Z
    return math.sqrt(dx * dx + dz * dz)
end

local function flatDir(a, b)
    local dx = b.X - a.X
    local dz = b.Z - a.Z
    local m = math.sqrt(dx * dx + dz * dz)
    if m < 0.0001 then
        return Vector3.new(0, 0, 0)
    end
    return Vector3.new(dx / m, 0, dz / m)
end

local function nearestWaypointIndex(pos, wps)
    local best, bestD = 1, math.huge
    for i = 1, #wps do
        local d = flatDist(pos, wps[i])
        if d < bestD then
            best, bestD = i, d
        end
    end
    return best
end

local function remainingDistance(pos, wps, idx)
    if type(wps) ~= "table" or #wps == 0 then
        return 0
    end
    idx = math.clamp(idx or 1, 1, #wps)
    local total = flatDist(pos, wps[idx])
    for i = idx, #wps - 1 do
        total = total + flatDist(wps[i], wps[i + 1])
    end
    return total
end

local function classifyOrder(order)
    if type(order) ~= "table" then
        return nil, false
    end
    local svc = tostring(order.ServiceType or "")
    if svc == "" then
        local pid = tostring(order.PickupLocationId or ""):upper()
        if pid:find("^MART_") then
            svc = "Romart"
        elseif pid:find("^FOOD_") or pid:find("^REST") then
            svc = "Rofood"
        elseif pid:find("^SEND_") or pid:find("^OFFICE_") or pid:find("^PACK_") then
            svc = "Rosend"
        elseif type(order.Items) == "table" and #order.Items > 0 then
            svc = "Rofood"
        end
    end
    local lower = svc:lower()
    local twoLeg = (lower == "rofood" or lower == "rosend" or lower == "romart")
    if order.SecondLocationId ~= nil then
        twoLeg = true
    end
    if not twoLeg and type(order.Items) == "table" and #order.Items > 0 then
        twoLeg = true
    end
    if svc == "" then
        svc = "Rojek"
    end
    return svc, twoLeg
end

local function isGoldenOrder(order)
    if type(order) ~= "table" then
        return false
    end
    if order.IsGolden == true then
        return true
    end
    return tostring(order.TraitId or ""):lower() == "golden"
end

local function describeLeg(route)
    if not state.order or type(route) ~= "table" then
        return ""
    end
    local tid = tostring(route.TargetLocationId or "")
    if tid == "" then
        return ""
    end
    local legs = {}
    if state.order.PickupLocationId then
        table.insert(legs, { id = tostring(state.order.PickupLocationId), name = "pickup" })
    end
    if state.order.DropoffLocationId then
        table.insert(legs, { id = tostring(state.order.DropoffLocationId), name = "dropoff" })
    end
    if state.order.SecondLocationId then
        table.insert(legs, { id = tostring(state.order.SecondLocationId), name = "stop2" })
    end
    for i = 1, #legs do
        if legs[i].id == tid then
            return string.format("leg %d/%d %s", i, #legs, legs[i].name)
        end
    end
    return tid
end

local function isMerchantRoute(route)
    if not state.twoLeg or not state.order then
        return false
    end
    route = route or state.route
    if type(route) ~= "table" then
        return false
    end
    -- Rosend pickup is the sender's address, not a shop counter. Do not run
    -- the cashier/walk sequence there; wait for the handover dialogue.
    if state.service == "Rosend" then
        return false
    end
    return tostring(route.TargetLocationId or "") == tostring(state.order.PickupLocationId or "")
end

local function summarizeResult(res)
    if type(res) == "table" then
        local bits = {}
        local keys = { "Ok", "OK", "Success", "Message", "Reason", "Error", "State" }
        for i = 1, #keys do
            if res[keys[i]] ~= nil then
                table.insert(bits, keys[i] .. "=" .. tostring(res[keys[i]]))
            end
        end
        if #bits > 0 then
            return "{" .. table.concat(bits, ", ") .. "}"
        end
        local n = 0
        for _ in pairs(res) do
            n = n + 1
        end
        return string.format("<table %d fields>", n)
    end
    return tostring(res)
end

local function rootOwnerName(root)
    if not root then
        return "-"
    end
    local ok, owner = pcall(function()
        return root:GetNetworkOwner()
    end)
    if not ok then
        return "unknown"
    end
    if owner then
        return owner.Name
    end
    return "server/none"
end

-- ================================================================
-- Keyboard input driver (needed for anchored/controller-driven bikes)
-- ================================================================
local VIM
pcall(function()
    VIM = game:GetService("VirtualInputManager")
end)

local KEY_ENUM = {
    W = Enum.KeyCode.W,
    A = Enum.KeyCode.A,
    S = Enum.KeyCode.S,
    D = Enum.KeyCode.D,
}
local KEY_VK = { W = 87, A = 65, S = 83, D = 68 }
local keyState = {}
local keyboardApiWarned = false

local function dispatchKey(name, down)
    local ok = false
    if VIM then
        ok = pcall(function()
            VIM:SendKeyEvent(down, KEY_ENUM[name], false, game)
        end)
    end
    if not ok then
        local fn
        if down then
            fn = keypress or keyPress
        else
            fn = keyrelease or keyRelease
        end
        if type(fn) == "function" then
            ok = pcall(fn, KEY_VK[name])
        end
    end
    if not ok and not keyboardApiWarned then
        keyboardApiWarned = true
        log("warn", "Keyboard input API unavailable (VirtualInputManager/keypress)")
    end
    return ok
end

local function setKey(name, down)
    if keyState[name] == down then
        return
    end
    keyState[name] = down
    dispatchKey(name, down)
end

local function releaseKeys()
    setKey("W", false)
    setKey("A", false)
    setKey("S", false)
    setKey("D", false)
end

local function keyDrive(rig, dir)
    setKey("W", true)
    setKey("S", false)

    local look = rig.root.CFrame.LookVector
    local forward = Vector3.new(look.X, 0, look.Z)
    if forward.Magnitude < 0.01 then
        forward = dir
    else
        forward = forward.Unit
    end
    local right = forward:Cross(Vector3.new(0, 1, 0))
    local side = right:Dot(dir)
    local dot = math.clamp(forward:Dot(dir), -1, 1)
    local angle = math.acos(dot)

    if angle <= 0.07 then
        setKey("A", false)
        setKey("D", false)
        state.lastKeyDriveAt = os.clock()
        return
    end

    local left = side < 0
    if CFG.steerInvert then
        left = not left
    end

    -- Hold for big corrections, pulse for small ones to avoid oversteer.
    local pulseOn = true
    if angle <= 0.45 then
        pulseOn = (os.clock() % 0.16) < 0.09
    end
    if pulseOn then
        setKey("A", left)
        setKey("D", not left)
    else
        setKey("A", false)
        setKey("D", false)
    end
    state.lastKeyDriveAt = os.clock()
end

-- ================================================================
-- Anti-AFK
-- ================================================================
local antiAfkConn = nil

local function antiAfkPulse()
    local now = os.clock()
    if now - (state.lastAntiAfkAt or 0) < 5 then
        return
    end
    state.lastAntiAfkAt = now

    local ok = pcall(function()
        local vu = game:GetService("VirtualUser")
        vu:CaptureController()
        vu:ClickButton2(Vector2.new(0, 0))
    end)
    if not ok then
        ok = pcall(function()
            local vu = game:GetService("VirtualUser")
            vu:CaptureController()
            vu:ClickButton1(Vector2.new(0, 0))
        end)
    end
    state.antiAfkCount = (state.antiAfkCount or 0) + 1
    if ok then
        log("info", string.format("Anti-AFK: idle detected, nudged (%d)", state.antiAfkCount))
    else
        log("warn", "Anti-AFK: VirtualUser nudge failed")
    end
    if updateStatus then
        updateStatus()
    end
end

local function setAntiAfk(on)
    CFG.antiAfk = on and true or false
    if antiAfkConn then
        pcall(function()
            antiAfkConn:Disconnect()
        end)
        antiAfkConn = nil
    end
    if CFG.antiAfk then
        antiAfkConn = LocalPlayer.Idled:Connect(antiAfkPulse)
    end
    log("info", "Anti-AFK " .. (CFG.antiAfk and "enabled" or "disabled"))
    if updateStatus then
        updateStatus()
    end
end

-- ================================================================
-- GUI (horizontal: status+log left, controls right)
-- ================================================================
local guiParent
if gethui then
    local ok, hui = pcall(function()
        return gethui()
    end)
    if ok and hui then
        guiParent = hui
    end
end
if not guiParent then
    local ok, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and cg then
        guiParent = cg
    end
end
if not guiParent then
    guiParent = LocalPlayer:WaitForChild("PlayerGui")
end

local WIN_W, WIN_H, MIN_H = 800, 450, 46
local LEFT_W, RIGHT_W, GAP = 452, 316, 8
local BODY_PAD = 12
local INNER_H = WIN_H - 46 - BODY_PAD * 2
local STATUS_H = 146
local LOG_Y = STATUS_H + 8
local LOG_H = INNER_H - LOG_Y

local screen = make("ScreenGui", {
    Name = "RojekAutoGui",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 999,
})
local parentOk = pcall(function()
    screen.Parent = guiParent
end)
if not parentOk or not screen.Parent then
    screen.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local win = make("Frame", {
    Name = "Window",
    Size = UDim2.fromOffset(WIN_W, WIN_H),
    Position = UDim2.new(0.5, 0, 0.5, -WIN_H / 2),
    AnchorPoint = Vector2.new(0.5, 0),
    BackgroundColor3 = C.bg,
    BorderSizePixel = 0,
    Active = true,
    ClipsDescendants = true,
})
win.Parent = screen
corner(win, 16)
stroke(win, C.line, 1)

-- Fit to small viewports.
local uiScale = make("UIScale", { Scale = 1 })
uiScale.Parent = win
local viewportConn = nil
local minimized = false
local function fitWindow()
    local cam = workspace.CurrentCamera
    if not cam then
        return
    end
    local vp = cam.ViewportSize
    local s = math.min(1, (vp.X - 24) / WIN_W, (vp.Y - 24) / WIN_H)
    uiScale.Scale = math.max(0.55, s)
    if not minimized then
        -- Top-anchored: the title bar stays put and the body opens downward.
        win.Position = UDim2.new(0.5, 0, 0.5, -(WIN_H * uiScale.Scale) / 2)
    end
end
local function watchCamera()
    if viewportConn then
        viewportConn:Disconnect()
        viewportConn = nil
    end
    local cam = workspace.CurrentCamera
    if cam then
        viewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(fitWindow)
    end
end
fitWindow()
watchCamera()
local currentCameraConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    watchCamera()
    fitWindow()
end)

-- ---------- title bar ----------
local bar = make("Frame", {
    Name = "Bar",
    Size = UDim2.new(1, 0, 0, 46),
    BackgroundTransparency = 1,
})
bar.Parent = win

local dragArea = make("Frame", {
    Size = UDim2.new(1, -90, 1, 0),
    BackgroundTransparency = 1,
    Active = true,
})
dragArea.Parent = bar

local logo = make("Frame", {
    Size = UDim2.fromOffset(28, 28),
    Position = UDim2.fromOffset(12, 9),
    BackgroundColor3 = C.accentDim,
    BorderSizePixel = 0,
})
logo.Parent = dragArea
corner(logo, 9)
local logoText = make("TextLabel", {
    Size = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    Text = "R",
    Font = Enum.Font.BuilderSansExtraBold,
    TextSize = 16,
    TextColor3 = C.text,
})
logoText.Parent = logo

local title = make("TextLabel", {
    Position = UDim2.fromOffset(48, 6),
    Size = UDim2.new(1, -60, 0, 18),
    BackgroundTransparency = 1,
    Text = "Rojek AutoPilot",
    Font = Enum.Font.BuilderSansBold,
    TextSize = 13,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
})
title.Parent = dragArea

local subtitle = make("TextLabel", {
    Position = UDim2.fromOffset(48, 23),
    Size = UDim2.new(1, -60, 0, 14),
    BackgroundTransparency = 1,
    Text = "v0.4  *  paused",
    Font = Enum.Font.BuilderSans,
    TextSize = 10,
    TextColor3 = C.muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
})
subtitle.Parent = dragArea

local function barButton(text, xOffset)
    local b = make("TextButton", {
        Size = UDim2.fromOffset(24, 24),
        Position = UDim2.new(1, xOffset, 0, 11),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = text,
        Font = Enum.Font.BuilderSansBold,
        TextSize = 13,
        TextColor3 = C.muted,
    })
    b.Parent = bar
    corner(b, 7)
    b.MouseEnter:Connect(function()
        b.BackgroundColor3 = C.line
    end)
    b.MouseLeave:Connect(function()
        b.BackgroundColor3 = C.card2
    end)
    return b
end

local minBtn = barButton("-", -60)
local closeBtn = barButton("x", -32)

-- ---------- body ----------
local body = make("Frame", {
    Name = "Body",
    Position = UDim2.new(0, 0, 0, 46),
    Size = UDim2.new(1, 0, 1, -46),
    BackgroundTransparency = 1,
})
body.Parent = win
local bodyPad = make("UIPadding", {
    PaddingLeft = UDim.new(0, BODY_PAD),
    PaddingRight = UDim.new(0, BODY_PAD),
    PaddingTop = UDim.new(0, BODY_PAD),
    PaddingBottom = UDim.new(0, BODY_PAD),
})
bodyPad.Parent = body

local leftCol = make("Frame", {
    Size = UDim2.new(0, LEFT_W, 0, INNER_H),
    BackgroundTransparency = 1,
})
leftCol.Parent = body

local rightCol = make("Frame", {
    Position = UDim2.fromOffset(LEFT_W + GAP, 0),
    Size = UDim2.new(0, RIGHT_W, 0, INNER_H),
    BackgroundTransparency = 1,
})
rightCol.Parent = body

-- ---------- status card ----------
local statusCard = make("Frame", {
    Size = UDim2.new(1, 0, 0, STATUS_H),
    BackgroundColor3 = C.card,
    BorderSizePixel = 0,
})
statusCard.Parent = leftCol
corner(statusCard, 12)
stroke(statusCard, C.line, 1)
local statusPad = make("UIPadding", {
    PaddingLeft = UDim.new(0, 11),
    PaddingRight = UDim.new(0, 11),
    PaddingTop = UDim.new(0, 9),
    PaddingBottom = UDim.new(0, 9),
})
statusPad.Parent = statusCard
local statusLayout = make("UIListLayout", {
    Padding = UDim.new(0, 2),
    SortOrder = Enum.SortOrder.LayoutOrder,
})
statusLayout.Parent = statusCard

local function statusLine(order, height, size, color, rich)
    local lbl = make("TextLabel", {
        LayoutOrder = order,
        Size = UDim2.new(1, 0, 0, height),
        BackgroundTransparency = 1,
        Font = Enum.Font.BuilderSans,
        TextSize = size,
        TextColor3 = color or C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
        RichText = rich == true,
        Text = "",
    })
    lbl.Parent = statusCard
    return lbl
end

local stateLabel = statusLine(1, 24, 18, C.text, true)
stateLabel.Font = Enum.Font.BuilderSansExtraBold
local metaLabel = statusLine(2, 16, 11, C.text, true)
local targetLabel = statusLine(3, 16, 11, C.text, true)
local rewardLabel = statusLine(4, 16, 11, C.text, true)
local driveLabel = statusLine(5, 16, 11, C.text, true)

-- ---------- log card ----------
local logCard = make("Frame", {
    Position = UDim2.new(0, 0, 0, LOG_Y),
    Size = UDim2.new(1, 0, 0, LOG_H),
    BackgroundColor3 = C.card,
    BorderSizePixel = 0,
})
logCard.Parent = leftCol
corner(logCard, 12)
stroke(logCard, C.line, 1)
local logHeader = make("Frame", {
    Size = UDim2.new(1, 0, 0, 26),
    BackgroundTransparency = 1,
})
logHeader.Parent = logCard
local function tabButton(text, x, width)
    local b = make("TextButton", {
        Position = UDim2.fromOffset(x, 4),
        Size = UDim2.fromOffset(width, 18),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = text,
        Font = Enum.Font.BuilderSansBold,
        TextSize = 10,
        TextColor3 = C.muted,
    })
    b.Parent = logHeader
    corner(b, 6)
    return b
end

state.logTab = tabButton("Log", 10, 46)
state.stockTab = tabButton("Stock", 60, 54)

local logEntries = {}
local logBuffer = {}
local logCounter = 0

local function headerButton(text, xOffset)
    local b = make("TextButton", {
        Size = UDim2.fromOffset(42, 18),
        Position = UDim2.new(1, xOffset, 0.5, -9),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = text,
        Font = Enum.Font.BuilderSans,
        TextSize = 10,
        TextColor3 = C.muted,
    })
    b.Parent = logHeader
    corner(b, 6)
    b.MouseEnter:Connect(function()
        b.BackgroundColor3 = C.line
    end)
    b.MouseLeave:Connect(function()
        b.BackgroundColor3 = C.card2
    end)
    return b
end

local tradeBtn = headerButton("trade", -184)
local onlineBtn = headerButton("online", -138)
local copyBtn = headerButton("copy", -92)
local clearBtn = headerButton("clear", -46)
state.refreshBtn = headerButton("refresh", -46)
state.refreshBtn.Visible = false

local logScroll = make("ScrollingFrame", {
    Position = UDim2.fromOffset(8, 26),
    Size = UDim2.new(1, -16, 1, -32),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = C.line,
})
logScroll.Parent = logCard
local logLayout = make("UIListLayout", {
    Padding = UDim.new(0, 2),
    SortOrder = Enum.SortOrder.LayoutOrder,
})
logLayout.Parent = logScroll

-- ---------- stock tab ----------
state.buildStockView = function(parent)
    local view = make("Frame", {
        Position = UDim2.fromOffset(8, 26),
        Size = UDim2.new(1, -16, 1, -32),
        BackgroundTransparency = 1,
        Visible = false,
    })
    view.Parent = parent
    state.stockView = view
    state.stockRows = state.stockRows or {}

    local summary = make("TextLabel", {
        Position = UDim2.fromOffset(6, 0),
        Size = UDim2.new(1, -12, 0, 16),
        BackgroundTransparency = 1,
        Text = "Waiting for exchange data...",
        Font = Enum.Font.BuilderSans,
        TextSize = 9,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    summary.Parent = view

    local listHeader = make("TextLabel", {
        Position = UDim2.fromOffset(10, 18),
        Size = UDim2.new(1, -20, 0, 12),
        BackgroundTransparency = 1,
        Text = string.format("%-9s %6s %7s %6s %6s %7s",
            "SYMBOL", "PRICE", "CHG%", "HELD", "AVG", "NET%"),
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    listHeader.Parent = view

    local scroll = make("ScrollingFrame", {
        Position = UDim2.fromOffset(4, 32),
        Size = UDim2.new(1, -8, 0, 92),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.line,
    })
    scroll.Parent = view
    local listLayout = make("UIListLayout", {
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder,
    })
    listLayout.Parent = scroll

    local detail = make("TextLabel", {
        Position = UDim2.fromOffset(6, 128),
        Size = UDim2.new(1, -12, 0, 14),
        BackgroundTransparency = 1,
        Text = "Select a stock",
        Font = Enum.Font.BuilderSansMedium,
        TextSize = 10,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    detail.Parent = view


    local qty = make("TextBox", {
        Position = UDim2.fromOffset(6, 148),
        Size = UDim2.fromOffset(62, 24),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "qty",
        PlaceholderColor3 = C.muted,
        Font = Enum.Font.BuilderSans,
        TextSize = 10,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
    })
    qty.Parent = view
    corner(qty, 6)
    local qtyPad = make("UIPadding", {
        PaddingLeft = UDim.new(0, 6),
        PaddingRight = UDim.new(0, 6),
        PaddingTop = UDim.new(0, 2),
        PaddingBottom = UDim.new(0, 2),
    })
    qtyPad.Parent = qty

    local function actionButton(text, x, width, bg, fg, cb)
        local b = make("TextButton", {
            Position = UDim2.fromOffset(x, 148),
            Size = UDim2.fromOffset(width, 24),
            BackgroundColor3 = bg,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = text,
            Font = Enum.Font.BuilderSansBold,
            TextSize = 9,
            TextColor3 = fg,
        })
        b.Parent = view
        corner(b, 6)
        b.Activated:Connect(cb)
        return b
    end

    local status = make("TextLabel", {
        Position = UDim2.fromOffset(6, 176),
        Size = UDim2.new(1, -12, 0, 14),
        BackgroundTransparency = 1,
        Text = "Ready",
        Font = Enum.Font.BuilderSans,
        TextSize = 9,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    status.Parent = view

    local limitLabel = make("TextLabel", {
        Position = UDim2.fromOffset(270, 148),
        Size = UDim2.new(1, -276, 0, 24),
        BackgroundTransparency = 1,
        Text = "limit OFF",
        Font = Enum.Font.BuilderSans,
        TextSize = 9,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Right,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    limitLabel.Parent = view

    state.stockSummary = summary
    state.stockDetail = detail
    state.stockQty = qty
    state.stockStatus = status
    state.stockLimitLabel = limitLabel

    local function getState()
        return (state.exchangeSnapshot and state.exchangeSnapshot.State) or {}
    end

    local function stockFor(symbol)
        local stocks = getState().Stocks or {}
        for _, stock in pairs(stocks) do
            if type(stock) == "table"
                and tostring(stock.Symbol or "") == tostring(symbol or "") then
                return stock
            end
        end
        return nil
    end

    local function maxQty(stock)
        if type(stock) ~= "table" then
            return 0
        end
        local held = math.floor(tonumber(stock.Quantity) or 0)
        if held > 0 then
            return held
        end
        local st = getState()
        local balance = tonumber(st.Balance) or 0
        local spread = tonumber(st.Spread) or 0.015
        local price = tonumber(stock.Price) or 0
        if price <= 0 then
            return 0
        end
        return math.floor(balance / (price * (1 + spread)))
    end

    local function selectStock(symbol, keepQty)
        state.stockSelectedSymbol = symbol
        local stock = stockFor(symbol)
        if not keepQty and stock then
            qty.Text = tostring(maxQty(stock))
        end
        for sym, row in pairs(state.stockRows) do
            row.BackgroundColor3 = sym == symbol and C.accentDim or C.card2
        end
        if not stock then
            detail.Text = "Select a stock"
            return
        end
        local st = getState()
        local spread = tonumber(st.Spread) or 0.015
        local price = tonumber(stock.Price) or 0
        local held = math.floor(tonumber(stock.Quantity) or 0)
        local avg = tonumber(stock.AverageCost) or 0
        local netSell = price * (1 - spread)
        if held > 0 and avg > 0 then
            detail.Text = string.format(
                "%s  price %.1f  net sell %.1f  held %d @ %.1f  net %+.2f%%",
                symbol, price, netSell, held, avg, (netSell / avg - 1) * 100)
        else
            detail.Text = string.format("%s  price %.1f  net sell %.1f  flat",
                symbol, price, netSell)
        end
        if CFG.exchangeLimitArmed
            and tostring(CFG.exchangeLimitSymbol) == tostring(symbol) then
            detail.Text = detail.Text .. string.format("   [limit <= %.1f]",
                tonumber(CFG.exchangeLimitPrice) or 0)
        end
    end
    state.selectStock = selectStock

    state.refreshStockLimitLabel = function()
        if CFG.exchangeLimitArmed then
            limitLabel.Text = string.format("limit %s <= %.1f",
                tostring(CFG.exchangeLimitSymbol or "?"),
                tonumber(CFG.exchangeLimitPrice) or 0)
            limitLabel.TextColor3 = C.gold
        else
            limitLabel.Text = "limit OFF"
            limitLabel.TextColor3 = C.muted
        end
    end
    state.refreshStockLimitLabel()

    state.stockTrade = function(side, symbol, quantity)
        if state.stockTradeBusy then
            status.Text = "Trade in progress"
            return
        end
        local stock = stockFor(symbol)
        if not stock then
            status.Text = "No stock selected"
            return
        end
        local st = getState()
        local spread = tonumber(st.Spread) or 0.015
        local balance = tonumber(st.Balance) or 0
        local price = tonumber(stock.Price) or 0
        local held = math.floor(tonumber(stock.Quantity) or 0)
        quantity = math.floor(tonumber(quantity) or 0)
        if side == "buy" then
            local maxBuy = price > 0
                and math.floor(balance / (price * (1 + spread))) or 0
            if quantity <= 0 then
                quantity = maxBuy
            end
            quantity = math.min(quantity, maxBuy)
            if quantity <= 0 then
                status.Text = "Not enough credits"
                return
            end
        else
            if quantity <= 0 then
                quantity = held
            end
            quantity = math.min(quantity, held)
            if quantity <= 0 then
                status.Text = "No shares to sell"
                return
            end
        end
        if CFG.dryRun then
            status.Text = string.format("[dry] %s %s x%d", side, symbol, quantity)
            log("action", status.Text)
            return
        end
        if not R.CityExchange then
            status.Text = "Exchange remote missing"
            return
        end
        state.stockTradeBusy = true
        status.Text = string.format("%s %s x%d ...", side, symbol, quantity)
        task.spawn(function()
            local qok, qres = pcall(function()
                return R.CityExchange:InvokeServer("Quote", {
                    Side = side,
                    Symbol = symbol,
                    Quantity = quantity,
                })
            end)
            if not qok or type(qres) ~= "table" or not qres.Ok
                or type(qres.Quote) ~= "table" then
                state.stockTradeBusy = false
                status.Text = "Quote: " .. summarizeResult(qres)
                log("warn", "Manual exchange quote: " .. summarizeResult(qres))
                return
            end
            local tok, tres = pcall(function()
                return R.CityExchange:InvokeServer("Trade", {
                    QuoteId = qres.Quote.Id,
                })
            end)
            state.stockTradeBusy = false
            if tok and type(tres) == "table" and tres.Ok then
                local ns = tres.State or {}
                status.Text = string.format("%s OK  balance=%s", side,
                    tostring(ns.Balance))
                log("reward", string.format("Manual exchange %s %s x%d OK",
                    side, symbol, quantity))
                if type(tres.State) == "table"
                    and type(tres.State.Stocks) == "table"
                    and state.renderStockView then
                    state.renderStockView({ Ok = true, State = tres.State })
                end
                state.stockDirty = true
                if state.refreshStockView then
                    state.refreshStockView(true)
                end
            else
                status.Text = "Trade: " .. summarizeResult(tres)
                log("warn", "Manual exchange trade: " .. summarizeResult(tres))
            end
        end)
    end

    state.renderStockView = function(snap)
        state.exchangeSnapshot = snap
        local st = snap.State or {}
        local stocks = st.Stocks or {}
        local spread = tonumber(st.Spread) or 0.015
        summary.Text = string.format("Credits %s   Rupiah %s   P/L %s   Spread %.1f%%",
            commas(st.Balance or 0), commas(st.RupiahBalance or 0),
            commas(st.DailyPL or 0), spread * 100)
        local list = {}
        for _, stock in pairs(stocks) do
            if type(stock) == "table" then
                table.insert(list, stock)
            end
        end
        table.sort(list, function(a, b)
            return tostring(a.Symbol or "") < tostring(b.Symbol or "")
        end)
        local seen = {}
        for i, stock in ipairs(list) do
            local sym = tostring(stock.Symbol or stock.Name or "?")
            seen[sym] = true
            local row = state.stockRows[sym]
            if not row then
                row = make("TextButton", {
                    Size = UDim2.new(1, 0, 0, 20),
                    BackgroundColor3 = C.card2,
                    BorderSizePixel = 0,
                    AutoButtonColor = false,
                    Text = "",
                    Font = Enum.Font.Code,
                    TextSize = 10,
                    TextColor3 = C.text,
                    TextXAlignment = Enum.TextXAlignment.Left,
                })
                row.Parent = scroll
                corner(row, 5)
                local rowPad = make("UIPadding", {
                    PaddingLeft = UDim.new(0, 6),
                    PaddingRight = UDim.new(0, 6),
                })
                rowPad.Parent = row
                local rowSym = sym
                row.Activated:Connect(function()
                    selectStock(rowSym)
                end)
                state.stockRows[sym] = row
            end
            local price = tonumber(stock.Price) or 0
            local change = tonumber(stock.Change) or 0
            local held = math.floor(tonumber(stock.Quantity) or 0)
            local avg = tonumber(stock.AverageCost) or 0
            local netPct = 0
            if held > 0 and avg > 0 then
                netPct = (price * (1 - spread) / avg - 1) * 100
            end
            row.LayoutOrder = i
            row.Visible = true
            row.Text = string.format(
                "%-9s %6.1f %6.1f%% %6d %6.1f %6.1f%%",
                sym, price, change, held, avg, netPct)
            row.TextColor3 = change < 0 and C.danger
                or (change > 0 and C.accent or C.text)
            row.BackgroundColor3 = sym == state.stockSelectedSymbol
                and C.accentDim or C.card2
        end
        for sym, row in pairs(state.stockRows) do
            if not seen[sym] then
                row.Visible = false
            end
        end
        if not state.stockSelectedSymbol or not seen[state.stockSelectedSymbol] then
            local pick
            for _, stock in ipairs(list) do
                if (tonumber(stock.Quantity) or 0) > 0 then
                    pick = tostring(stock.Symbol)
                    break
                end
            end
            if not pick and list[1] then
                pick = tostring(list[1].Symbol)
            end
            if pick then
                selectStock(pick)
            end
        else
            selectStock(state.stockSelectedSymbol, true)
        end
        if state.refreshStockLimitLabel then
            state.refreshStockLimitLabel()
        end
    end

    actionButton("MAX", 72, 38, C.card2, C.muted, function()
        local stock = stockFor(state.stockSelectedSymbol)
        if stock then
            qty.Text = tostring(maxQty(stock))
        end
    end)
    actionButton("BUY", 114, 44, C.accentDim, C.text, function()
        state.stockTrade("buy", state.stockSelectedSymbol, qty.Text)
    end)
    actionButton("SELL", 162, 44, C.card2, C.danger, function()
        state.stockTrade("sell", state.stockSelectedSymbol, qty.Text)
    end)
    actionButton("LIMIT", 210, 54, C.card2, C.gold, function()
        if state.openLimitPopup then
            state.openLimitPopup(state.stockSelectedSymbol)
        end
    end)
end
state.buildStockView(logCard)

state.refreshStockView = function(force)
    local now = os.clock()
    if state.stockRefreshBusy then
        local age = now - (state.stockRefreshStartedAt or 0)
        if (force and age > 2) or age > 10 then
            if state.stockRefreshThread then
                pcall(task.cancel, state.stockRefreshThread)
                state.stockRefreshThread = nil
            end
            state.stockRefreshBusy = false
            if state.stockStatus then
                state.stockStatus.Text = "Snapshot timeout - retrying"
            end
            if not state.stockTimeoutLogged then
                state.stockTimeoutLogged = true
                log("warn", "Stock Snapshot timed out - cancelled and retrying")
            end
        else
            return
        end
    end
    if not force and state.leftTab ~= "stock" then
        return
    end
    if not force and not state.stockDirty and now < (state.stockNextRefreshAt or 0) then
        return
    end
    if not state.initialLoaded then
        if state.stockStatus then
            state.stockStatus.Text = "Waiting for initial state..."
        end
        state.stockNextRefreshAt = now + 1
        return
    end
    state.stockDirty = false
    state.stockNextRefreshAt = now + 5
    state.stockRefreshBusy = true
    state.stockRefreshStartedAt = now
    local token = (state.stockRefreshToken or 0) + 1
    state.stockRefreshToken = token
    local thread = coroutine.create(function()
        if not R.CityExchange then
            if state.stockRefreshToken ~= token then
                return
            end
            state.stockRefreshBusy = false
            state.stockRefreshThread = nil
            if state.stockStatus then
                state.stockStatus.Text = "Exchange remote missing"
            end
            return
        end
        local ok, snap = pcall(function()
            return R.CityExchange:InvokeServer("Snapshot", nil)
        end)
        if state.stockRefreshToken ~= token then
            return
        end
        state.stockRefreshBusy = false
        state.stockRefreshThread = nil
        if not ok or type(snap) ~= "table" or not snap.Ok then
            local reason = type(snap) == "table" and snap.Reason or snap
            state.stockWaiting = reason == "Wait"
            if type(snap) == "table" and type(snap.State) == "table"
                and type(snap.State.Stocks) == "table"
                and state.renderStockView then
                state.renderStockView(snap)
            end
            local wait = state.stockWaiting and state.nextExchangeWait
                and state.nextExchangeWait(snap) or nil
            state.stockNextRefreshAt = os.clock() + (wait or 2)
            if state.stockWaiting and not state.stockWaitLogged then
                state.stockWaitLogged = true
                log("info", "Exchange snapshot wait"
                    .. (wait and string.format(" %.1fs", wait) or "")
                    .. " - " .. summarizeResult(snap))
            end
            if state.stockStatus then
                if state.stockWaiting then
                    if state.exchangeSnapshot then
                        state.stockStatus.Text = wait
                            and string.format("Live - next update in %.1fs", wait)
                            or "Live - waiting for next update"
                    else
                        state.stockStatus.Text = wait
                            and string.format("Waiting %.1fs for first update...", wait)
                            or "Waiting for first update..."
                    end
                else
                    state.stockStatus.Text = "Snapshot: " .. summarizeResult(snap)
                end
            end
            return
        end
        state.stockNextRefreshAt = os.clock()
            + ((state.nextExchangeWait and state.nextExchangeWait(snap)) or 4)
        state.stockWaitLogged = false
        state.stockTimeoutLogged = false
        if state.stockWaiting and state.stockStatus and not state.stockTradeBusy then
            state.stockStatus.Text = "Ready"
        end
        state.stockWaiting = false
        if state.renderStockView then
            state.renderStockView(snap)
        end
    end)
    state.stockRefreshThread = thread
    task.spawn(thread)
end

-- Direct, user-initiated refresh. This mirrors the proven "trade" button
-- path instead of the background watchdog thread.
state.syncStockView = function()
    if not R.CityExchange then
        if state.stockStatus then
            state.stockStatus.Text = "Exchange remote missing"
        end
        return
    end
    if not state.initialLoaded then
        if state.stockStatus then
            state.stockStatus.Text = "Waiting for initial state..."
        end
        return
    end
    if state.stockRefreshThread then
        pcall(task.cancel, state.stockRefreshThread)
        state.stockRefreshThread = nil
    end
    state.stockRefreshBusy = true
    state.stockRefreshStartedAt = os.clock()
    if state.stockStatus then
        state.stockStatus.Text = "Refreshing..."
    end
    local ok, snap = pcall(function()
        return R.CityExchange:InvokeServer("Snapshot", nil)
    end)
    state.stockRefreshBusy = false
    if ok and type(snap) == "table" and snap.Ok then
        state.stockWaiting = false
        state.stockWaitLogged = false
        state.stockTimeoutLogged = false
        state.stockNextRefreshAt = os.clock()
            + ((state.nextExchangeWait and state.nextExchangeWait(snap)) or 4)
        if state.stockStatus and not state.stockTradeBusy then
            state.stockStatus.Text = "Ready"
        end
        if state.renderStockView then
            state.renderStockView(snap)
        end
        return
    end
    local reason = type(snap) == "table" and snap.Reason or snap
    if type(snap) == "table" and type(snap.State) == "table"
        and type(snap.State.Stocks) == "table"
        and state.renderStockView then
        state.renderStockView(snap)
    end
    if reason == "Wait" then
        state.stockWaiting = true
        local wait = state.nextExchangeWait and state.nextExchangeWait(snap)
        state.stockNextRefreshAt = os.clock() + (wait or 2)
        if state.stockStatus then
            state.stockStatus.Text = wait
                and string.format("Live - next update in %.1fs", wait)
                or "Live - waiting for next update"
        end
    else
        state.stockWaiting = false
        if state.stockStatus then
            state.stockStatus.Text = "Snapshot: " .. summarizeResult(snap)
        end
    end
end

state.openLimitPopup = function(symbol)
    local popup = state.limitPopup
    if not popup then
        local frame = make("Frame", {
            Name = "LimitBuyPopup",
            Size = UDim2.fromOffset(300, 210),
            Position = UDim2.fromScale(0.5, 0.5),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = C.card,
            BorderSizePixel = 0,
            ZIndex = 50,
        })
        frame.Parent = win
        corner(frame, 12)
        stroke(frame, C.line, 1)

        local title = make("TextLabel", {
            Position = UDim2.fromOffset(14, 10),
            Size = UDim2.new(1, -60, 0, 20),
            BackgroundTransparency = 1,
            Text = "Limit buy",
            Font = Enum.Font.BuilderSansBold,
            TextSize = 13,
            TextColor3 = C.text,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 51,
        })
        title.Parent = frame

        local close = make("TextButton", {
            Position = UDim2.new(1, -32, 0, 8),
            Size = UDim2.fromOffset(24, 24),
            BackgroundColor3 = C.card2,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "x",
            Font = Enum.Font.BuilderSansBold,
            TextSize = 11,
            TextColor3 = C.muted,
            ZIndex = 51,
        })
        close.Parent = frame
        corner(close, 7)
        close.Activated:Connect(function()
            frame.Visible = false
        end)

        local function label(text, y)
            local lbl = make("TextLabel", {
                Position = UDim2.fromOffset(14, y),
                Size = UDim2.fromOffset(86, 26),
                BackgroundTransparency = 1,
                Text = text,
                Font = Enum.Font.BuilderSans,
                TextSize = 10,
                TextColor3 = C.muted,
                TextXAlignment = Enum.TextXAlignment.Left,
                ZIndex = 51,
            })
            lbl.Parent = frame
            return lbl
        end

        local function textBox(y, placeholder, value)
            local box = make("TextBox", {
                Position = UDim2.fromOffset(104, y),
                Size = UDim2.new(1, -118, 0, 26),
                BackgroundColor3 = C.card2,
                BorderSizePixel = 0,
                Text = value or "",
                PlaceholderText = placeholder or "",
                PlaceholderColor3 = C.muted,
                Font = Enum.Font.BuilderSans,
                TextSize = 10,
                TextColor3 = C.text,
                TextXAlignment = Enum.TextXAlignment.Left,
                ClearTextOnFocus = false,
                ZIndex = 51,
            })
            box.Parent = frame
            corner(box, 8)
            local pad = make("UIPadding", {
                PaddingLeft = UDim.new(0, 8),
                PaddingRight = UDim.new(0, 8),
                PaddingTop = UDim.new(0, 3),
                PaddingBottom = UDim.new(0, 3),
            })
            pad.Parent = box
            return box
        end

        label("Symbol", 42)
        label("Buy at or below", 78)
        local symBox = textBox(42, "e.g. ZYR/RKC", CFG.exchangeLimitSymbol)
        local priceBox = textBox(78, "price",
            (tonumber(CFG.exchangeLimitPrice) or 0) > 0
                and tostring(CFG.exchangeLimitPrice) or "")

        local hint = make("TextLabel", {
            Position = UDim2.fromOffset(14, 108),
            Size = UDim2.new(1, -28, 0, 24),
            BackgroundTransparency = 1,
            Text = "Buys at or below the target whenever flat. Overrides automatic entries. Master must be ON.",
            Font = Enum.Font.BuilderSans,
            TextSize = 9,
            TextColor3 = C.muted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = true,
            ZIndex = 51,
        })
        hint.Parent = frame

        local status = make("TextLabel", {
            Position = UDim2.fromOffset(14, 136),
            Size = UDim2.new(1, -28, 0, 16),
            BackgroundTransparency = 1,
            Text = "",
            Font = Enum.Font.BuilderSansMedium,
            TextSize = 10,
            TextColor3 = C.muted,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex = 51,
        })
        status.Parent = frame

        local arm = make("TextButton", {
            Position = UDim2.fromOffset(14, 164),
            Size = UDim2.fromOffset(140, 28),
            BackgroundColor3 = C.accentDim,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "Arm limit buy",
            Font = Enum.Font.BuilderSansBold,
            TextSize = 10,
            TextColor3 = C.text,
            ZIndex = 51,
        })
        arm.Parent = frame
        corner(arm, 8)

        local cancel = make("TextButton", {
            Position = UDim2.fromOffset(166, 164),
            Size = UDim2.fromOffset(120, 28),
            BackgroundColor3 = C.card2,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = "Cancel limit",
            Font = Enum.Font.BuilderSansBold,
            TextSize = 10,
            TextColor3 = C.muted,
            ZIndex = 51,
        })
        cancel.Parent = frame
        corner(cancel, 8)

        local function refresh()
            if state.refreshStockLimitLabel then
                state.refreshStockLimitLabel()
            end
            if CFG.exchangeLimitArmed then
                status.Text = string.format("ARMED: %s at or below %.1f",
                    tostring(CFG.exchangeLimitSymbol or "?"),
                    tonumber(CFG.exchangeLimitPrice) or 0)
                if not CFG.enabled then
                    status.Text = status.Text .. "  (Master OFF)"
                end
                status.TextColor3 = C.gold
            else
                status.Text = "OFF - no limit buy"
                status.TextColor3 = C.muted
            end
        end

        arm.Activated:Connect(function()
            local sym = tostring(symBox.Text or ""):upper():gsub("%s+", "")
            local raw = tostring(priceBox.Text or ""):gsub(",", "")
            local price = tonumber(raw)
            if sym == "" or not sym:find("/", 1, true) then
                status.Text = "Enter a symbol like ZYR/RKC"
                status.TextColor3 = C.warn
                return
            end
            if not price or price <= 0 then
                status.Text = "Enter a valid target price"
                status.TextColor3 = C.warn
                return
            end
            local stocks = (state.exchangeSnapshot and state.exchangeSnapshot.State
                and state.exchangeSnapshot.State.Stocks) or nil
            if stocks and next(stocks) then
                local found = false
                for _, stock in pairs(stocks) do
                    if type(stock) == "table"
                        and tostring(stock.Symbol or ""):upper() == sym then
                        found = true
                        break
                    end
                end
                if not found then
                    status.Text = "Symbol not found in the market"
                    status.TextColor3 = C.warn
                    return
                end
            end
            CFG.exchangeLimitSymbol = sym
            CFG.exchangeLimitPrice = price
            CFG.exchangeLimitArmed = true
            log("info", string.format("Limit buy armed: %s <= %.1f", sym, price))
            refresh()
        end)

        cancel.Activated:Connect(function()
            CFG.exchangeLimitArmed = false
            log("info", "Limit buy cancelled")
            refresh()
        end)

        state.limitPopup = {
            frame = frame,
            symBox = symBox,
            priceBox = priceBox,
            status = status,
            refresh = refresh,
        }
        state.refreshLimitPopup = refresh
        refresh()
    end

    popup.frame.Visible = true
    if symbol and symbol ~= "" then
        popup.symBox.Text = symbol
        local same = CFG.exchangeLimitArmed
            and tostring(CFG.exchangeLimitSymbol) == tostring(symbol)
        if not same then
            local stocks = (state.exchangeSnapshot and state.exchangeSnapshot.State
                and state.exchangeSnapshot.State.Stocks) or {}
            for _, stock in pairs(stocks) do
                if type(stock) == "table"
                    and tostring(stock.Symbol or "") == tostring(symbol) then
                    local price = tonumber(stock.Price) or 0
                    if price > 0 then
                        popup.priceBox.Text = string.format("%.1f", price)
                    end
                    break
                end
            end
        end
    end
    popup.refresh()
end

state.setLeftTab = function(tab)
    local stock = tab == "stock"
    state.leftTab = stock and "stock" or "log"
    logScroll.Visible = not stock
    state.stockView.Visible = stock
    tradeBtn.Visible = not stock
    onlineBtn.Visible = not stock
    copyBtn.Visible = not stock
    clearBtn.Visible = not stock
    state.refreshBtn.Visible = stock
    local function style(btn, on)
        btn.BackgroundColor3 = on and C.accentDim or C.card2
        btn.TextColor3 = on and C.text or C.muted
    end
    style(state.logTab, not stock)
    style(state.stockTab, stock)
    if stock then
        if state.syncStockView then
            state.syncStockView()
        elseif state.refreshStockView then
            state.refreshStockView(true)
        end
    elseif state.limitPopup then
        state.limitPopup.frame.Visible = false
    end
end

state.logTab.Activated:Connect(function()
    state.setLeftTab("log")
end)
state.stockTab.Activated:Connect(function()
    state.setLeftTab("stock")
end)
state.refreshBtn.Activated:Connect(function()
    if state.syncStockView then
        state.syncStockView()
    elseif state.refreshStockView then
        state.refreshStockView(true)
    end
end)
state.setLeftTab("log")

-- ---------- controls card ----------
local controls = make("Frame", {
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundColor3 = C.card,
    BorderSizePixel = 0,
})
controls.Parent = rightCol
corner(controls, 12)
stroke(controls, C.line, 1)
local controlsPad = make("UIPadding", {
    PaddingLeft = UDim.new(0, 9),
    PaddingRight = UDim.new(0, 9),
    PaddingTop = UDim.new(0, 9),
    PaddingBottom = UDim.new(0, 9),
})
controlsPad.Parent = controls
local controlsLayout = make("UIListLayout", {
    Padding = UDim.new(0, 5),
    SortOrder = Enum.SortOrder.LayoutOrder,
})
controlsLayout.Parent = controls

local gridHolder = make("Frame", {
    LayoutOrder = 1,
    Size = UDim2.new(1, 0, 0, 152),
    BackgroundTransparency = 1,
})
gridHolder.Parent = controls
local grid = make("UIGridLayout", {
    CellSize = UDim2.new(0.5, -3, 0, 20),
    CellPadding = UDim2.new(0, 6, 0, 2),
    SortOrder = Enum.SortOrder.LayoutOrder,
})
grid.Parent = gridHolder

local function makeToggle(layoutOrder, label, initial, onChange)
    local cell = make("TextButton", {
        LayoutOrder = layoutOrder,
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
    })
    cell.Parent = gridHolder
    corner(cell, 8)

    local text = make("TextLabel", {
        Position = UDim2.fromOffset(9, 0),
        Size = UDim2.new(1, -46, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        Font = Enum.Font.BuilderSansMedium,
        TextSize = 11,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    text.Parent = cell

    local track = make("Frame", {
        Size = UDim2.fromOffset(28, 16),
        Position = UDim2.new(1, -35, 0.5, -8),
        BackgroundColor3 = C.line,
        BorderSizePixel = 0,
    })
    track.Parent = cell
    corner(track, 8)

    local knob = make("Frame", {
        Size = UDim2.fromOffset(12, 12),
        Position = UDim2.fromOffset(2, 2),
        BackgroundColor3 = C.muted,
        BorderSizePixel = 0,
    })
    knob.Parent = track
    corner(knob, 6)

    local api = { Value = initial and true or false }
    local function render()
        local on = api.Value == true
        track.BackgroundColor3 = on and C.accentDim or C.line
        knob.BackgroundColor3 = on and C.accent or C.muted
        TweenService:Create(knob, TweenInfo.new(0.15), {
            Position = UDim2.fromOffset(on and 14 or 2, 2),
        }):Play()
    end
    function api:Set(value, silent)
        api.Value = value and true or false
        render()
        if not silent and onChange then
            onChange(api.Value)
        end
    end
    cell.Activated:Connect(function()
        api:Set(not api.Value)
    end)
    render()
    return api
end

local function onMaster(v)
    CFG.enabled = v
    if v then
        log("info", "Autopilot enabled" .. (CFG.dryRun and " (dry run - server actions are only logged)" or " (LIVE)"))
        state.nextMountAt = 0
        state.spawnAttempts = 0
        state.onlineAttempts = 0
        state.nextOnlineAt = 0
        state.onlineGaveUp = false
        state.phoneOpened = false
        if CFG.autoOnline and ensureOnline then
            ensureOnline(false)
        end
        if pullInitialState then
            pullInitialState()
        end
        if state.jobState == "OfferPending" and state.order and scheduleAccept then
            scheduleAccept(state.order)
        end
    else
        log("warn", "Autopilot paused")
        local rig = getRig()
        if rig then
            stopMotion(rig)
        end
        if clearAlign then
            clearAlign()
        end
    end
    updateStatus()
end

local function onDry(v)
    CFG.dryRun = v
    if v then
        log("info", "Dry run ON - remotes are logged, not fired")
    else
        log("warn", "Dry run OFF - remote actions will fire")
        if CFG.enabled and CFG.autoOnline and ensureOnline then
            ensureOnline(false)
        end
        if CFG.enabled and state.jobState == "OfferPending" and state.order and scheduleAccept then
            state.lastAcceptOrderId = nil
            scheduleAccept(state.order)
        end
    end
    updateStatus()
end

local function onAutoOnline(v)
    CFG.autoOnline = v
    log("info", "Auto SetOnline " .. (v and "enabled" or "disabled"))
    if v and CFG.enabled and ensureOnline then
        ensureOnline(false)
    end
end

local function onAccept(v)
    CFG.autoAccept = v
    if v and CFG.enabled and state.jobState == "OfferPending" and state.order and scheduleAccept then
        scheduleAccept(state.order)
    end
end

local function onGoldenOnly(v)
    CFG.goldenOnly = v
    log("info", "Golden orders only " .. (v and "enabled" or "disabled"))
    if CFG.enabled and state.jobState == "OfferPending" and state.order and scheduleAccept then
        state.lastAcceptOrderId = nil
        scheduleAccept(state.order)
    end
end

local function onMount(v)
    CFG.autoMount = v
end

local function onDialogue(v)
    CFG.autoDialogue = v
end

local function onDrive(v)
    CFG.autoDrive = v
    if not v then
        releaseKeys()
        local rig = getRig()
        if rig then
            stopMotion(rig)
        end
    end
end
local function onShop(v)
    CFG.autoShop = v
    if not v and state.shopPhase then
        state.shopPhase = nil
        state.shopFinishAt = nil
        state.nextMountAt = 0
        log("info", "Auto Shop disabled mid-sequence")
    end
end

local function onDebug(v)
    CFG.debug = v
end

makeToggle(1, "Master", CFG.enabled, onMaster)
makeToggle(2, "Dry Run", CFG.dryRun, onDry)
makeToggle(3, "Auto Online", CFG.autoOnline, onAutoOnline)
makeToggle(4, "Auto Accept", CFG.autoAccept, onAccept)
makeToggle(5, "Auto Mount", CFG.autoMount, onMount)
makeToggle(6, "Auto Dialogue", CFG.autoDialogue, onDialogue)
makeToggle(7, "Auto Drive", CFG.autoDrive, onDrive)
makeToggle(8, "Auto Shop", CFG.autoShop, onShop)
makeToggle(9, "Debug Drive", CFG.debug, onDebug)
makeToggle(10, "Golden Only", CFG.goldenOnly, onGoldenOnly)
state.exchangeToggle = makeToggle(11, "Exchange Auto", CFG.exchangeAuto, function(v)
    CFG.exchangeAuto = v and true or false
    if not CFG.exchangeAuto then
        state.exchangeBusy = false
    end
    log("info", "Exchange auto trading " .. (CFG.exchangeAuto and "enabled" or "disabled"))
end)
state.depositToggle = makeToggle(12, "Auto Deposit", CFG.exchangeAutoDeposit, function(v)
    CFG.exchangeAutoDeposit = v and true or false
    log("info", "Exchange golden auto-deposit " .. (CFG.exchangeAutoDeposit and "enabled" or "disabled"))
end)
makeToggle(13, "Anti AFK", CFG.antiAfk, setAntiAfk)

-- driver mode cycler
local MODES = { "Auto", "Keyboard", "Velocity", "Seat", "CFrame", "Teleport", "Fly", "Humanoid", "None" }
local modeRow = make("TextButton", {
    LayoutOrder = 2,
    Size = UDim2.new(1, 0, 0, 24),
    BackgroundColor3 = C.card2,
    BorderSizePixel = 0,
    AutoButtonColor = false,
    Text = "",
})
modeRow.Parent = controls
corner(modeRow, 8)
local modeName = make("TextLabel", {
    Position = UDim2.fromOffset(10, 0),
    Size = UDim2.new(1, -120, 1, 0),
    BackgroundTransparency = 1,
    Text = "Driver mode",
    Font = Enum.Font.BuilderSans,
    TextSize = 11,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
})
modeName.Parent = modeRow
local modeValue = make("TextLabel", {
    Position = UDim2.new(1, -110, 0, 0),
    Size = UDim2.fromOffset(100, 24),
    BackgroundTransparency = 1,
    Text = CFG.driverMode .. "  >",
    Font = Enum.Font.BuilderSansBold,
    TextSize = 11,
    TextColor3 = C.accent,
    TextXAlignment = Enum.TextXAlignment.Right,
})
modeValue.Parent = modeRow

modeRow.Activated:Connect(function()
    local current = 1
    for i = 1, #MODES do
        if MODES[i] == CFG.driverMode then
            current = i
            break
        end
    end
    local newMode = MODES[(current % #MODES) + 1]
    CFG.driverMode = newMode
    state.autoPick = nil
    state.autoCandidate = nil
    state.autoCheckAt = 0
    releaseKeys()
    if exitFly then
        exitFly()
    end
    if newMode ~= "Velocity" and clearAlign then
        clearAlign()
    end
    modeValue.Text = newMode .. "  >"
    log("info", "Driver mode -> " .. newMode)
    updateStatus()
end)

local function makeStepper(layoutOrder, label, key, step, min, max, fmt)
    local row = make("Frame", {
        LayoutOrder = layoutOrder,
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
    })
    row.Parent = controls
    corner(row, 8)

    local name = make("TextLabel", {
        Position = UDim2.fromOffset(10, 0),
        Size = UDim2.new(1, -140, 1, 0),
        BackgroundTransparency = 1,
        Text = label,
        Font = Enum.Font.BuilderSans,
        TextSize = 11,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    name.Parent = row

    local value = make("TextLabel", {
        Position = UDim2.new(1, -108, 0, 0),
        Size = UDim2.fromOffset(50, 26),
        BackgroundTransparency = 1,
        Text = string.format(fmt, CFG[key]),
        Font = Enum.Font.BuilderSansBold,
        TextSize = 11,
        TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Right,
    })
    value.Parent = row

    local function makeStepBtn(text, x)
        local b = make("TextButton", {
            Size = UDim2.fromOffset(20, 20),
            Position = UDim2.new(1, x, 0.5, -10),
            BackgroundColor3 = C.bg,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Text = text,
            Font = Enum.Font.BuilderSansBold,
            TextSize = 13,
            TextColor3 = C.muted,
        })
        b.Parent = row
        corner(b, 6)
        b.MouseEnter:Connect(function()
            b.BackgroundColor3 = C.line
        end)
        b.MouseLeave:Connect(function()
            b.BackgroundColor3 = C.bg
        end)
        return b
    end

    local minus = makeStepBtn("-", -54)
    local plus = makeStepBtn("+", -30)
    local function refresh()
        value.Text = string.format(fmt, CFG[key])
    end
    local function nudge(delta)
        local before = CFG[key]
        CFG[key] = math.clamp(CFG[key] + delta, min, max)
        refresh()
        if CFG[key] ~= before then
            if key == "speed" then
                log("info", string.format("Cruise speed -> %d", CFG.speed))
            elseif key == "teleportSpeed" then
                log("info", string.format("Teleport speed -> %d studs/s",
                    CFG.teleportSpeed))
            end
        end
    end
    minus.Activated:Connect(function()
        nudge(-step)
    end)
    plus.Activated:Connect(function()
        nudge(step)
    end)
    return row
end

makeStepper(3, "Cruise speed", "speed", 5, 20, 100, "%d")
makeStepper(4, "Teleport speed", "teleportSpeed", 10, 50, 400, "%d")
makeStepper(5, "Reply delay", "dialogueDelay", 0.1, 0.3, 3.0, "%.1fs")
makeStepper(6, "Accept delay", "acceptDelay", 0.1, 0.2, 3.0, "%.1fs")

-- diagnostics box
local diagBox = make("Frame", {
    LayoutOrder = 7,
    Size = UDim2.new(1, 0, 0, 52),
    BackgroundColor3 = C.card2,
    BorderSizePixel = 0,
})
diagBox.Parent = controls
corner(diagBox, 8)
local diagPad = make("UIPadding", {
    PaddingLeft = UDim.new(0, 8),
    PaddingRight = UDim.new(0, 8),
    PaddingTop = UDim.new(0, 6),
    PaddingBottom = UDim.new(0, 6),
})
diagPad.Parent = diagBox
local diagLabel = make("TextLabel", {
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    Font = Enum.Font.BuilderSans,
    TextSize = 10,
    TextColor3 = C.text,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    TextWrapped = true,
    RichText = true,
    Text = "",
})
diagLabel.Parent = diagBox

-- ---------- log implementation ----------
local LOG_COLORS = {
    info = C.muted,
    action = C.accent,
    warn = C.warn,
    error = C.danger,
    reward = C.gold,
}
local LOG_TAGS = {
    info = "*",
    action = ">",
    warn = "!",
    error = "x",
    reward = "=",
}

function log(level, message)
    if state.dead then
        return
    end
    level = LOG_COLORS[level] and level or "info"
    local color = LOG_COLORS[level]
    local stamp = os.date("%H:%M:%S")
    local text = string.format(
        "<font color='#%s'>%s</font>  <font color='#%s'>%s</font>  %s",
        hex(C.muted), stamp, hex(color), LOG_TAGS[level], esc(message)
    )
    logCounter = logCounter + 1
    local entry = make("TextLabel", {
        LayoutOrder = logCounter,
        Size = UDim2.new(1, -6, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Font = Enum.Font.BuilderSans,
        TextSize = 11,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        RichText = true,
        Text = text,
    })
    entry.Parent = logScroll
    table.insert(logEntries, entry)

    table.insert(logBuffer, string.format("%s [%s] %s", stamp, level:upper(), tostring(message)))
    if #logBuffer > 400 then
        table.remove(logBuffer, 1)
    end

    if #logEntries > CFG.maxLogEntries then
        local old = table.remove(logEntries, 1)
        if old then
            old:Destroy()
        end
    end
    task.defer(function()
        if logScroll and logScroll.Parent then
            logScroll.CanvasPosition = Vector2.new(0, logLayout.AbsoluteContentSize.Y)
        end
    end)
end

local function showCopyPopup(text)
    local popup = make("Frame", {
        Size = UDim2.fromOffset(460, 300),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.bg,
        BorderSizePixel = 0,
        ZIndex = 60,
    })
    popup.Parent = screen
    corner(popup, 12)
    stroke(popup, C.line, 1)
    local box = make("TextBox", {
        Position = UDim2.fromOffset(12, 40),
        Size = UDim2.new(1, -24, 1, -52),
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        Text = text,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        MultiLine = true,
        ClearTextOnFocus = false,
        ZIndex = 61,
    })
    box.Parent = popup
    corner(box, 8)
    local tip = make("TextLabel", {
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -60, 0, 20),
        BackgroundTransparency = 1,
        Text = "Ctrl+A, Ctrl+C to copy",
        Font = Enum.Font.BuilderSans,
        TextSize = 11,
        TextColor3 = C.muted,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 61,
    })
    tip.Parent = popup
    local x = make("TextButton", {
        Size = UDim2.fromOffset(24, 20),
        Position = UDim2.new(1, -32, 0, 10),
        BackgroundColor3 = C.card2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "x",
        Font = Enum.Font.BuilderSansBold,
        TextSize = 12,
        TextColor3 = C.muted,
        ZIndex = 62,
    })
    x.Parent = popup
    corner(x, 6)
    x.Activated:Connect(function()
        popup:Destroy()
    end)
    box:CaptureFocus()
end

function copyLogs()
    if #logBuffer == 0 then
        return
    end
    local text = table.concat(logBuffer, "\n")
    local ok = false
    if typeof(setclipboard) == "function" then
        ok = pcall(setclipboard, text)
    elseif typeof(toclipboard) == "function" then
        ok = pcall(toclipboard, text)
    end
    if ok then
        log("info", "Log copied (" .. #logBuffer .. " lines)")
    else
        log("warn", "No clipboard API - copy from the popup")
        showCopyPopup(text)
    end
end

tradeBtn.Activated:Connect(function()
    if exchangeStatus then
        exchangeStatus()
    end
end)

copyBtn.Activated:Connect(function()
    copyLogs()
end)
clearBtn.Activated:Connect(function()
    for i = 1, #logEntries do
        if logEntries[i] and logEntries[i].Parent then
            logEntries[i]:Destroy()
        end
    end
    logEntries = {}
    logBuffer = {}
    logCounter = 0
end)
onlineBtn.Activated:Connect(function()
    if ensureOnline then
        ensureOnline(true)
    end
end)

-- ---------- window behaviour ----------
local function setMinimized(v)
    minimized = v
    body.Visible = not v
    TweenService:Create(win, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
        Size = UDim2.fromOffset(WIN_W, v and MIN_H or WIN_H),
    }):Play()
end
minBtn.Activated:Connect(function()
    setMinimized(not minimized)
end)
closeBtn.Activated:Connect(function()
    if destroy then
        destroy()
    end
end)

local dragging = false
local dragStart = nil
local winStart = nil
dragArea.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        winStart = win.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)
local dragChangedConn = UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        win.Position = UDim2.new(
            winStart.X.Scale,
            winStart.X.Offset + delta.X,
            winStart.Y.Scale,
            winStart.Y.Offset + delta.Y
        )
    end
end)

-- ================================================================
-- Remotes
-- ================================================================
local R = {}
local connections = {}

local function on(signal, fn)
    local conn = signal:Connect(fn)
    table.insert(connections, conn)
    return conn
end

local function resolveRemotes()
    local rojek = ReplicatedStorage:WaitForChild("Rojek", 15)
    if not rojek then
        log("error", "ReplicatedStorage.Rojek not found - is this the Rojek game?")
        return false
    end
    local remotes = rojek:WaitForChild("Remotes", 10)
    if not remotes then
        log("error", "Rojek.Remotes folder missing")
        return false
    end
    local names = {
        "PlayerAction",
        "StateSync",
        "RouteUpdate",
        "Dialogue",
        "RewardFx",
        "Notification",
        "GetInitialState",
        "GachaAction",
        "CityExchange",
    }
    local all = true
    for i = 1, #names do
        local name = names[i]
        local inst = remotes:FindFirstChild(name)
        if not inst then
            inst = remotes:WaitForChild(name, 5)
        end
        R[name] = inst
        if not inst then
            all = false
            log("warn", "Remote missing: " .. name)
        end
    end
    return all
end

-- ================================================================
-- Remote helpers
-- ================================================================
local function invokeAction(name, payload)
    if CFG.dryRun then
        log("action", string.format("[dry] PlayerAction:%s %s", name, esc(payload and payload.OrderId or "{}")))
        if not state.dryHintShown then
            state.dryHintShown = true
            log("warn", "Dry Run: no server actions are sent. Toggle Dry Run OFF for SpawnMotor/AcceptOffer/SetOnline.")
        end
        return true, "dry-run"
    end
    if not R.PlayerAction then
        log("error", "PlayerAction missing")
        return false, "PlayerAction missing"
    end
    local ok, res = pcall(function()
        return R.PlayerAction:InvokeServer(name, payload or {})
    end)
    if ok then
        log("action", string.format("PlayerAction:%s -> %s", name, summarizeResult(res)))
    else
        log("error", string.format("PlayerAction:%s failed: %s", name, tostring(res)))
    end
    return ok, res
end

-- Claim the free stored Daily box. One normal open only; do not touch
    -- Count/cooldown/state tricks.
local function checkFreeBox()
    if not CFG.freeBox or state.boxBusy or state.dead then
        return
    end
    if state.order or state.airdropBusy or state.airdropPending then
        return
    end
    local now = os.clock()
    if now < state.boxNextCheckAt then
        return
    end
    state.boxBusy = true
    state.boxNextCheckAt = now + 120
    task.spawn(function()
        if CFG.dryRun then
            log("action", "[dry] GachaAction:State / Open Daily")
            state.boxBusy = false
            return
        end
        invokeAction("GarageMode", { Open = true })
        task.wait(0.6)
        if R.GachaAction then
            local ok, sres = pcall(function()
                return R.GachaAction:InvokeServer("State")
            end)
            if ok and type(sres) == "table" then
                local free = tonumber(sres.freeStored) or 0
                local wait = tonumber(sres.nextFreeIn) or 120
                log("info", string.format("Free box stored=%d next=%s",
                    free, tostring(sres.nextFreeIn or "?")))
                if free > 0 and not sres.restricted then
                    local ook, ores = pcall(function()
                        return R.GachaAction:InvokeServer("Open", { BoxId = "Daily", Count = 1 })
                    end)
                    if ook then
                        log("reward", "Daily box opened: " .. summarizeResult(ores))
                    else
                        log("warn", "Daily box open failed: " .. tostring(ores))
                    end
                end
                state.boxNextCheckAt = os.clock() + math.clamp(wait, 60, 600)
            else
                log("warn", "GachaAction State failed: " .. tostring(sres))
            end
        else
            log("warn", "GachaAction remote missing")
        end
        invokeAction("GarageMode", { Open = false, Drive = false })
        state.boxBusy = false
    end)
end

-- Simple rate-limited exchange trader: dip-buy, take-profit, stop-loss.
-- This is mechanical, not a guaranteed edge; default OFF.
-- Candle helpers for the smart entry filter.
local function candleCloses(group)
    local out = {}
    if type(group) ~= "table" then
        return out
    end
    for _, c in ipairs(group) do
        if type(c) == "table" then
            local close = tonumber(c[4]) or tonumber(c[#c])
            if close then
                out[#out + 1] = close
            end
        end
    end
    return out
end

local function smaOfLast(closes, n)
    local count = math.min(n or 5, #closes)
    if count <= 0 then
        return nil
    end
    local sum = 0
    for i = #closes - count + 1, #closes do
        sum = sum + closes[i]
    end
    return sum / count
end

state.nextExchangeWait = function(snap)
    local nextUpdate = type(snap) == "table" and tonumber(snap.NextUpdate) or nil
    if not nextUpdate and type(snap) == "table"
        and type(snap.State) == "table" then
        nextUpdate = tonumber(snap.State.NextUpdate)
    end
    if not nextUpdate then
        return nil
    end
    if nextUpdate < 1000000000 then
        return math.clamp(nextUpdate + 0.35, 0.5, 5)
    end
    local now = os.time()
    local ok, t = pcall(function()
        return workspace:GetServerTimeNow()
    end)
    if ok and tonumber(t) then
        now = tonumber(t)
    end
    return math.clamp(nextUpdate - now + 0.35, 0.5, 5)
end

local function exchangeTick()
    if not (CFG.exchangeAuto or CFG.exchangeAutoDeposit or CFG.exchangeLimitArmed)
        or state.dead then
        return
    end
    if state.exchangeBusy then
        if os.clock() - (state.exchangeStartedAt or 0) > 10 then
            state.exchangeBusy = false
        else
            return
        end
    end
    local now = os.clock()
    if now < state.exchangeNextAt then
        return
    end
    state.exchangeBusy = true
    state.exchangeStartedAt = now
    state.exchangeNextAt = now + 6
    task.spawn(function()
        if not R.CityExchange then
            log("warn", "Exchange remote missing")
            state.exchangeBusy = false
            return
        end
        local ok, snap = pcall(function()
            return R.CityExchange:InvokeServer("Snapshot", nil)
        end)
        if not ok or type(snap) ~= "table" or not snap.Ok then
            local reason = type(snap) == "table" and snap.Reason or snap
            if reason ~= "Wait" then
                log("info", "Exchange snapshot: " .. tostring(reason))
                state.exchangeNextAt = os.clock() + 2
            else
                state.exchangeNextAt = os.clock()
                    + ((state.nextExchangeWait and state.nextExchangeWait(snap)) or 2)
            end
            state.exchangeBusy = false
            return
        end
        local st = snap.State or {}
        local stocks = st.Stocks or {}
        local spread = tonumber(st.Spread) or 0.015
        state.exchangeSnapshot = snap
        if state.leftTab == "stock" and state.renderStockView then
            state.renderStockView(snap)
        end
        local action

        -- Golden reward deposit, before any stock trade.
        if state.depositPending then
            local rupiah = tonumber(st.RupiahBalance) or 0
            local rate = tonumber(st.RupiahPerCredit) or 10
            local want = tonumber(CFG.exchangeDepositRupiah) or 50000
            local spend = want > 0 and math.min(rupiah, want) or rupiah
            local credits = math.floor(spend / rate)
            if credits <= 0 then
                state.depositAttempts = (state.depositAttempts or 0) + 1
                log("info", string.format(
                    "Exchange deposit waiting - Rupiah=%s (attempt %d/5)",
                    tostring(rupiah), state.depositAttempts))
                if state.depositAttempts >= 5 then
                    state.depositPending = false
                    log("warn", "Exchange deposit dropped - no Rupiah after 5 tries")
                end
            elseif CFG.dryRun then
                log("action", string.format("[dry] Exchange deposit %d credits (Rp%d)",
                    credits, spend))
                state.depositPending = false
            else
                log("info", string.format("Exchange deposit: %d credits (Rp%d)",
                    credits, spend))
                local qok, qres = pcall(function()
                    return R.CityExchange:InvokeServer("Quote", {
                        Side = "deposit",
                        Quantity = credits,
                    })
                end)
                if not qok or type(qres) ~= "table" or not qres.Ok
                    or type(qres.Quote) ~= "table" then
                    state.depositAttempts = (state.depositAttempts or 0) + 1
                    log("info", "Exchange deposit wait: " .. summarizeResult(qres))
                else
                    local tok, tres = pcall(function()
                        return R.CityExchange:InvokeServer("Trade", {
                            QuoteId = qres.Quote.Id,
                        })
                    end)
                    if tok and type(tres) == "table" and tres.Ok then
                        local ns = tres.State or {}
                        state.depositPending = false
                        state.depositAttempts = 0
                        log("reward", string.format(
                            "Exchange deposit OK  credits=%s  rupiah=%s",
                            tostring(ns.Balance), tostring(ns.RupiahBalance)))
                    else
                        state.depositAttempts = (state.depositAttempts or 0) + 1
                        log("warn", "Exchange deposit: " .. summarizeResult(tres))
                    end
                end
                if state.depositAttempts >= 5 then
                    state.depositPending = false
                    log("warn", "Exchange deposit dropped after 5 tries")
                end
            end
            state.exchangeBusy = false
            return
        end

        -- Exit first: take profit after the sell spread, or stop out.
        -- Sells require Exchange Auto; a limit buy alone does not sell.
        if CFG.exchangeAuto then
            for _, stock in pairs(stocks) do
                if type(stock) == "table" then
                    local qty = tonumber(stock.Quantity) or 0
                    local avg = tonumber(stock.AverageCost) or 0
                    local price = tonumber(stock.Price) or 0
                    if qty > 0 and avg > 0 and price > 0 then
                        local netSell = price * (1 - spread)
                        if netSell >= avg * (1 + CFG.exchangeProfit)
                            or netSell <= avg * (1 - CFG.exchangeStop) then
                            action = {
                                side = "sell",
                                symbol = stock.Symbol,
                                quantity = math.floor(qty),
                            }
                            break
                        end
                    end
                end
            end
        end

        -- Limit buy takes priority over the automatic entry. It stays armed
        -- as a standing order: buy at or below the target whenever flat.
        if not action and CFG.exchangeLimitArmed then
            local wantSym = tostring(CFG.exchangeLimitSymbol or ""):upper()
            local target = tonumber(CFG.exchangeLimitPrice) or 0
            local balance = tonumber(st.Balance) or 0
            if wantSym ~= "" and target > 0 then
                for _, stock in pairs(stocks) do
                    if type(stock) == "table"
                        and tostring(stock.Symbol or ""):upper() == wantSym then
                        local price = tonumber(stock.Price) or 0
                        local held = tonumber(stock.Quantity) or 0
                        if held <= 0 and price > 0 and price <= target then
                            local spend = tonumber(CFG.exchangeSpend) or 0
                            local budget = spend > 0 and math.min(spend, balance) or balance
                            local qty = math.floor(budget / (price * (1 + spread)))
                            if qty > 0 then
                                action = {
                                    side = "buy",
                                    symbol = stock.Symbol,
                                    quantity = qty,
                                    limit = true,
                                }
                                log("info", string.format(
                                    "Limit buy trigger: %s price=%.1f <= %.1f",
                                    tostring(stock.Symbol), price, target))
                            end
                        end
                        break
                    end
                end
            end
        elseif not action and CFG.exchangeAuto then
            -- Otherwise buy: long timeframe trend up + short timeframe dip.
            local best, bestScore
            local balance = tonumber(st.Balance) or 0
            for _, stock in pairs(stocks) do
                if type(stock) == "table" and (tonumber(stock.Quantity) or 0) <= 0 then
                    local price = tonumber(stock.Price) or 0
                    if price > 0 and price <= balance then
                        if CFG.exchangeSmart then
                            local groups = stock.Candles
                            if type(groups) == "table" and #groups >= 2 then
                                local longCloses = candleCloses(groups[#groups])
                                local shortCloses = candleCloses(groups[1])
                                local longLast = longCloses[#longCloses]
                                local shortLast = shortCloses[#shortCloses]
                                local longSMA = smaOfLast(longCloses, 5)
                                local shortSMA = smaOfLast(shortCloses, 5)
                                if longLast and shortLast and longSMA and shortSMA then
                                    local trendUp = longLast > longSMA
                                    local dip = shortLast < shortSMA * 0.995
                                    if trendUp and dip then
                                        local score = (longLast / longSMA - 1)
                                            + (shortSMA / shortLast - 1)
                                        if not bestScore or score > bestScore then
                                            best, bestScore = stock, score
                                        end
                                    end
                                end
                            end
                        else
                            local change = tonumber(stock.Change) or 0
                            if change <= -CFG.exchangeDip then
                                if not bestScore or change < bestScore then
                                    best, bestScore = stock, change
                                end
                            end
                        end
                    end
                end
            end
            if best then
                local price = tonumber(best.Price) or 0
                local balance = tonumber(st.Balance) or 0
                local spend = tonumber(CFG.exchangeSpend) or 0
                local budget = spend > 0 and math.min(spend, balance) or balance
                local qty = math.floor(budget / (price * (1 + spread)))
                if qty > 0 then
                    action = {
                        side = "buy",
                        symbol = best.Symbol,
                        quantity = qty,
                    }
                    if CFG.exchangeSmart then
                        log("info", string.format(
                            "Exchange smart pick: %s (uptrend + short dip)",
                            tostring(best.Symbol)))
                    end
                end
            end
        end

        if not action then
            state.exchangeBusy = false
            return
        end
        if CFG.dryRun then
            log("action", string.format("[dry] Exchange %s %s x%d", action.side,
                tostring(action.symbol), action.quantity))
            state.exchangeBusy = false
            return
        end

        log("action", string.format("Exchange %s %s x%d", action.side,
            tostring(action.symbol), action.quantity))
        local qok, qres = pcall(function()
            return R.CityExchange:InvokeServer("Quote", {
                Side = action.side,
                Symbol = action.symbol,
                Quantity = action.quantity,
            })
        end)
        if not qok or type(qres) ~= "table" or not qres.Ok
            or type(qres.Quote) ~= "table" then
            log("warn", "Exchange quote: " .. summarizeResult(qres))
            state.exchangeBusy = false
            return
        end
        local tok, tres = pcall(function()
            return R.CityExchange:InvokeServer("Trade", { QuoteId = qres.Quote.Id })
        end)
        if tok and type(tres) == "table" and tres.Ok then
            local ns = tres.State or {}
            log("reward", string.format("Exchange trade OK  balance=%s  P/L=%s",
                tostring(ns.Balance), tostring(ns.DailyPL)))
            if action.limit then
                log("reward", string.format("Limit buy filled: %s (standing order stays armed)",
                    tostring(action.symbol)))
            end
            state.stockDirty = true
            if state.refreshLimitPopup then
                state.refreshLimitPopup()
            end
        else
            log("warn", "Exchange trade: " .. summarizeResult(tres))
        end
        state.exchangeBusy = false
    end)
end

-- One-shot diagnostic: prints the exact sell/hold decision for every
-- position using the same math as exchangeTick.
function exchangeStatus()
    if not R.CityExchange then
        log("warn", "Exchange status: remote missing")
        return
    end
    local ok, snap = pcall(function()
        return R.CityExchange:InvokeServer("Snapshot", nil)
    end)
    if not ok or type(snap) ~= "table" or not snap.Ok then
        local detail = summarizeResult(snap)
        local wait = state.nextExchangeWait and state.nextExchangeWait(snap)
        if wait then
            detail = detail .. string.format("  retry in %.1fs", wait)
        end
        log("warn", "Exchange status: snapshot failed: " .. detail)
        return
    end
    local st = snap.State or {}
    local stocks = st.Stocks or {}
    local spread = tonumber(st.Spread) or 0.015
    local profit = tonumber(CFG.exchangeProfit) or 0.04
    state.stockWaiting = false
    if state.renderStockView then
        state.renderStockView(snap)
    end
    local stop = tonumber(CFG.exchangeStop) or 0.05
    log("info", string.format(
        "Exchange status: trading=%s deposit=%s pending=%s next=%.1fs spread=%.2f%%",
        CFG.exchangeAuto and "ON" or "OFF",
        CFG.exchangeAutoDeposit and "ON" or "OFF",
        state.depositPending and "yes" or "no",
        math.max(0, (state.exchangeNextAt or 0) - os.clock()),
        spread * 100))
    log("info", string.format(
        "Exchange state: credits=%s rupiah=%s P/L=%s",
        tostring(st.Balance), tostring(st.RupiahBalance), tostring(st.DailyPL)))
    if CFG.exchangeLimitArmed then
        log("info", string.format("Exchange limit: ARMED %s <= %s",
            tostring(CFG.exchangeLimitSymbol or "?"),
            tostring(CFG.exchangeLimitPrice or 0)))
    else
        log("info", "Exchange limit: OFF")
    end
    for _, stock in pairs(stocks) do
        if type(stock) == "table" then
            local name = tostring(stock.Symbol or stock.Name or "?")
            local price = tonumber(stock.Price) or 0
            local qty = tonumber(stock.Quantity) or 0
            local avg = tonumber(stock.AverageCost) or 0
            if qty > 0 and avg > 0 and price > 0 then
                local netSell = price * (1 - spread)
                local pct = (netSell / avg - 1) * 100
                local target = avg * (1 + profit) / (1 - spread)
                local cut = avg * (1 - stop) / (1 - spread)
                local verdict
                if netSell >= avg * (1 + profit) then
                    verdict = string.format("SELL take-profit (net %+.2f%%)", pct)
                elseif netSell <= avg * (1 - stop) then
                    verdict = string.format("SELL stop (net %+.2f%%)", pct)
                else
                    verdict = string.format(
                        "HOLD (net %+.2f%%, sell at >= %.1f or <= %.1f)",
                        pct, target, cut)
                end
                log("info", string.format(
                    "  %s price=%.1f qty=%d avg=%.2f -> %s",
                    name, price, math.floor(qty), avg, verdict))
            elseif price > 0 then
                log("info", string.format("  %s price=%.1f no position", name, price))
            end
        end
    end
    if not CFG.exchangeAuto then
        log("info", "Exchange trading is OFF - no auto sells (limit buy can still run)")
    end
    if not CFG.enabled then
        log("info", "Master is OFF - exchange ticks do not run")
    end
end

function setOnline(onState)
    if CFG.dryRun then
        log("action", "[dry] PlayerAction:SetOnline " .. tostring(onState))
        return
    end
    if state.onlineBusy then
        return
    end
    state.onlineBusy = true
    state.onlineSent = true
    task.spawn(function()
        -- SetOnline is gated behind the phone tutorial steps. The working
        -- manual flow is: cancel Rojek service -> open phone -> open driver
        -- app -> SetOnline. RecordTutorialStep mirrors the two taps.
        if onState then
            invokeAction("ToggleService", { ServiceType = "Rojek", Enabled = false })
            task.wait(0.3)
            invokeAction("RecordTutorialStep", { EventKey = "OpenPhone" })
            task.wait(0.5)
            invokeAction("RecordTutorialStep", { EventKey = "OpenDriverApp" })
            task.wait(0.5)
        end
        if state.order and state.jobState ~= "OfferPending" then
            log("info", "SetOnline skipped - order active")
            state.onlineBusy = false
            return
        end
        invokeAction("SetOnline", { Online = onState and true or false })
        state.onlineBusy = false
    end)
end

local function findRojekGui()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    return pg and pg:FindFirstChild("RojekGui")
end

local function openPhone()
    local gui = findRojekGui()
    local bridge = gui and gui:FindFirstChild("ClientBridge")
    if bridge and bridge:IsA("BindableFunction") then
        local ok = pcall(function()
            return bridge:Invoke("OpenPhone")
        end)
        return ok
    end
    return false
end

function ensureOnline(force)
    if not CFG.autoOnline and not force then
        return
    end
    if CFG.dryRun then
        if force then
            log("info", "Online request skipped (dry run)")
        end
        return
    end
    if state.availability == "Online" and not force then
        state.onlineAttempts = 0
        state.nextOnlineAt = 0
        state.onlineGaveUp = false
        state.phoneOpened = false
        return
    end
    -- SetOnline is rejected while an order is active ("Tidak dapat mengubah
    -- status saat sedang mengerjakan order"). Wait until the job is done.
    if state.order and state.jobState ~= "OfferPending" and not force then
        return
    end
    if (state.airdropBusy or state.airdropPending) and not force then
        return
    end
    if state.boxBusy and not force then
        return
    end
    local now = os.clock()
    if not force and now < state.nextOnlineAt then
        return
    end
    if not force and state.onlineAttempts >= 6 then
        if not state.onlineGaveUp then
            state.onlineGaveUp = true
            log("warn", "Still not Online - press 'online' in the log header to retry")
        end
        return
    end
    if force then
        state.onlineAttempts = 0
        state.onlineGaveUp = false
    end
    state.onlineAttempts = state.onlineAttempts + 1
    state.nextOnlineAt = now + math.min(3 + state.onlineAttempts * 2, 15)
    log("action", string.format("Online request (%d/6)", state.onlineAttempts))
    setOnline(true)

    -- Remote SetOnline may be gated behind the phone app; open it as a fallback.
    if state.onlineAttempts >= 2 and not state.phoneOpened then
        state.phoneOpened = true
        local opened = openPhone()
        log("warn", opened
            and "SetOnline not confirmed - phone opened; press Online once"
            or "SetOnline not confirmed - open the phone and press Online once")
    end
end

local function restoreCamera()
    local cam = workspace.CurrentCamera
    if not cam then
        return
    end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    pcall(function()
        cam.CameraType = Enum.CameraType.Custom
        if hum then
            cam.CameraSubject = hum
        end
    end)
end

local function facePosition(rig, pos)
    if not rig or not rig.root or rig.seated then
        return
    end
    local p = rig.root.Position
    local target = Vector3.new(pos.X, p.Y, pos.Z)
    if (target - p).Magnitude < 0.5 then
        return
    end
    pcall(function()
        rig.root.CFrame = CFrame.lookAt(p, target)
    end)
end

local function closeDialogueUI()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local gui = pg and pg:FindFirstChild("RojekDialogue")
    local card = gui and gui:FindFirstChild("DialogueCard")
    if card then
        pcall(function()
            card.Visible = false
        end)
    end
    -- The game's dialogue controller locks a scripted camera while the card
    -- is open; firing the remote skips its restore callback.
    restoreCamera()
end

local function chooseDialogue(dialogueId, optionId)
    if CFG.dryRun then
        log("action", string.format("[dry] Dialogue:Choose(%s, %s)", tostring(dialogueId), tostring(optionId)))
        return true
    end
    if not R.Dialogue then
        return false
    end
    local ok, err = pcall(function()
        R.Dialogue:FireServer("Choose", dialogueId, optionId)
    end)
    if ok then
        log("action", string.format("Dialogue:Choose(%s, %s) sent", tostring(dialogueId), tostring(optionId)))
        -- Firing the remote advances the server, but the client card can stay
        -- open because the button's local close callback never ran.
        closeDialogueUI()
    else
        log("error", "Dialogue:Choose failed: " .. tostring(err))
    end
    return ok
end

-- ================================================================
-- Rig helpers
-- ================================================================
function getRig()
    local char = LocalPlayer.Character
    if not char then
        return nil
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then
        return nil
    end
    local seat = hum.SeatPart
    local root = char:FindFirstChild("HumanoidRootPart")
    if seat then
        root = seat.AssemblyRootPart or seat
    end
    if not root then
        return nil
    end
    return { char = char, hum = hum, seat = seat, root = root, seated = seat ~= nil }
end

local function groundYAt(x, z, hintY)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ignore = {}
    local char = LocalPlayer.Character
    if char then
        table.insert(ignore, char)
    end
    local seat = state.mySeat
    local bike = seat and seat:FindFirstAncestorOfClass("Model")
    if bike then
        table.insert(ignore, bike)
    end
    params.FilterDescendantsInstances = ignore
    local function ray(y, dist)
        local hit = workspace:Raycast(Vector3.new(x, y, z), Vector3.new(0, -dist, 0), params)
        return hit and hit.Position.Y or nil
    end
    local gy = ray((hintY or 0) + 12, 60)
    if not gy then
        gy = ray(1000, 2200)
    end
    return gy
end

local function beginWarpFreeze(rig)
    if not rig or not rig.char or not rig.root then
        return
    end
    state.warpPose = {}
    state.warpCollide = {}
    state.warpGroundAt = 0
    state.warpGroundY = nil
    state.warpGroundOffset = CFG.warpHeight or 10
    local rootCF = rig.root.CFrame
    for _, p in ipairs(rig.char:GetDescendants()) do
        if p:IsA("BasePart") then
            state.warpPose[p] = rootCF:Inverse() * p.CFrame
            state.warpCollide[p] = p.CanCollide
            pcall(function()
                p.CanCollide = false
            end)
        end
    end
    if rig.hum then
        pcall(function()
            rig.hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
            rig.hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
        end)
    end
end

local function applyWarpPose(rig, rootCF, hintY)
    if not state.warpPose then
        return
    end
    local now = os.clock()
    if not state.warpGroundY or now >= state.warpGroundAt then
        state.warpGroundY = groundYAt(rootCF.X, rootCF.Z, hintY)
        state.warpGroundAt = now + 0.15
    end
    local gy = state.warpGroundY
    if gy then
        local y = gy + (state.warpGroundOffset or 3)
        rootCF = CFrame.new(rootCF.X, y, rootCF.Z) * (rootCF - rootCF.Position)
    end
    state.warpLastCF = rootCF
    for p, offset in pairs(state.warpPose) do
        if p.Parent then
            pcall(function()
                p.CFrame = rootCF * offset
            end)
        end
    end
end

local function reapplyWarpPose()
    if not state.warpPose or not state.warpLastCF then
        return
    end
    for p, offset in pairs(state.warpPose) do
        if p.Parent then
            pcall(function()
                p.CFrame = state.warpLastCF * offset
            end)
        end
    end
end

local function endWarpFreeze(rig)
    if state.warpCollide then
        for p, can in pairs(state.warpCollide) do
            if p.Parent then
                pcall(function()
                    p.CanCollide = can
                end)
            end
        end
    end
    state.warpPose = nil
    state.warpCollide = nil
    state.warpGroundY = nil
    state.warpGroundAt = 0
    state.warpLastCF = nil
    if rig and rig.hum then
        pcall(function()
            rig.hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, true)
            rig.hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, true)
        end)
    end
end

function exitFly()
    local rig = getRig()
    endWarpFreeze(rig)
    state.flyUnseatAt = nil
    state.teleportNextAt = 0
    if not state.flyActive then
        return
    end
    state.flyActive = false
    if rig and rig.hum then
        pcall(function()
            rig.hum.PlatformStand = false
        end)
    end
end

function stopMotion(rig)
    if not rig then
        return
    end
    exitFly()
    releaseKeys()
    if rig.seat and rig.seat:IsA("VehicleSeat") then
        pcall(function()
            rig.seat.ThrottleFloat = 0
            rig.seat.SteerFloat = 0
            rig.seat.Throttle = 0
            rig.seat.Steer = 0
        end)
    end
    if rig.root and rig.seated then
        local v = rig.root.AssemblyLinearVelocity
        rig.root.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
    elseif not rig.seated and rig.hum then
        rig.hum:MoveTo(rig.root.Position)
    end
end

local function setVelocity(rig, dir, speed, dt)
    if not rig.root then
        return
    end
    local current = rig.root.AssemblyLinearVelocity
    local desired = Vector3.new(dir.X * speed, current.Y, dir.Z * speed)
    local blend = 1 - math.exp(-10 * math.max(dt, 0.001))
    rig.root.AssemblyLinearVelocity = current:Lerp(desired, blend)
end

local function applyAlign(rig, dir)
    if not CFG.stabilize or not rig.root then
        return
    end
    local root = rig.root
    local ao = root:FindFirstChild("RojekAutoAlign")
    if not ao then
        local att = make("Attachment", { Name = "RojekAutoAtt" })
        att.Parent = root
        ao = make("AlignOrientation", {
            Name = "RojekAutoAlign",
            Mode = Enum.OrientationAlignmentMode.OneAttachment,
            Attachment0 = att,
            MaxTorque = 1e8,
            RigidityEnabled = true,
        })
        pcall(function()
            ao.AlignType = Enum.AlignType.Parallel
        end)
        ao.Parent = root
    end
    ao.CFrame = CFrame.lookAt(root.Position, root.Position + Vector3.new(dir.X, 0, dir.Z))
end

function clearAlign()
    local rig = getRig()
    if rig and rig.root then
        local ao = rig.root:FindFirstChild("RojekAutoAlign")
        if ao then
            ao:Destroy()
        end
        local att = rig.root:FindFirstChild("RojekAutoAtt")
        if att then
            att:Destroy()
        end
    end
end

local function steerSeat(seat, dir, speed)
    local localDir = seat.CFrame:VectorToObjectSpace(dir)
    local steer = math.clamp(localDir.X * 3, -1, 1)
    if CFG.steerInvert then
        steer = -steer
    end
    pcall(function()
        seat.SteerFloat = steer
        seat.ThrottleFloat = math.clamp(speed / math.max(CFG.speed, 1), 0, 1)
    end)
end

-- Direct CFrame stepping: works even when the game's controller ignores
-- throttle/velocity, but bypasses collisions. Used only as the last Auto fallback.
local function cframeDrive(rig, dir, speed, dt)
    if not rig.root then
        return
    end
    local step = math.min(speed * dt, 1.2)
    if step <= 0 then
        return
    end
    local rootCF = rig.root.CFrame
    local newPos = rootCF.Position + dir * step
    local newRoot = CFrame.lookAt(newPos, newPos + Vector3.new(dir.X, 0, dir.Z))
    local worldDelta = newRoot * rootCF:Inverse()
    local seat = rig.seat
    local model = seat and seat:FindFirstAncestorOfClass("Model")
    if model and model ~= rig.char then
        model:PivotTo(worldDelta * model:GetPivot())
    else
        rig.root.CFrame = newRoot
    end
    pcall(function()
        rig.root.AssemblyLinearVelocity = Vector3.zero
        rig.root.AssemblyAngularVelocity = Vector3.zero
    end)
end

-- Both on-foot warp modes need to get off the anchored bike first.
local function warpDismount(rig)
    releaseKeys()
    if not state.flyUnseatAt then
        state.flyUnseatAt = os.clock()
    end
    pcall(function()
        rig.hum.Sit = false
        rig.hum.Jump = true
    end)
    if not CFG.dryRun and os.clock() - state.flyUnseatAt > 1.2 then
        state.flyUnseatAt = os.clock() + 2
        task.spawn(function()
            invokeAction("DismountMotor", {})
        end)
    end
end

-- Fly: moves the character itself, bypassing the anchored bike/controller.
-- Works on mobile because the local character is client-owned. The bike stays behind.
local function flyDrive(dt, rig, dir, dist)
    if rig.seated then
        warpDismount(rig)
        return
    end
    if not state.flyActive then
        state.flyActive = true
        state.flyUnseatAt = nil
        log("action", "Fly: moving character along route (bike stays behind)")
        beginWarpFreeze(rig)
    end
    pcall(function()
        rig.hum.PlatformStand = true
    end)
    local speed = math.min(CFG.speed, 45)
    local step = math.min(speed * dt, math.max(dist, 0))
    if step <= 0 or not rig.root then
        return
    end
    local pos = rig.root.Position
    local newPos = pos + dir * step
    local newCF = CFrame.lookAt(newPos, newPos + Vector3.new(dir.X, 0, dir.Z))
    rig.root.CFrame = newCF
    applyWarpPose(rig, newCF, newCF.Y)
    pcall(function()
        rig.root.AssemblyLinearVelocity = Vector3.zero
        rig.root.AssemblyAngularVelocity = Vector3.zero
    end)
end

-- Pick a safe standing spot at the marker: exact spot when it is clear,
-- otherwise step back along the approach until the character hull fits.
local function safeArrivePos(target, fromPos)
    local approach = flatDir(fromPos, target)
    local function blocked(p)
        local params = OverlapParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        local char = LocalPlayer.Character
        if char then
            params.FilterDescendantsInstances = { char }
        end
        local ok, parts = pcall(function()
            return workspace:GetPartBoundsInRadius(p + Vector3.new(0, 4, 0), 2.4, params)
        end)
        if not ok or type(parts) ~= "table" then
            return false
        end
        for i = 1, #parts do
            local part = parts[i]
            if part:IsA("BasePart") and part.CanCollide then
                return true
            end
        end
        return false
    end

    local baseY = fromPos.Y
    local gy = groundYAt(target.X, target.Z, target.Y)
    if gy then
        baseY = gy + 3
    end
    local base = Vector3.new(target.X, baseY, target.Z)
    for i = 0, 4 do
        local p = base
        if i > 0 and approach.Magnitude > 0.01 then
            p = base - approach * (i * 2)
        end
        if not blocked(p) then
            return p
        end
    end
    return base
end

-- Teleport: snaps the character to the server waypoints instead of steering
-- the bike through geometry. Hops are capped so the server can follow, and
-- every hop stays on the road polyline, so it never clips a building.
local TELEPORT_INTERVAL = 0.35
local TELEPORT_MAX_HOP = 60

local function teleportDrive(rig, target, dir)
    if rig.seated then
        warpDismount(rig)
        return
    end
    if not state.flyActive then
        state.flyActive = true
        state.flyUnseatAt = nil
        state.teleportNextAt = 0
        log("action", "Teleport: warping to route waypoints (bike stays behind)")
        beginWarpFreeze(rig)
    end
    pcall(function()
        rig.hum.PlatformStand = true
    end)
    -- Teleport speed is measured in studs/s. Higher values shorten the hop
    -- interval instead of making every single jump larger.
    local speed = math.max(tonumber(CFG.teleportSpeed) or 170, 1)
    local interval = TELEPORT_INTERVAL
    local step = speed * interval
    if step > TELEPORT_MAX_HOP then
        step = TELEPORT_MAX_HOP
        interval = math.clamp(TELEPORT_MAX_HOP / speed, 0.15, TELEPORT_INTERVAL)
    end

    local now = os.clock()
    if now < state.teleportNextAt then
        return
    end
    state.teleportNextAt = now + interval

    local pos = rig.root.Position
    local delta = Vector3.new(target.X - pos.X, 0, target.Z - pos.Z)
    local d = delta.Magnitude
    if d < 0.1 then
        return
    end
    local moveDir = delta.Unit
    step = math.min(d, math.max(step, 6))
    local newPos = pos + moveDir * step
    local look = Vector3.new(dir.X, 0, dir.Z)
    if look.Magnitude < 0.01 then
        look = moveDir
    end
    local newCF = CFrame.lookAt(newPos, newPos + look)
    rig.root.CFrame = newCF
    applyWarpPose(rig, newCF, target.Y)
    pcall(function()
        rig.root.AssemblyLinearVelocity = Vector3.zero
        rig.root.AssemblyAngularVelocity = Vector3.zero
    end)
end

-- ================================================================
-- Route / state
-- ================================================================
function setRoute(route)
    if type(route) ~= "table" then
        return
    end
    local wps = {}
    local raw = route.Waypoints
    if type(raw) == "table" then
        for i = 1, #raw do
            if typeof(raw[i]) == "Vector3" then
                table.insert(wps, raw[i])
            end
        end
    end
    if #wps == 0 and typeof(route.TargetPosition) == "Vector3" then
        table.insert(wps, route.TargetPosition)
    end

    local parts = {}
    for i = 1, #wps do
        parts[i] = string.format("%.1f:%.1f", wps[i].X, wps[i].Z)
    end
    local sig = tostring(route.TargetLocationId) .. "|" .. table.concat(parts, ";")
    local changed = sig ~= state.routeSig
    local prevTarget = tostring(state.routeTargetId or "")

    state.route = route
    state.waypoints = wps
    state.routeSig = sig
    state.routeTargetId = route.TargetLocationId
    state.routeTargetName = route.TargetName or route.TargetLocationId or "target"
    -- Use the order's exact position, not the last path waypoint. The route
    -- waypoint can end at the counter entrance while the actual pickup marker
    -- (and dialogue range) is the CurrentOrder PickupPosition.
    local exactTarget = route.TargetPosition
    local order = state.order
    if type(order) == "table" then
        local tid = tostring(route.TargetLocationId or "")
        if state.jobState == "ToPickup" or state.jobState == "AtPickup"
            or state.jobState == "PickupProcessing" then
            -- Rosend hands over at TakePosition (the green marker by the
            -- sender NPC), not at the warehouse entrance PickupPosition.
            if state.service == "Rosend" and typeof(order.TakePosition) == "Vector3" then
                exactTarget = order.TakePosition
            elseif typeof(order.PickupPosition) == "Vector3" then
                exactTarget = order.PickupPosition
            end
        elseif state.jobState == "ToDropoff" and typeof(order.DropoffPosition) == "Vector3" then
            if tid == "" or tid == tostring(order.DropoffLocationId or "") then
                exactTarget = order.DropoffPosition
            end
        end
    end
    state.routeTargetPos = typeof(exactTarget) == "Vector3" and exactTarget or nil
    state.routeDistance = tonumber(route.TotalDistanceStuds)

    -- Merchant pickup finished -> next leg arrived -> remount and drive.
    if state.shopPhase and not isMerchantRoute(route) then
        state.shopPhase = nil
        state.shopFinishAt = nil
        state.shopPath = nil
        state.shopPathGoal = nil
        state.shopNpc = nil
        state.shopTargetPos = nil
        state.shopTakenFor = nil
        state.nextMountAt = 0
        state.spawnAttempts = 0
        log("action", "Next leg ready - remounting")
    end

    if changed and #wps > 0 then
        local rig = getRig()
        local pos = rig and rig.root.Position or Vector3.new(0, 0, 0)
        local sameTarget = prevTarget ~= "" and prevTarget == tostring(route.TargetLocationId or "")
        -- Anchor on the exact order point; the server re-sends the route with
        -- new waypoints while the player is already standing at the door.
        local anchor = state.routeTargetPos or wps[#wps]
        local stillThere = sameTarget and state.arrived
            and flatDist(pos, anchor) <= math.max(CFG.arriveRadius * 3, 15)
        if stillThere then
            state.wpIndex = #wps
            -- Keep the unseated warp character on the safe stand-off spot,
            -- never on the door/wall itself.
            if not rig.seated and rig.root and state.arrivePos then
                local p = rig.root.Position
                local snap = Vector3.new(state.arrivePos.X, p.Y, state.arrivePos.Z)
                pcall(function()
                    rig.root.CFrame = CFrame.lookAt(snap, snap + rig.root.CFrame.LookVector)
                end)
            end
        else
            state.wpIndex = nearestWaypointIndex(pos, wps)
            state.arrived = false
            state.arrivePos = nil
        end
        state.stuckSince = nil
        state.reverseUntil = 0
        local leg = describeLeg(route)
        log("action", string.format(
            "Route -> %s (%s)%s  %d wp  %s studs",
            tostring(state.routeTargetName),
            tostring(state.routeTargetId),
            leg ~= "" and (", " .. leg) or "",
            #wps,
            state.routeDistance and string.format("%.0f", state.routeDistance) or "?"
        ))
    end
end

local function pickDialogueOption(payload)
    local options = payload.Options
    if type(options) ~= "table" or #options == 0 then
        return nil
    end
    local speaker = tostring(payload.Speaker or ""):lower()
    local focusName = ""
    if typeof(payload.Focus) == "Instance" then
        focusName = payload.Focus.Name:lower()
    end

    local function findId(...)
        local wanted = { ... }
        for w = 1, #wanted do
            for o = 1, #options do
                if tostring(options[o].Id or ""):lower() == wanted[w] then
                    return options[o]
                end
            end
        end
        return nil
    end

    if state.shopPhase or speaker:find("kasir") or focusName:find("cashier") then
        local choice = findId("take", "ambil", "iya", "yes")
        if choice then
            return choice
        end
    end
    if state.jobState == "ToPickup" then
        local choice = findId("take", "ambil", "terima", "board", "naik", "geton", "iya", "yes")
        if choice then
            return choice
        end
    end
    if state.jobState == "ToDropoff" or state.arrived then
        local choice = findId("done", "finish", "drop", "dropoff", "antar", "terima",
            "selesai", "serah", "deliver", "kirim", "iya", "yes")
        if choice then
            return choice
        end
    end
    for o = 1, #options do
        if options[o].Primary == true then
            return options[o]
        end
    end
    return options[1]
end

local function isNotReadyText(text)
    local lower = tostring(text or ""):lower()
    return lower:find("still being prepared", 1, true)
        or lower:find("still preparing", 1, true)
        or lower:find("just a moment", 1, true)
        or lower:find("sedang disiapkan", 1, true)
        or lower:find("masih disiapkan", 1, true)
        or lower:find("belum siap", 1, true)
        or lower:find("not ready", 1, true)
end

function handleDialogue(payload)
    if type(payload) ~= "table" then
        return
    end
    if type(payload.Options) ~= "table" or #payload.Options == 0 then
        return
    end
    if state.shopPhase and typeof(payload.Focus) == "Instance" then
        state.shopNpc = payload.Focus
    end
    if not CFG.enabled or not CFG.autoDialogue then
        return
    end
    local key = tostring(payload.Id) .. "|" .. tostring(payload.Text)
    if state.lastDialogueKey == key then
        if isNotReadyText(payload.Text) then
            state.pickupNotReadyUntil = os.clock() + 8
            state.pickupPromptAt = state.pickupNotReadyUntil
            local again = pickDialogueOption(payload)
            if again then
                chooseDialogue(payload.Id, again.Id)
            end
        elseif state.shopPhase and os.clock() - (state.lastChoiceAt or 0) > 2 then
            -- Same handover card reopened (choice may not have registered).
            state.lastChoiceAt = os.clock()
            local again = pickDialogueOption(payload)
            if again then
                chooseDialogue(payload.Id, again.Id)
            end
        end
        closeDialogueUI()
        return
    end
    local pick = pickDialogueOption(payload)
    if not pick then
        return
    end
    local notReady = isNotReadyText(payload.Text)
    if notReady and (state.jobState == "AtPickup" or state.jobState == "ToPickup"
        or state.jobState == "PickupProcessing") then
        -- Stop the prompt scanner from reopening the same "not ready" card.
        -- It will retry after 8s, or immediately when the ready notif arrives.
        state.pickupNotReadyUntil = os.clock() + 8
        state.pickupPromptAt = state.pickupNotReadyUntil
        log("info", "Order not ready yet - waiting before retrying")
    end
    state.lastDialogueKey = key
    log("info", string.format(
        "Dialogue #%s (%s) -> '%s' in %.1fs",
        tostring(payload.Id),
        tostring(payload.Speaker or "?"),
        tostring(pick.Label or pick.Id),
        CFG.dialogueDelay
    ))
    task.delay(CFG.dialogueDelay, function()
        if not CFG.enabled or not CFG.autoDialogue then
            return
        end
        -- After Fly/Teleport the bike is recalled at the pickup. Give Auto
        -- Mount a moment to seat us before accepting the passenger.
        local id = tostring(pick.Id or ""):lower()
        if state.jobState == "ToPickup" and not state.shopPhase
            and (id == "board" or id == "naik" or id == "geton") then
            local started = os.clock()
            while not state.seated and CFG.enabled and os.clock() - started < 3 do
                task.wait(0.2)
            end
        end
        local sent = chooseDialogue(payload.Id, pick.Id)
        if sent and state.shopPhase and not notReady then
            -- Only a real handover advances the shop. The "still being
            -- prepared" reply must leave us waiting at the counter.
            state.shopTakenFor = tostring(state.order and state.order.OrderId or "")
                .. "|" .. tostring(state.routeTargetId or "")
            state.shopTakenAt = os.clock()
            state.lastChoiceAt = os.clock()
            state.shopPhase = "Finishing"
            state.shopFinishAt = os.clock() + 1.8
        end
    end)
end

function handleReward(payload)
    if type(payload) ~= "table" then
        return
    end
    if payload.Kind ~= "Order" then
        log("info", "Reward event: " .. tostring(payload.Kind))
        return
    end
    state.lastReward = payload
    state.completed = state.completed + 1
    state.arrived = false
    state.arrivePos = nil
    local golden = payload.Golden == true or payload.Golden == 1
        or payload.IsGolden == true or payload.IsGolden == 1
        or state.orderGolden
        or (state.order and (state.order.IsGolden == true
            or tostring(state.order.TraitId or ""):lower() == "golden"))
    if golden and CFG.exchangeAutoDeposit then
        state.depositPending = true
        state.depositAttempts = 0
        log("info", "Golden reward - exchange deposit queued")
    elseif golden then
        log("info", "Golden reward - exchange auto-deposit is OFF")
    end
    state.orderGolden = false
    state.order = nil
    state.service = nil
    state.twoLeg = false
    state.route = nil
    state.waypoints = {}
    state.routeSig = nil
    state.routeTargetId = nil
    state.routeTargetName = nil
    state.routeTargetPos = nil
    state.routeDistance = nil
    state.wpIndex = 1
    state.shopPhase = nil
    state.shopFinishAt = nil
    state.shopPath = nil
    state.shopTakenFor = nil
    state.autoPick = nil
    state.autoCandidate = nil
    exitFly()
    clearAlign()
    log("reward", string.format(
        "Job reward: Rp %s (double Rp %s)  rating %s  perfect %s  streak %s  golden %s",
        commas(payload.Amount or 0),
        commas(payload.DoublePayAmount or 0),
        tostring(payload.Rating or "?"),
        tostring(payload.Perfect == true),
        tostring(payload.Streak or 0),
        tostring(golden)
    ))
    updateStatus()
end

local function clearJob(reason)
    if state.order or state.route then
        log("info", "Job cleared" .. (reason and (" (" .. reason .. ")") or ""))
    end
    state.order = nil
    state.service = nil
    state.twoLeg = false
    state.route = nil
    state.waypoints = {}
    state.routeSig = nil
    state.routeTargetId = nil
    state.routeTargetName = nil
    state.routeTargetPos = nil
    state.routeDistance = nil
    state.arrived = false
    state.arrivePos = nil
    state.wpIndex = 1
    state.stuckSince = nil
    state.reverseUntil = 0
    state.lastDialogueKey = nil
    state.shopPhase = nil
    state.shopFinishAt = nil
    state.shopPath = nil
    state.shopNpc = nil
    state.shopTargetPos = nil
    state.shopTakenFor = nil
    state.autoPick = nil
    state.autoCandidate = nil
    exitFly()
end

function scheduleAccept(order)
    if not CFG.enabled or not CFG.autoAccept then
        return
    end
    if state.airdropBusy or state.airdropPending then
        return
    end
    if type(order) ~= "table" or order.OrderId == nil then
        return
    end
    local id = tostring(order.OrderId)
    if state.lastAcceptOrderId == id then
        return
    end
    if CFG.goldenOnly and not isGoldenOrder(order) then
        state.lastAcceptOrderId = id
        log("info", "Offer " .. id .. " is not golden - declining")
        task.delay(0.5, function()
            if not CFG.enabled or state.jobState ~= "OfferPending" then
                return
            end
            if state.order and tostring(state.order.OrderId) == id then
                invokeAction("DeclineOffer", { OrderId = id })
            end
        end)
        return
    end
    state.lastAcceptOrderId = id
    local started = os.clock()

    local function fire()
        if not CFG.enabled then
            return
        end
        if state.jobState ~= "OfferPending" then
            log("info", "Offer " .. id .. " no longer pending - skipped")
            return
        end
        if state.order and tostring(state.order.OrderId) ~= id then
            return
        end
        if CFG.goldenOnly and not isGoldenOrder(order) then
            log("info", "Offer " .. id .. " is not golden - declining")
            invokeAction("DeclineOffer", { OrderId = id })
            return
        end
        if CFG.autoMount and not state.seated and (os.clock() - started) < 3 then
            task.delay(0.35, fire)
            return
        end
        state.acceptedOrderId = id
        invokeAction("AcceptOffer", { OrderId = id })
    end

    log("action", string.format(
        "Offer %s%s - accepting in %.1fs",
        id,
        (CFG.autoMount and not state.seated) and " (after mount)" or "",
        CFG.acceptDelay
    ))
    task.delay(CFG.acceptDelay, fire)
end

function applyState(snapshot)
    if type(snapshot) ~= "table" then
        return
    end
    state.full = snapshot
    local prevJob = state.jobState

    if type(snapshot.JobState) == "string" then
        state.jobState = snapshot.JobState
    end
    if state.jobState == "OfferPending" and prevJob ~= "OfferPending" then
        state.offerAt = os.clock()
    end
    if type(snapshot.Availability) == "string" then
        if snapshot.Availability ~= state.availability then
            log("info", "Availability -> " .. tostring(snapshot.Availability))
        end
        state.availability = snapshot.Availability
        if snapshot.Availability == "Online" then
            state.onlineAttempts = 0
            state.nextOnlineAt = 0
            state.onlineGaveUp = false
            state.phoneOpened = false
        end
    end
    if type(snapshot.Profile) == "table" then
        state.profile = snapshot.Profile
    end

    local idle = (state.jobState == "Idle" or state.jobState == "None" or state.jobState == "Completed")
    local order = snapshot.CurrentOrder

    if type(order) == "table" then
        local firstTime = not state.order or tostring(state.order.OrderId) ~= tostring(order.OrderId)
        state.order = order
        state.service, state.twoLeg = classifyOrder(order)
        state.orderGolden = isGoldenOrder(order)
        if firstTime then
            state.wpIndex = 1
            state.arrived = false
            state.arrivePos = nil
            state.spawnAttempts = 0
            state.lastDialogueKey = nil
            state.stuckSince = nil
            state.reverseUntil = 0
            state.autoPick = nil
            state.autoCandidate = nil
            state.autoCheckAt = 0
            state.autoSamplePos = nil
            state.probeOrderId = nil
            state.debugAt = 0
            state.shopPhase = nil
            state.shopFinishAt = nil
            state.shopPath = nil
            state.shopNpc = nil
            state.shopTargetPos = nil
            state.shopTakenFor = nil
            exitFly()
            log("info", string.format(
                "Order %s  %s%s",
                tostring(order.OrderId),
                tostring(state.service),
                state.twoLeg and " (multi-leg)" or ""
            ))
        end
    elseif idle then
        -- A stale initial snapshot can say Idle while an offer just arrived.
        -- Keep the fresh offer for a few seconds instead of clearing it.
        local fresh = prevJob == "OfferPending" and state.order
            and os.clock() - (state.offerAt or 0) < 10
        if not fresh then
            clearJob("idle")
        end
    end

    if type(snapshot.ActiveRoute) == "table" and not idle then
        setRoute(snapshot.ActiveRoute)
    end

    -- The game marks the merchant order ready with PickupProcessing/AtPickup
    -- and points at the green TakePosition. Walk there instead of waiting at
    -- the cashier/NPC forever.
    if state.shopPhase and type(state.order) == "table"
        and (state.jobState == "PickupProcessing" or state.jobState == "AtPickup") then
        local take = state.order.TakePosition
        if typeof(take) == "Vector3" then
            local rig = getRig()
            state.shopTargetPos = rig and safeArrivePos(take, rig.root.Position) or take
            state.shopPathGoal = nil
            state.shopCloseTried = false
            if rig and flatDist(rig.root.Position, take) > 6 then
                state.shopPhase = "Walking"
                state.shopPath = nil
                state.shopNpc = nil
                state.shopPathAt = 0
                state.shopNpcScanAt = 0
                state.shopLastMove = nil
                log("action", string.format("Order ready - moving to TakePosition d=%.0f",
                    flatDist(rig.root.Position, take)))
            end
        end
    end

    -- AtDropoff/AtPickup means the game considers the leg reached. Keep the
    -- latched arrival even if the server re-sends the route, otherwise the
    -- script flies away and never finishes the handover.
    if (state.jobState == "AtDropoff" or state.jobState == "AtPickup")
        and state.routeTargetPos then
        local rig = getRig()
        if rig and flatDist(rig.root.Position, state.routeTargetPos) <= 25 then
            state.arrived = true
            exitFly()
            state.arrivePos = safeArrivePos(state.routeTargetPos, rig.root.Position)
            pcall(function()
                rig.root.CFrame = CFrame.lookAt(state.arrivePos,
                    state.arrivePos + rig.root.CFrame.LookVector)
            end)
        end
    end

    if state.jobState == "OfferPending" and type(state.order) == "table" then
        scheduleAccept(state.order)
    end

    if prevJob ~= state.jobState then
        log("info", "Job state -> " .. tostring(state.jobState))
        if state.jobState == "ToPickup" or state.jobState == "ToDropoff" then
            state.arrived = false
            state.stuckSince = nil
            state.reverseUntil = 0
        end
    end
end

-- ================================================================
-- Mounting
-- ================================================================
local OWNER_ATTRS = {
    "OwnerUserId",
    "DriverUserId",
    "PlayerUserId",
    "OwnerId",
    "OwnerName",
    "Owner",
}

local function modelOwnerMatches(model)
    if not model then
        return false
    end
    for i = 1, #OWNER_ATTRS do
        local v = model:GetAttribute(OWNER_ATTRS[i])
        if v == LocalPlayer.UserId or v == LocalPlayer.Name then
            return true
        end
    end
    if model.Name:find(LocalPlayer.Name, 1, true) then
        return true
    end
    return false
end

local function modelHasForeignOwner(model)
    if not model then
        return false
    end
    if modelOwnerMatches(model) then
        return false
    end
    for i = 1, #OWNER_ATTRS do
        if model:GetAttribute(OWNER_ATTRS[i]) ~= nil then
            return true
        end
    end
    return false
end

local function findSeat(nearOnly)
    local rig = getRig()
    if not rig then
        return nil, nil
    end
    local pos = rig.root.Position
    local bestMine, bestMineD = nil, nil
    local bestNear, bestNearD = nil, nil
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("VehicleSeat") and inst.Occupant == nil and inst.Disabled ~= true then
            local model = inst:FindFirstAncestorOfClass("Model")
            local d = (inst.Position - pos).Magnitude
            if modelOwnerMatches(model) then
                if not bestMineD or d < bestMineD then
                    bestMine, bestMineD = inst, d
                end
            elseif nearOnly and d <= 30 and not modelHasForeignOwner(model) then
                if not bestNearD or d < bestNearD then
                    bestNear, bestNearD = inst, d
                end
            end
        end
    end
    if bestMine then
        return bestMine, bestMineD
    end
    return bestNear, bestNearD
end

local function sitIn(seat, rig)
    if not seat or not seat.Parent or not rig or not rig.hum then
        return false
    end
    local ok = pcall(function()
        seat:Sit(rig.hum)
    end)
    if ok then
        state.mySeat = seat
        log("action", "Mounting " .. seat:GetFullName())
        return true
    end
    pcall(function()
        rig.hum:MoveTo(seat.Position)
    end)
    return false
end

local function snapshotSeats()
    local t = {}
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("VehicleSeat") then
            t[inst] = true
        end
    end
    return t
end

local function findNewSeat(baseline)
    local rig = getRig()
    if not rig then
        return nil
    end
    local pos = rig.root.Position
    local best, bestD = nil, nil
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("VehicleSeat") and not baseline[inst]
            and inst.Occupant == nil and inst.Disabled ~= true then
            local d = (inst.Position - pos).Magnitude
            if not bestD or d < bestD then
                best, bestD = inst, d
            end
        end
    end
    return best
end

-- Best-effort bike follow. Only touches models the client is allowed to move
-- (no anchored parts); anchored/server bikes are handled by SpawnMotor instead.
local function warpBikeNear(rig)
    local seat = state.mySeat
    if not seat or not seat.Parent then
        return false
    end
    local model = seat:FindFirstAncestorOfClass("Model")
    if not model then
        return false
    end
    for _, p in ipairs(model:GetDescendants()) do
        if p:IsA("BasePart") and p.Anchored then
            return false
        end
    end
    local root = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    if not root then
        return false
    end
    local okOwner, owner = pcall(function()
        return root:GetNetworkOwner()
    end)
    if not okOwner or owner ~= LocalPlayer then
        return false
    end
    local pivot = model:GetPivot()
    local pos = rig.root.Position
    local target = CFrame.new(pos.X, pos.Y - 2.5, pos.Z) * (pivot - pivot.Position)
    local ok = pcall(function()
        model:PivotTo(target)
    end)
    if ok then
        log("info", "Bike follow: warped bike to player")
    end
    return ok
end

function tryMount()
    local rig = getRig()
    if not rig or rig.seated then
        state.spawnAttempts = 0
        state.mountWarned = false
        return
    end
    local now = os.clock()
    if now < state.nextMountAt then
        return
    end
    state.nextMountAt = now + 6

    local seat = state.mySeat
    if seat and seat.Parent and (seat.Position - rig.root.Position).Magnitude > 30 then
        warpBikeNear(rig)
    end
    if seat and seat.Parent and seat.Occupant == nil
        and (seat.Position - rig.root.Position).Magnitude <= 30 then
        if sitIn(seat, rig) then
            return
        end
    elseif seat and seat.Parent then
        -- Bike was left behind by Fly/Teleport; do not yank the character
        -- back to it. SpawnMotor below will recall/spawn one here instead.
        state.mySeat = nil
    end

    local found = findSeat(true)
    if found and sitIn(found, rig) then
        return
    end

    if state.spawnAttempts < 2 then
        state.spawnAttempts = state.spawnAttempts + 1
        log("action", "SpawnMotor (attempt " .. state.spawnAttempts .. ")")
        local baseline = snapshotSeats()
        task.spawn(function()
            invokeAction("SpawnMotor", {})
        end)
        task.delay(1.2, function()
            if not CFG.enabled or state.dead then
                return
            end
            local r = getRig()
            if r and not r.seated then
                local s = findNewSeat(baseline) or findSeat(true)
                if s then
                    sitIn(s, r)
                end
            end
        end)
    elseif not state.mountWarned then
        state.mountWarned = true
        log("warn", "Could not mount: no owned/new VehicleSeat found. Check Auto Mount / seat detection.")
    end
end

-- ================================================================
-- Merchant pickup (dismount + walk to cashier + remount)
-- ================================================================
local function instancePos(inst)
    if not inst then
        return nil
    end
    if inst:IsA("Model") then
        return inst:GetPivot().Position
    elseif inst:IsA("BasePart") then
        return inst.Position
    elseif inst:IsA("Attachment") then
        return inst.WorldPosition
    end
    return nil
end

local function firstVector(t, depth)
    if type(t) ~= "table" or (depth or 0) > 2 then
        return nil
    end
    for k, v in pairs(t) do
        local key = tostring(k):lower()
        if typeof(v) == "Vector3"
            and (key:find("pos") or key:find("loc") or key:find("target")) then
            return v
        end
    end
    for _, v in pairs(t) do
        if typeof(v) == "Vector3" then
            return v
        elseif type(v) == "table" then
            local p = firstVector(v, (depth or 0) + 1)
            if p then
                return p
            end
        end
    end
    return nil
end

local function findAirdropWorldPos(area)
    local rig = getRig()
    local pos = rig and rig.root.Position
    local best, bestScore, bestD = nil, -1, math.huge
    local shown = 0
    for _, inst in ipairs(workspace:GetDescendants()) do
        local isModel = inst:IsA("Model")
        local isPart = inst:IsA("BasePart")
        local isBillboard = inst:IsA("BillboardGui")
        local isBeam = inst:IsA("Beam")
        if isModel or isPart or isBillboard or isBeam then
            local name = inst.Name:lower()
            local nameFlat = name:gsub("%s+", "")
            local score = 0
            if name:find("airdrop", 1, true) or nameFlat:find("airdrop", 1, true)
                or nameFlat:find("bonuspackage", 1, true)
                or nameFlat:find("paketbonus", 1, true)
                or nameFlat:find("supplydrop", 1, true)
                or nameFlat:find("carepackage", 1, true)
                or nameFlat:find("bonusbox", 1, true) then
                score = 5
            elseif name:find("bonus", 1, true) then
                score = 3
            end
            if score > 0 then
                local p
                if isBillboard then
                    p = inst.Adornee and instancePos(inst.Adornee) or nil
                elseif isBeam then
                    local att = inst.Attachment1 or inst.Attachment0
                    p = att and att.WorldPosition or nil
                else
                    p = instancePos(inst)
                end
                if p and p.Magnitude > 1 then
                    local d = pos and (p - pos).Magnitude or 0
                    if score > bestScore or (score == bestScore and d < bestD) then
                        best, bestScore, bestD = p, score, d
                    end
                    if shown < 10 and CFG.airdropDebug then
                        shown = shown + 1
                        log("info", "Airdrop candidate: " .. inst:GetFullName() ..
                            " @ " .. tostring(p) .. " score=" .. score)
                    end
                end
            end
        end
    end
    return best
end

local function dumpAirdropInfo(payload)
    if not CFG.airdropDebug then
        return
    end
    if type(payload) == "table" then
        for k, v in pairs(payload) do
            if typeof(v) == "Vector3" then
                log("info", "Airdrop payload." .. tostring(k) .. " = " .. tostring(v))
            elseif type(v) ~= "table" then
                log("info", "Airdrop payload." .. tostring(k) .. " = " .. tostring(v))
            end
        end
    end
    if type(state.full) == "table" then
        for k, v in pairs(state.full) do
            local key = tostring(k):lower()
            if key:find("bonus") or key:find("air") or key:find("drop") or key:find("package") then
                if typeof(v) == "Vector3" then
                    log("info", "Airdrop state." .. tostring(k) .. " = " .. tostring(v))
                elseif type(v) ~= "table" then
                    log("info", "Airdrop state." .. tostring(k) .. " = " .. tostring(v))
                end
            end
        end
    end
end

local function findShopNpc()
    local runtime = workspace:FindFirstChild("RojekRuntime")
    local staff = runtime and runtime:FindFirstChild("ShopStaff")
    local rig = getRig()
    local pos = rig and rig.root.Position or nil
    local want = tostring(state.routeTargetId or "")

    if staff then
        local best, bestScore, bestDist = nil, -1, math.huge
        for _, inst in ipairs(staff:GetDescendants()) do
            local p = instancePos(inst)
            if p then
                local name = inst.Name
                local score = 0
                if want ~= "" and name:find(want, 1, true) then
                    score = 10
                elseif name:lower():find("cashier") then
                    score = 3
                elseif name:lower():find("kasir") then
                    score = 3
                elseif name:lower():find("staff") then
                    score = 1
                end
                if score > 0 then
                    local d = pos and (p - pos).Magnitude or 0
                    if d <= 100 and (score > bestScore or (score == bestScore and d < bestDist)) then
                        best, bestScore, bestDist = inst, score, d
                    end
                end
            end
        end
        if best then
            return best
        end
    end

    -- Sender/customer pickup (Rosend and similar): the customer model
    -- name contains the order id, e.g. Customer_<uid>_<OrderId>.
    local customers = runtime and runtime:FindFirstChild("Customers")
    local orderId = state.order and tostring(state.order.OrderId or "") or ""
    if customers then
        local targetPos = state.route and state.route.TargetPosition
        for _, inst in ipairs(customers:GetDescendants()) do
            if inst:IsA("Model") and orderId ~= "" and inst.Name:find(orderId, 1, true) then
                local p = instancePos(inst)
                -- Only the sender standing at THIS pickup. The recipient
                -- model also carries the order id, but lives at the dropoff;
                -- walking to it sent the character across the map.
                if p and (typeof(targetPos) ~= "Vector3"
                    or (p - targetPos).Magnitude <= 60) then
                    return inst
                end
            end
        end
        local best, bestD = nil, nil
        if state.route then
            local targetPos = state.route.TargetPosition
            if typeof(targetPos) == "Vector3" then
                for _, inst in ipairs(customers:GetDescendants()) do
                    if inst:IsA("Model") then
                        local p = instancePos(inst)
                        if p then
                            local d = (p - targetPos).Magnitude
                            if d <= 40 and (not bestD or d < bestD) then
                                best, bestD = inst, d
                            end
                        end
                    end
                end
            end
        end
        if best then
            return best
        end
    end
    return nil
end

local function requestShopPath(rig, npcPos)
    if state.shopPathBusy then
        return
    end
    state.shopPathBusy = true
    state.shopPathAt = os.clock() + 3
    local from = rig.root.Position
    task.spawn(function()
        local function compute(toPos)
            local path = PathfindingService:CreatePath({
                AgentRadius = 1.6,
                AgentHeight = 4.5,
                AgentCanJump = true,
                AgentJumpHeight = 8,
                AgentMaxSlope = 50,
            })
            local ok = pcall(function()
                path:ComputeAsync(from, toPos)
            end)
            if ok and path.Status == Enum.PathStatus.Success then
                return path:GetWaypoints()
            end
            return nil
        end

        local goal = npcPos
        local wps = compute(npcPos)
        if not wps then
            -- Target is often inside/behind a wall. Try reachable points
            -- around it and walk to the closest one; prompt range is 25.
            local best, bestD = nil, nil
            for radius = 5, 20, 5 do
                for i = 0, 11 do
                    local ang = i * math.pi / 6
                    local p = Vector3.new(
                        npcPos.X + math.cos(ang) * radius,
                        npcPos.Y,
                        npcPos.Z + math.sin(ang) * radius
                    )
                    local candidate = compute(p)
                    if candidate then
                        local d = (p - npcPos).Magnitude
                        if not bestD or d < bestD then
                            best, bestD = candidate, d
                            goal = p
                        end
                    end
                end
                if best then
                    break
                end
            end
            wps = best
        end
        state.shopPathGoal = goal
        if wps then
            state.shopPath = wps
        else
            state.shopPath = {}
            log("warn", "No walkable path to pickup point - trying prompt from here")
        end
        state.shopPathIndex = 2
        state.shopLastMove = nil
        state.shopPathBusy = false
    end)
end

local function beginShopSequence(rig)
    if state.shopPhase or not CFG.autoShop then
        return
    end
    exitFly()
    state.shopPhase = "Dismounting"
    state.shopStartedAt = os.clock()
    state.shopNpc = nil
    state.shopTargetPos = nil
    if state.order and typeof(state.order.TakePosition) == "Vector3" then
        -- TakePosition is often the cashier's side of the counter. Stand in
        -- front of it so the camera does not clip inside the counter.
        state.shopTargetPos = safeArrivePos(state.order.TakePosition, rig.root.Position)
        log("action", string.format("TakePosition target d=%.0f",
            flatDist(rig.root.Position, state.shopTargetPos)))
    end
    state.shopPath = nil
    state.shopPathGoal = nil
    state.shopWarned = false
    state.shopRetryAt = 0
    state.shopFinishAt = nil
    state.shopTalkAt = 0
    state.lastPromptName = nil
    state.promptHoldUntil = 0
    state.lastChoiceAt = 0
    state.shopTakenAt = 0
    state.shopCloseTried = false
    releaseKeys()
    -- A stray grocery/shop panel can block the handover; close it first.
    local gui = findRojekGui()
    local bridge = gui and gui:FindFirstChild("ClientBridge")
    if bridge and bridge:IsA("BindableFunction") then
        pcall(function()
            bridge:Invoke("CloseGameplayPanels")
        end)
    end
    log("action", "Merchant leg: dismounting to collect the order")
    task.spawn(function()
        invokeAction("DismountMotor", {})
    end)
    task.delay(0.8, function()
        if state.dead or not CFG.enabled then
            return
        end
        if state.shopPhase ~= "Dismounting" then
            return
        end
        local r = getRig()
        if r and r.seated then
            pcall(function()
                r.hum.Sit = false
                r.hum.Jump = true
            end)
        end
        if state.shopPhase == "Dismounting" then
            state.shopPhase = "Walking"
            state.shopNpcScanAt = 0
        end
    end)
end
local function holdPrompt(prompt)
    if not prompt or not prompt.Parent or not prompt.Enabled then
        return false
    end
    local now = os.clock()
    if now < (state.promptHoldUntil or 0) then
        return true
    end
    -- TAKE ORDER / handover prompts can have a real HoldDuration. The old
    -- fixed 0.2s release never filled the ring, so the prompt never fired.
    -- Keep a minimum hold too: some prompts report 0 but still animate.
    local hold = math.max(tonumber(prompt.HoldDuration) or 0, CFG.promptHoldMin or 1.2)
    pcall(function()
        -- Prompts default to camera line-of-sight; the camera can be behind
        -- the player at a counter, so disable it locally before holding.
        prompt.RequiresLineOfSight = false
        -- Also allow triggering from a little farther if the counter blocks
        -- the exact stand point.
        local maxDist = tonumber(prompt.MaxActivationDistance) or 10
        if maxDist < 25 then
            prompt.MaxActivationDistance = 25
        end
    end)
    if state.lastPromptName ~= tostring(prompt.ActionText) then
        state.lastPromptName = tostring(prompt.ActionText)
        log("action", string.format("Holding prompt %s (%.1fs)",
            tostring(prompt.ActionText or "?"), hold))
    end
    state.promptHoldUntil = now + math.max(hold + 0.3, 0.4)
    pcall(function()
        prompt:InputHoldBegin()
        task.delay(math.max(hold + 0.15, 0.25), function()
            pcall(function()
                prompt:InputHoldEnd()
            end)
        end)
    end)
    return true
end

local function triggerHandoverPrompt(npc)
    if not npc or not npc.Parent then
        return false
    end
    for _, inst in ipairs(npc:GetDescendants()) do
        if inst:IsA("ProximityPrompt") and inst.Enabled then
            local text = (tostring(inst.ActionText) .. " " .. tostring(inst.ObjectText)):lower()
            local shopPrompt = text:find("shop", 1, true) or text:find("buy", 1, true)
                or text:find("beli", 1, true) or text:find("store", 1, true)
                or text:find("toko", 1, true)
            local handover = text:find("take", 1, true) or text:find("ambil", 1, true)
                or text:find("order", 1, true) or text:find("pesanan", 1, true)
                or text:find("serah", 1, true) or text:find("pickup", 1, true)
                or text:find("jemput", 1, true) or text:find("paket", 1, true)
                or text:find("barang", 1, true) or text:find("greet", 1, true)
                or text:find("sapa", 1, true) or text:find("deliver", 1, true)
                or text:find("antar", 1, true) or text:find("kirim", 1, true)
                or text:find("dropoff", 1, true) or text:find("claim", 1, true)
                or text:find("klaim", 1, true) or text:find("bonus", 1, true)
            if handover and not shopPrompt then
                return holdPrompt(inst)
            end
        end
    end
    return false
end

local function promptPosition(prompt)
    local node = prompt and prompt.Parent
    if not node then
        return nil
    end
    if node:IsA("BasePart") then
        return node.Position
    end
    if node:IsA("Attachment") then
        return node.WorldPosition
    end
    local part = node:FindFirstChildWhichIsA("BasePart", true)
    return part and part.Position or nil
end

local function triggerNearbyHandoverPrompt(rig)
    if not rig or not rig.root then
        return false
    end
    local runtime = workspace:FindFirstChild("RojekRuntime")
    if not runtime then
        return false
    end
    local pos = rig.root.Position
    local best, bestD = nil, nil
    for _, inst in ipairs(runtime:GetDescendants()) do
        if inst:IsA("ProximityPrompt") and inst.Enabled then
            local text = (tostring(inst.ActionText) .. " " .. tostring(inst.ObjectText)):lower()
            local shopPrompt = text:find("shop", 1, true) or text:find("buy", 1, true)
                or text:find("beli", 1, true) or text:find("store", 1, true)
                or text:find("toko", 1, true)
            local handover = text:find("take", 1, true) or text:find("ambil", 1, true)
                or text:find("order", 1, true) or text:find("pesanan", 1, true)
                or text:find("serah", 1, true) or text:find("pickup", 1, true)
                or text:find("jemput", 1, true) or text:find("paket", 1, true)
                or text:find("barang", 1, true) or text:find("greet", 1, true)
                or text:find("sapa", 1, true) or text:find("deliver", 1, true)
                or text:find("antar", 1, true) or text:find("kirim", 1, true)
                or text:find("dropoff", 1, true) or text:find("claim", 1, true)
                or text:find("klaim", 1, true) or text:find("bonus", 1, true)
            if handover and not shopPrompt then
                local p = promptPosition(inst)
                if p then
                    local d = (p - pos).Magnitude
                    if d <= 20 and (not bestD or d < bestD) then
                        best, bestD = inst, d
                    end
                end
            end
        end
    end
    if not best then
        return false
    end
    return holdPrompt(best)
end

local function updateAirdrop(rig)
    local now = os.clock()
    if not CFG.collectAirdrop or (now - state.airdropAnnouncedAt > 240) then
        state.airdropBusy = false
        state.airdropPending = false
        state.airdropPos = nil
        if rig and rig.hum then
            pcall(function()
                rig.hum.PlatformStand = false
            end)
        end
        return
    end
    if not state.airdropPos then
        if CFG.airdropDebug then
            log("warn", "Airdrop: no position found - skipping")
        end
        state.airdropBusy = false
        state.airdropPending = false
        return
    end
    if rig.seated then
        warpDismount(rig)
        return
    end
    pcall(function()
        rig.hum.PlatformStand = true
    end)

    local pos = rig.root.Position
    local d = flatDist(pos, state.airdropPos)
    if d <= 8 then
        if not state.airdropReachedAt then
            state.airdropReachedAt = now
            if CFG.airdropDebug then
                log("action", "Airdrop: arrived, collecting")
            end
        end
        pcall(function()
            rig.hum:MoveTo(rig.root.Position)
        end)
        if now >= state.airdropNextAt then
            state.airdropNextAt = now + 1.5
            triggerNearbyHandoverPrompt(rig)
        end
        if now - state.airdropReachedAt > 6 then
            if CFG.airdropDebug then
                log("action", "Airdrop: collection window done")
            end
            state.airdropBusy = false
            state.airdropPending = false
            state.airdropPos = nil
            state.airdropReachedAt = nil
            pcall(function()
                rig.hum.PlatformStand = false
            end)
        end
        return
    end

    if now < state.airdropNextAt then
        return
    end
    state.airdropNextAt = now + 0.35
    local dir = flatDir(pos, state.airdropPos)
    if dir.Magnitude < 0.01 then
        return
    end
    local step = math.min(d, 60)
    local newPos = pos + dir * step
    local gy = groundYAt(newPos.X, newPos.Z, state.airdropPos.Y)
    if gy then
        newPos = Vector3.new(newPos.X, gy + 3, newPos.Z)
    end
    rig.root.CFrame = CFrame.lookAt(newPos, newPos + dir)
    pcall(function()
        rig.root.AssemblyLinearVelocity = Vector3.zero
        rig.root.AssemblyAngularVelocity = Vector3.zero
    end)
end

function updateShop(rig)
    if not state.shopPhase then
        return
    end
    local now = os.clock()

    if state.shopFinishAt and now >= state.shopFinishAt then
        state.shopPhase = nil
        state.shopFinishAt = nil
        state.shopPath = nil
        state.shopPathGoal = nil
        state.shopNpc = nil
        state.shopTargetPos = nil
        state.shopTakenFor = nil
        state.nextMountAt = 0
        state.spawnAttempts = 0
        log("action", "Shop pickup complete - remounting")
        return
    end

    if state.shopPhase == "Dismounting" then
        if now - state.shopStartedAt > 1.0 then
            state.shopPhase = "Walking"
        end
        return
    end
    if state.shopPhase == "Finishing" then
        return
    end
    if state.shopPhase == "Talking" then
        if state.shopTalkAt == 0 then
            state.shopTalkAt = now
        end
        local npc = state.shopNpc
        local npcPos = state.shopTargetPos or state.shopPathGoal or (npc and instancePos(npc))
        local facePos = (npc and instancePos(npc))
            or (state.order and state.order.TakePosition) or npcPos
        if facePos then
            facePosition(rig, facePos)
        end
        if npcPos then
            local d = (rig.root.Position - npcPos).Magnitude
            if d > 3.5 then
                rig.hum:MoveTo(npcPos)
            end
            -- Pathfinding sometimes parks across the street. If the marker is
            -- still >8 studs away after 2s, close the remaining gap and hold
            -- the prompt from the actual TakePosition.
            if d > 8 and now - state.shopTalkAt > 2 and not state.shopCloseTried then
                state.shopCloseTried = true
                local gy = groundYAt(npcPos.X, npcPos.Z, npcPos.Y)
                local p = Vector3.new(npcPos.X, gy and gy + 3 or npcPos.Y, npcPos.Z)
                pcall(function()
                    rig.root.CFrame = CFrame.lookAt(p, p + rig.root.CFrame.LookVector)
                end)
                log("info", "Closed shop gap to pickup point")
            end
        end
        -- Only trigger a handover prompt. The cashier also exposes a shop/buy
        -- prompt; holding that opens the grocery UI instead of the order.
        if now >= state.shopPromptAt and now >= state.pickupNotReadyUntil then
            state.shopPromptAt = now + 1.5
            if not triggerNearbyHandoverPrompt(rig) and npc then
                triggerHandoverPrompt(npc)
            end
        end
        if now - state.shopTalkAt > 12 and not state.shopWarned then
            state.shopWarned = true
            log("warn", "No handover dialogue after 12s - waiting for the order")
        end
        return
    end

    if not rig then
        return
    end
    if rig.seated then
        if now - state.shopRetryAt > 1.5 then
            state.shopRetryAt = now
            pcall(function()
                rig.hum.Sit = false
                rig.hum.Jump = true
            end)
        end
        return
    end

    if now >= state.shopNpcScanAt then
        state.shopNpcScanAt = now + 3
        local npc = findShopNpc()
        if npc then
            state.shopNpc = npc
            state.shopWarned = false
            state.shopLastMove = nil
        elseif not state.shopWarned and now - state.shopStartedAt > 12 then
            state.shopWarned = true
            log("warn", "No ShopStaff cashier found - waiting for dialogue")
        end
    end

    local npc = state.shopNpc
    if not state.shopTargetPos and (not npc or not npc.Parent) then
        return
    end
    local npcPos = state.shopTargetPos or instancePos(npc)
    if not npcPos then
        return
    end
    local goalPos = state.shopPathGoal or npcPos
    local d = (rig.root.Position - goalPos).Magnitude

    -- Try the handover prompt even while walking; the target may be behind a
    -- wall and the prompt can still be activated within 25 studs.
    if now >= state.shopPromptAt and now >= state.pickupNotReadyUntil then
        state.shopPromptAt = now + 1.5
        if not triggerNearbyHandoverPrompt(rig) and npc then
            triggerHandoverPrompt(npc)
        end
    end

    if d <= 10 then
        state.shopPhase = "Talking"
        state.shopTalkAt = now
        state.shopPromptAt = 0
        state.shopWarned = false
        pcall(function()
            rig.hum:MoveTo(rig.root.Position)
        end)
        log("action", state.shopTargetPos
            and "At pickup point - waiting for handover dialogue"
            or "At cashier - waiting for handover dialogue")
        log("info", "Handover npc=" .. tostring(npc and npc:GetFullName() or "none"))
        return
    end

    if now >= state.shopPathAt then
        requestShopPath(rig, npcPos)
    end
    local wps = state.shopPath
    if type(wps) == "table" and #wps > 0 then
        local idx = math.clamp(state.shopPathIndex, 1, #wps)
        local wp = wps[idx]
        while wp and (rig.root.Position - wp.Position).Magnitude <= 3.5 and idx < #wps do
            idx = idx + 1
            wp = wps[idx]
        end
        state.shopPathIndex = idx
        if wp then
            if not state.shopLastMove or (state.shopLastMove - wp.Position).Magnitude > 1 then
                state.shopLastMove = wp.Position
                rig.hum:MoveTo(wp.Position)
            end
        end
    end
end

-- ================================================================
-- Driving
-- ================================================================
local function autoCandidateStep(mode)
    if mode == "Keyboard" then
        return "Seat"
    elseif mode == "Seat" then
        return "Velocity"
    elseif mode == "Velocity" then
        return "CFrame"
    elseif mode == "CFrame" then
        return "Teleport"
    elseif mode == "Teleport" then
        return "Fly"
    end
    return nil
end

function driveTick(dt, rig)
    if not CFG.autoDrive or CFG.driverMode == "None" or state.arrived then
        return
    end
    if not state.order then
        state.driveReason = "no order"
        return
    end
    if state.jobState == "OfferPending" and state.acceptedOrderId ~= tostring(state.order.OrderId) then
        state.driveReason = "offer not accepted yet"
        return
    end
    local wps = state.waypoints
    if type(wps) ~= "table" or #wps == 0 then
        state.driveReason = "no route from server yet"
        return
    end

    local now = os.clock()
    if state.probeOrderId ~= tostring(state.order.OrderId) then
        state.probeOrderId = tostring(state.order.OrderId)
        log("info", string.format(
            "Drive probe: seat=%s root=%s anchored=%s owner=%s mode=%s",
            rig.seat and rig.seat:GetFullName() or "none",
            rig.root and rig.root.Name or "none",
            tostring(rig.root and rig.root.Anchored),
            rootOwnerName(rig.root),
            CFG.driverMode
        ))
    end

    local pos = rig.root.Position
    local idx = math.clamp(state.wpIndex or 1, 1, #wps)
    local target = wps[idx]
    local d = flatDist(pos, target)
    while d <= CFG.waypointRadius and idx < #wps do
        idx = idx + 1
        target = wps[idx]
        d = flatDist(pos, target)
    end
    state.wpIndex = idx

    local isFinal = (idx == #wps)
    -- The last path waypoint can sit a few studs off the actual door/marker.
    -- Prefer the route's TargetPosition for the final approach.
    if isFinal and state.routeTargetPos then
        target = state.routeTargetPos
        d = flatDist(pos, target)
    end
    local arriveDist = CFG.arriveRadius
    if isFinal and not rig.seated then
        -- On foot (Fly/Teleport/Humanoid) the marker can sit across a curb;
        -- snap from a slightly wider radius instead of stopping short.
        arriveDist = math.max(arriveDist, 12)
    end
    if isFinal and d <= arriveDist then
        -- Do not stand inside the door/wall. Park a few studs in front of
        -- the exact marker, on the side we approached from.
        state.arrivePos = nil
        if not rig.seated and rig.root then
            local p = rig.root.Position
            local approach = flatDir(p, target)
            if approach.Magnitude < 0.01 and idx > 1 then
                approach = flatDir(wps[idx - 1], target)
            end
            local snap = safeArrivePos(target, p)
            state.arrivePos = snap
            local look = approach.Magnitude > 0.01 and approach or rig.root.CFrame.LookVector
            pcall(function()
                rig.root.CFrame = CFrame.lookAt(snap, snap + look)
            end)
        end
        state.arrived = true
        state.arrivedAt = now
        state.stuckSince = nil
        state.driveReason = "arrived at " .. tostring(state.routeTargetName or "target")
        stopMotion(rig)
        -- Allow the next mount tick to recall/spawn the bike at this target
        -- (needed for Rojek pickups after flying there on foot).
        state.nextMountAt = 0
        state.spawnAttempts = 0
        state.mountWarned = false
        log("action", "Arrived at " .. tostring(state.routeTargetName or "target") ..
            (describeLeg(state.route) ~= "" and (" (" .. describeLeg(state.route) .. ")") or "") ..
            string.format("  d=%.1f target=%s", d, tostring(state.routeTargetPos)))
        if isMerchantRoute(state.route) then
            beginShopSequence(rig)
        end
        return
    end

    local aim = Vector3.new(target.X, pos.Y, target.Z)
    local delta = aim - pos
    delta = Vector3.new(delta.X, 0, delta.Z)
    local dist = delta.Magnitude
    if dist < 0.05 then
        return
    end
    local dir = delta.Unit

    local desiredSpeed = CFG.speed
    if isFinal then
        desiredSpeed = math.min(desiredSpeed, math.max(10, dist * 1.4))
    end
    if idx < #wps then
        local a = flatDir(pos, target)
        local b = flatDir(target, wps[idx + 1])
        if a:Dot(b) < 0.35 then
            desiredSpeed = math.min(desiredSpeed, 24)
        end
    end

    -- Auto driver selection: Seat -> Velocity -> CFrame -> Teleport -> Fly,
    -- locked once a mode actually moves.
    local mode = CFG.driverMode
    local autoSelecting = (CFG.driverMode == "Auto" and not state.autoPick)
    if mode == "Auto" then
        if state.autoPick then
            mode = state.autoPick
        elseif not rig.seated and (state.autoCandidate == "Teleport" or state.autoCandidate == "Fly") then
            -- These modes unseat first; keep using them instead of dropping
            -- back to Humanoid as soon as the character leaves the bike.
            mode = state.autoCandidate
        elseif rig.seated then
            if not state.autoCandidate then
                local preferred = "Seat"
                if UserInputService.KeyboardEnabled then
                    preferred = "Keyboard"
                end
                state.autoCandidate = (rig.seat and rig.seat:IsA("VehicleSeat")) and preferred or "Velocity"
                state.autoCheckAt = now + 2
                state.autoSamplePos = rig.root.Position
                state.autoSampleWp = state.wpIndex
                log("info", "Auto drive: trying " .. state.autoCandidate)
            elseif now >= state.autoCheckAt then
                local moved = state.autoSamplePos and flatDist(state.autoSamplePos, rig.root.Position) or 0
                local advanced = (state.wpIndex or 0) ~= (state.autoSampleWp or 0)
                if moved >= 2.5 or advanced then
                    state.autoPick = state.autoCandidate
                    log("action", "Auto drive locked: " .. state.autoPick)
                else
                    local nextMode = autoCandidateStep(state.autoCandidate)
                    if nextMode then
                        log("warn", "Auto drive: no movement on " .. state.autoCandidate .. ", trying " .. nextMode)
                        if state.autoCandidate == "Keyboard" then
                            releaseKeys()
                        end
                        state.autoCandidate = nextMode
                        state.autoCheckAt = now + 2
                        state.autoSamplePos = rig.root.Position
                        state.autoSampleWp = state.wpIndex
                        state.stuckSince = nil
                        state.reverseUntil = 0
                        clearAlign()
                    else
                        state.autoPick = state.autoCandidate
                        log("warn", "Auto drive: no mode confirmed for " .. tostring(state.autoCandidate))
                    end
                end
            end
            mode = state.autoCandidate
        else
            mode = "Humanoid"
        end
    end

    if now < state.reverseUntil then
        if rig.seated then
            setVelocity(rig, -dir, 10, dt)
        elseif rig.hum then
            rig.hum:MoveTo(pos - dir * 8)
        end
        return
    end

    if mode == "Teleport" then
        state.driveReason = string.format("Teleport wp %d/%d d=%.0f v=%.0f",
            idx, #wps, d, math.max(tonumber(CFG.teleportSpeed) or 170, 1))
        teleportDrive(rig, target, dir)
    elseif mode == "Fly" then
        state.driveReason = string.format("Fly wp %d/%d d=%.0f", idx, #wps, d)
        flyDrive(dt, rig, dir, dist)
    elseif not rig.seated then
        state.driveReason = "on foot -> " .. mode
        if rig.hum then
            rig.hum:MoveTo(aim)
        end
    elseif mode == "Keyboard" then
        state.driveReason = string.format("Keyboard wp %d/%d d=%.0f", idx, #wps, d)
        keyDrive(rig, dir)
    elseif mode == "Seat" then
        state.driveReason = string.format("Seat wp %d/%d d=%.0f", idx, #wps, d)
        if rig.seat and rig.seat:IsA("VehicleSeat") then
            steerSeat(rig.seat, dir, desiredSpeed)
        else
            setVelocity(rig, dir, desiredSpeed, dt)
        end
    elseif mode == "CFrame" then
        state.driveReason = string.format("CFrame wp %d/%d d=%.0f", idx, #wps, d)
        cframeDrive(rig, dir, desiredSpeed, dt)
    elseif mode == "Humanoid" then
        state.driveReason = string.format("Humanoid wp %d/%d d=%.0f", idx, #wps, d)
        if rig.hum then
            rig.hum:MoveTo(aim)
        end
    else
        state.driveReason = string.format("Velocity wp %d/%d d=%.0f", idx, #wps, d)
        applyAlign(rig, dir)
        setVelocity(rig, dir, desiredSpeed, dt)
    end

    -- Stuck detection (not meaningful for CFrame/Keyboard/Fly or while Auto is testing modes).
    if rig.seated and mode ~= "CFrame" and mode ~= "Keyboard" and mode ~= "Fly" and not autoSelecting then
        local v = rig.root.AssemblyLinearVelocity
        local horiz = math.sqrt(v.X * v.X + v.Z * v.Z)
        if horiz < 2.5 and desiredSpeed > 5 then
            state.stuckSince = state.stuckSince or now
            if now - state.stuckSince > 2.5 then
                state.stuckSince = nil
                state.reverseUntil = now + 0.7
                log("warn", "Stuck - reversing")
            end
        else
            state.stuckSince = nil
        end
    end

    if CFG.debug and now >= state.debugAt then
        state.debugAt = now + 2
        local v = rig.root.AssemblyLinearVelocity
        local horiz = math.sqrt(v.X * v.X + v.Z * v.Z)
        log("info", string.format(
            "Drive[%s] wp %d/%d d=%.0f vel=%.1f seat=%s anchored=%s",
            tostring(mode),
            idx,
            #wps,
            d,
            horiz,
            tostring(rig.seated),
            tostring(rig.root.Anchored)
        ))
    end
end

-- ================================================================
-- Status panel
-- ================================================================
function updateStatus()
    if state.dead then
        return
    end
    local rig = getRig()
    local speed = 0
    if rig and rig.root then
        local v = rig.root.AssemblyLinearVelocity
        speed = math.sqrt(v.X * v.X + v.Z * v.Z)
    end

    local label, color
    if not CFG.enabled then
        label, color = "PAUSED", C.muted
    elseif state.shopPhase then
        label, color = "SHOP - " .. state.shopPhase:upper(), C.warn
    elseif state.jobState == "OfferPending" then
        label, color = "OFFER PENDING", C.warn
    elseif state.jobState == "ToPickup" then
        label, color = state.arrived and "WAITING AT PICKUP" or "EN ROUTE - PICKUP", C.accent
    elseif state.jobState == "ToDropoff" then
        label, color = state.arrived and "WAITING AT DROPOFF" or "EN ROUTE - DROPOFF", C.accent
    elseif state.jobState == "Idle" or state.jobState == "None" then
        label, color = "WAITING FOR OFFER", C.info
    else
        label, color = tostring(state.jobState):gsub("_", " "):upper(), C.accent
    end

    stateLabel.Text = "<font color='#" .. hex(color) .. "'>o</font>  " .. esc(label)
    subtitle.Text = "v0.4  *  " .. label:lower() .. (CFG.dryRun and "  *  dry-run" or "")

    local wpTotal = #state.waypoints
    local left = 0
    if rig and wpTotal > 0 then
        left = remainingDistance(rig.root.Position, state.waypoints, state.wpIndex)
    end

    metaLabel.Text = table.concat({
        kv("Job", state.jobState),
        kv("Svc", (state.service or "-") .. (state.twoLeg and "+" or "")),
        kv("Avail", state.availability),
        kv("Seat", rig and rig.seated and "yes" or "no"),
        kv("Spd", string.format("%.0f", speed)),
    }, "  ")

    targetLabel.Text = table.concat({
        kv("Target", state.routeTargetName or "-"),
        kv("Leg", describeLeg(state.route) ~= "" and describeLeg(state.route) or "-"),
        kv("Left", string.format("%.0f", left) .. " st"),
        kv("WP", string.format("%d/%d", math.min(state.wpIndex or 0, wpTotal), wpTotal)),
    }, "  ")

    local r = state.lastReward
    rewardLabel.Text = table.concat({
        kv("Reward", r
            and (string.format("Rp %s (x2 %s)", commas(r.Amount or 0), commas(r.DoublePayAmount or 0))
                .. (r.Perfect and " perf" or ""))
            or "-"),
        kv("Done", tostring(state.completed or 0)),
    }, "  ")

    driveLabel.Text = kv("Drive", state.driveReason or "-")

    local mode = CFG.driverMode
    if mode == "Auto" then
        mode = state.autoPick or state.autoCandidate or "Auto"
    end
    local anchored = rig and rig.root and tostring(rig.root.Anchored) or "-"
    local owner = rig and rig.root and rootOwnerName(rig.root) or "-"
    diagLabel.Text = table.concat({
        kv("seat", rig and rig.seated and "yes" or "no") .. "  " .. kv("mode", mode) .. "  " .. kv("anch", anchored),
        kv("wp", string.format("%d/%d", math.min(state.wpIndex or 0, wpTotal), wpTotal)) .. "  " ..
            kv("left", string.format("%.0f", left)) .. "  " .. kv("vel", string.format("%.1f", speed)),
        kv("owner", owner) .. "  " .. kv("shop", state.shopPhase or "-") .. "  " ..
            kv("afk", tostring(state.antiAfkCount or 0)),
    }, "\n")
end

-- ================================================================
-- Hooks
-- ================================================================
log("info", "Resolving remotes...")
local remotesOk = resolveRemotes()
if not remotesOk then
    log("warn", "Some remotes are unavailable - check the game/place.")
end

if R.StateSync then
    on(R.StateSync.OnClientEvent, function(payload)
        applyState(payload)
    end)
end
if R.RouteUpdate then
    on(R.RouteUpdate.OnClientEvent, function(payload)
        setRoute(payload)
    end)
end
if R.Dialogue then
    on(R.Dialogue.OnClientEvent, function(payload)
        handleDialogue(payload)
    end)
end
if R.RewardFx then
    on(R.RewardFx.OnClientEvent, function(payload)
        handleReward(payload)
    end)
end
if R.Notification then
    on(R.Notification.OnClientEvent, function(payload)
        if type(payload) == "table" and payload.Message then
            local msg = tostring(payload.Message)
            log("info", "Notif: " .. msg)
            local lower = msg:lower()
            if lower:find("siap", 1, true) or lower:find("ready", 1, true)
                or lower:find("diambil", 1, true) then
                -- Order is ready: resume prompt scans immediately.
                state.pickupNotReadyUntil = 0
                state.pickupPromptAt = 0
                state.lastDialogueKey = nil
            end
            local kind = tostring(payload.Kind or ""):lower()
            local announced = lower:find("muncul", 1, true)
                or lower:find("appeared", 1, true)
                or lower:find("incoming", 1, true)
                or lower:find("cek peta", 1, true)
            local isBonus = kind ~= "success" and announced
                and (lower:find("paket bonus", 1, true)
                    or lower:find("airdrop", 1, true)
                    or lower:find("bonus package", 1, true)
                    or lower:find("paket hadiah", 1, true))
            if isBonus then
                local area = msg:match("[Dd]i%s+([^!%.]+)")
                if area then
                    area = area:gsub("%s+$", "")
                end
                state.airdropPending = true
                state.airdropAnnouncedAt = os.clock()
                state.airdropArea = area
                state.airdropPos = firstVector(payload) or findAirdropWorldPos(area)
                if CFG.airdropDebug then
                    log("action", "Airdrop queued: " .. tostring(state.airdropPos) ..
                        (area and (" area=" .. area) or ""))
                end
                dumpAirdropInfo(payload)

                -- The bonus model can spawn just after the toast. Diff the
                -- workspace for 3s and log anything new.
                if CFG.airdropDebug then
                    state.airdropBaseline = {}
                    for _, inst in ipairs(workspace:GetDescendants()) do
                        state.airdropBaseline[inst] = true
                    end
                    task.delay(3, function()
                        if not state.airdropBaseline then
                            return
                        end
                        local shown = 0
                        for _, inst in ipairs(workspace:GetDescendants()) do
                            if not state.airdropBaseline[inst]
                                and (inst:IsA("Model") or inst:IsA("BasePart")
                                    or inst:IsA("BillboardGui") or inst:IsA("Beam")) then
                                if shown < 20 then
                                    shown = shown + 1
                                    log("info", "Airdrop new world object: " .. inst:GetFullName() ..
                                        " @ " .. tostring(instancePos(inst)))
                                end
                            end
                        end
                        state.airdropBaseline = nil
                    end)
                end
            end
        end
    end)
end

-- ================================================================
-- Initial state + main loop
-- ================================================================
function pullInitialState()
    if not R.GetInitialState or state.pulling then
        return
    end
    state.pulling = true
    task.spawn(function()
        local ok, res = pcall(function()
            return R.GetInitialState:InvokeServer()
        end)
        state.pulling = false
        if ok and type(res) == "table" then
            state.initialLoaded = true
            applyState(res)
            log("info", "Initial state loaded")
        else
            log("warn", "GetInitialState failed: " .. tostring(res))
        end
    end)
end

local mountAcc = 0
local uiAcc = 0

on(RunService.Heartbeat, function(dt)
    uiAcc = uiAcc + dt
    if uiAcc >= 0.25 then
        uiAcc = 0
        updateStatus()
    end

    -- Release synthetic movement keys if the keyboard driver stopped
    -- producing frames (pause, arrival, mode switch, respawn, error).
    if os.clock() - (state.lastKeyDriveAt or 0) > 0.35 then
        releaseKeys()
    end

    -- The stock tab works even while Master is off; manual buy/sell are
    -- user-driven and the limit-buy tick is gated below by Master.
    if state.leftTab == "stock" and state.refreshStockView then
        state.refreshStockView(false)
    end

    if not CFG.enabled then
        return
    end

    if CFG.exchangeAuto or CFG.exchangeAutoDeposit or CFG.exchangeLimitArmed then
        exchangeTick()
    end

    if CFG.freeBox and not state.order and not state.airdropBusy
        and not state.airdropPending and not state.pulling
        and (state.jobState == "Idle" or state.jobState == "None"
            or state.jobState == "Completed") then
        checkFreeBox()
    end

    if CFG.autoOnline and not CFG.dryRun then
        ensureOnline(false)
    end

    local rig = getRig()
    if not rig then
        state.seated = false
        return
    end
    state.seated = rig.seated

    -- Keep the ragdoll pose pinned every frame; teleport hops are 0.35s apart
    -- and physics would otherwise flop the limbs between hops.
    if state.flyActive then
        reapplyWarpPose()
    end

    -- Collect a queued bonus package only between orders. The order is
    -- cleared on reward; then we leave the normal route and warp to it.
    if state.airdropPending and not state.airdropBusy and not state.order then
        if os.clock() - state.airdropAnnouncedAt <= 240 then
            if not state.airdropPos then
                state.airdropPos = findAirdropWorldPos(state.airdropArea)
            end
            state.airdropPending = false
            state.airdropBusy = true
            state.airdropStartAt = os.clock()
            state.airdropNextAt = 0
            state.airdropReachedAt = nil
            if CFG.airdropDebug then
                log("action", "Airdrop: heading to " .. tostring(state.airdropPos or "unknown"))
            end
        else
            state.airdropPending = false
            if CFG.airdropDebug then
                log("info", "Airdrop expired")
            end
        end
    end
    if state.airdropBusy then
        updateAirdrop(rig)
        return
    end

    -- If a take choice was sent but the job still hasn't advanced after 8s,
    -- clear the guard and let the shop/prompt cycle try again.
    if state.shopTakenFor and state.shopTakenAt > 0
        and os.clock() - state.shopTakenAt > 8
        and (state.jobState == "AtPickup" or state.jobState == "PickupProcessing")
        and not state.shopPhase then
        log("warn", "Take not confirmed - retrying handover")
        state.shopTakenFor = nil
        state.shopTakenAt = 0
        state.lastDialogueKey = nil
        state.lastChoiceAt = 0
        state.pickupNotReadyUntil = 0
        state.pickupPromptAt = 0
    end

    local shopActive = state.shopPhase ~= nil
    if shopActive then
        updateShop(rig)
    end

    -- Loaded mid-job at AtPickup: driveTick never runs, so the merchant shop
    -- sequence never starts. Kick it off from the heartbeat, but do not
    -- restart it after a take while the server is still sending the next leg.
    local shopKey = state.order
        and (tostring(state.order.OrderId or "") .. "|" .. tostring(state.routeTargetId or ""))
        or nil
    if not state.shopPhase and state.arrived and CFG.autoShop
        and (state.jobState == "AtPickup" or state.jobState == "PickupProcessing")
        and isMerchantRoute(state.route)
        and (not shopKey or state.shopTakenFor ~= shopKey) then
        beginShopSequence(rig)
    end

    local warpWanted = (CFG.driverMode == "Fly" or CFG.driverMode == "Teleport")
        or (state.autoPick == "Fly" or state.autoPick == "Teleport")
        or (state.autoCandidate == "Fly" or state.autoCandidate == "Teleport")
    -- Rosend/Rofood/Romart pickups are on foot (package/counter). Only a
    -- Rojek passenger pickup needs the bike. At dropoffs always stay on foot.
    local waitOnFoot = (state.jobState == "AtPickup" or state.jobState == "PickupProcessing")
        and state.service ~= "Rojek"
    local stayOnFoot = (state.jobState == "AtDropoff")
        or waitOnFoot
        or (state.arrived and state.jobState == "ToPickup" and state.service ~= "Rojek")
    if stayOnFoot and rig.seated then
        releaseKeys()
        pcall(function()
            rig.hum.Sit = false
            rig.hum.Jump = true
        end)
    end
    -- Suppress Auto Mount only while warping. Once arrived, let it run so a
    -- bike is spawned/recalled at the destination for passenger pickups.
    local warpActive = warpWanted and not state.arrived
    if not rig.seated and CFG.autoMount and not warpWanted and not state.shopPhase
        and not warpActive and not stayOnFoot then
        mountAcc = mountAcc + dt
        if mountAcc >= 0.5 then
            mountAcc = 0
            tryMount()
        end
    end

    if state.shopPhase then
        return
    end

    -- Pickups without a shop counter (Rosend sender house, Rojek passenger)
    -- just need the nearby handover/greet prompt. Do not pathfind away.
    if state.arrived and (state.jobState == "ToPickup"
        or state.jobState == "ToDropoff"
        or state.jobState == "PickupProcessing"
        or state.jobState == "AtPickup"
        or state.jobState == "AtDropoff") then
        local now = os.clock()
        if now >= state.pickupPromptAt and now >= state.pickupNotReadyUntil then
            state.pickupPromptAt = now + 2
            local npc = findShopNpc()
            local p = npc and instancePos(npc)
            local facePos = state.routeTargetPos
            if p and (p - rig.root.Position).Magnitude <= 40 then
                facePos = p
            end
            if facePos then
                facePosition(rig, facePos)
            end
            if not triggerNearbyHandoverPrompt(rig) then
                if p and (p - rig.root.Position).Magnitude <= 20 then
                    triggerHandoverPrompt(npc)
                end
            end
        end
    end

    if CFG.autoDrive and CFG.driverMode ~= "None" then
        if state.arrived then
            -- Descend from warp hover and hold the exact marker on the ground.
            local aim = state.arrivePos or state.routeTargetPos
            if not rig.seated and aim then
                if state.flyActive then
                    exitFly()
                end
                local pos = rig.root.Position
                local gy = groundYAt(aim.X, aim.Z, aim.Y)
                local y = gy and (gy + 3) or pos.Y
                local snap = Vector3.new(aim.X, y, aim.Z)
                if flatDist(pos, snap) > 1 or math.abs(pos.Y - y) > 1 then
                    pcall(function()
                        rig.root.CFrame = CFrame.lookAt(snap, snap + rig.root.CFrame.LookVector)
                    end)
                end
            end
            -- Do not cancel a mount walk with an on-foot MoveTo.
            if rig.seated or not CFG.autoMount then
                stopMotion(rig)
            end
        else
            driveTick(dt, rig)
        end
    end
end)

on(UserInputService.InputBegan, function(input, gameProcessed)
    if gameProcessed then
        return
    end
    if input.KeyCode == Enum.KeyCode.RightShift then
        setMinimized(not minimized)
    end
end)

-- ================================================================
-- Teardown
-- ================================================================
function destroy()
    CFG.enabled = false
    state.dead = true
    exitFly()
    releaseKeys()
    local rig = getRig()
    if rig then
        stopMotion(rig)
    end
    clearAlign()
    for i = 1, #connections do
        pcall(function()
            connections[i]:Disconnect()
        end)
    end
    connections = {}
    if dragChangedConn then
        pcall(function()
            dragChangedConn:Disconnect()
        end)
    end
    if viewportConn then
        pcall(function()
            viewportConn:Disconnect()
        end)
    end
    if currentCameraConn then
        pcall(function()
            currentCameraConn:Disconnect()
        end)
    end
    if antiAfkConn then
        pcall(function()
            antiAfkConn:Disconnect()
        end)
        antiAfkConn = nil
    end
    if screen then
        pcall(function()
            screen:Destroy()
        end)
    end
    _G.RojekAuto = nil
end

local function inspectClientModule(name)
    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    local client = ps and ps:FindFirstChild("RojekClient")
    local mod = client and client:FindFirstChild(name)
    if not mod then
        log("warn", "Inspect " .. name .. ": module not found")
        return
    end
    local ok, res = pcall(require, mod)
    if not ok then
        log("warn", "Inspect " .. name .. ": " .. tostring(res))
        return
    end
    if type(res) ~= "table" then
        log("info", "Inspect " .. name .. ": " .. typeof(res))
        return
    end
    log("info", "Inspect " .. name .. ":")
    local shown = 0
    for k, v in pairs(res) do
        shown = shown + 1
        if shown <= 40 then
            log("info", string.format("  %s = %s", tostring(k), typeof(v)))
        end
    end
end

local function dumpPhoneButtons()
    local gui = findRojekGui()
    if not gui then
        log("warn", "DumpPhone: RojekGui not found - open the phone first")
        return
    end
    local count = 0
    for _, inst in ipairs(gui:GetDescendants()) do
        if inst:IsA("GuiButton") and inst.Visible then
            local text = inst:IsA("TextButton") and inst.Text or ""
            log("info", string.format(
                "%s | %q | %d,%d | %dx%d",
                inst:GetFullName(),
                text,
                inst.AbsolutePosition.X,
                inst.AbsolutePosition.Y,
                inst.AbsoluteSize.X,
                inst.AbsoluteSize.Y
            ))
            count = count + 1
            if count >= 40 then
                break
            end
        end
    end
    log("info", "DumpPhone: " .. count .. " visible buttons")
end

local function dumpPrompts()
    local rig = getRig()
    local pos = rig and rig.root.Position
    local count = 0
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("ProximityPrompt") then
            local p = promptPosition(inst)
            local d = p and pos and (p - pos).Magnitude or -1
            if d >= 0 and d <= 50 then
                log("info", string.format(
                    "%s | %q | %q | hold=%.2f | enabled=%s | d=%.0f",
                    inst:GetFullName(),
                    tostring(inst.ActionText),
                    tostring(inst.ObjectText),
                    tonumber(inst.HoldDuration) or 0,
                    tostring(inst.Enabled),
                    d
                ))
                count = count + 1
            end
        end
    end
    log("info", "DumpPrompts: " .. count .. " nearby prompts")
end

local function dumpValue(v, depth)
    depth = depth or 0
    if typeof(v) == "Vector3" then
        return tostring(v)
    end
    if type(v) ~= "table" or depth > 3 then
        return tostring(v)
    end
    local parts = {}
    local n = 0
    for k, val in pairs(v) do
        n = n + 1
        if n > 24 then
            parts[#parts + 1] = "..."
            break
        end
        parts[#parts + 1] = tostring(k) .. "=" .. dumpValue(val, depth + 1)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function dumpTableKeys(prefix, t, depth, max)    if type(t) ~= "table" or (depth or 0) > 2 then
        return
    end
    local n = 0
    for k, v in pairs(t) do
        n = n + 1
        if n > (max or 60) then
            break
        end
        local key = tostring(k)
        if typeof(v) == "Vector3" then
            log("info", prefix .. key .. " = " .. tostring(v))
        elseif type(v) == "table" then
            log("info", prefix .. key .. " = <table>")
        else
            log("info", prefix .. key .. " = " .. typeof(v) .. " " .. tostring(v))
        end
    end
end

local function dumpExchange()
    local rojek = ReplicatedStorage:FindFirstChild("Rojek")
    local remotes = rojek and rojek:FindFirstChild("Remotes")
    if remotes then
        for _, inst in ipairs(remotes:GetChildren()) do
            log("info", "Remote: " .. inst.Name .. " (" .. inst.ClassName .. ")")
        end
        local ce = remotes:FindFirstChild("CityExchange")
        if ce then
            local ok, snap = pcall(function()
                return ce:InvokeServer("Snapshot", nil)
            end)
            if ok then
                log("info", "CityExchange Snapshot:")
                dumpTableKeys("  ", snap, 0, 80)
                if type(snap) == "table" and type(snap.State) == "table" then
                    log("info", "CityExchange Snapshot.State:")
                    dumpTableKeys("  State.", snap.State, 1, 80)
                    local stocks = snap.State.Stocks
                    if type(stocks) == "table" then
                        local shown = 0
                        for k, stock in pairs(stocks) do
                            if type(stock) == "table" then
                                shown = shown + 1
                                log("info", "  Stock " .. tostring(k) .. " fields:")
                                dumpTableKeys("    ", stock, 1, 25)
                                local candles = stock.Candles
                                if type(candles) == "table" then
                                    local n = #candles
                                    log("info", "    Candles = " ..
                                        tostring(n > 0 and n or "map"))
                                    if n > 0 then
                                        for i = math.max(1, n - 4), n do
                                            log("info", "      " .. i .. " = " ..
                                                dumpValue(candles[i], 1))
                                        end
                                    else
                                        local cshown = 0
                                        for ci, cv in pairs(candles) do
                                            cshown = cshown + 1
                                            if cshown <= 5 then
                                                log("info", "      " .. tostring(ci) .. " = " ..
                                                    dumpValue(cv, 1))
                                            end
                                        end
                                    end
                                end
                                if shown >= 8 then
                                    break
                                end
                            end
                        end
                    end
                end
            else
                log("warn", "CityExchange Snapshot failed: " .. tostring(snap))
            end
        else
            log("warn", "CityExchange remote not found")
        end
    end
    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    local client = ps and ps:FindFirstChild("RojekClient")
    local mod = client and client:FindFirstChild("CityExchangeController")
    if mod then
        local ok, ctrl = pcall(require, mod)
        if ok and type(ctrl) == "table" then
            log("info", "CityExchangeController keys:")
            dumpTableKeys("  ", ctrl, 0, 100)
        else
            log("warn", "CityExchangeController require failed: " .. tostring(ctrl))
        end
    else
        log("warn", "CityExchangeController not found")
    end
end

local function hookExchange()
    local rojek = ReplicatedStorage:FindFirstChild("Rojek")
    local remotes = rojek and rojek:FindFirstChild("Remotes")
    local ce = remotes and remotes:FindFirstChild("CityExchange")
    if not ce then
        log("warn", "CityExchange remote not found")
        return
    end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then
        log("warn", "Executor has no hookmetamethod/getnamecallmethod")
        return
    end
    local old
    old = hookmetamethod(game, "__namecall", function(self, ...)
        if self == ce then
            local method = getnamecallmethod()
            if method == "InvokeServer" or method == "invokeServer" then
                local args = { ... }
                local parts = {}
                for i = 1, #args do
                    local v = args[i]
                    if type(v) == "table" then
                        parts[i] = dumpValue(v, 0)
                    else
                        parts[i] = tostring(v)
                    end
                end
                log("info", "CityExchange call: " .. table.concat(parts, ", "))
            end
        end
        return old(self, ...)
    end)
    log("info", "CityExchange hook installed - use the exchange UI now")
end

local function quoteExchange(args)
    local rojek = ReplicatedStorage:FindFirstChild("Rojek")
    local remotes = rojek and rojek:FindFirstChild("Remotes")
    local ce = remotes and remotes:FindFirstChild("CityExchange")
    if not ce then
        log("warn", "CityExchange remote not found")
        return false
    end
    local ok, res = pcall(function()
        return ce:InvokeServer("Quote", args or { Side = "deposit", Quantity = 1000 })
    end)
    if ok then
        log("info", "Quote -> " .. dumpValue(res, 0))
    else
        log("warn", "Quote failed: " .. tostring(res))
    end
    return ok, res
end

local function tradeExchange(quoteId)
    local rojek = ReplicatedStorage:FindFirstChild("Rojek")
    local remotes = rojek and rojek:FindFirstChild("Remotes")
    local ce = remotes and remotes:FindFirstChild("CityExchange")
    if not ce then
        log("warn", "CityExchange remote not found")
        return false
    end
    if type(quoteId) ~= "string" or quoteId == "" then
        log("warn", "TradeExchange needs a QuoteId")
        return false
    end
    local ok, res = pcall(function()
        return ce:InvokeServer("Trade", { QuoteId = quoteId })
    end)
    if ok then
        log("info", "Trade -> " .. dumpValue(res, 0))
    else
        log("warn", "Trade failed: " .. tostring(res))
    end
    return ok, res
end

local function quoteTrade(args, delay)
    local rojek = ReplicatedStorage:FindFirstChild("Rojek")
    local remotes = rojek and rojek:FindFirstChild("Remotes")
    local ce = remotes and remotes:FindFirstChild("CityExchange")
    if not ce then
        log("warn", "CityExchange remote not found")
        return false
    end
    args = args or { Side = "buy", Symbol = "ZYR/RKC", Quantity = 1 }
    local qok, qres = pcall(function()
        return ce:InvokeServer("Quote", args)
    end)
    if not qok then
        log("warn", "QuoteTrade quote failed: " .. tostring(qres))
        return false
    end
    if type(qres) ~= "table" or not qres.Ok or type(qres.Quote) ~= "table" then
        log("warn", "QuoteTrade rejected: " .. dumpValue(qres, 0))
        return false
    end
    local q = qres.Quote
    log("info", "QuoteTrade quote: " .. dumpValue(q, 0))
    if delay and delay > 0 then
        task.wait(delay)
    end
    if q.ExpiresAt and os.time() >= q.ExpiresAt then
        log("warn", "QuoteTrade: quote expired before trade")
        return false
    end
    local tok, tres = pcall(function()
        return ce:InvokeServer("Trade", { QuoteId = q.Id })
    end)
    if tok then
        log("info", "QuoteTrade trade: " .. dumpValue(tres, 0))
    else
        log("warn", "QuoteTrade trade failed: " .. tostring(tres))
    end
    return tok, tres
end

local function dumpAirdrop()
    local prevDebug = CFG.airdropDebug
    CFG.airdropDebug = true
    log("info", string.format("Airdrop: pending=%s busy=%s area=%s pos=%s",
        tostring(state.airdropPending), tostring(state.airdropBusy),
        tostring(state.airdropArea), tostring(state.airdropPos)))
    log("info", "Airdrop world scan: " .. tostring(findAirdropWorldPos(state.airdropArea)))
    if type(state.full) == "table" then
        for k, v in pairs(state.full) do
            local key = tostring(k):lower()
            if key:find("bonus") or key:find("world") or key:find("event")
                or key:find("air") or key:find("drop") or key:find("package")
                or key:find("map") or key:find("radar") or key:find("special")
                or key:find("spawn") or key:find("location") then
                log("info", "Airdrop state key: " .. tostring(k) .. " = " .. typeof(v))
                if type(v) == "table" then
                    for k2, v2 in pairs(v) do
                        if typeof(v2) == "Vector3" then
                            log("info", "  ." .. tostring(k2) .. " = " .. tostring(v2))
                        elseif type(v2) ~= "table" then
                            log("info", "  ." .. tostring(k2) .. " = " .. tostring(v2))
                        end
                    end
                elseif typeof(v) == "Vector3" then
                    log("info", "  = " .. tostring(v))
                end
            end
        end
    end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local gui = pg and pg:FindFirstChild("RojekGui")
    if gui then
        local markers = gui:FindFirstChild("MarkersLayer", true)
        if markers then
            for _, inst in ipairs(markers:GetDescendants()) do
                if inst:IsA("GuiObject") then
                    log("info", "Airdrop marker GUI: " .. inst:GetFullName() ..
                        " visible=" .. tostring(inst.Visible) ..
                        " pos=" .. tostring(inst.AbsolutePosition) ..
                        " size=" .. tostring(inst.AbsoluteSize))
                    for ak, av in pairs(inst:GetAttributes()) do
                        log("info", "  attr " .. tostring(ak) .. " = " .. tostring(av))
                    end
                end
            end
        end
        local shown = 0
        for _, inst in ipairs(gui:GetDescendants()) do
            if inst:IsA("GuiObject") then
                local name = inst.Name:lower()
                if not name:find("maptile", 1, true) and not name:find("routeseg", 1, true) then
                    if name:find("bonus") or name:find("airdrop") or name:find("marker")
                        or name:find("radar") or name:find("blip") or name:find("special") then
                        if shown < 25 then
                            shown = shown + 1
                            log("info", "Airdrop GUI: " .. inst:GetFullName() ..
                                " visible=" .. tostring(inst.Visible) ..
                                " pos=" .. tostring(inst.AbsolutePosition))
                            for ak, av in pairs(inst:GetAttributes()) do
                                log("info", "  attr " .. tostring(ak) .. " = " .. tostring(av))
                            end
                        end
                    end
                end
            end
        end
    end

    local ps = LocalPlayer:FindFirstChild("PlayerScripts")
    local client = ps and ps:FindFirstChild("RojekClient")
    local mc = client and client:FindFirstChild("MapController")
    if mc then
        local ok, mod = pcall(require, mc)
        if ok and type(mod) == "table" then
            for _, key in ipairs({ "CenterWorldPos", "Zoom", "Viewport", "Canvas",
                "WorldToNormalized", "WorldToCanvasPixels" }) do
                local v = mod[key]
                log("info", "Airdrop map." .. key .. " = " .. typeof(v) .. " " .. tostring(v))
            end
        end
    end
    CFG.airdropDebug = prevDebug
end

_G.RojekAuto = {
    Destroy = destroy,
    Config = CFG,
    State = state,
    InspectControllers = function()
        log("info", "InspectControllers: dumping client modules...")
        inspectClientModule("VehicleInputController")
        inspectClientModule("AutoDriveController")
        inspectClientModule("NavigationController")
        inspectClientModule("AppController")
        inspectClientModule("CityExchangeController")
    end,
    DumpPhone = dumpPhoneButtons,
    DumpPrompts = dumpPrompts,
    DumpAirdrop = dumpAirdrop,
    DumpExchange = dumpExchange,
    HookExchange = hookExchange,
    QuoteExchange = quoteExchange,
    TradeExchange = tradeExchange,
    QuoteTrade = quoteTrade,
    DepositExchange = function(amount)
        if amount ~= nil then
            CFG.exchangeDepositRupiah = math.max(0, tonumber(amount) or 0)
        end
        CFG.exchangeAutoDeposit = true
        if state.depositToggle then
            state.depositToggle:Set(true, true)
        end
        state.depositPending = true
        log("info", string.format(
            "Exchange deposit queued: %s Rupiah",
            CFG.exchangeDepositRupiah == 0 and "ALL" or tostring(CFG.exchangeDepositRupiah)))
    end,
    ExchangeAuto = function(v, deposit)
        CFG.exchangeAuto = v and true or false
        if state.exchangeToggle then
            state.exchangeToggle:Set(CFG.exchangeAuto, true)
        end
        if v and deposit ~= false then
            CFG.exchangeAutoDeposit = true
            if state.depositToggle then
                state.depositToggle:Set(true, true)
            end
        end
        log("info", "Exchange auto " .. (CFG.exchangeAuto and "ON" or "OFF")
            .. " / deposit " .. (CFG.exchangeAutoDeposit and "ON" or "OFF"))
        if not CFG.exchangeAuto then
            state.exchangeBusy = false
        end
        return CFG.exchangeAuto
    end,
    ExchangeStatus = exchangeStatus,
    LimitBuy = function(symbol, price)
        local sym = tostring(symbol or ""):upper():gsub("%s+", "")
        local p = tonumber(price) or 0
        if sym == "" or not sym:find("/", 1, true) then
            log("warn", "LimitBuy needs a symbol like ZYR/RKC")
            return false
        end
        if p <= 0 then
            log("warn", "LimitBuy needs a positive price")
            return false
        end
        CFG.exchangeLimitSymbol = sym
        CFG.exchangeLimitPrice = p
        CFG.exchangeLimitArmed = true
        if state.refreshLimitPopup then
            state.refreshLimitPopup()
        end
        log("info", string.format("Limit buy armed: %s <= %.1f", sym, p))
        return true
    end,
    LimitCancel = function()
        CFG.exchangeLimitArmed = false
        if state.refreshLimitPopup then
            state.refreshLimitPopup()
        end
        log("info", "Limit buy cancelled")
    end,
}

setAntiAfk(CFG.antiAfk)
updateStatus()
log("info", "Rojek AutoPilot v0.4 loaded. Master OFF. RightShift hides the panel.")
log("info", "Build 0.4.44: add Anti-AFK toggle; separate Teleport speed stepper (50-400 studs/s).")
log("info", "Dry Run is ON - only state reads until you turn it off.")
log("info", "If the bike stands still, check the probe line and Drive[] logs, then use copy.")
