--[[
ASMODEUS — aimbot + ESP para Roblox mobile (Delta)
feito por asmodeus
assinatura: asmodeus | não remova esta marca

Para distribuir, hospede no GitHub (raw) e solte:
  loadstring(game:HttpGet("https://raw.githubusercontent.com/.../main.lua"))()
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local Camera = Workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer

-- ============================================================
-- ASSINATURA (não mude sem querer)
-- ============================================================
-- "asmodeus" em bytes ASCII — fica escondido de busca por string
local _AUTHOR_BYTES = {97, 115, 109, 111, 100, 101, 117, 115}
local _SIG_TITLE = "ASMODEUS"
local _SIG_SUB = "feito por asmodeus"

local function _author_name()
    local t = {}
    for i = 1, #_AUTHOR_BYTES do
        t[i] = string.char(_AUTHOR_BYTES[i])
    end
    return table.concat(t)
end

-- ============================================================
-- RANDOMIZAÇÃO DE IDENTIDADE DA GUI
-- ============================================================
do
    local seed = math.floor((tick() * 1000 + math.random(1, 999999))) % 2147483647
    math.randomseed(seed)
end

local function rand_hex(len)
    local chars = "0123456789abcdef"
    local out = {}
    for i = 1, len do
        local idx = math.random(1, #chars)
        out[i] = chars:sub(idx, idx)
    end
    return table.concat(out)
end

local _gui_id = rand_hex(12)
local _esp_id = rand_hex(12)

-- ============================================================
-- TEMA
-- ============================================================
local Wine = {
    Background   = Color3.fromRGB(12, 15, 22),
    Window       = Color3.fromRGB(24, 28, 38),
    Panel        = Color3.fromRGB(31, 37, 50),
    PanelHover   = Color3.fromRGB(40, 46, 60),
    Burgundy     = Color3.fromRGB(112, 24, 47),
    BurgundyHover= Color3.fromRGB(145, 32, 60),
    Red          = Color3.fromRGB(220, 65, 80),
    White        = Color3.fromRGB(245, 247, 250),
    Muted        = Color3.fromRGB(165, 175, 195),
    Border       = Color3.fromRGB(53, 63, 80),
}

-- ============================================================
-- CACHES
-- ============================================================
local esp_cache = {}
local bot_cache = {}
local bot_pending = {}
local joint_cache = setmetatable({}, {__mode = "k"})
local move_state = setmetatable({}, {__mode = "k"})
local known_player_models = setmetatable({}, {__mode = "k"})
local known_player_names = {}
local ui_refreshers = {}

-- ============================================================
-- CONFIG
-- ============================================================
local CONFIG_FILE = "asmodeus_cfg.json"
local JITTER_STUDS = 0.5
local DRAG_THRESHOLD = 10
local HEALTH_EPSILON = 0.01
local MOVE_THRESHOLD = 0.5
local MOVE_TIMEOUT = 3.0

local DEFAULT_STATE = {
    Aimbot = false,
    FOV = 60,
    AimSmooth = 0.15,
    AimJitter = false,
    AimRequireMove = true,
    WallCheck = true,
    ESP = false,
    ESPBox = true,
    ESPLine = true,
    ESPSkeleton = true,
    DetectBots = true,
    ESPColor = Color3.fromRGB(220, 65, 80),
    AutoSave = true,
}

local State = {}
for k, v in pairs(DEFAULT_STATE) do State[k] = v end
State.FPS = 0

local function load_config()
    if not (isfile and readfile and isfile(CONFIG_FILE)) then return nil end
    local ok, content = pcall(readfile, CONFIG_FILE)
    if not ok or not content or content == "" then return nil end
    local ok2, data = pcall(function() return HttpService:JSONDecode(content) end)
    if not ok2 or type(data) ~= "table" then return nil end
    return data
end

local saved = load_config()
if saved then
    for k, v in pairs(saved) do
        if State[k] ~= nil then
            if type(v) == "table" and v.__c then
                State[k] = Color3.new(v.r, v.g, v.b)
            elseif type(v) == "number" or type(v) == "boolean" or type(v) == "string" then
                State[k] = v
            end
        end
    end
end

local function save_config()
    if not writefile then return end
    local data = {}
    for k, v in pairs(State) do
        if k ~= "FPS" then
            if typeof(v) == "Color3" then
                data[k] = {__c = true, r = v.R, g = v.G, b = v.B}
            elseif type(v) == "number" or type(v) == "boolean" or type(v) == "string" then
                data[k] = v
            end
        end
    end
    local ok, encoded = pcall(function() return HttpService:JSONEncode(data) end)
    if ok then pcall(writefile, CONFIG_FILE, encoded) end
end

local function try_save()
    if State.AutoSave then save_config() end
end

-- ============================================================
-- REGISTRO DE PLAYERS
-- ============================================================
local function register_player(player)
    if not player then return end
    known_player_names[player.Name] = true
    if player.DisplayName then known_player_names[player.DisplayName] = true end
    if player.Character then known_player_models[player.Character] = true end
    player.CharacterAdded:Connect(function(char)
        if char then known_player_models[char] = true end
    end)
end

for _, p in ipairs(Players:GetPlayers()) do register_player(p) end
Players.PlayerAdded:Connect(register_player)

-- ============================================================
-- FILTRO
-- ============================================================
local MAX_DISTANCE = 800
local MIN_Y = -500

local function is_valid_char(char, player)
    if not char then return false end
    if not char:IsDescendantOf(Workspace) then return false end

    if player then
        if player.Character ~= char then return false end
        local team = player.Team
        if team and (team.Name == "Lobby" or team.Name == "Spectators" or team.Name == "Dead") then
            return false
        end
    end

    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid or not humanoid.Parent then return false end
    if humanoid.Health <= HEALTH_EPSILON then return false end

    local ok, state = pcall(function() return humanoid:GetState() end)
    if ok and state then
        if state == Enum.HumanoidStateType.Dead
            or state == Enum.HumanoidStateType.Physics
            or state == Enum.HumanoidStateType.Ragdoll then
            return false
        end
    end

    if char:GetAttribute("Dead") == true or char:GetAttribute("IsDead") == true then return false end
    if humanoid:GetAttribute("Dead") == true or humanoid:GetAttribute("IsDead") == true then return false end

    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    if hrp.Position.Y < MIN_Y then return false end

    local dist = (hrp.Position - Camera.CFrame.Position).Magnitude
    if dist > MAX_DISTANCE then return false end
    return true
end

local function is_valid_target(player)
    if player == LocalPlayer then return false end
    return is_valid_char(player.Character, player)
end

local function is_moving(char)
    if not char then return false end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if humanoid then
        local ok, state = pcall(function() return humanoid:GetState() end)
        if ok and state and (state == Enum.HumanoidStateType.Physics
            or state == Enum.HumanoidStateType.Ragdoll
            or state == Enum.HumanoidStateType.Dead) then
            return false
        end
    end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    local s = move_state[char]
    local now = tick()
    if not s then
        move_state[char] = {last_pos = hrp.Position, last_move = 0}
        return false
    end
    if (hrp.Position - s.last_pos).Magnitude > MOVE_THRESHOLD then
        s.last_pos = hrp.Position
        s.last_move = now
        return true
    end
    return (now - s.last_move) < MOVE_TIMEOUT
end

local function is_any_player_char(model)
    if not model then return false end
    if known_player_models[model] then return true end
    if known_player_names[model.Name] then return true end
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Character == model then return true end
        if p.Name == model.Name then return true end
    end
    return false
end

local function safe_gethui()
    local ok, result = pcall(function()
        if type(gethui) == "function" then return gethui() end
        return nil
    end)
    if ok and result then return result end
    return game:GetService("CoreGui")
end
local parent_gui = safe_gethui()

-- ============================================================
-- GUI DO MENU (nome randomizado)
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = _gui_id
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 10
gui.Parent = parent_gui

-- watermark invisível (StringValue com nome do autor)
local _wm = Instance.new("StringValue")
_wm.Name = "a"
_wm.Value = _author_name()
_wm.Parent = gui
pcall(function() gui:SetAttribute("a", _author_name()) end)

local floatBtn = Instance.new("TextButton")
floatBtn.Size = UDim2.new(0, 56, 0, 56)
floatBtn.Position = UDim2.new(0, 24, 0.5, -28)
floatBtn.BackgroundColor3 = Wine.Burgundy
floatBtn.BorderSizePixel = 0
floatBtn.Text = "A"
floatBtn.TextColor3 = Wine.White
floatBtn.TextSize = 26
floatBtn.Font = Enum.Font.GothamBold
floatBtn.AutoButtonColor = false
floatBtn.Active = true
floatBtn.Parent = gui
Instance.new("UICorner", floatBtn).CornerRadius = UDim.new(0, 14)
local fs = Instance.new("UIStroke", floatBtn)
fs.Color = Wine.Red
fs.Thickness = 1.5

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 360, 0, 470)
main.Position = UDim2.new(0.5, -180, 0.5, -235)
main.BackgroundColor3 = Wine.Window
main.BorderSizePixel = 0
main.Visible = false
main.Parent = gui
Instance.new("UICorner", main).CornerRadius = UDim.new(0, 12)
local ms = Instance.new("UIStroke", main)
ms.Color = Wine.Border
ms.Thickness = 1

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 44)
header.BackgroundColor3 = Wine.Burgundy
header.BorderSizePixel = 0
header.Parent = main
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 12)
local headerFix = Instance.new("Frame")
headerFix.Size = UDim2.new(1, 0, 0, 14)
headerFix.Position = UDim2.new(0, 0, 1, -14)
headerFix.BackgroundColor3 = Wine.Burgundy
headerFix.BorderSizePixel = 0
headerFix.Parent = header

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -90, 1, 0)
title.Position = UDim2.new(0, 14, 0, 0)
title.BackgroundTransparency = 1
title.Text = _SIG_TITLE
title.TextColor3 = Wine.White
title.TextSize = 18
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Active = false
title.Parent = header

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.new(0, 30, 0, 30)
closeBtn.Position = UDim2.new(1, -38, 0, 7)
closeBtn.BackgroundColor3 = Wine.Background
closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"
closeBtn.TextColor3 = Wine.Red
closeBtn.TextSize = 16
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Parent = header
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 8)

