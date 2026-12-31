-- Blokkesmod for Turbo Soccer
-- F2 to toggle UI

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")

-- Teardown previous run if executed directly from Real's editor (where STATE is nil)
if type(_G.BlokkesmodCleanup) == "function" then
    pcall(_G.BlokkesmodCleanup)
end

local _connections = {}
local _cleanups = {}

local function safeConnect(sig, fn)
    if type(STATE) == "table" and type(STATE.connect) == "function" then
        return STATE.connect(sig, fn)
    end
    local conn = sig:Connect(fn)
    table.insert(_connections, conn)
    return conn
end

local function runCleanup()
    for _, conn in ipairs(_connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(_connections)
    for _, fn in ipairs(_cleanups) do
        pcall(fn)
    end
    table.clear(_cleanups)
end

_G.BlokkesmodCleanup = runCleanup
if type(STATE) == "table" and type(STATE.onCleanup) == "function" then
    STATE.onCleanup(runCleanup)
end

local WorldModule = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sim"):WaitForChild("World"))
local ArenaGeom = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sim"):WaitForChild("ArenaGeom"))
local Const = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sim"):WaitForChild("Const"))

-- Find active World instance in memory (Freeplay)
local function getActiveWorld()
    if type(filtergc) == "function" then
        local obj = filtergc("table", { Metatable = WorldModule }, true)
        if type(obj) == "table" and obj.ball and obj.car then
            return obj
        end
    end
    return nil
end

-- State
local currentTab = "Quick Settings"
local currentMode = "Normal mode"
local currentVariance = "Low variance"

local pluginEnabled = {
    ["Ball prediction plugin"] = false,
    ["Airdribble plugin"] = true,
    ["Redirect plugin"] = true,
    ["Wallhit plugin"] = true,
    ["Special commands"] = true,
}

local unlimitedBoostEnabled = true
local infiniteJumpEnabled = false
local ballSpeedEnabled = false
local ballSpeedMultiplier = 8.0
local lastBallHitTick = -1

local VARIANCE_SCALE = {
    ["Very low variance"] = 0.05,
    ["Low variance"] = 0.15,
    ["Medium variance"] = 0.35,
    ["High variance"] = 0.65,
}

local function applyVariance(vec, scale)
    local rx = (math.random() * 2 - 1) * scale
    local ry = (math.random() * 2 - 1) * scale * 0.5
    local rz = (math.random() * 2 - 1) * scale
    return vec + Vector3.new(rx, ry, rz)
end

local function applyMode(modeName)
    currentMode = modeName
    local world = getActiveWorld()
    if not world or not world.ball or not world.ball.body or not world.car or not world.car.body then
        return
    end

    -- Turbo Soccer World sim uses Rocket League uu (1 stud = 10 uu) with Z = up
    local vScale = VARIANCE_SCALE[currentVariance] or 0.15
    local carPos = world.car.body.pos or Vector3.new(0, 0, 20)
    local carVel = world.car.body.vel or Vector3.new(0, 0, 0)
    local forward = world.car.body.fwd or Vector3.new(0, 1, 0)
    local right = world.car.body.right or Vector3.new(1, 0, 0)

    if modeName == "Normal mode" then
        world:resetKickoff(true)
    elseif modeName == "Air dribble mode" then
        world.ball.body.pos = carPos + forward * 240 + Vector3.new(0, 0, 180)
        world.ball.body.vel = applyVariance(carVel * 0.85 + forward * 350 + Vector3.new(0, 0, 480), vScale * 250)
    elseif modeName == "Passing mode" then
        local side = (math.random() > 0.5) and 1 or -1
        world.ball.body.pos = carPos + forward * 650 + right * (side * 800) + Vector3.new(0, 0, 200)
        world.ball.body.vel = applyVariance((-right * side * 950) + Vector3.new(0, 0, 320), vScale * 300)
    elseif modeName == "Wall hits mode" then
        local side = (math.random() > 0.5) and 1 or -1
        world.ball.body.pos = carPos + right * (side * 700) + Vector3.new(0, 0, 220)
        world.ball.body.vel = applyVariance(right * (side * 850) + Vector3.new(0, 0, 620), vScale * 280)
    end
end

-- UI Setup
local parentGui = (type(gethui) == "function" and gethui()) or CoreGui
local existing = parentGui:FindFirstChild("BlokkesmodUI")
if existing then
    existing:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "BlokkesmodUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.DisplayOrder = 999
screenGui.Parent = parentGui

local COLORS = {
    WindowBg = Color3.fromRGB(10, 12, 16),
    TitleBg = Color3.fromRGB(7, 8, 11),
    Border = Color3.fromRGB(44, 52, 64),
    TabBarBg = Color3.fromRGB(14, 16, 21),
    TabActive = Color3.fromRGB(44, 86, 136),
    TabInactive = Color3.fromRGB(20, 24, 30),
    BtnDefault = Color3.fromRGB(34, 66, 104),
    BtnHover = Color3.fromRGB(46, 86, 134),
    BtnActive = Color3.fromRGB(58, 108, 166),
    BtnBorder = Color3.fromRGB(70, 116, 170),
    ListBg = Color3.fromRGB(11, 13, 17),
    ListSelected = Color3.fromRGB(48, 106, 176),
    Text = Color3.fromRGB(244, 247, 250),
    TextDim = Color3.fromRGB(175, 184, 196),
}

local TAB_SIZES = {
    ["Quick Settings"] = UDim2.fromOffset(720, 240),
    ["Plugins"] = UDim2.fromOffset(760, 380),
}

local inputBlocker = Instance.new("TextButton")
inputBlocker.Name = "InputBlocker"
inputBlocker.Size = UDim2.fromScale(1, 1)
inputBlocker.BackgroundTransparency = 1
inputBlocker.Text = ""
inputBlocker.AutoButtonColor = false
inputBlocker.Active = true
inputBlocker.Modal = true
inputBlocker.ZIndex = 1
inputBlocker.Visible = true
inputBlocker.Parent = screenGui

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = TAB_SIZES[currentTab]
mainFrame.Position = UDim2.new(0.5, -360, 0.22, 0)
mainFrame.BackgroundColor3 = COLORS.WindowBg
mainFrame.BackgroundTransparency = 0.12
mainFrame.BorderSizePixel = 1
mainFrame.BorderColor3 = COLORS.Border
mainFrame.Active = true
mainFrame.ZIndex = 2
mainFrame.Visible = true
mainFrame.Parent = screenGui

-- Title Bar
local titleBar = Instance.new("Frame")
titleBar.Name = "TitleBar"
titleBar.Size = UDim2.new(1, 0, 0, 24)
titleBar.BackgroundColor3 = COLORS.TitleBg
titleBar.BorderSizePixel = 0
titleBar.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -48, 1, 0)
titleLabel.Position = UDim2.fromOffset(24, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.SourceSansSemibold
titleLabel.TextSize = 15
titleLabel.TextColor3 = COLORS.Text
titleLabel.Text = "Blokkesmod"
titleLabel.Parent = titleBar

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(24, 24)
closeBtn.Position = UDim2.new(1, -24, 0, 0)
closeBtn.BackgroundTransparency = 1
closeBtn.Font = Enum.Font.SourceSansBold
closeBtn.TextSize = 14
closeBtn.TextColor3 = COLORS.TextDim
closeBtn.Text = "X"
closeBtn.Modal = true
closeBtn.Parent = titleBar

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Size = UDim2.new(1, 0, 0, 24)
tabBar.Position = UDim2.fromOffset(0, 24)
tabBar.BackgroundColor3 = COLORS.TabBarBg
tabBar.BorderSizePixel = 0
tabBar.Parent = mainFrame

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Padding = UDim.new(0, 4)
tabLayout.Parent = tabBar

local tabPad = Instance.new("UIPadding")
tabPad.PaddingLeft = UDim.new(0, 6)
tabPad.PaddingTop = UDim.new(0, 2)
tabPad.Parent = tabBar

local tabButtons = {}
local tabPages = {}

local function switchTab(tabName)
    currentTab = tabName
    mainFrame.Size = TAB_SIZES[tabName] or TAB_SIZES["Quick Settings"]
    for name, btn in pairs(tabButtons) do
        btn.BackgroundColor3 = (name == tabName) and COLORS.TabActive or COLORS.TabInactive
    end
    for name, page in pairs(tabPages) do
        page.Visible = (name == tabName)
    end
end

local function createTab(tabName, width)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(width, 20)
    btn.BackgroundColor3 = COLORS.TabInactive
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.SourceSansSemibold
    btn.TextSize = 14
    btn.TextColor3 = COLORS.Text
    btn.Text = tabName
    btn.Parent = tabBar
    tabButtons[tabName] = btn

    local page = Instance.new("Frame")
    page.Name = tabName .. "Page"
    page.Size = UDim2.new(1, -16, 1, -60)
    page.Position = UDim2.fromOffset(8, 54)
    page.BackgroundTransparency = 1
    page.Visible = false
    page.Parent = mainFrame
    tabPages[tabName] = page

    btn.MouseButton1Click:Connect(function()
        switchTab(tabName)
    end)

    return page
end

-- Page 1: Quick Settings
local quickPage = createTab("Quick Settings", 110)

local function makeRow(parentPage, yScale, heightScale)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, heightScale, -4)
    row.Position = UDim2.new(0, 0, yScale, 0)
    row.BackgroundTransparency = 1
    row.Parent = parentPage

    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Padding = UDim.new(0, 6)
    layout.Parent = row
    return row
