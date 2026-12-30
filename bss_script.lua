--[[
    Bee Swarm Simulator — Улучшенный AutoFarm без NoClip (Xeon / Luau)
    Особенности:
      - Без NoClip: PathfindingService + Humanoid:MoveTo + прыжок + боковой обход застреваний.
      - Улучшенный авто-фарм:
          * 4 маршрута внутри поля: Спираль, Сетка, Змейка, Случайно.
          * Умный сбор токенов с фильтрацией по высоте, полу (Raycast), прозрачности и игнором проблемных токенов.
          * Надёжная авто-конвертация у улья с детектором зависания и повторным запуском.
          * Умная установка спринклера (один раз при заходе на поле / по кулдауну).
          * Живая статистика сессии: заработанный мёд, мёд/мин, время, конвертации, токены.
      - Приоритет №1: векторное убегание от мобов с проверкой пола (Raycast).
      - Авто-покупка предметов/улучшений, авто-диспенсеры, Анти-АФК.
      - Русский интерфейс на 3 вкладки: Фарм | Магазин | Движение и др.
]]

--// Защита от повторного запуска
if getgenv and getgenv().__BSS_SUITE_CLEANUP then
    pcall(getgenv().__BSS_SUITE_CLEANUP)
end

--// Сервисы
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = select(2, pcall(function() return game:GetService("VirtualInputManager") end))
if typeof(VirtualInputManager) ~= "Instance" then VirtualInputManager = nil end
local VirtualUser = select(2, pcall(function() return game:GetService("VirtualUser") end))
if typeof(VirtualUser) ~= "Instance" then VirtualUser = nil end
local CoreGui = select(2, pcall(function() return game:GetService("CoreGui") end))
if typeof(CoreGui) ~= "Instance" then CoreGui = nil end

local LocalPlayer = Players.LocalPlayer

--// =========================================================================
--// ЦЕНТРАЛИЗОВАННЫЕ ПУТИ ИГРЫ (ПРОВЕРИТЬ ЧЕРЕЗ DARK DEX / REMOTESPY)
--// =========================================================================
local GamePaths = {
    -- Папки Workspace
    FlowerZonesFolder  = "FlowerZones",          -- FILL/VERIFY: Workspace.FlowerZones
    CollectiblesFolder = "Collectibles",         -- FILL/VERIFY: Workspace.Collectibles
    HiveFolder         = "Honeycombs",           -- FILL/VERIFY: Workspace.Honeycombs
    MonstersFolder     = "Monsters",             -- FILL/VERIFY: Workspace.Monsters

    -- Статы игрока (LocalPlayer)
    CoreStatsFolder    = "CoreStats",            -- FILL/VERIFY: LocalPlayer.CoreStats
    PollenStat         = "Pollen",               -- FILL/VERIFY: LocalPlayer.CoreStats.Pollen
    CapacityStat       = "Capacity",             -- FILL/VERIFY: LocalPlayer.CoreStats.Capacity
    HoneyStat          = "Honey",                -- FILL/VERIFY: LocalPlayer.CoreStats.Honey

    -- События ReplicatedStorage.Events
    EventsFolder       = "Events",               -- FILL/VERIFY: ReplicatedStorage.Events
    ToolCollectRemote  = "ToolCollect",          -- FILL/VERIFY: Events.ToolCollect
    MakeHoneyRemote    = "PlayerHiveCommand",    -- FILL/VERIFY: Events.PlayerHiveCommand
    SprinklerRemote    = "PlayerActivesCommand", -- FILL/VERIFY: Events.PlayerActivesCommand
    ToyEventRemote     = "ToyEvent",             -- FILL/VERIFY: Events.ToyEvent
    ShopPurchaseRemote = "ItemPackageEvent",     -- FILL/VERIFY: Events.ItemPackageEvent ("Purchase", {Type = ...})
}

--// =========================================================================
--// КОНФИГУРАЦИЯ
--// =========================================================================
local Config = {
    -- Фарм
    AutoFarm             = false,
    SelectedField        = "Sunflower Field",
    FarmPattern          = "Спираль",   -- "Спираль" | "Сетка" | "Змейка" | "Случайно"
    AutoConvert          = true,
    ConvertThreshold     = 0.98,        -- 0.85 | 0.90 | 0.95 | 0.98 | 1.00
    AutoTool             = true,
    ToolDelay            = 0.22,
    AutoSprinkler        = false,
    SprinklerCooldown    = 25,
    CollectTokens        = true,
    TokenRadius          = 55,          -- 35 | 50 | 65 | 80
    PrioritizeRare       = true,

    -- Мобы (Убегание)
    AvoidMonsters        = true,
    MobSafeDistance      = 26,
    JumpOnEvade          = true,

    -- Авто-покупка предметов и улучшений
    AutoBuyEnabled       = false,
    AutoBuyInterval      = 15,
    BuyList = {
        ["Basic Egg"]              = false,
        ["Royal Jelly"]            = false,
        ["Treat"]                  = false,
        ["Ticket"]                 = false,
        ["Magic Bean"]             = false,
        ["Gumdrops"]               = false,
        ["Porcelain Dipper"]       = false,
        ["Porcelain Port-O-Hive"]  = false,
        ["Beekeeper's Boots"]      = false,
        ["Beekeeper's Mask"]       = false,
        ["Mondo Belt Bag"]         = false,
        ["Honey Mask"]             = false,
        ["Petal Wand"]             = false,
    },

    -- Движение и утилиты (Без NoClip)
    AutoDispensers       = false,
    DispenserInterval    = 300,
    WalkSpeedEnabled     = false,
    WalkSpeed            = 32,
    JumpPowerEnabled     = false,
    JumpPower            = 60,
    PathTimeout          = 35,
    StuckThreshold       = 1.0,
    AntiAFK              = true,
}