-- ============================================================
-- DRAG
-- ============================================================
local function make_draggable(handle, target, on_click)
    target = target or handle
    local dragging = false
    local drag_input = nil
    local drag_start = nil
    local start_pos = nil
    local moved = false
    local start_input = nil

    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
        dragging = true
        moved = false
        drag_start = input.Position
        start_pos = target.Position
        start_input = input
    end)

    handle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            drag_input = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if input == drag_input and dragging then
            local delta = input.Position - drag_start
            if delta.Magnitude > DRAG_THRESHOLD then moved = true end
            target.Position = UDim2.new(
                start_pos.X.Scale, start_pos.X.Offset + delta.X,
                start_pos.Y.Scale, start_pos.Y.Offset + delta.Y
            )
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input == start_input and dragging then
            dragging = false
            drag_input = nil
            start_input = nil
            if not moved and on_click then on_click() end
        end
    end)
end

make_draggable(floatBtn, floatBtn, function() main.Visible = not main.Visible end)
make_draggable(title, main)
closeBtn.MouseButton1Click:Connect(function() main.Visible = false end)

-- ============================================================
-- ABAS
-- ============================================================
local tabsBar = Instance.new("Frame")
tabsBar.Size = UDim2.new(1, -20, 0, 36)
tabsBar.Position = UDim2.new(0, 10, 0, 52)
tabsBar.BackgroundColor3 = Wine.Background
tabsBar.BorderSizePixel = 0
tabsBar.Parent = main
Instance.new("UICorner", tabsBar).CornerRadius = UDim.new(0, 8)