end

local row1 = makeRow(quickPage, 0, 0.5)
local row2 = makeRow(quickPage, 0.5, 0.5)

local modeButtons = {}
local varianceButtons = {}

local function refreshButtonStates()
    for name, btn in pairs(modeButtons) do
        btn.BackgroundColor3 = (name == currentMode) and COLORS.BtnActive or COLORS.BtnDefault
    end
    for name, btn in pairs(varianceButtons) do
        btn.BackgroundColor3 = (name == currentVariance) and COLORS.BtnActive or COLORS.BtnDefault
    end
end

local function createGridButton(parentRow, labelText, countInRow, onClick, registry)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1 / countInRow, -((countInRow - 1) * 6) / countInRow, 1, 0)
    btn.BackgroundColor3 = COLORS.BtnDefault
    btn.BackgroundTransparency = 0
    btn.BorderSizePixel = 1
    btn.BorderColor3 = COLORS.BtnBorder
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.SourceSansSemibold
    btn.TextSize = 15
    btn.TextColor3 = COLORS.Text
    btn.Text = labelText
    btn.Parent = parentRow

    registry[labelText] = btn

    btn.MouseEnter:Connect(function()
        if currentMode ~= labelText and currentVariance ~= labelText then
            btn.BackgroundColor3 = COLORS.BtnHover
        end
    end)
    btn.MouseLeave:Connect(function()
        refreshButtonStates()
    end)
    btn.MouseButton1Click:Connect(function()
        onClick(labelText)
        refreshButtonStates()
    end)