local KnownFields = {
    "Sunflower Field", "Dandelion Field", "Mushroom Field",
    "Blue Flower Field", "Clover Field", "Spider Field",
    "Strawberry Field", "Bamboo Field", "Pineapple Patch",
    "Stump Field", "Cactus Field", "Pumpkin Patch",
    "Pine Tree Forest", "Rose Field", "Mountain Top Field",
    "Coconut Field", "Pepper Patch", "Hub Field", "Ant Field",
}

--// =========================================================================
--// СОСТОЯНИЕ И ТЕЛЕМЕТРИЯ СЕССИИ
--// =========================================================================
local State = {
    Running           = true,
    Status            = "Ожидание",
    ShopStatus        = "Ожидание",
    Connections       = {},
    Character         = nil,
    Humanoid          = nil,
    RootPart          = nil,
    OrigWalkSpeed     = 16,
    OrigJumpPower     = 50,
    OwnedHive         = nil,
    LastDispenserTick = 0,
    LastShopTick      = 0,
    LastSprinklerTick = 0,
    LastSprinklerPos  = nil,
    IgnoredTokens     = {},
    -- Маршрутизация
    SpiralAngle       = 0,
    SpiralRadius      = 4,
    SnakeRow          = -1,
    SnakeDir          = 1,
    -- Статистика
    SessionStart      = os.clock(),
    StartHoney        = nil,
    Conversions       = 0,
    TokensCollected   = 0,
    GUI               = nil,
}

local function TrackConnection(conn)
    if conn then table.insert(State.Connections, conn) end
    return conn
end

local function BindCharacter(char)
    if not char then return end
    State.Character = char
    local hum = char:WaitForChild("Humanoid", 10)
    local root = char:WaitForChild("HumanoidRootPart", 10)
    if hum and root then
        State.Humanoid = hum
        State.RootPart = root
        State.OrigWalkSpeed = hum.WalkSpeed
        State.OrigJumpPower = hum.JumpPower
    end
end

if LocalPlayer.Character then BindCharacter(LocalPlayer.Character) end
TrackConnection(LocalPlayer.CharacterAdded:Connect(BindCharacter))

local function IsAlive()
    return State.Running
        and State.Character ~= nil
        and State.Character.Parent ~= nil
        and State.Humanoid ~= nil
        and State.Humanoid.Health > 0
        and State.RootPart ~= nil
end

--// =========================================================================
--// БЕЗОПАСНЫЙ ПОИСК ОБЪЕКТОВ И REMOTES
--// =========================================================================
local function GetFolder(parent, name)
    if not parent or not name then return nil end
    return parent:FindFirstChild(name)
end

local function GetRemote(name)
    if not name then return nil end
    local events = GetFolder(ReplicatedStorage, GamePaths.EventsFolder)
    if events then
        local r = events:FindFirstChild(name)
        if r then return r end
    end
    return ReplicatedStorage:FindFirstChild(name, true)
end

local function GetPollenAndCapacity()
    local stats = LocalPlayer:FindFirstChild(GamePaths.CoreStatsFolder)
    if not stats then return 0, 1, 0 end
    local pollenObj = stats:FindFirstChild(GamePaths.PollenStat)
    local capObj = stats:FindFirstChild(GamePaths.CapacityStat)
    local honeyObj = stats:FindFirstChild(GamePaths.HoneyStat)
    local pollen = pollenObj and tonumber(pollenObj.Value) or 0
    local cap = capObj and tonumber(capObj.Value) or 1
    local honey = honeyObj and tonumber(honeyObj.Value) or 0
    if cap <= 0 then cap = 1 end
    if State.StartHoney == nil and honeyObj then
        State.StartHoney = honey
    end
    return pollen, cap, honey
end

local function FormatNumber(n)
    n = math.floor(tonumber(n) or 0)
    if n >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(n)
end

--// =========================================================================
--// НАВИГАЦИЯ БЕЗ NOCLIP (PATHFINDING + SIDESTEP UNSTUCK + RAYCAST)
--// =========================================================================
local Movement = {}

function Movement.HasGroundAt(pos)
    if not IsAlive() then return false end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { State.Character }
    local result = Workspace:Raycast(pos + Vector3.new(0, 6, 0), Vector3.new(0, -28, 0), params)
    return result ~= nil
end

function Movement.GetGroundPointNear(basePos, radius)
    if not IsAlive() then return basePos end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { State.Character }
    local r = radius or 4
    local offsets = {
        Vector3.new(0, 0, 0),
        Vector3.new(r, 0, 0), Vector3.new(-r, 0, 0),
        Vector3.new(0, 0, r), Vector3.new(0, 0, -r),
        Vector3.new(r, 0, r), Vector3.new(-r, 0, r),
        Vector3.new(r, 0, -r), Vector3.new(-r, 0, -r),
    }
    for _, off in ipairs(offsets) do
        local probe = basePos + off + Vector3.new(0, 8, 0)
        local hit = Workspace:Raycast(probe, Vector3.new(0, -30, 0), params)
        if hit and hit.Position then
            return hit.Position + Vector3.new(0, 2.5, 0)
        end
    end
    return basePos + Vector3.new(0, 2.5, 0)
end