local function make_tab(name, xScale, xOffset)
    local tab = Instance.new("TextButton")
    tab.Size = UDim2.new(1/3, -4, 1, -6)
    tab.Position = UDim2.new(xScale, xOffset, 0, 3)
    tab.BackgroundColor3 = Wine.Panel
    tab.BorderSizePixel = 0
    tab.Text = name
    tab.TextColor3 = Wine.Muted
    tab.TextSize = 13
    tab.Font = Enum.Font.GothamBold
    tab.AutoButtonColor = false
    tab.Parent = tabsBar
    Instance.new("UICorner", tab).CornerRadius = UDim.new(0, 6)
    return tab
end

local tabAimbot = make_tab("Aimbot", 0, 3)
local tabESP = make_tab("ESP", 1/3, 3)
local tabConfig = make_tab("Config", 2/3, 3)

local container = Instance.new("Frame")
container.Size = UDim2.new(1, -20, 1, -104)
container.Position = UDim2.new(0, 10, 0, 96)
container.BackgroundTransparency = 1
container.Parent = main

local function make_page()
    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = Wine.Burgundy
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.Parent = container
    return page
end

local pageAimbot = make_page()
local pageESP = make_page()
local pageConfig = make_page()

-- ============================================================
-- UI HELPERS
-- ============================================================
local function make_section(parent, text, y)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, -12, 0, 36)
    f.Position = UDim2.new(0, 6, 0, y)
    f.BackgroundColor3 = Wine.Panel
    f.BorderSizePixel = 0
    f.Parent = parent
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -16, 1, 0)
    l.Position = UDim2.new(0, 12, 0, 0)
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextColor3 = Wine.White
    l.TextSize = 14
    l.Font = Enum.Font.GothamBold
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = f
end

local function make_toggle(parent, y, text, getter, setter)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, -12, 0, 42)
    f.Position = UDim2.new(0, 6, 0, y)
    f.BackgroundColor3 = Wine.Panel
    f.BorderSizePixel = 0
    f.Parent = parent
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)

    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -70, 1, 0)
    l.Position = UDim2.new(0, 12, 0, 0)
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextColor3 = Wine.White
    l.TextSize = 14
    l.Font = Enum.Font.Gotham
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = f

    local pill = Instance.new("TextButton")
    pill.Size = UDim2.new(0, 48, 0, 24)
    pill.Position = UDim2.new(1, -60, 0.5, -12)
    pill.BackgroundColor3 = Wine.Background
    pill.BorderSizePixel = 0
    pill.Text = ""
    pill.AutoButtonColor = false
    pill.Parent = f
    Instance.new("UICorner", pill).CornerRadius = UDim.new(0, 12)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 18, 0, 18)
    knob.Position = UDim2.new(0, 3, 0.5, -9)
    knob.BackgroundColor3 = Wine.Muted
    knob.BorderSizePixel = 0
    knob.Parent = pill
    Instance.new("UICorner", knob).CornerRadius = UDim.new(0, 9)

    local function refresh()
        local on = getter()
        pill.BackgroundColor3 = on and Wine.Burgundy or Wine.Background
        knob.BackgroundColor3 = on and Wine.White or Wine.Muted
        TweenService:Create(knob, TweenInfo.new(0.15),
            { Position = on and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9) }
        ):Play()
    end
    table.insert(ui_refreshers, refresh)
    pill.MouseButton1Click:Connect(function()
        setter(not getter())
        refresh()
        try_save()
    end)
    refresh()
end