end

local modes = { "Normal mode", "Air dribble mode", "Passing mode", "Wall hits mode" }
for _, m in ipairs(modes) do
    createGridButton(row1, m, #modes, applyMode, modeButtons)
end

local variances = { "Very low variance", "Low variance", "Medium variance", "High variance" }
for _, v in ipairs(variances) do
    createGridButton(row2, v, #variances, function(name)
        currentVariance = name
    end, varianceButtons)
end

refreshButtonStates()

-- Page 2: Plugins
local pluginsPage = createTab("Plugins", 80)

local pluginListFrame = Instance.new("ScrollingFrame")
pluginListFrame.Size = UDim2.new(0, 175, 1, 0)
pluginListFrame.Position = UDim2.fromOffset(0, 0)
pluginListFrame.BackgroundColor3 = COLORS.ListBg
pluginListFrame.BackgroundTransparency = 0.15
pluginListFrame.BorderSizePixel = 1
pluginListFrame.BorderColor3 = COLORS.Border
pluginListFrame.ScrollBarThickness = 4
pluginListFrame.CanvasSize = UDim2.fromOffset(0, 0)
pluginListFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
pluginListFrame.Parent = pluginsPage

local listLayout = Instance.new("UIListLayout")
listLayout.SortOrder = Enum.SortOrder.LayoutOrder
listLayout.Padding = UDim.new(0, 1)
listLayout.Parent = pluginListFrame

local pluginDetailFrame = Instance.new("Frame")
pluginDetailFrame.Size = UDim2.new(1, -185, 1, 0)
pluginDetailFrame.Position = UDim2.fromOffset(185, 0)
pluginDetailFrame.BackgroundTransparency = 1
pluginDetailFrame.Parent = pluginsPage

local detailLayout = Instance.new("UIListLayout")
detailLayout.SortOrder = Enum.SortOrder.LayoutOrder
detailLayout.Padding = UDim.new(0, 6)
detailLayout.Parent = pluginDetailFrame

local selectedPlugin = "Plugin manager"
local pluginListButtons = {}

local function clearDetailPane()
    for _, child in ipairs(pluginDetailFrame:GetChildren()) do
        if not child:IsA("UIListLayout") then
            child:Destroy()
        end
    end
end

local function addDetailText(text, isTitle)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, isTitle and 20 or 0)
    lbl.AutomaticSize = isTitle and Enum.AutomaticSize.None or Enum.AutomaticSize.Y
    lbl.BackgroundTransparency = 1
    lbl.Font = isTitle and Enum.Font.SourceSansSemibold or Enum.Font.SourceSans
    lbl.TextSize = isTitle and 16 or 14
    lbl.TextColor3 = isTitle and COLORS.Text or COLORS.TextDim
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextWrapped = true
    lbl.Text = text
    lbl.Parent = pluginDetailFrame
    return lbl