function Movement.MoveToPointDirect(targetPos, timeout, stopDist)
    if not IsAlive() then return false end
    local hum = State.Humanoid
    local root = State.RootPart
    timeout = timeout or 4.0
    stopDist = stopDist or 3.5

    local startTime = os.clock()
    local lastPos = root.Position
    local lastProgressTime = startTime
    local unstuckCount = 0

    hum:MoveTo(targetPos)

    while IsAlive() and (os.clock() - startTime) < timeout do
        local flatDist = (Vector3.new(targetPos.X, 0, targetPos.Z) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude
        if flatDist <= stopDist then
            return true
        end

        local moved = (root.Position - lastPos).Magnitude
        if moved > 0.45 then
            lastPos = root.Position
            lastProgressTime = os.clock()
        elseif (os.clock() - lastProgressTime) >= Config.StuckThreshold then
            unstuckCount = unstuckCount + 1
            hum.Jump = true
            local dir = targetPos - root.Position
            local flat = Vector3.new(dir.X, 0, dir.Z)
            if flat.Magnitude > 0.1 then
                local side = (unstuckCount % 2 == 0) and Vector3.new(-flat.Z, 0, flat.X).Unit or Vector3.new(flat.Z, 0, -flat.X).Unit
                hum:MoveTo(root.Position + side * 4.5)
                task.wait(0.24)
            end
            hum:MoveTo(targetPos)
            lastProgressTime = os.clock()
            if unstuckCount >= 4 then
                return false
            end
        end

        task.wait(0.08)
    end
    local finalFlat = (Vector3.new(targetPos.X, 0, targetPos.Z) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude
    return finalFlat <= (stopDist + 2.5)
end

function Movement.PathfindTo(targetPos, abortCheck, stopDist, maxRetries)
    if not IsAlive() then return false end
    local root = State.RootPart
    local hum = State.Humanoid
    stopDist = stopDist or 9.0
    maxRetries = maxRetries or 4

    if (root.Position - targetPos).Magnitude <= stopDist then
        return true
    end
    if (root.Position - targetPos).Magnitude < 14 then
        return Movement.MoveToPointDirect(targetPos, 3.5, stopDist)
    end

    local overallStart = os.clock()

    for attempt = 1, maxRetries do
        if not IsAlive() or (abortCheck and abortCheck()) then return false end
        if (os.clock() - overallStart) > Config.PathTimeout then break end

        local path = PathfindingService:CreatePath({
            AgentRadius = 2.0,
            AgentHeight = 5.0,
            AgentCanJump = true,
            AgentCanClimb = true,
            WaypointSpacing = 4.0,
        })

        local ok = pcall(function()
            path:ComputeAsync(root.Position, targetPos)
        end)

        if not ok or path.Status ~= Enum.PathStatus.Success then
            local jitter = Vector3.new(math.random(-5, 5), 0, math.random(-5, 5))
            local altTarget = Movement.GetGroundPointNear(targetPos + jitter, 3)
            ok = pcall(function()
                path:ComputeAsync(root.Position, altTarget)
            end)
        end

        if not ok or path.Status ~= Enum.PathStatus.Success then
            local delta = targetPos - root.Position
            if delta.Magnitude > 0.1 then
                local stepPos = root.Position + delta.Unit * math.min(18, delta.Magnitude)
                Movement.MoveToPointDirect(stepPos, 3.0, 4.0)
            end
            task.wait(0.2)
        else
            local waypoints = path:GetWaypoints()
            local blocked = false
            local blockedConn = path.Blocked:Connect(function() blocked = true end)

            for i = 2, #waypoints do
                if not IsAlive() or (abortCheck and abortCheck()) then
                    if blockedConn then blockedConn:Disconnect() end
                    return false
                end
                if blocked or (os.clock() - overallStart) > Config.PathTimeout then break end
                if (root.Position - targetPos).Magnitude <= stopDist then
                    if blockedConn then blockedConn:Disconnect() end
                    return true
                end

                local wp = waypoints[i]
                if wp.Action == Enum.PathWaypointAction.Jump then
                    hum.Jump = true
                end
                if not Movement.MoveToPointDirect(wp.Position, 3.0, 4.2) then
                    break
                end
            end

            if blockedConn then blockedConn:Disconnect() end
        end

        if IsAlive() and (State.RootPart.Position - targetPos).Magnitude <= stopDist + 2.5 then
            return true
        end
        task.wait(0.15)
    end

    return IsAlive() and (State.RootPart.Position - targetPos).Magnitude <= stopDist + 3.0
end

--// =========================================================================
--// ПОИСК В МИРЕ: ПОЛЯ, УЛЕЙ, ТОКЕНЫ, МОБЫ
--// =========================================================================
local WorldQuery = {}

function WorldQuery.GetFieldPart(fieldName)
    local zones = GetFolder(Workspace, GamePaths.FlowerZonesFolder)
    if not zones or not fieldName then return nil end
    local field = zones:FindFirstChild(fieldName)
    if not field then
        local lowerTarget = string.lower(fieldName)
        for _, child in ipairs(zones:GetChildren()) do
            if string.find(string.lower(child.Name), lowerTarget, 1, true) then
                field = child
                break
            end
        end
    end
    if field and field:IsA("BasePart") then
        return field
    elseif field and field:IsA("Model") then
        return field.PrimaryPart or field:FindFirstChildWhichIsA("BasePart")
    end
    return nil
end

function WorldQuery.GetAllFieldNames()
    local list = {}
    local zones = GetFolder(Workspace, GamePaths.FlowerZonesFolder)
    if zones then
        for _, child in ipairs(zones:GetChildren()) do
            table.insert(list, child.Name)
        end
        table.sort(list)
    end
    if #list == 0 then
        for _, f in ipairs(KnownFields) do table.insert(list, f) end
    end
    return list
end

function WorldQuery.FindOwnedHive()
    if State.OwnedHive and State.OwnedHive.Parent then return State.OwnedHive end
    local hives = GetFolder(Workspace, GamePaths.HiveFolder)
    if not hives then return nil end
    for _, hive in ipairs(hives:GetChildren()) do
        local owner = hive:FindFirstChild("Owner")
        if owner and ((owner:IsA("ObjectValue") and owner.Value == LocalPlayer) or (owner:IsA("StringValue") and owner.Value == LocalPlayer.Name)) then
            State.OwnedHive = hive
            return hive
        end
    end
    return nil
end

function WorldQuery.GetHiveStandPosition(hive)
    if not hive then return nil end
    local spawnPos = hive:FindFirstChild("SpawnPos") or hive:FindFirstChild("Pad") or hive.PrimaryPart or hive:FindFirstChildWhichIsA("BasePart")
    if spawnPos and spawnPos:IsA("BasePart") then
        return Movement.GetGroundPointNear(spawnPos.Position, 3)
    elseif spawnPos and spawnPos:IsA("CFrameValue") then
        return Movement.GetGroundPointNear(spawnPos.Value.Position, 3)
    end
    return nil
end

-- Умный поиск токенов с фильтрацией по высоте, полу, игнору и приоритету редких токенов
function WorldQuery.GetBestToken(fieldPart, maxRadius)
    local folder = GetFolder(Workspace, GamePaths.CollectiblesFolder)
    if not folder or not IsAlive() or not fieldPart then return nil end

    local now = os.clock()
    for tok, expiry in pairs(State.IgnoredTokens) do
        if (not tok) or (not tok.Parent) or now >= expiry then
            State.IgnoredTokens[tok] = nil
        end
    end

    local playerPos = State.RootPart.Position
    local fieldCenter = fieldPart.Position
    local bestToken, bestScore = nil, math.huge

    for _, token in ipairs(folder:GetChildren()) do
        if token:IsA("BasePart") and token.Transparency < 0.85 and not State.IgnoredTokens[token] then
            local tokPos = token.Position
            local heightDiff = math.abs(tokPos.Y - playerPos.Y)
            if heightDiff <= 10 and (tokPos - fieldCenter).Magnitude <= maxRadius then
                local dist = (tokPos - playerPos).Magnitude
                local score = dist
                -- Приоритет цветных / способность-токенов
                if Config.PrioritizeRare and token.Color ~= Color3.fromRGB(255, 255, 255) then
                    score = score * 0.65
                end
                -- Штраф за почти исчезнувшие токены
                if token.Transparency > 0.45 then
                    score = score * 1.4
                end
                if score < bestScore then
                    bestScore = score
                    bestToken = token
                end
            end
        end
    end
    return bestToken
end

function WorldQuery.GetMobEscapeVector(safeDist)
    local folder = GetFolder(Workspace, GamePaths.MonstersFolder)
    if not folder or not IsAlive() then return nil, 0 end
    local playerPos = State.RootPart.Position
    local totalRepulsion = Vector3.zero
    local threatCount = 0
    for _, mob in ipairs(folder:GetChildren()) do
        local mobRoot = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart or mob:FindFirstChildWhichIsA("BasePart")
        if mobRoot then
            local delta = Vector3.new(playerPos.X - mobRoot.Position.X, 0, playerPos.Z - mobRoot.Position.Z)
            local d = delta.Magnitude
            if d < safeDist and d > 0.05 then
                totalRepulsion = totalRepulsion + (delta.Unit * ((safeDist - d) / safeDist))
                threatCount = threatCount + 1
            end
        end
    end
    if threatCount == 0 or totalRepulsion.Magnitude < 0.01 then return nil, 0 end
    return totalRepulsion.Unit, threatCount
end

--// =========================================================================
--// ДЕЙСТВИЯ: ИНСТРУМЕНТ, СПРИНКЛЕР, КОНВЕРТ, МАГАЗИН, ДИСПЕНСЕРЫ
--// =========================================================================
local Actions = {}

function Actions.UseTool()
    if not IsAlive() then return end
    local tool = State.Character:FindFirstChildWhichIsA("Tool")
    if tool then pcall(function() tool:Activate() end) end
    local remote = GetRemote(GamePaths.ToolCollectRemote)
    if remote and remote:IsA("RemoteEvent") then
        pcall(function() remote:FireServer() end)
    end
end

function Actions.TryPlaceSprinkler(fieldPos)
    if not Config.AutoSprinkler or not IsAlive() then return end
    local now = os.clock()
    local movedFar = (not State.LastSprinklerPos) or ((State.LastSprinklerPos - fieldPos).Magnitude > 30)
    if movedFar or (now - State.LastSprinklerTick) >= Config.SprinklerCooldown then
        local remote = GetRemote(GamePaths.SprinklerRemote)
        if remote and remote:IsA("RemoteEvent") then
            local ok = pcall(function()
                remote:FireServer({ Name = "Sprinkler Builder" })
            end)
            if ok then
                State.LastSprinklerTick = now
                State.LastSprinklerPos = fieldPos
            end
        end
    end
end

function Actions.TriggerConvert()
    local remote = GetRemote(GamePaths.MakeHoneyRemote)
    if remote and remote:IsA("RemoteEvent") then
        pcall(function() remote:FireServer("ToggleHoneyMaking") end)
    else
        pcall(function()
            VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
            task.wait(0.08)
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
        end)
    end
end

function Actions.RunAutoBuy()
    local remote = GetRemote(GamePaths.ShopPurchaseRemote)
    if not remote then
        State.ShopStatus = "Remote не найден (проверь GamePaths)"
        return
    end
    local boughtAny = false
    for itemName, enabled in pairs(Config.BuyList) do
        if enabled then
            boughtAny = true
            State.ShopStatus = "Покупка: " .. itemName
            pcall(function()
                if remote:IsA("RemoteEvent") then
                    remote:FireServer("Purchase", { Type = itemName })
                elseif remote:IsA("RemoteFunction") then
                    remote:InvokeServer("Purchase", { Type = itemName })
                end
            end)
            task.wait(0.25)
        end
    end
    State.ShopStatus = boughtAny and "Цикл покупок завершен" or "Ничего не выбрано"
end

function Actions.RunDispensers()
    local remote = GetRemote(GamePaths.ToyEventRemote)
    if not remote or not remote:IsA("RemoteEvent") then return end
    local dispensers = {
        "Wealth Clock", "Blueberry Dispenser", "Strawberry Dispenser",
        "Coconut Dispenser", "Glue Dispenser", "Free Royal Jelly Dispenser",
        "Free Ant Pass Dispenser", "Blue Field Booster", "Red Field Booster", "Field Booster",
    }
    for _, name in ipairs(dispensers) do
        pcall(function() remote:FireServer(name) end)
        task.wait(0.15)
    end
end

TrackConnection(LocalPlayer.Idled:Connect(function()
    if Config.AntiAFK then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end))

--// =========================================================================
--// МАРШРУТЫ АВТО-ФАРМА И ОСНОВНОЙ ЦИКЛ
--// =========================================================================
local function GetNextFarmPoint(fieldPart)
    local halfX = math.max(8, (fieldPart.Size.X * 0.5) - 5.5)
    local halfZ = math.max(8, (fieldPart.Size.Z * 0.5) - 5.5)
    local offset

    if Config.FarmPattern == "Спираль" then
        State.SpiralAngle = State.SpiralAngle + 0.82
        State.SpiralRadius = State.SpiralRadius + 1.4
        if State.SpiralRadius > math.min(halfX, halfZ) then State.SpiralRadius = 4 end
        offset = Vector3.new(
            math.cos(State.SpiralAngle) * State.SpiralRadius,
            2.5,
            math.sin(State.SpiralAngle) * State.SpiralRadius
        )
    elseif Config.FarmPattern == "Сетка" then
        local t = os.clock() * 0.85
        offset = Vector3.new(math.sin(t) * halfX, 2.5, math.cos(t * 0.5) * halfZ)
    elseif Config.FarmPattern == "Змейка" then
        local rows = 4
        State.SnakeRow = State.SnakeRow + State.SnakeDir
        if State.SnakeRow > 1 then
            State.SnakeRow = 1
            State.SnakeDir = -1
        elseif State.SnakeRow < -1 then
            State.SnakeRow = -1
            State.SnakeDir = 1
        end
        local zStep = math.sin(os.clock() * 0.45) * halfZ
        local xStep = (State.SnakeRow / (rows / 4)) * halfX
        offset = Vector3.new(xStep, 2.5, zStep)
    else
        offset = Vector3.new(
            math.random(-math.floor(halfX), math.floor(halfX)),
            2.5,
            math.random(-math.floor(halfZ), math.floor(halfZ))
        )
    end

    return fieldPart.Position + offset
end

local function TryEvadeMobs()
    if not Config.AvoidMonsters or not IsAlive() then return false end
    local escapeDir, count = WorldQuery.GetMobEscapeVector(Config.MobSafeDistance)
    if not escapeDir then return false end

    State.Status = string.format("Убегаю от мобов (%d)", count)
    local candidate = State.RootPart.Position + (escapeDir * 16)
    if not Movement.HasGroundAt(candidate) then
        local side = Vector3.new(-escapeDir.Z, 0, escapeDir.X) * 14
        candidate = Movement.HasGroundAt(State.RootPart.Position + side) and (State.RootPart.Position + side) or (State.RootPart.Position - side)
    end
    if Config.JumpOnEvade then State.Humanoid.Jump = true end
    Movement.MoveToPointDirect(candidate, 1.0, 3.5)
    return true
end

-- Удержание WalkSpeed / JumpPower
TrackConnection(RunService.Heartbeat:Connect(function()
    if not IsAlive() then return end
    if Config.WalkSpeedEnabled then State.Humanoid.WalkSpeed = Config.WalkSpeed end
    if Config.JumpPowerEnabled then State.Humanoid.JumpPower = Config.JumpPower end
end))

-- Независимый поток взмахов инструментом
task.spawn(function()
    while State.Running do
        if Config.AutoFarm and Config.AutoTool and IsAlive() then
            Actions.UseTool()
        end
        task.wait(Config.ToolDelay)
    end
end)

-- Основной цикл AutoFarm
task.spawn(function()
    while State.Running do
        if Config.AutoDispensers and (os.clock() - State.LastDispenserTick) >= Config.DispenserInterval then
            State.LastDispenserTick = os.clock()
            Actions.RunDispensers()
        end

        if Config.AutoBuyEnabled and (os.clock() - State.LastShopTick) >= Config.AutoBuyInterval then
            State.LastShopTick = os.clock()
            Actions.RunAutoBuy()
        end

        -- Приоритет №1: Убегание от мобов
        if TryEvadeMobs() then
            task.wait(0.05)
            continue
        end

        if Config.AutoFarm and IsAlive() then
            local pollen, cap = GetPollenAndCapacity()

            -- Авто-конвертация у улья с защитой от зависания
            if Config.AutoConvert and (pollen / cap) >= Config.ConvertThreshold then
                State.Status = "Путь к улью (конвертация)"
                local hive = WorldQuery.FindOwnedHive()
                local hivePos = WorldQuery.GetHiveStandPosition(hive)
                if hivePos then
                    local reached = Movement.PathfindTo(hivePos, function() return not Config.AutoFarm end, 8.5, 4)
                    if reached and IsAlive() then
                        Actions.TriggerConvert()
                        local convStart = os.clock()
                        local lastPollen = pollen
                        local lastDropTime = convStart

                        while State.Running and Config.AutoFarm and IsAlive() do
                            if TryEvadeMobs() then break end
                            local curP, curCap = GetPollenAndCapacity()
                            if curP <= 5 or (curP / curCap) < 0.02 then
                                State.Conversions = State.Conversions + 1
                                break
                            end
                            if (os.clock() - convStart) > 100 then break end
                            if curP < lastPollen then
                                lastPollen = curP
                                lastDropTime = os.clock()
                            elseif (os.clock() - lastDropTime) >= 5.0 then
                                -- Если конвертация зависла, повторно запускаем
                                Actions.TriggerConvert()
                                lastDropTime = os.clock()
                            end
                            State.Status = string.format("Конвертация: %s ост.", FormatNumber(curP))
                            task.wait(0.45)
                        end
                    end
                else
                    State.Status = "Улей не найден (займите улей)"
                    task.wait(1.0)
                end
            else
                -- Фарм выбранного поля
                local fieldPart = WorldQuery.GetFieldPart(Config.SelectedField)
                if fieldPart then
                    local fieldPos = fieldPart.Position + Vector3.new(0, 2.5, 0)
                    local maxHalf = math.max(fieldPart.Size.X, fieldPart.Size.Z) * 0.62

                    if (State.RootPart.Position - fieldPos).Magnitude > maxHalf then
                        State.Status = "Путь к полю: " .. Config.SelectedField
                        local arrived = Movement.PathfindTo(fieldPos, function() return not Config.AutoFarm end, 10, 4)
                        if arrived then
                            Actions.TryPlaceSprinkler(fieldPart.Position)
                        end
                    else
                        Actions.TryPlaceSprinkler(fieldPart.Position)

                        local movedToToken = false
                        if Config.CollectTokens then
                            local token = WorldQuery.GetBestToken(fieldPart, Config.TokenRadius)
                            if token then
                                State.Status = "Сбор токена"
                                local got = Movement.MoveToPointDirect(token.Position, 1.8, 3.0)
                                if got or not token.Parent then
                                    State.TokensCollected = State.TokensCollected + 1
                                else
                                    State.IgnoredTokens[token] = os.clock() + 3.0
                                end
                                movedToToken = true
                            end
                        end

                        if not movedToToken then
                            State.Status = "Фарм: " .. Config.SelectedField .. " (" .. Config.FarmPattern .. ")"
                            Movement.MoveToPointDirect(GetNextFarmPoint(fieldPart), 2.0, 3.2)
                        end
                    end
                else
                    State.Status = "Поле не найдено: " .. tostring(Config.SelectedField)
                    task.wait(1.0)
                end
            end
        else
            State.Status = "Ожидание"
            task.wait(0.2)
        end

        task.wait(0.05)
    end
end)

--// =========================================================================
--// РУССКИЙ ИНТЕРФЕЙС НА 3 ВКЛАДКИ (XEON)
--// =========================================================================
local function CreateUI()
    local screen = Instance.new("ScreenGui")
    screen.Name = "BSS_AutoFarm_NoNoclip"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.DisplayOrder = 999999
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local mounted = false
    local candidates = {}
    if type(gethui) == "function" then
        local ok, res = pcall(gethui)
        if ok and typeof(res) == "Instance" then
            table.insert(candidates, res)
        end
    end
    if CoreGui then
        table.insert(candidates, CoreGui)
    end
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)
    if pg then
        table.insert(candidates, pg)
    end

    for _, parentGui in ipairs(candidates) do
        local ok = pcall(function()
            screen.Parent = parentGui
        end)
        if ok and screen.Parent == parentGui then
            mounted = true
            break
        end
    end

    if not mounted then
        warn("[BSS] Не удалось примонтировать ScreenGui ни в gethui, ни в CoreGui, ни в PlayerGui")
        return
    end
    State.GUI = screen

    local Theme = {
        Bg       = Color3.fromRGB(18, 20, 26),
        Header   = Color3.fromRGB(24, 27, 35),
        Card     = Color3.fromRGB(28, 32, 42),
        Stroke   = Color3.fromRGB(52, 58, 74),
        Accent   = Color3.fromRGB(245, 184, 46),
        Active   = Color3.fromRGB(46, 148, 88),
        Inactive = Color3.fromRGB(42, 46, 58),
        Danger   = Color3.fromRGB(185, 56, 56),
        Text     = Color3.fromRGB(238, 240, 246),
        Muted    = Color3.fromRGB(155, 162, 180),
    }

    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, 540, 0, 420)
    main.Position = UDim2.new(0.5, -270, 0.5, -210)
    main.BackgroundColor3 = Theme.Bg
    main.BorderSizePixel = 0
    main.Active = true
    main.Draggable = true
    main.Parent = screen
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)
    local mainStroke = Instance.new("UIStroke", main)
    mainStroke.Color = Theme.Stroke
    mainStroke.Thickness = 1.2

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 42)
    header.BackgroundColor3 = Theme.Header
    header.BorderSizePixel = 0
    header.Parent = main
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -150, 1, 0)
    title.Position = UDim2.new(0, 14, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "BSS AutoFarm Pro • Без NoClip"
    title.TextColor3 = Theme.Accent
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 86, 0, 26)
    closeBtn.Position = UDim2.new(1, -96, 0.5, -13)
    closeBtn.BackgroundColor3 = Theme.Danger
    closeBtn.Text = "Выгрузить"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 12
    closeBtn.Parent = header
    Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

    local tabBar = Instance.new("Frame")
    tabBar.Size = UDim2.new(1, -20, 0, 34)
    tabBar.Position = UDim2.new(0, 10, 0, 48)
    tabBar.BackgroundTransparency = 1
    tabBar.Parent = main
    local tabLayout = Instance.new("UIListLayout", tabBar)
    tabLayout.FillDirection = Enum.FillDirection.Horizontal
    tabLayout.Padding = UDim.new(0, 8)

    local pagesHolder = Instance.new("Frame")
    pagesHolder.Size = UDim2.new(1, -20, 1, -122)
    pagesHolder.Position = UDim2.new(0, 10, 0, 88)
    pagesHolder.BackgroundColor3 = Theme.Card
    pagesHolder.BorderSizePixel = 0
    pagesHolder.Parent = main
    Instance.new("UICorner", pagesHolder).CornerRadius = UDim.new(0, 8)
    local pageStroke = Instance.new("UIStroke", pagesHolder)
    pageStroke.Color = Theme.Stroke
    pageStroke.Thickness = 1

    local statusLbl = Instance.new("TextLabel")
    statusLbl.Size = UDim2.new(1, -24, 0, 24)
    statusLbl.Position = UDim2.new(0, 12, 1, -28)
    statusLbl.BackgroundTransparency = 1
    statusLbl.Text = "Статус: Ожидание | RightShift — скрыть меню"
    statusLbl.TextColor3 = Theme.Muted
    statusLbl.Font = Enum.Font.Gotham
    statusLbl.TextSize = 12
    statusLbl.TextXAlignment = Enum.TextXAlignment.Left
    statusLbl.Parent = main

    local tabs, pages = {}, {}
    local function SelectTab(name)
        for tName, btn in pairs(tabs) do
            local active = (tName == name)
            TweenService:Create(btn, TweenInfo.new(0.16), {
                BackgroundColor3 = active and Theme.Accent or Theme.Inactive,
                TextColor3 = active and Color3.fromRGB(20, 20, 20) or Theme.Text,
            }):Play()
            pages[tName].Visible = active
        end
    end

    local function CreateTab(name, width)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0, width or 150, 1, 0)
        btn.BackgroundColor3 = Theme.Inactive
        btn.Text = name
        btn.TextColor3 = Theme.Text
        btn.Font = Enum.Font.GothamSemibold
        btn.TextSize = 13
        btn.Parent = tabBar
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)

        local page = Instance.new("ScrollingFrame")
        page.Size = UDim2.new(1, -8, 1, -8)
        page.Position = UDim2.new(0, 4, 0, 4)
        page.BackgroundTransparency = 1
        page.BorderSizePixel = 0
        page.ScrollBarThickness = 4
        page.AutomaticCanvasSize = Enum.AutomaticSize.Y
        page.CanvasSize = UDim2.new(0, 0, 0, 0)
        page.Visible = false
        page.Parent = pagesHolder

        local list = Instance.new("UIListLayout", page)
        list.Padding = UDim.new(0, 7)
        local pad = Instance.new("UIPadding", page)
        pad.PaddingTop = UDim.new(0, 8)
        pad.PaddingBottom = UDim.new(0, 8)
        pad.PaddingLeft = UDim.new(0, 8)
        pad.PaddingRight = UDim.new(0, 8)

        tabs[name] = btn
        pages[name] = page
        btn.MouseButton1Click:Connect(function() SelectTab(name) end)
        return page
    end

    local function AddSectionLabel(page, text, color)
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -4, 0, 22)
        lbl.BackgroundTransparency = 1
        lbl.Text = text
        lbl.TextColor3 = color or Theme.Accent
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = 12
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = page
        return lbl
    end

    local function AddToggle(page, label, tbl, key, onChange)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -4, 0, 32)
        btn.BackgroundColor3 = tbl[key] and Theme.Active or Theme.Inactive
        btn.Text = string.format("%s: %s", label, tbl[key] and "ВКЛ" or "ВЫКЛ")
        btn.TextColor3 = Theme.Text
        btn.Font = Enum.Font.GothamSemibold
        btn.TextSize = 13
        btn.Parent = page
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
        btn.MouseButton1Click:Connect(function()
            tbl[key] = not tbl[key]
            TweenService:Create(btn, TweenInfo.new(0.14), { BackgroundColor3 = tbl[key] and Theme.Active or Theme.Inactive }):Play()
            btn.Text = string.format("%s: %s", label, tbl[key] and "ВКЛ" or "ВЫКЛ")
            if onChange then onChange(tbl[key]) end
        end)
        return btn
    end

    local function AddCycle(page, label, getListFn, tbl, key, formatFn)
        local fmt = formatFn or tostring
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -4, 0, 32)
        btn.BackgroundColor3 = Color3.fromRGB(48, 56, 76)
        btn.Text = string.format("%s: %s", label, fmt(tbl[key]))
        btn.TextColor3 = Theme.Text
        btn.Font = Enum.Font.GothamSemibold
        btn.TextSize = 13
        btn.Parent = page
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
        btn.MouseButton1Click:Connect(function()
            local list = getListFn()
            local idx = table.find(list, tbl[key]) or 0
            local nextIdx = (idx % #list) + 1
            tbl[key] = list[nextIdx]
            btn.Text = string.format("%s: %s", label, fmt(tbl[key]))
        end)
    end

    --// Вкладка 1: Фарм (Улучшенный)
    local farmPage = CreateTab("Фарм", 160)
    AddSectionLabel(farmPage, "Основные настройки авто-фарма (Без NoClip)")
    AddToggle(farmPage, "Авто-фарм", Config, "AutoFarm")
    AddCycle(farmPage, "Поле", WorldQuery.GetAllFieldNames, Config, "SelectedField")
    AddCycle(farmPage, "Маршрут", function() return {"Спираль", "Сетка", "Змейка", "Случайно"} end, Config, "FarmPattern")
    AddToggle(farmPage, "Авто-конвертация у улья", Config, "AutoConvert")
    AddCycle(farmPage, "Порог конвертации", function() return {0.85, 0.90, 0.95, 0.98, 1.00} end, Config, "ConvertThreshold", function(v) return math.floor(v * 100) .. "%" end)
    AddToggle(farmPage, "Авто-удар инструментом", Config, "AutoTool")
    AddToggle(farmPage, "Умный спринклер", Config, "AutoSprinkler")
    AddToggle(farmPage, "Умный сбор токенов", Config, "CollectTokens")
    AddCycle(farmPage, "Радиус токенов", function() return {35, 50, 55, 65, 80} end, Config, "TokenRadius", function(v) return v .. " ст." end)
    AddToggle(farmPage, "Приоритет редких токенов", Config, "PrioritizeRare")

    local statsHeader = AddSectionLabel(farmPage, "Статистика сессии")
    local statsLbl = AddSectionLabel(farmPage, "Мёд: +0 (0/мин) | Токены: 0 | Конверт.: 0", Theme.Muted)

    --// Вкладка 2: Магазин
    local shopPage = CreateTab("Магазин", 160)
    AddSectionLabel(shopPage, "Авто-покупка предметов и улучшений")
    AddToggle(shopPage, "Включить авто-покупку", Config, "AutoBuyEnabled")
    local buyOrder = {
        { id = "Basic Egg",             ru = "Базовое яйцо (Basic Egg)" },
        { id = "Royal Jelly",           ru = "Королевское желе (Royal Jelly)" },
        { id = "Treat",                 ru = "Угощение (Treat)" },
        { id = "Ticket",                ru = "Билет (Ticket)" },
        { id = "Magic Bean",            ru = "Волшебный боб (Magic Bean)" },
        { id = "Gumdrops",              ru = "Жвачка (Gumdrops)" },
        { id = "Porcelain Dipper",      ru = "Фарфоровый сачок (Porcelain Dipper)" },
        { id = "Porcelain Port-O-Hive", ru = "Фарфоровый рюкзак (Porcelain Port-O-Hive)" },
        { id = "Beekeeper's Boots",     ru = "Ботинки пчеловода (Beekeeper's Boots)" },
        { id = "Beekeeper's Mask",      ru = "Маска пчеловода (Beekeeper's Mask)" },
        { id = "Mondo Belt Bag",        ru = "Пояс Мондо (Mondo Belt Bag)" },
        { id = "Honey Mask",            ru = "Медовая маска (Honey Mask)" },
        { id = "Petal Wand",            ru = "Лепестковая палочка (Petal Wand)" },
    }
    for _, item in ipairs(buyOrder) do
        AddToggle(shopPage, item.ru, Config.BuyList, item.id)
    end

    --// Вкладка 3: Движение и др.
    local miscPage = CreateTab("Движение и др.", 180)
    AddSectionLabel(miscPage, "Защита от мобов и движение (Без NoClip)")
    AddToggle(miscPage, "Убегать от мобов", Config, "AvoidMonsters")
    AddToggle(miscPage, "Прыжок при побеге от мобов", Config, "JumpOnEvade")
    AddToggle(miscPage, "Ускорение ходьбы (" .. Config.WalkSpeed .. ")", Config, "WalkSpeedEnabled", function(on)
        if not on and IsAlive() then State.Humanoid.WalkSpeed = State.OrigWalkSpeed end
    end)
    AddToggle(miscPage, "Высокий прыжок (" .. Config.JumpPower .. ")", Config, "JumpPowerEnabled", function(on)
        if not on and IsAlive() then State.Humanoid.JumpPower = State.OrigJumpPower end
    end)
    AddToggle(miscPage, "Авто-диспенсеры и бустеры", Config, "AutoDispensers")
    AddToggle(miscPage, "Анти-АФК", Config, "AntiAFK")

    SelectTab("Фарм")

    -- Обновление статуса и статистики
    task.spawn(function()
        while State.Running and screen.Parent do
            local p, c, h = GetPollenAndCapacity()
            local elapsedMin = math.max(0.05, (os.clock() - State.SessionStart) / 60)
            local gained = math.max(0, h - (State.StartHoney or h))
            local hpm = gained / elapsedMin

            statusLbl.Text = string.format("Статус: %s | Пыльца: %s/%s | RightShift — скрыть", State.Status, FormatNumber(p), FormatNumber(c))
            statsLbl.Text = string.format(
                "Мёд: +%s (%s/мин) | Токены: %d | Конверт.: %d",
                FormatNumber(gained), FormatNumber(hpm), State.TokensCollected, State.Conversions
            )
            task.wait(0.35)
        end
    end)

    TrackConnection(UserInputService.InputBegan:Connect(function(input, processed)
        if not processed and input.KeyCode == Enum.KeyCode.RightShift then
            main.Visible = not main.Visible
        end
    end))

    closeBtn.MouseButton1Click:Connect(function()
        if getgenv and getgenv().__BSS_SUITE_CLEANUP then getgenv().__BSS_SUITE_CLEANUP() end
    end)
end

--// =========================================================================
--// ВЫГРУЗКА / ОЧИСТКА
--// =========================================================================
local function Cleanup()
    State.Running = false
    Config.AutoFarm = false
    Config.AutoBuyEnabled = false
    for _, conn in ipairs(State.Connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(State.Connections)
    if State.Humanoid and State.Humanoid.Parent then
        pcall(function()
            State.Humanoid.WalkSpeed = State.OrigWalkSpeed
            State.Humanoid.JumpPower = State.OrigJumpPower
        end)
    end
    if State.GUI then
        pcall(function() State.GUI:Destroy() end)
        State.GUI = nil
    end
end

if getgenv then getgenv().__BSS_SUITE_CLEANUP = Cleanup end
local uiOk, uiErr = pcall(CreateUI)
if not uiOk then
    warn("[BSS] Ошибка создания UI: " .. tostring(uiErr))
end