local function make_slider(parent, y, text, min, max, getter, setter, format)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, -12, 0, 62)
    f.Position = UDim2.new(0, 6, 0, y)
    f.BackgroundColor3 = Wine.Panel
    f.BorderSizePixel = 0
    f.Parent = parent
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)

    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -90, 0, 24)
    l.Position = UDim2.new(0, 12, 0, 4)
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextColor3 = Wine.White
    l.TextSize = 13
    l.Font = Enum.Font.Gotham
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = f

    local val = Instance.new("TextLabel")
    val.Size = UDim2.new(0, 60, 0, 24)
    val.Position = UDim2.new(1, -72, 0, 4)
    val.BackgroundTransparency = 1
    val.Text = format and format(getter()) or tostring(getter())
    val.TextColor3 = Wine.Red
    val.TextSize = 13
    val.Font = Enum.Font.GothamBold
    val.TextXAlignment = Enum.TextXAlignment.Right
    val.Parent = f

    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -24, 0, 6)
    track.Position = UDim2.new(0, 12, 0, 40)
    track.BackgroundColor3 = Wine.Background
    track.BorderSizePixel = 0
    track.Parent = f
    Instance.new("UICorner", track).CornerRadius = UDim.new(0, 3)

    local fill = Instance.new("Frame")
    fill.BackgroundColor3 = Wine.Burgundy
    fill.BorderSizePixel = 0
    fill.Parent = track
    Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 3)

    local handle = Instance.new("Frame")
    handle.Size = UDim2.new(0, 14, 0, 14)
    handle.BackgroundColor3 = Wine.White
    handle.BorderSizePixel = 0
    handle.ZIndex = 5
    handle.Parent = track
    Instance.new("UICorner", handle).CornerRadius = UDim.new(0, 7)

    local function refresh()
        local v = getter()
        val.Text = format and format(v) or tostring(v)
        local t = (v - min) / (max - min)
        fill.Size = UDim2.new(t, 0, 1, 0)
        handle.Position = UDim2.new(t, -7, 0.5, -7)
    end
    table.insert(ui_refreshers, refresh)
    refresh()

    local dragging = false
    local function set_from_x(x)
        local abs = track.AbsolutePosition.X
        local w = track.AbsoluteSize.X
        local t = math.clamp((x - abs) / w, 0, 1)
        local v = math.floor(min + t * (max - min) + 0.5)
        setter(v)
        refresh()
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            set_from_x(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            set_from_x(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then try_save() end
            dragging = false
        end
    end)
end

local function make_display(parent, y, text, initial)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1, -12, 0, 42)
    f.Position = UDim2.new(0, 6, 0, y)
    f.BackgroundColor3 = Wine.Panel
    f.BorderSizePixel = 0
    f.Parent = parent
    Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)

    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -90, 1, 0)
    l.Position = UDim2.new(0, 12, 0, 0)
    l.BackgroundTransparency = 1
    l.Text = text
    l.TextColor3 = Wine.White
    l.TextSize = 14
    l.Font = Enum.Font.Gotham
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Parent = f

    local v = Instance.new("TextLabel")
    v.Size = UDim2.new(0, 80, 0, 24)
    v.Position = UDim2.new(1, -84, 0.5, -12)
    v.BackgroundTransparency = 1
    v.Text = tostring(initial)
    v.TextColor3 = Wine.Red
    v.TextSize = 14
    v.Font = Enum.Font.GothamBold
    v.TextXAlignment = Enum.TextXAlignment.Right
    v.Parent = f

    return v
end

local function make_button(parent, y, text, on_click)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -12, 0, 42)
    btn.Position = UDim2.new(0, 6, 0, y)
    btn.BackgroundColor3 = Wine.Panel
    btn.BorderSizePixel = 0
    btn.Text = text
    btn.TextColor3 = Wine.White
    btn.TextSize = 14
    btn.Font = Enum.Font.GothamBold
    btn.AutoButtonColor = false
    btn.Parent = parent
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

    btn.MouseEnter:Connect(function() btn.BackgroundColor3 = Wine.PanelHover end)
    btn.MouseLeave:Connect(function() btn.BackgroundColor3 = Wine.Panel end)
    btn.MouseButton1Click:Connect(on_click)
    return btn
end

-- ============================================================
-- AIMBOT CONTENT
-- ============================================================
make_section(pageAimbot, "AIMBOT", 6)
make_toggle(pageAimbot, 48, "Ativar Aimbot",
    function() return State.Aimbot end,
    function(v) State.Aimbot = v end)
make_slider(pageAimbot, 96, "FOV", 30, 600,
    function() return State.FOV end,
    function(v) State.FOV = v end)
make_slider(pageAimbot, 164, "Suavidade", 5, 100,
    function() return math.floor(State.AimSmooth * 100) end,
    function(v) State.AimSmooth = v / 100 end,
    function(v) return string.format("%.2f", v / 100) end)
make_toggle(pageAimbot, 232, "Jitter (humanizar)",
    function() return State.AimJitter end,
    function(v) State.AimJitter = v end)
make_toggle(pageAimbot, 280, "Wall Check",
    function() return State.WallCheck end,
    function(v) State.WallCheck = v end)
make_toggle(pageAimbot, 328, "Só mirar em movimento",
    function() return State.AimRequireMove end,
    function(v) State.AimRequireMove = v end)

-- ============================================================
-- ESP CONTENT
-- ============================================================
make_section(pageESP, "ESP", 6)
make_toggle(pageESP, 48, "Ativar ESP",
    function() return State.ESP end,
    function(v) State.ESP = v end)
make_toggle(pageESP, 96, "Caixa",
    function() return State.ESPBox end,
    function(v) State.ESPBox = v end)
make_toggle(pageESP, 144, "Linha",
    function() return State.ESPLine end,
    function(v) State.ESPLine = v end)
make_toggle(pageESP, 192, "Esqueleto",
    function() return State.ESPSkeleton end,
    function(v) State.ESPSkeleton = v end)
make_toggle(pageESP, 240, "Detectar Bots/NPCs",
    function() return State.DetectBots end,
    function(v)
        State.DetectBots = v
        if not v then
            for model, _ in pairs(bot_cache) do remove_bot_esp(model) end
        end
    end)

local color_container = Instance.new("Frame")
color_container.Size = UDim2.new(1, -12, 0, 88)
color_container.Position = UDim2.new(0, 6, 0, 288)
color_container.BackgroundColor3 = Wine.Panel
color_container.BorderSizePixel = 0
color_container.Parent = pageESP
Instance.new("UICorner", color_container).CornerRadius = UDim.new(0, 8)