end

local function addDetailButton(text, onClick)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(180, 24)
    btn.BackgroundColor3 = COLORS.BtnDefault
    btn.BorderSizePixel = 1
    btn.BorderColor3 = COLORS.BtnBorder
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.SourceSansSemibold
    btn.TextSize = 14
    btn.TextColor3 = COLORS.Text
    btn.Text = text
    btn.Parent = pluginDetailFrame

    btn.MouseEnter:Connect(function()
        btn.BackgroundColor3 = COLORS.BtnHover
    end)
    btn.MouseLeave:Connect(function()
        btn.BackgroundColor3 = COLORS.BtnDefault
    end)
    btn.MouseButton1Click:Connect(function()
        onClick(btn)
    end)
    return btn
end

local ballSpeedLiveLbl = nil

local function addDetailSlider(labelText, minVal, maxVal, initialVal, onChange)
    local wrap = Instance.new("Frame")
    wrap.Size = UDim2.fromOffset(240, 38)
    wrap.BackgroundTransparency = 1
    wrap.Parent = pluginDetailFrame

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 16)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.SourceSansSemibold
    lbl.TextSize = 13
    lbl.TextColor3 = COLORS.Text
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Text = string.format("%s: %.2fx", labelText, initialVal)
    lbl.Parent = wrap

    local track = Instance.new("Frame")
    track.Size = UDim2.fromOffset(220, 10)
    track.Position = UDim2.fromOffset(0, 22)
    track.BackgroundColor3 = COLORS.ListBg
    track.BorderSizePixel = 1
    track.BorderColor3 = COLORS.BtnBorder
    track.Parent = wrap

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((initialVal - minVal) / (maxVal - minVal), 0, 1, 0)
    fill.BackgroundColor3 = COLORS.BtnActive
    fill.BorderSizePixel = 0
    fill.Parent = track

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(10, 14)
    knob.AnchorPoint = Vector2.new(0.5, 0.5)
    knob.Position = UDim2.new((initialVal - minVal) / (maxVal - minVal), 0, 0.5, 0)
    knob.BackgroundColor3 = COLORS.Text
    knob.BorderSizePixel = 1
    knob.BorderColor3 = COLORS.Border
    knob.Parent = track

    local sliding = false
    local function updateFromX(x)
        local rel = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local val = math.floor((minVal + rel * (maxVal - minVal)) * 100 + 0.5) / 100
        fill.Size = UDim2.new(rel, 0, 1, 0)
        knob.Position = UDim2.new(rel, 0, 0.5, 0)
        lbl.Text = string.format("%s: %.2fx", labelText, val)
        onChange(val)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            sliding = true
            updateFromX(input.Position.X)
        end
    end)

    safeConnect(UserInputService.InputChanged, function(input)
        if sliding and input.UserInputType == Enum.UserInputType.MouseMovement then
            updateFromX(input.Position.X)
        end
    end)

    safeConnect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            sliding = false
        end
    end)