local color_label = Instance.new("TextLabel")
color_label.Size = UDim2.new(1, -16, 0, 24)
color_label.Position = UDim2.new(0, 12, 0, 4)
color_label.BackgroundTransparency = 1
color_label.Text = "Cor do ESP"
color_label.TextColor3 = Wine.White
color_label.TextSize = 13
color_label.Font = Enum.Font.Gotham
color_label.TextXAlignment = Enum.TextXAlignment.Left
color_label.Parent = color_container

local COLOR_PRESETS = {
    Color3.fromRGB(220, 65, 80),
    Color3.fromRGB(255, 130, 50),
    Color3.fromRGB(255, 220, 50),
    Color3.fromRGB(80, 220, 120),
    Color3.fromRGB(80, 220, 220),
    Color3.fromRGB(80, 130, 255),
    Color3.fromRGB(180, 80, 220),
    Color3.fromRGB(245, 247, 250),
}

local color_buttons = {}

local function set_esp_color(color, silent)
    State.ESPColor = color
    for _, data in pairs(esp_cache) do
        if data.box_stroke then data.box_stroke.Color = color end
        if data.line then data.line.BackgroundColor3 = color end
        for _, f in pairs(data.skeleton_frames) do f.BackgroundColor3 = color end
    end
    for _, data in pairs(bot_cache) do
        if data.box_stroke then data.box_stroke.Color = color end
        if data.line then data.line.BackgroundColor3 = color end
        for _, f in pairs(data.skeleton_frames) do f.BackgroundColor3 = color end
    end
    if not silent then try_save() end
end

local function find_current_color_button()
    for i, c in ipairs(COLOR_PRESETS) do
        if math.abs(c.R - State.ESPColor.R) < 0.02
            and math.abs(c.G - State.ESPColor.G) < 0.02
            and math.abs(c.B - State.ESPColor.B) < 0.02 then
            return color_buttons[i]
        end
    end
    return color_buttons[1]
end

local function update_color_selection()
    for _, b in ipairs(color_buttons) do
        local s = b:FindFirstChildOfClass("UIStroke")
        if s then s:Destroy() end
    end
    local sel = find_current_color_button()
    if sel then
        local s = Instance.new("UIStroke", sel)
        s.Color = Wine.White
        s.Thickness = 2
    end
end

for i, c in ipairs(COLOR_PRESETS) do
    local row = math.floor((i - 1) / 4)
    local col = (i - 1) % 4
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 74, 0, 24)
    btn.Position = UDim2.new(0, 6 + col * 80, 0, 30 + row * 28)
    btn.BackgroundColor3 = c
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Parent = color_container
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    table.insert(color_buttons, btn)
    btn.MouseButton1Click:Connect(function()
        set_esp_color(c)
        update_color_selection()
    end)
end

update_color_selection()

-- ============================================================
-- CONFIG: RESET + APPLY
-- ============================================================
local function apply_state_to_ui()
    for _, fn in ipairs(ui_refreshers) do
        pcall(fn)
    end
    update_color_selection()
    set_esp_color(State.ESPColor, true)
end

local function reset_config()
    local fps = State.FPS
    for k, v in pairs(DEFAULT_STATE) do
        State[k] = v
    end
    State.FPS = fps
    apply_state_to_ui()
    if type(delfile) == "function" then
        pcall(delfile, CONFIG_FILE)
    end
    if State.AutoSave then
        save_config()
    end
end

-- ============================================================
-- CONFIG CONTENT
-- ============================================================
make_section(pageConfig, "CONFIG", 6)
local fps_label = make_display(pageConfig, 48, "FPS", 0)

make_toggle(pageConfig, 96, "Auto-salvar",
    function() return State.AutoSave end,
    function(v) State.AutoSave = v end)

local save_btn = make_button(pageConfig, 144, "Salvar agora", function()
    save_config()
    save_btn.Text = "Config salvo!"
    task.delay(1.5, function() save_btn.Text = "Salvar agora" end)
end)

local reset_btn = make_button(pageConfig, 192, "Resetar Config", function()
    reset_config()
    reset_btn.Text = "Resetado!"
    task.delay(1.5, function() reset_btn.Text = "Resetar Config" end)
end)

local sig = Instance.new("Frame")
sig.Size = UDim2.new(1, -12, 0, 62)
sig.Position = UDim2.new(0, 6, 0, 244)
sig.BackgroundColor3 = Wine.Background
sig.BorderSizePixel = 0
sig.Parent = pageConfig
Instance.new("UICorner", sig).CornerRadius = UDim.new(0, 8)
local sig_stroke = Instance.new("UIStroke", sig)
sig_stroke.Color = Wine.Burgundy
sig_stroke.Thickness = 1

local sig_text = Instance.new("TextLabel")
sig_text.Size = UDim2.new(1, -24, 0, 24)
sig_text.Position = UDim2.new(0, 12, 0, 8)
sig_text.BackgroundTransparency = 1
sig_text.Text = _SIG_TITLE
sig_text.TextColor3 = Wine.White
sig_text.TextSize = 22
sig_text.Font = Enum.Font.GothamBlack
sig_text.TextXAlignment = Enum.TextXAlignment.Left
sig_text.Parent = sig

local sig_sub = Instance.new("TextLabel")
sig_sub.Size = UDim2.new(1, -24, 0, 16)
sig_sub.Position = UDim2.new(0, 12, 0, 36)
sig_sub.BackgroundTransparency = 1
sig_sub.Text = _SIG_SUB
sig_sub.TextColor3 = Wine.Red
sig_sub.TextSize = 12
sig_sub.Font = Enum.Font.GothamMedium
sig_sub.TextXAlignment = Enum.TextXAlignment.Left
sig_sub.Parent = sig

-- ============================================================
-- VERIFICAÇÃO DE ASSINATURA
-- ============================================================
local _sig_violated = false

local function verify_signature()
    if _sig_violated then return false end
    if not gui or not gui.Parent then return true end

    local t1 = (title and title.Parent and title.Text) or nil
    local t2 = (sig_text and sig_text.Parent and sig_text.Text) or nil
    local t3 = (sig_sub and sig_sub.Parent and sig_sub.Text) or nil

    local ok = (t1 == _SIG_TITLE) and (t2 == _SIG_TITLE) and (t3 == _SIG_SUB)

    -- bônus: confere a marca invisível se ela existir
    local wm = gui:FindFirstChild("a")
    if wm and wm:IsA("StringValue") and wm.Value ~= _author_name() then
        ok = false
    end

    if not ok then
        _sig_violated = true
        State.Aimbot = false
        State.ESP = false
        pcall(function()
            if title then title.Text = "ASSINATURA VIOLADA" end
            if sig_text then sig_text.Text = "ASSINATURA VIOLADA" end
            if sig_sub then sig_sub.Text = "script modificado" end
            main.Visible = true
        end)
        warn("[ASMODEUS] Assinatura modificada. Script desativado.")
        return false
    end
    return true
end

-- ============================================================
-- TROCA DE ABA
-- ============================================================
local function set_tab(idx)
    pageAimbot.Visible = idx == 1
    pageESP.Visible = idx == 2
    pageConfig.Visible = idx == 3
    tabAimbot.BackgroundColor3 = idx == 1 and Wine.Burgundy or Wine.Panel
    tabAimbot.TextColor3 = idx == 1 and Wine.White or Wine.Muted
    tabESP.BackgroundColor3 = idx == 2 and Wine.Burgundy or Wine.Panel
    tabESP.TextColor3 = idx == 2 and Wine.White or Wine.Muted
    tabConfig.BackgroundColor3 = idx == 3 and Wine.Burgundy or Wine.Panel
    tabConfig.TextColor3 = idx == 3 and Wine.White or Wine.Muted
end
set_tab(1)
tabAimbot.MouseButton1Click:Connect(function() set_tab(1) end)
tabESP.MouseButton1Click:Connect(function() set_tab(2) end)
tabConfig.MouseButton1Click:Connect(function() set_tab(3) end)

-- ============================================================
-- ESP GUI (nome randomizado)
-- ============================================================
local espGui = Instance.new("ScreenGui")
espGui.Name = _esp_id
espGui.ResetOnSpawn = false
espGui.IgnoreGuiInset = true
espGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
espGui.DisplayOrder = 1
espGui.Parent = parent_gui

-- watermark invisível no ESP também
local _wm2 = Instance.new("StringValue")
_wm2.Name = "a"
_wm2.Value = _author_name()
_wm2.Parent = espGui

local fovFrame = Instance.new("Frame")
fovFrame.BackgroundTransparency = 1
fovFrame.BorderSizePixel = 0
fovFrame.Visible = false
fovFrame.Parent = espGui
local fovStroke = Instance.new("UIStroke", fovFrame)
fovStroke.Color = Wine.Red
fovStroke.Thickness = 1.5
Instance.new("UICorner", fovFrame).CornerRadius = UDim.new(0.5, 0)

-- ============================================================
-- ESP ENTRIES
-- ============================================================
local function create_esp_entry()
    local box = Instance.new("Frame")
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Visible = false
    box.Parent = espGui
    local box_stroke = Instance.new("UIStroke", box)
    box_stroke.Color = State.ESPColor
    box_stroke.Thickness = 1

    local line = Instance.new("Frame")
    line.BackgroundColor3 = State.ESPColor
    line.BorderSizePixel = 0
    line.BackgroundTransparency = 0.3
    line.Visible = false
    line.Parent = espGui

    return {
        box = box,
        box_stroke = box_stroke,
        line = line,
        skeleton_frames = {},
    }
end

local function get_bone_frame(data, i)
    if not data.skeleton_frames[i] then
        local f = Instance.new("Frame")
        f.BackgroundColor3 = State.ESPColor
        f.BorderSizePixel = 0
        f.Visible = false
        f.Parent = espGui
        data.skeleton_frames[i] = f
    end
    return data.skeleton_frames[i]
end

function create_esp(player)
    if player == LocalPlayer then return end
    esp_cache[player] = create_esp_entry()
end

function create_bot_esp(model)
    if bot_cache[model] then return end
    bot_cache[model] = create_esp_entry()
end

function remove_esp(player)
    local data = esp_cache[player]
    if data then
        data.box:Destroy()
        data.line:Destroy()
        for _, f in pairs(data.skeleton_frames) do f:Destroy() end
        esp_cache[player] = nil
    end
end

function remove_bot_esp(model)
    local data = bot_cache[model]
    if data then
        data.box:Destroy()
        data.line:Destroy()
        for _, f in pairs(data.skeleton_frames) do f:Destroy() end
        bot_cache[model] = nil
    end
end