end

local PLUGINS = {
    {
        name = "Plugin manager",
        render = function()
            addDetailText("Plugin manager", true)
            addDetailText("Manage active Blokkesmod plugins for Turbo Soccer Freeplay.", false)
            for pName, enabled in pairs(pluginEnabled) do
                addDetailButton(pName .. ": " .. (enabled and "ON" or "OFF"), function(btn)
                    pluginEnabled[pName] = not pluginEnabled[pName]
                    btn.Text = pName .. ": " .. (pluginEnabled[pName] and "ON" or "OFF")
                end)
            end
        end,
    },
    {
        name = "Ball prediction plugin",
        render = function()
            addDetailText("Ball prediction plugin", true)
            addDetailText("Draws the ball trajectory arc in Freeplay using gravity prediction.", false)
            addDetailButton("Trajectory: " .. (pluginEnabled["Ball prediction plugin"] and "ON" or "OFF"), function(btn)
                pluginEnabled["Ball prediction plugin"] = not pluginEnabled["Ball prediction plugin"]
                btn.Text = "Trajectory: " .. (pluginEnabled["Ball prediction plugin"] and "ON" or "OFF")
            end)
        end,
    },
    {
        name = "Airdribble plugin",
        render = function()
            addDetailText("Airdribble plugin", true)
            addDetailText("Launches the ball ahead and above your car for air dribble setups.", false)
            addDetailButton("Trigger Air Dribble", function()
                if not pluginEnabled["Airdribble plugin"] then return end
                applyMode("Air dribble mode")
                refreshButtonStates()
            end)
        end,
    },
    {
        name = "Redirect plugin",
        render = function()
            addDetailText("Redirect plugin", true)
            addDetailText("Sends a cross-field pass toward your car's path.", false)
            addDetailButton("Trigger Pass / Redirect", function()
                if not pluginEnabled["Redirect plugin"] then return end
                applyMode("Passing mode")
                refreshButtonStates()
            end)
        end,
    },
    {
        name = "Wallhit plugin",
        render = function()
            addDetailText("Wallhit plugin", true)
            addDetailText("Rolls and pops the ball up the nearest side wall.", false)
            addDetailButton("Trigger Wall Hit", function()
                if not pluginEnabled["Wallhit plugin"] then return end
                applyMode("Wall hits mode")
                refreshButtonStates()
            end)
        end,
    },
    {
        name = "Special commands",
        render = function()
            addDetailText("Special commands", true)
            addDetailText("Quick Freeplay utilities for Turbo Soccer.", false)
            addDetailButton("Reset Kickoff", function()
                if not pluginEnabled["Special commands"] then return end
                applyMode("Normal mode")
                refreshButtonStates()
            end)
            addDetailButton("Unlimited Boost: " .. (unlimitedBoostEnabled and "ON" or "OFF"), function(btn)
                if not pluginEnabled["Special commands"] then return end
                unlimitedBoostEnabled = not unlimitedBoostEnabled
                btn.Text = "Unlimited Boost: " .. (unlimitedBoostEnabled and "ON" or "OFF")
                local world = getActiveWorld()
                if world and world.setUnlimitedBoost then
                    world:setUnlimitedBoost(unlimitedBoostEnabled)
                end
            end)
            addDetailButton("Infinite Jump: " .. (infiniteJumpEnabled and "ON" or "OFF"), function(btn)
                if not pluginEnabled["Special commands"] then return end
                infiniteJumpEnabled = not infiniteJumpEnabled
                btn.Text = "Infinite Jump: " .. (infiniteJumpEnabled and "ON" or "OFF")
            end)
            addDetailButton("Set ball speed: " .. (ballSpeedEnabled and "ON" or "OFF"), function(btn)
                if not pluginEnabled["Special commands"] then return end
                ballSpeedEnabled = not ballSpeedEnabled
                btn.Text = "Set ball speed: " .. (ballSpeedEnabled and "ON" or "OFF")
            end)
            addDetailSlider("Ball speed", 1.0, 10.0, ballSpeedMultiplier, function(val)
                ballSpeedMultiplier = val
            end)
            ballSpeedLiveLbl = addDetailText("Current ball speed: 0.00", false)
        end,
    },
}