Players.PlayerAdded:Connect(create_esp)
Players.PlayerRemoving:Connect(remove_esp)
for _, p in ipairs(Players:GetPlayers()) do create_esp(p) end

-- ============================================================
-- BOT DETECTION
-- ============================================================
local function schedule_bot(model)
    if not State.DetectBots then return end
    if bot_cache[model] or bot_pending[model] then return end
    if is_any_player_char(model) then return end
    if not is_valid_char(model, nil) then return end
    bot_pending[model] = tick()
    task.delay(2, function()
        bot_pending[model] = nil
        if not State.DetectBots then return end
        if not model.Parent then return end
        if bot_cache[model] then return end
        if is_any_player_char(model) then return end
        if not is_valid_char(model, nil) then return end
        create_bot_esp(model)
    end)
end

Workspace.DescendantAdded:Connect(function(desc)
    if desc:IsA("Humanoid") then
        local model = desc.Parent
        if model and model:IsA("Model") then
            schedule_bot(model)
        end
    end
end)

task.spawn(function()
    while true do
        task.wait(3)
        if State.DetectBots then
            for _, desc in ipairs(Workspace:GetDescendants()) do
                if desc:IsA("Humanoid") then
                    local model = desc.Parent
                    if model and model:IsA("Model")
                        and not bot_cache[model]
                        and not bot_pending[model]
                        and not is_any_player_char(model)
                        and is_valid_char(model, nil) then
                        schedule_bot(model)
                    end
                end
            end
        end
    end
end)

-- ============================================================
-- AIMBOT
-- ============================================================
local function is_visible(char, head)
    if not State.WallCheck then return true end
    if not head then return false end
    local origin = Camera.CFrame.Position
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Blacklist
    params.FilterDescendantsInstances = { LocalPlayer.Character, Camera }
    params.IgnoreWater = true
    local result = Workspace:Raycast(origin, head.Position - origin, params)
    if not result then return true end
    return result.Instance:IsDescendantOf(char)
end

local function closest_target()
    local closest_char, closest_head = nil, nil
    local shortest = math.huge
    local vp = Camera.ViewportSize
    local center = Vector2.new(vp.X / 2, vp.Y / 2)

    local function consider(char, player)
        if not is_valid_char(char, player) then return end
        if State.AimRequireMove and not is_moving(char) then return end
        local head = char:FindFirstChild("Head")
        if not head then return end
        local sp, on = Camera:WorldToViewportPoint(head.Position)
        if not on then return end
        local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
        if d <= State.FOV and d < shortest and is_visible(char, head) then
            shortest = d
            closest_char = char
            closest_head = head
        end
    end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then consider(p.Character, p) end
    end
    for model in pairs(bot_cache) do
        if model.Parent then consider(model, nil) end
    end

    return closest_char, closest_head
end

RunService.RenderStepped:Connect(function()
    if not State.Aimbot then
        fovFrame.Visible = false
        return
    end
    local vp = Camera.ViewportSize
    fovFrame.Size = UDim2.new(0, State.FOV * 2, 0, State.FOV * 2)
    fovFrame.Position = UDim2.new(0, vp.X / 2 - State.FOV, 0, vp.Y / 2 - State.FOV)
    fovFrame.Visible = true

    local char, head = closest_target()
    if char and head then
        local cam_pos = Camera.CFrame.Position
        local target_pos = head.Position
        if State.AimJitter then
            local j = JITTER_STUDS
            target_pos = target_pos + Vector3.new(
                (math.random() - 0.5) * j,
                (math.random() - 0.5) * j,
                (math.random() - 0.5) * j
            )
        end
        local target_cf = CFrame.new(cam_pos, target_pos)
        if State.AimSmooth >= 0.99 then
            Camera.CFrame = target_cf
        else
            Camera.CFrame = Camera.CFrame:Lerp(target_cf, State.AimSmooth)
        end
    end
end)