local function selectPlugin(pluginName)
    selectedPlugin = pluginName
    for name, btn in pairs(pluginListButtons) do
        btn.BackgroundColor3 = (name == pluginName) and COLORS.ListSelected or COLORS.ListBg
        btn.BackgroundTransparency = (name == pluginName) and 0 or 1
    end
    clearDetailPane()
    for _, p in ipairs(PLUGINS) do
        if p.name == pluginName then
            p.render()
            break
        end
    end
end

local pluginApi = {
    getActiveWorld = getActiveWorld,
    applyMode = applyMode,
    setPluginEnabled = function(name, val)
        pluginEnabled[name] = val
    end,
    addDetailText = addDetailText,
    addDetailButton = addDetailButton,
    connect = function(sig, fn)
        return safeConnect(sig, fn)
    end,
}

local loadedExternalCount = 0

local function loadExternalPlugins()
    if type(listfiles) ~= "function" or type(loadfile) ~= "function" then
        return
    end
    local ok, files = pcall(listfiles, "Blokkesmod/plugins")
    if not ok or type(files) ~= "table" then
        return
    end
    for _, path in ipairs(files) do
        if path:sub(-5) == ".luau" then
            local fn, err = loadfile(path)
            if fn then
                local runOk, mod = pcall(fn)
                if runOk and type(mod) == "table" and mod.name then
                    if mod.init then
                        pcall(mod.init, pluginApi)
                    end
                    local exists = false
                    for _, existingPlugin in ipairs(PLUGINS) do
                        if existingPlugin.name == mod.name then
                            exists = true
                            break
                        end
                    end
                    if not exists then
                        loadedExternalCount = loadedExternalCount + 1
                        table.insert(PLUGINS, {
                            name = mod.name,
                            render = function()
                                if mod.render then
                                    mod.render(pluginApi)
                                elseif mod.onAction then
                                    addDetailText(mod.name, true)
                                    addDetailText(mod.description or "External Blokkesmod plugin.", false)
                                    addDetailButton("Run " .. mod.name, function()
                                        mod.onAction(pluginApi)
                                    end)
                                end
                            end,
                        })
                    end
                end
            else
                warn("[Blokkesmod] Failed to load plugin " .. tostring(path) .. ": " .. tostring(err))
            end
        end
    end
end

loadExternalPlugins()

for _, p in ipairs(PLUGINS) do
    local item = Instance.new("TextButton")
    item.Size = UDim2.new(1, 0, 0, 22)
    item.BackgroundColor3 = COLORS.ListBg
    item.BackgroundTransparency = 1
    item.BorderSizePixel = 0
    item.AutoButtonColor = false
    item.Font = Enum.Font.SourceSans
    item.TextSize = 14
    item.TextColor3 = COLORS.Text
    item.TextXAlignment = Enum.TextXAlignment.Left
    item.Text = "  " .. p.name
    item.Parent = pluginListFrame

    pluginListButtons[p.name] = item
    item.MouseButton1Click:Connect(function()
        selectPlugin(p.name)
    end)
end

selectPlugin(selectedPlugin)
switchTab(currentTab)

-- Dragging
local dragging = false
local dragStart, startPos

titleBar.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = true
        dragStart = input.Position
        startPos = mainFrame.Position
    end
end)

safeConnect(UserInputService.InputChanged, function(input)
    if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

safeConnect(UserInputService.InputEnded, function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging = false
    end
end)

-- Close & F2 Toggle
local savedMouseBehavior = UserInputService.MouseBehavior
local savedMouseIconEnabled = UserInputService.MouseIconEnabled

local function setUiVisible(visible)
    if visible and not mainFrame.Visible then
        savedMouseBehavior = UserInputService.MouseBehavior
        savedMouseIconEnabled = UserInputService.MouseIconEnabled
    end
    mainFrame.Visible = visible
    inputBlocker.Visible = visible
    if visible then
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
        UserInputService.MouseIconEnabled = true
    else
        UserInputService.MouseBehavior = savedMouseBehavior
        UserInputService.MouseIconEnabled = savedMouseIconEnabled
    end
end

-- Start closed; show 10s notification
setUiVisible(false)

local toast = Instance.new("Frame")
toast.Name = "BlokkesmodToast"
toast.Size = UDim2.fromOffset(300, 36)
toast.Position = UDim2.new(1, -316, 1, -52)
toast.BackgroundColor3 = COLORS.TitleBg
toast.BackgroundTransparency = 0.08
toast.BorderSizePixel = 1
toast.BorderColor3 = COLORS.BtnBorder
toast.ZIndex = 5
toast.Parent = screenGui

local toastLbl = Instance.new("TextLabel")
toastLbl.Size = UDim2.new(1, -16, 1, 0)
toastLbl.Position = UDim2.fromOffset(8, 0)
toastLbl.BackgroundTransparency = 1
toastLbl.Font = Enum.Font.SourceSansSemibold
toastLbl.TextSize = 14
toastLbl.TextColor3 = COLORS.Text
toastLbl.Text = "Blokkesmod loaded - Press F2 to open/close UI"
toastLbl.Parent = toast

task.delay(10, function()
    if toast and toast.Parent then
        toast:Destroy()
    end
end)

closeBtn.MouseButton1Click:Connect(function()
    setUiVisible(false)
end)

safeConnect(UserInputService.InputBegan, function(input)
    if not UserInputService:GetFocusedTextBox() and input.KeyCode == Enum.KeyCode.F2 then
        setUiVisible(not mainFrame.Visible)
    end
end)

-- Ball Prediction Drawing Lines
local predLines = {}
local PRED_SEGMENTS = 30
for i = 1, PRED_SEGMENTS do
    local line = Drawing.new("Line")
    line.Color = Color3.fromRGB(90, 170, 255)
    line.Thickness = 2
    line.Transparency = 0.9
    line.Visible = false
    predLines[i] = line
end

local function updateBallPrediction()
    if not pluginEnabled["Ball prediction plugin"] then
        for i = 1, PRED_SEGMENTS do
            predLines[i].Visible = false
        end
        return
    end
    local world = getActiveWorld()
    local cam = workspace.CurrentCamera
    if not world or not world.ball or not world.ball.body or not world.ball.body.pos or not world.ball.body.vel or not cam then
        for i = 1, PRED_SEGMENTS do
            predLines[i].Visible = false
        end
        return
    end

    local pos = world.ball.body.pos
    local vel = world.ball.body.vel
    local dt = 0.05
    local gravity = Vector3.new(0, 0, Const.GRAVITY_Z or -650)
    local radius = world.ball.body.radius or 91.25
    local restitution = Const.BALLWORLD_RESTITUTION or 0.6

    for i = 1, PRED_SEGMENTS do
        local nextVel = vel + gravity * dt
        local nextPos = pos + vel * dt

        local dist, normal = ArenaGeom.query(nextPos, radius)
        if dist and normal and dist < radius then
            nextPos = nextPos + normal * (radius - dist)
            local vn = nextVel:Dot(normal)
            if vn < 0 then
                nextVel = nextVel - (1 + restitution) * vn * normal
            end
        end

        local ws1 = Vector3.new(pos.X * 0.1, pos.Z * 0.1, pos.Y * 0.1)
        local ws2 = Vector3.new(nextPos.X * 0.1, nextPos.Z * 0.1, nextPos.Y * 0.1)
        local p1 = cam:WorldToViewportPoint(ws1)
        local p2 = cam:WorldToViewportPoint(ws2)
        if p1.Z > 0 and p2.Z > 0 then
            predLines[i].From = Vector2.new(p1.X, p1.Y)
            predLines[i].To = Vector2.new(p2.X, p2.Y)
            predLines[i].Visible = true
        else
            predLines[i].Visible = false
        end

        pos = nextPos
        vel = nextVel
    end
end

-- Custom Cursor (fallback when game overrides MouseIcon)
local cursorOutline = Drawing.new("Triangle")
cursorOutline.Color = Color3.fromRGB(0, 0, 0)
cursorOutline.Filled = true
cursorOutline.Thickness = 1
cursorOutline.Visible = false

local cursorFill = Drawing.new("Triangle")
cursorFill.Color = Color3.fromRGB(255, 255, 255)
cursorFill.Filled = true
cursorFill.Thickness = 1
cursorFill.Visible = false

local function updateCursor(visible)
    if not visible then
        cursorOutline.Visible = false
        cursorFill.Visible = false
        return
    end
    local m = UserInputService:GetMouseLocation()
    cursorOutline.PointA = m + Vector2.new(-1, -1)
    cursorOutline.PointB = m + Vector2.new(13, 8)
    cursorOutline.PointC = m + Vector2.new(4, 15)
    cursorOutline.Visible = true

    cursorFill.PointA = m
    cursorFill.PointB = m + Vector2.new(11, 7)
    cursorFill.PointC = m + Vector2.new(4, 13)
    cursorFill.Visible = true
end

local function updateSpecialCommands()
    local world = getActiveWorld()
    if ballSpeedLiveLbl and ballSpeedLiveLbl.Parent and world and world.ball and world.ball.body and world.ball.body.vel then
        ballSpeedLiveLbl.Text = string.format("Current ball speed: %.2f", world.ball.body.vel.Magnitude)
    end
    if not pluginEnabled["Special commands"] then
        return
    end
    if not infiniteJumpEnabled and not ballSpeedEnabled then
        return
    end
    if not world or not world.car then
        return
    end
    if infiniteJumpEnabled then
        world.car.hasDoubleJumped = false
        world.car.hasFlipped = false
        world.car.hasFlipReset = true
        world.car.airTimeSinceJump = 0
    end
    if ballSpeedEnabled and world.ball and world.ball.body then
        local hitTick = world.car.ballHitTick
        if type(hitTick) == "number" and hitTick > 0 and hitTick ~= lastBallHitTick then
            lastBallHitTick = hitTick
            if world.ball.body.vel then
                world.ball.body.vel = world.ball.body.vel * ballSpeedMultiplier
            end
        end
    end
end

safeConnect(RunService.RenderStepped, function()
    updateSpecialCommands()
    updateBallPrediction()
    if mainFrame.Visible then
        updateCursor(true)
    else
        updateCursor(false)
    end
end)

RunService:BindToRenderStep("BlokkesmodMouseUnlock", Enum.RenderPriority.Last.Value + 10, function()
    if mainFrame.Visible then
        UserInputService.MouseBehavior = Enum.MouseBehavior.Default
        UserInputService.MouseIconEnabled = true
    end
end)

table.insert(_cleanups, function()
    pcall(function() RunService:UnbindFromRenderStep("BlokkesmodMouseUnlock") end)
    for i = 1, PRED_SEGMENTS do
        predLines[i]:Remove()
    end
    cursorOutline:Remove()
    cursorFill:Remove()
    UserInputService.MouseBehavior = savedMouseBehavior
    UserInputService.MouseIconEnabled = savedMouseIconEnabled
    if screenGui and screenGui.Parent then
        screenGui:Destroy()
    end
end)