-- ============================================================
-- ESP RENDER
-- ============================================================
local R15_BONES = {
    {"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
    {"UpperTorso", "LeftUpperArm"}, {"LeftUpperArm", "LeftLowerArm"},
    {"LeftLowerArm", "LeftHand"},
    {"UpperTorso", "RightUpperArm"}, {"RightUpperArm", "RightLowerArm"},
    {"RightLowerArm", "RightHand"},
    {"LowerTorso", "LeftUpperLeg"}, {"LeftUpperLeg", "LeftLowerLeg"},
    {"LeftLowerLeg", "LeftFoot"},
    {"LowerTorso", "RightUpperLeg"}, {"RightUpperLeg", "RightLowerLeg"},
    {"RightLowerLeg", "RightFoot"},
}
local R6_BONES = {
    {"Head", "Torso"}, {"Torso", "Left Arm"}, {"Torso", "Right Arm"},
    {"Torso", "Left Leg"}, {"Torso", "Right Leg"},
}

local JOINT_NAMES = {
    "Head", "UpperTorso", "LowerTorso", "Torso",
    "LeftUpperArm", "LeftLowerArm", "LeftHand",
    "RightUpperArm", "RightLowerArm", "RightHand",
    "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
    "RightUpperLeg", "RightLowerLeg", "RightFoot",
    "Left Arm", "Right Arm", "Left Leg", "Right Leg",
}

local function get_joints(char)
    local c = joint_cache[char]
    if c and c.head and c.head.Parent == char then return c end
    local joints = {}
    for _, name in ipairs(JOINT_NAMES) do
        local part = char:FindFirstChild(name)
        if part and part:IsA("BasePart") then
            joints[name] = part
        end
    end
    c = {
        joints = joints,
        head = joints.Head,
        is_r15 = char:FindFirstChild("UpperTorso") ~= nil,
    }
    joint_cache[char] = c
    return c
end

local function hide_all(data)
    data.box.Visible = false
    data.line.Visible = false
    for _, f in pairs(data.skeleton_frames) do f.Visible = false end
end

local function update_bone(data, i, x1, y1, x2, y2, visible)
    local f = get_bone_frame(data, i)
    if not visible then f.Visible = false; return end
    local dx = x2 - x1
    local dy = y2 - y1
    local L = math.sqrt(dx * dx + dy * dy)
    if L < 1 then f.Visible = false; return end
    local angle = math.atan2(dy, dx)
    local mx = (x1 + x2) * 0.5
    local my = (y1 + y2) * 0.5
    f.Position = UDim2.new(0, mx - L * 0.5, 0, my - 1)
    f.Size = UDim2.new(0, L, 0, 2)
    f.Rotation = math.deg(angle)
    f.Visible = true
end

local function render_char(char, data, player)
    if not is_valid_char(char, player) then hide_all(data); return end
    local cache = get_joints(char)
    local projections = {}
    local min_x, max_x, min_y, max_y = math.huge, -math.huge, math.huge, -math.huge
    local any = false

    for name, part in pairs(cache.joints) do
        local sp, on = Camera:WorldToViewportPoint(part.Position)
        if on then
            local v = Vector2.new(sp.X, sp.Y)
            projections[name] = v
            any = true
            if v.X < min_x then min_x = v.X end
            if v.X > max_x then max_x = v.X end
            if v.Y < min_y then min_y = v.Y end
            if v.Y > max_y then max_y = v.Y end
        end
    end

    if not any then
        local hrp = char:FindFirstChild("HumanoidRootPart")
        if not hrp then hide_all(data); return end
        local tsp, ton = Camera:WorldToViewportPoint(hrp.Position + Vector3.new(0, 2.5, 0))
        local bsp, bon = Camera:WorldToViewportPoint(hrp.Position - Vector3.new(0, 2.5, 0))
        if not (ton and bon) then hide_all(data); return end
        local h = bsp.Y - tsp.Y
        local w = h * 0.4
        min_x = tsp.X - w / 2
        max_x = tsp.X + w / 2
        min_y = tsp.Y
        max_y = bsp.Y
    end

    local raw_w = max_x - min_x
    local raw_h = max_y - min_y
    local pad_x = math.max(raw_w * 0.15, 6)
    local pad_y = math.max(raw_h * 0.05, 4)
    local bx = min_x - pad_x
    local by = min_y - pad_y
    local bw = raw_w + pad_x * 2
    local bh = raw_h + pad_y * 2

    data.box.Position = UDim2.new(0, bx, 0, by)
    data.box.Size = UDim2.new(0, bw, 0, bh)
    data.box.Visible = State.ESPBox

    local line_x = bx + bw * 0.5
    local line_top = by + bh
    local line_h = Camera.ViewportSize.Y - line_top
    data.line.Position = UDim2.new(0, line_x - 1, 0, line_top)
    data.line.Size = UDim2.new(0, 2, 0, math.max(line_h, 0))
    data.line.Visible = State.ESPLine

    if State.ESPSkeleton then
        local bones = cache.is_r15 and R15_BONES or R6_BONES
        local idx = 1
        for _, pair in ipairs(bones) do
            local v1 = projections[pair[1]]
            local v2 = projections[pair[2]]
            if v1 and v2 then
                update_bone(data, idx, v1.X, v1.Y, v2.X, v2.Y, true)
            else
                update_bone(data, idx, 0, 0, 0, 0, false)
            end
            idx = idx + 1
        end
        for i = idx, 14 do
            if data.skeleton_frames[i] then data.skeleton_frames[i].Visible = false end
        end
    else
        for _, f in pairs(data.skeleton_frames) do f.Visible = false end
    end
end

local esp_prev_enabled = false
local esp_frame = 0

RunService.Heartbeat:Connect(function()
    if not State.ESP then
        if esp_prev_enabled then
            for _, data in pairs(esp_cache) do hide_all(data) end
            for _, data in pairs(bot_cache) do hide_all(data) end
            esp_prev_enabled = false
        end
        return
    end
    esp_prev_enabled = true

    esp_frame = esp_frame + 1
    if esp_frame % 2 ~= 0 then return end

    for player, data in pairs(esp_cache) do
        if player == LocalPlayer then
            hide_all(data)
        else
            render_char(player.Character, data, player)
        end
    end

    for model, data in pairs(bot_cache) do
        if not model.Parent then
            remove_bot_esp(model)
        elseif State.DetectBots then
            render_char(model, data, nil)
        else
            hide_all(data)
        end
    end
end)

-- ============================================================
-- FPS COUNTER
-- ============================================================
local fps_frames = 0
local fps_last = tick()

RunService.RenderStepped:Connect(function()
    fps_frames = fps_frames + 1
    local now = tick()
    if now - fps_last >= 1 then
        State.FPS = fps_frames
        fps_frames = 0
        fps_last = now
        fps_label.Text = tostring(State.FPS)
    end
end)

-- ============================================================
-- VERIFICAÇÃO PERIÓDICA DE ASSINATURA
-- ============================================================
verify_signature()

task.spawn(function()
    while true do
        task.wait(5)
        verify_signature()
    end
end)
