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
      - Авто-квесты с реальным чтением задач из UI (PlayerGui -> Quests) и выполнением (поле / цвет / моб / токены / конвертация), а не просто ходьбой к медведям.
      - Фарм боссов (Mondo Chick, King Beetle, Tunnel Bear, Coconut Crab, Vicious Bee, Commando Chick) с орбитой и сбором лута.
      - Русский интерфейс на 4 вкладки: Фарм | Квесты/Боссы | Магазин | Движение.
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
local HttpService = select(2, pcall(function() return game:GetService("HttpService") end))
if typeof(HttpService) ~= "Instance" then HttpService = nil end
local TeleportService = select(2, pcall(function() return game:GetService("TeleportService") end))
if typeof(TeleportService) ~= "Instance" then TeleportService = nil end
local GuiService = select(2, pcall(function() return game:GetService("GuiService") end))
if typeof(GuiService) ~= "Instance" then GuiService = nil end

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
    SproutsFolder      = "Sprouts",              -- FILL/VERIFY: Workspace.Sprouts
    NPCsFolder         = "NPCs",                 -- FILL/VERIFY: Workspace.NPCs (или Workspace.NPCs / Workspace.Hive...)
    ToysFolder         = "Toys",                 -- FILL/VERIFY: Workspace.Toys
    ParticlesFolder    = "Particles",            -- FILL/VERIFY: Workspace.Particles (Bubbles/Flames/Marks)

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
    UseItemRemote      = "PlayerActivesCommand", -- FILL/VERIFY: Events.PlayerActivesCommand ({ Name = item })
    ToyEventRemote     = "ToyEvent",             -- FILL/VERIFY: Events.ToyEvent
    ClaimHiveRemote    = "ClaimHive",            -- FILL/VERIFY: Events.ClaimHive
    ShopPurchaseRemote = "ItemPackageEvent",     -- FILL/VERIFY: Events.ItemPackageEvent ("Purchase", {Type = ...})
    FeedBeeRemote      = "ConstructHiveCellFromEgg", -- FILL/VERIFY: RemoteSpy проверка аргументов кормёжки ячейки улья
    PlanterRemote      = "PlayerActivesCommand",     -- FILL/VERIFY: RemoteSpy проверка аргументов посадки/сбора плантатора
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
    SprinklerCenterFirst = true,        -- Ставить спринклер в центре поля при заходе / после конверта
    SprinklerCooldown    = 25,
    CollectTokens        = true,
    FastTokenCollect     = true,        -- Быстрая цепочка: мгновенный сброс собранного токена и опрос 0.02с
    TokenRadius          = 55,          -- 35 | 50 | 65 | 80
    PrioritizeRare       = true,
    AutoBubblesFlames    = true,        -- Лопать пузыри / собирать огоньки / пушинки на поле
    StayInMarks          = false,       -- Стоять внутри активных марок (Marks), когда нет токенов
    -- Заполнить точными rbxassetid текстур из Dark Dex при желании (пусто = приоритет по цвету + наличию декали)
    RareTokenTextures    = {},
    AutoSprouts          = false,
    AutoGumdrops         = false,       -- Авто-мармеладки (Gumdrops) прямо на поле
    GumdropsInterval     = 8,           -- Интервал (сек) для Gumdrops
    AutoConsumables      = false,
    ConsumableInterval   = 180,         -- сек между применением бафов
    ConsumablesList = {
        ["Gumdrops"]        = false,
        ["Field Dice"]      = false,
        ["Red Extract"]     = false,
        ["Blue Extract"]    = false,
        ["Glue"]            = false,
        ["Oil"]             = false,
        ["Enzymes"]         = false,
        ["Micro-Converter"] = false,
    },

    -- Мобы (Убегание)
    AvoidMonsters        = true,
    MobSafeDistance      = 26,
    JumpOnEvade          = true,

    -- Авто-квесты (чтение активных задач из UI + авто-взятие + выполнение)
    AutoQuests           = false,
    AutoTakeQuests       = true,      -- Идти брать новый квест, если у выбранного медведя нет активного
    AutoClaimQuests      = true,      -- Сдавать выполненные квесты
    AutoUseQuestItems    = true,      -- Использовать расходники/игрушки, если требует активный квест
    QuestScanInterval    = 2.0,
    QuestNPCList = {
        ["Black Bear"]   = true,
        ["Mother Bear"]  = true,
        ["Brown Bear"]   = true,
        ["Panda Bear"]   = true,
        ["Science Bear"] = true,
        ["Polar Bear"]   = true,
        ["Spirit Bear"]  = false,
        ["Onett"]        = false,
        ["Bucko Bee"]    = false,
        ["Riley Bee"]    = false,
    },

    -- Фарм боссов
    AutoBosses           = false,
    AutoEnterBossCaves   = false,       -- Пробовать заходить в триггер пещеры King Beetle / Tunnel Bear
    BossOrbitRadius      = 16,
    BossLootSeconds      = 5.0,
    BossList = {
        ["Mondo Chick"]    = true,
        ["King Beetle"]    = true,
        ["Tunnel Bear"]    = true,
        ["Coconut Crab"]   = false,
        ["Vicious Bee"]    = true,
        ["Commando Chick"] = false,
    },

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
    AutoClaimHive        = true,
    LowHPRetreat         = true,
    MinHealthPercent     = 0.35,
    AutoWealthClock      = false,
    WealthClockInterval  = 3600,
    AutoDispensers       = false,
    DispenserInterval    = 300,
    WalkSpeedEnabled     = false,
    WalkSpeed            = 32,
    JumpPowerEnabled     = false,
    JumpPower            = 60,
    UseParachute         = true,        -- Использовать парашют / глайдер на спусках и длинных переходах
    ParachuteMinDrop     = 10,          -- Мин. перепад высоты вниз (студов) для раскрытия парашюта
    PathTimeout          = 35,
    StuckThreshold       = 1.0,
    AntiAFK              = true,
    AutoReconnect        = false,
    WebhookEnabled       = false,
    WebhookUrl           = "",
    WebhookInterval      = 600,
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
    LastDispenserTick  = 0,
    LastWealthTick     = 0,
    LastConsumableTick = 0,
    LastWebhookTick    = 0,
    LastHiveTryTick   = 0,
    LastShopTick      = 0,
    LastSprinklerTick = 0,
    LastGliderTick    = 0,
    LastGumdropsTick    = 0,
    LastSproutPos       = nil,
    LastSproutLootUntil = 0,
    SproutPopTime       = 0,
    LastSproutEmptyTicks = 0,
    LastSproutHardStop  = 0,
    RetreatingLowHP     = false,
    LastSprinklerPos  = nil,
    LastFieldName     = nil,
    IgnoredTokens     = {},
    DiagStatus        = "Не проверялось",
    ConfigStatus      = "Не сохранялось",
    -- Маршрутизация
    SpiralAngle       = 0,
    SpiralRadius      = 4,
    SnakeRow          = -1,
    SnakeCol          = -1,
    SnakeDir          = 1,
    GridIndex         = 0,
    -- Квесты и боссы
    FightingMob       = false,
    LastQuestScanTick = 0,
    ActiveQuests      = {},
    QuestStatus       = "Выкл.",
    QuestSummaryText  = "Нет активных задач",
    BossStatus        = "Ожидание",
    BossCooldowns     = {},
    LastNPCClaimTick  = {},
    LastNPCTakeTick   = {},
    LastQuestLogText  = "",
    LastCompletedNPC  = nil,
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

local function IsAnyModeActive()
    return Config.AutoFarm or Config.AutoQuests or Config.AutoBosses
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

local _groundRayParams = RaycastParams.new()
_groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
local _groundRayChar = nil

function Movement.HasGroundAt(pos)
    if not IsAlive() then return false end
    if _groundRayChar ~= State.Character then
        _groundRayChar = State.Character
        _groundRayParams.FilterDescendantsInstances = { State.Character }
    end
    local result = Workspace:Raycast(pos + Vector3.new(0, 6, 0), Vector3.new(0, -28, 0), _groundRayParams)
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

function Movement.MoveToPointDirect(targetPos, timeout, stopDist, abortFn, pollInterval)
    if not IsAlive() then return false end
    local hum = State.Humanoid
    local root = State.RootPart
    timeout = timeout or 4.0
    stopDist = stopDist or 3.5
    local poll = pollInterval or 0.08

    local startTime = os.clock()
    local lastFlatPos = Vector3.new(root.Position.X, 0, root.Position.Z)
    local lastProgressTime = startTime
    local lastMoveIssueTime = startTime
    local unstuckCount = 0

    hum:MoveTo(targetPos)

    while IsAlive() and (os.clock() - startTime) < timeout do
        if abortFn and abortFn() then
            return true
        end
        local now = os.clock()
        local curFlat = Vector3.new(root.Position.X, 0, root.Position.Z)
        local flatDist = (Vector3.new(targetPos.X, 0, targetPos.Z) - curFlat).Magnitude
        if flatDist <= stopDist then
            return true
        end

        if (now - lastMoveIssueTime) >= 0.75 then
            hum:MoveTo(targetPos)
            lastMoveIssueTime = now
        end

        -- Проверяем именно горизонтальное смещение, чтобы прыжки на месте не сбрасывали таймер застревания
        local flatMoved = (curFlat - lastFlatPos).Magnitude
        if flatMoved > 0.55 then
            lastFlatPos = curFlat
            lastProgressTime = now
        elseif (now - lastProgressTime) >= Config.StuckThreshold then
            unstuckCount = unstuckCount + 1
            hum.Jump = true
            local flat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
            if flat.Magnitude > 0.1 then
                local candidate
                if unstuckCount == 3 then
                    candidate = root.Position - flat.Unit * 5.0
                else
                    local side = (unstuckCount % 2 == 0) and Vector3.new(-flat.Z, 0, flat.X).Unit or Vector3.new(flat.Z, 0, -flat.X).Unit
                    candidate = root.Position + side * 4.5
                end
                if not Movement.HasGroundAt(candidate) then
                    local alt = root.Position + (root.Position - candidate)
                    candidate = Movement.HasGroundAt(alt) and alt or root.Position
                end
                hum:MoveTo(candidate)
                task.wait(unstuckCount == 3 and 0.28 or 0.24)
            end
            hum:MoveTo(targetPos)
            lastMoveIssueTime = os.clock()
            lastProgressTime = os.clock()
            if unstuckCount >= 4 then
                return false
            end
        end

        task.wait(poll)
    end
    local finalFlat = (Vector3.new(targetPos.X, 0, targetPos.Z) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude
    return finalFlat <= (stopDist + 2.5)
end

-- Раскрытие парашюта / глайдера (Space в воздухе)
function Movement.DeployParachute()
    if not Config.UseParachute or not IsAlive() or not VirtualInputManager then return false end
    local now = os.clock()
    if (now - State.LastGliderTick) < 1.1 then return false end
    local hum = State.Humanoid
    local root = State.RootPart
    if hum.FloorMaterial ~= Enum.Material.Air then return false end
    -- Раскрываем на апексе прыжка или при падении
    if root.AssemblyLinearVelocity.Y > 6 then return false end
    State.LastGliderTick = now
    pcall(function()
        VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
        task.wait(0.06)
        VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
    end)
    return true
end

-- Короткий спуск на парашюте к точке ниже игрока (без NoClip)
function Movement.TryGlideTo(targetPos, abortCheck, stopDist)
    if not Config.UseParachute or not IsAlive() or not VirtualInputManager then return false end
    local root = State.RootPart
    local hum = State.Humanoid
    local drop = root.Position.Y - targetPos.Y
    local flatVec = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
    local flatDist = flatVec.Magnitude

    -- Планируем только при заметном перепаде высоты вниз и разумной дистанции
    if drop < (Config.ParachuteMinDrop or 10) or flatDist < 18 or flatDist > 260 then
        return false
    end

    -- Быстрая проверка, что впереди не сплошная стена прямо перед лицом
    local wallParams = RaycastParams.new()
    wallParams.FilterType = Enum.RaycastFilterType.Exclude
    wallParams.FilterDescendantsInstances = { State.Character }
    local wallHit = Workspace:Raycast(root.Position + Vector3.new(0, 1.5, 0), flatVec.Unit * 9, wallParams)
    if wallHit then return false end

    State.Status = "Парашют -> полёт к цели"
    local prevAutoRotate = hum.AutoRotate
    hum.AutoRotate = false
    local function restoreControl()
        if hum and hum.Parent then
            pcall(function()
                hum:Move(Vector3.zero, false)
                hum.AutoRotate = prevAutoRotate
            end)
        end
    end

    -- Начальный прыжок и вектор в мировых координатах (без CFrame.lookAt, который конфликтует с глайдером)
    local startDir = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
    if startDir.Magnitude > 0.1 then
        hum:Move(startDir.Unit, false)
    end
    hum.Jump = true
    task.wait(0.24)
    if not IsAlive() or (abortCheck and abortCheck()) then
        restoreControl()
        return false
    end

    Movement.DeployParachute()

    local glideStart = os.clock()
    local maxGlideTime = 7.0
    local landedFrames = 0
    while IsAlive() and (os.clock() - glideStart) < maxGlideTime do
        if abortCheck and abortCheck() then break end
        local delta = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z)
        local curFlat = delta.Magnitude
        local yDiff = math.abs(root.Position.Y - targetPos.Y)
        local onGround = hum.FloorMaterial ~= Enum.Material.Air

        -- Считаем долетел ТОЛЬКО если уже на земле или почти на одной высоте с целью
        if curFlat <= (stopDist or 9.0) and (onGround or yDiff <= 6.5) then
            break
        end

        if curFlat > 1.5 then
            hum:Move(delta.Unit, false)
        else
            -- Уже над точкой: прекращаем лететь дальше, ждём приземления вниз
            hum:Move(Vector3.zero, false)
        end

        if not onGround then
            landedFrames = 0
            if root.AssemblyLinearVelocity.Y < -14 and (os.clock() - State.LastGliderTick) >= 1.2 then
                Movement.DeployParachute()
            end
        else
            landedFrames = landedFrames + 1
            if landedFrames >= 3 then break end
        end
        task.wait(0.04)
    end

    restoreControl()
    if not IsAlive() then return false end
    local finalFlat = Vector3.new(targetPos.X - root.Position.X, 0, targetPos.Z - root.Position.Z).Magnitude
    local finalY = math.abs(root.Position.Y - targetPos.Y)
    return hum.FloorMaterial ~= Enum.Material.Air and finalFlat <= (stopDist or 9.0) + 3.0 and finalY <= 8.0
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

    -- Если цель заметно ниже — сначала пробуем спуск на парашюте (экономит время на обходах)
    if Config.UseParachute and (root.Position.Y - targetPos.Y) >= (Config.ParachuteMinDrop or 10) then
        if Movement.TryGlideTo(targetPos, abortCheck, stopDist) then
            return true
        end
        if not IsAlive() or (abortCheck and abortCheck()) then return false end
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
        pcall(function() path:Destroy() end)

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

function WorldQuery.GetFieldAtPosition(pos)
    local zones = GetFolder(Workspace, GamePaths.FlowerZonesFolder)
    if not zones or not pos then return nil end
    local best, bestDist = nil, math.huge
    for _, child in ipairs(zones:GetChildren()) do
        local part = child:IsA("BasePart") and child or (child:IsA("Model") and (child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")))
        if part and math.abs(pos.Y - part.Position.Y) <= 18 then
            local halfX = (part.Size.X * 0.5) + 4
            local halfZ = (part.Size.Z * 0.5) + 4
            if math.abs(pos.X - part.Position.X) <= halfX and math.abs(pos.Z - part.Position.Z) <= halfZ then
                local d = (pos - part.Position).Magnitude
                if d < bestDist then
                    best, bestDist = part, d
                end
            end
        end
    end
    return best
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
    local spawnPos = hive:FindFirstChild("SpawnPos") or hive:FindFirstChild("Platform") or hive:FindFirstChild("Pad") or hive.PrimaryPart or hive:FindFirstChildWhichIsA("BasePart")
    if spawnPos and spawnPos:IsA("BasePart") then
        return Movement.GetGroundPointNear(spawnPos.Position, 3)
    elseif spawnPos and spawnPos:IsA("CFrameValue") then
        return Movement.GetGroundPointNear(spawnPos.Value.Position, 3)
    end
    return nil
end

-- Умный поиск токенов: прямоугольные границы поля, высота, пол (Raycast), игнор и приоритет редких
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
    local halfX = (fieldPart.Size.X * 0.5) + 4.0
    local halfZ = (fieldPart.Size.Z * 0.5) + 4.0
    local useBox = fieldPart.Size.X > 16 and fieldPart.Size.Z > 16
    local candidates = {}

    for _, token in ipairs(folder:GetChildren()) do
        if token:IsA("BasePart") and token.Transparency < 0.85 and not State.IgnoredTokens[token] then
            local tokPos = token.Position
            local heightDiff = math.abs(tokPos.Y - playerPos.Y)
            if heightDiff <= 10 then
                local inBounds
                if useBox then
                    inBounds = math.abs(tokPos.X - fieldCenter.X) <= halfX
                        and math.abs(tokPos.Z - fieldCenter.Z) <= halfZ
                        and (tokPos - playerPos).Magnitude <= maxRadius
                else
                    inBounds = (tokPos - fieldCenter).Magnitude <= maxRadius
                end
                if inBounds then
                    local dist = (tokPos - playerPos).Magnitude
                    local score = dist
                    -- Бонус за ближний кластер (подбираем соседние токены подряд без зигзагов)
                    if Config.FastTokenCollect and dist <= 16 then
                        score = score * 0.82
                    end
                    -- Приоритет редких токенов: таблица RareTokenTextures (BackDecal/FrontDecal) + цвет способности
                    if Config.PrioritizeRare then
                        local back = token:FindFirstChild("BackDecal")
                        local front = token:FindFirstChild("FrontDecal")
                        local tex = (back and back:IsA("Decal") and back.Texture) or (front and front:IsA("Decal") and front.Texture) or ""
                        local matchedRare = false
                        if tex ~= "" and Config.RareTokenTextures then
                            for _, pat in ipairs(Config.RareTokenTextures) do
                                if pat ~= "" and string.find(tex, pat, 1, true) then
                                    matchedRare = true
                                    break
                                end
                            end
                        end
                        if matchedRare then
                            score = score * 0.42
                        elseif token.Color ~= Color3.fromRGB(255, 255, 255) then
                            score = score * 0.65
                        end
                    end
                    -- Штраф за почти исчезнувшие токены
                    if token.Transparency > 0.45 then
                        score = score * 1.4
                    end
                    table.insert(candidates, { token = token, score = score, pos = tokPos })
                end
            end
        end
    end

    table.sort(candidates, function(a, b) return a.score < b.score end)
    -- Проверяем пол через Raycast только для топ-5 кандидатов, чтобы не нагружать кадры
    for i = 1, math.min(5, #candidates) do
        local c = candidates[i]
        if Movement.HasGroundAt(c.pos) then
            return c.token
        else
            State.IgnoredTokens[c.token] = now + 2.5
        end
    end
    return nil
end


-- Поиск пузырей / огоньков / пушинок / марок внутри границ активного поля
function WorldQuery.FindFieldFeature(fieldPart, kind)
    if not IsAlive() or not fieldPart then return nil end
    local searchFolders = {
        GetFolder(Workspace, GamePaths.ParticlesFolder),
    }
    if kind == "bubble_flame" then
        table.insert(searchFolders, GetFolder(Workspace, "Bubbles"))
        table.insert(searchFolders, GetFolder(Workspace, "Flames"))
    elseif kind == "mark" then
        table.insert(searchFolders, GetFolder(Workspace, "Marks"))
    end

    local playerPos = State.RootPart.Position
    local fc = fieldPart.Position
    local halfX = (fieldPart.Size.X * 0.5) + 2.0
    local halfZ = (fieldPart.Size.Z * 0.5) + 2.0
    local best, bestDist = nil, math.huge

    for _, folder in ipairs(searchFolders) do
        if folder then
            for _, obj in ipairs(folder:GetChildren()) do
                local nLow = string.lower(obj.Name)
                local match = false
                if kind == "bubble_flame" then
                    match = string.find(nLow, "bubble", 1, true) ~= nil
                        or string.find(nLow, "flame", 1, true) ~= nil
                        or string.find(nLow, "fuzz", 1, true) ~= nil
                elseif kind == "mark" then
                    match = string.find(nLow, "mark", 1, true) ~= nil
                end
                if match then
                    local part = obj:IsA("BasePart") and obj or (obj:IsA("Model") and (obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")))
                    if part and part.Parent and part.Transparency < 0.9 then
                        local p = part.Position
                        if math.abs(p.Y - playerPos.Y) <= 10
                            and math.abs(p.X - fc.X) <= halfX
                            and math.abs(p.Z - fc.Z) <= halfZ then
                            local d = (p - playerPos).Magnitude
                            if d < bestDist then
                                best, bestDist = part, d
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

function WorldQuery.GetMobEscapeVector(safeDist)
    local folder = GetFolder(Workspace, GamePaths.MonstersFolder)
    if not folder or not IsAlive() then return nil, 0 end
    local playerPos = State.RootPart.Position
    local totalRepulsion = Vector3.zero
    local threatCount = 0
    for _, mob in ipairs(folder:GetChildren()) do
        local hum = mob:FindFirstChildOfClass("Humanoid")
        local alive = (not hum) or hum.Health > 0
        local mobRoot = alive and (mob:FindFirstChild("HumanoidRootPart") or (mob:IsA("Model") and mob.PrimaryPart) or mob:FindFirstChildWhichIsA("BasePart"))
        if mobRoot and math.abs(playerPos.Y - mobRoot.Position.Y) <= 14 then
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
    if State.Humanoid.FloorMaterial == Enum.Material.Air then return end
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

function Actions.TryUseGumdrops()
    if not Config.AutoGumdrops or not IsAlive() then return false end
    local now = os.clock()
    local interval = Config.GumdropsInterval or 8
    if (now - State.LastGumdropsTick) < interval then return false end
    State.LastGumdropsTick = now

    local fired = false
    local remote = GetRemote(GamePaths.UseItemRemote)
    if remote then
        local ok = pcall(function()
            if remote:IsA("RemoteEvent") then
                remote:FireServer({ Name = "Gumdrops" })
            elseif remote:IsA("RemoteFunction") then
                remote:InvokeServer({ Name = "Gumdrops" })
            end
        end)
        if ok then
            fired = true
            print(string.format("[BSS Gumdrops] Отправлен %s (интервал %dс)", remote.Name, interval))
        else
            warn("[BSS Gumdrops] Ошибка вызова " .. remote.Name)
        end
    else
        warn("[BSS Gumdrops] Remote не найден: " .. tostring(GamePaths.UseItemRemote))
    end

    -- Резерв: если Gumdrops есть в хотбаре UI, пробуем активировать кнопку (если доступен firesignal)
    if type(firesignal) == "function" then
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local sg = pg and pg:FindFirstChild("ScreenGui")
        if sg then
            for _, btn in ipairs(sg:GetDescendants()) do
                if btn:IsA("GuiButton") and string.find(string.lower(btn.Name), "gumdrop", 1, true) then
                    pcall(firesignal, btn.MouseButton1Click)
                    pcall(firesignal, btn.Activated)
                    fired = true
                    break
                end
            end
        end
    end
    return fired
end

function Actions.TriggerConvert()
    local remote = GetRemote(GamePaths.MakeHoneyRemote)
    if remote and remote:IsA("RemoteEvent") then
        pcall(function() remote:FireServer("ToggleHoneyMaking") end)
    elseif VirtualInputManager then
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

function Actions.RunWealthClock()
    local remote = GetRemote(GamePaths.ToyEventRemote)
    if not remote or not remote:IsA("RemoteEvent") then return end
    pcall(function() remote:FireServer("Wealth Clock") end)
end

function Actions.TryClaimFreeHive()
    if not IsAlive() or WorldQuery.FindOwnedHive() then return false end
    local hives = GetFolder(Workspace, GamePaths.HiveFolder)
    if not hives then return false end

    local bestHive, bestPos, bestDist = nil, nil, math.huge
    for _, hive in ipairs(hives:GetChildren()) do
        local owner = hive:FindFirstChild("Owner")
        local isFree = (owner == nil) or (owner:IsA("ObjectValue") and owner.Value == nil) or (owner:IsA("StringValue") and owner.Value == "")
        if isFree then
            local pos = WorldQuery.GetHiveStandPosition(hive)
            if pos then
                local d = (pos - State.RootPart.Position).Magnitude
                if d < bestDist then
                    bestHive, bestPos, bestDist = hive, pos, d
                end
            end
        end
    end

    if not bestHive or not bestPos then return false end
    State.Status = "Иду занимать свободный улей"
    local reached = Movement.PathfindTo(bestPos, function() return not Config.AutoClaimHive end, 8.5, 4)
    if reached and IsAlive() then
        local remote = GetRemote(GamePaths.ClaimHiveRemote)
        local hiveId = tonumber(bestHive.Name:match("%d+"))
        if remote and remote:IsA("RemoteEvent") then
            pcall(function()
                if hiveId then
                    remote:FireServer(hiveId)
                else
                    remote:FireServer(bestHive.Name)
                end
            end)
        end
        if VirtualInputManager then
            pcall(function()
                VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
                task.wait(0.08)
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
            end)
        end
        task.wait(0.4)
        return WorldQuery.FindOwnedHive() ~= nil
    end
    return false
end

function Actions.SendWebhook(msg)
    if not Config.WebhookEnabled or not Config.WebhookUrl or Config.WebhookUrl == "" then return end
    local req = (syn and syn.request) or http_request or request
    if not req or not HttpService then return end
    pcall(function()
        req({
            Url = Config.WebhookUrl,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ content = tostring(msg) }),
        })
    end)
end

--// Сохранение / загрузка конфига (bss_config.json)
local CONFIG_FILE = "bss_config.json"

local function SaveConfig()
    if not (writefile and HttpService) then
        State.ConfigStatus = "writefile недоступен"
        return false
    end
    local ok, err = pcall(function()
        local data = {
            SelectedField    = Config.SelectedField,
            FarmPattern      = Config.FarmPattern,
            AutoConvert      = Config.AutoConvert,
            ConvertThreshold = Config.ConvertThreshold,
            AutoTool         = Config.AutoTool,
            AutoSprinkler      = Config.AutoSprinkler,
            CollectTokens      = Config.CollectTokens,
            FastTokenCollect   = Config.FastTokenCollect,
            TokenRadius        = Config.TokenRadius,
            PrioritizeRare       = Config.PrioritizeRare,
            SprinklerCenterFirst = Config.SprinklerCenterFirst,
            AutoBubblesFlames    = Config.AutoBubblesFlames,
            StayInMarks          = Config.StayInMarks,
            AutoEnterBossCaves   = Config.AutoEnterBossCaves,
            AutoSprouts        = Config.AutoSprouts,
            AutoGumdrops       = Config.AutoGumdrops,
            GumdropsInterval   = Config.GumdropsInterval,
            AutoConsumables    = Config.AutoConsumables,
            ConsumableInterval = Config.ConsumableInterval,
            ConsumablesList    = Config.ConsumablesList,
            AvoidMonsters      = Config.AvoidMonsters,
            MobSafeDistance    = Config.MobSafeDistance,
            JumpOnEvade        = Config.JumpOnEvade,
            AutoClaimHive      = Config.AutoClaimHive,
            LowHPRetreat       = Config.LowHPRetreat,
            AutoWealthClock    = Config.AutoWealthClock,
            AutoDispensers     = Config.AutoDispensers,
            WalkSpeedEnabled   = Config.WalkSpeedEnabled,
            WalkSpeed          = Config.WalkSpeed,
            JumpPowerEnabled   = Config.JumpPowerEnabled,
            JumpPower          = Config.JumpPower,
            UseParachute       = Config.UseParachute,
            ParachuteMinDrop   = Config.ParachuteMinDrop,
            AntiAFK            = Config.AntiAFK,
            AutoReconnect      = Config.AutoReconnect,
            WebhookEnabled     = Config.WebhookEnabled,
            WebhookUrl         = Config.WebhookUrl,
            AutoQuests         = Config.AutoQuests,
            AutoTakeQuests     = Config.AutoTakeQuests,
            AutoClaimQuests    = Config.AutoClaimQuests,
            AutoUseQuestItems  = Config.AutoUseQuestItems,
            QuestNPCList       = Config.QuestNPCList,
            AutoBosses         = Config.AutoBosses,
            BossList           = Config.BossList,
            BuyList            = Config.BuyList,
        }
        writefile(CONFIG_FILE, HttpService:JSONEncode(data))
    end)
    State.ConfigStatus = ok and "Сохранено в " .. CONFIG_FILE or ("Ошибка: " .. tostring(err))
    return ok
end

local function LoadConfig()
    if not (readfile and isfile and HttpService) then return false end
    local existsOk, exists = pcall(isfile, CONFIG_FILE)
    if not (existsOk and exists) then return false end
    local ok, decoded = pcall(function()
        return HttpService:JSONDecode(readfile(CONFIG_FILE))
    end)
    if not ok or type(decoded) ~= "table" then return false end
    for k, v in pairs(decoded) do
        if k == "BuyList" and type(v) == "table" then
            for item, flag in pairs(v) do
                if Config.BuyList[item] ~= nil and type(flag) == "boolean" then
                    Config.BuyList[item] = flag
                end
            end
        elseif k == "ConsumablesList" and type(v) == "table" then
            for item, flag in pairs(v) do
                if Config.ConsumablesList[item] ~= nil and type(flag) == "boolean" then
                    Config.ConsumablesList[item] = flag
                end
            end
        elseif k == "BossList" and type(v) == "table" then
            for item, flag in pairs(v) do
                if Config.BossList[item] ~= nil and type(flag) == "boolean" then
                    Config.BossList[item] = flag
                end
            end
        elseif k == "QuestNPCList" and type(v) == "table" then
            for item, flag in pairs(v) do
                if Config.QuestNPCList[item] ~= nil and type(flag) == "boolean" then
                    Config.QuestNPCList[item] = flag
                end
            end
        elseif Config[k] ~= nil and type(Config[k]) == type(v) then
            Config[k] = v
        end
    end
    State.ConfigStatus = "Загружен " .. CONFIG_FILE
    return true
end

LoadConfig()

--// Диагностика путей GamePaths
local function RunDiagnostics()
    local checks = {
        { "Workspace." .. GamePaths.FlowerZonesFolder,  GetFolder(Workspace, GamePaths.FlowerZonesFolder) ~= nil },
        { "Workspace." .. GamePaths.CollectiblesFolder, GetFolder(Workspace, GamePaths.CollectiblesFolder) ~= nil },
        { "Workspace." .. GamePaths.HiveFolder,         GetFolder(Workspace, GamePaths.HiveFolder) ~= nil },
        { "Workspace." .. GamePaths.MonstersFolder,     GetFolder(Workspace, GamePaths.MonstersFolder) ~= nil },
        { "Workspace." .. GamePaths.SproutsFolder,      GetFolder(Workspace, GamePaths.SproutsFolder) ~= nil },
        { "Workspace." .. GamePaths.NPCsFolder,         GetFolder(Workspace, GamePaths.NPCsFolder) ~= nil },
        { "Workspace." .. GamePaths.ToysFolder,         GetFolder(Workspace, GamePaths.ToysFolder) ~= nil },
        { "CoreStats",                                  LocalPlayer:FindFirstChild(GamePaths.CoreStatsFolder) ~= nil },
        { "Remote:" .. GamePaths.ToolCollectRemote,     GetRemote(GamePaths.ToolCollectRemote) ~= nil },
        { "Remote:" .. GamePaths.MakeHoneyRemote,       GetRemote(GamePaths.MakeHoneyRemote) ~= nil },
        { "Remote:" .. GamePaths.SprinklerRemote,       GetRemote(GamePaths.SprinklerRemote) ~= nil },
        { "Remote:" .. GamePaths.ToyEventRemote,        GetRemote(GamePaths.ToyEventRemote) ~= nil },
        { "Remote:" .. GamePaths.ClaimHiveRemote,       GetRemote(GamePaths.ClaimHiveRemote) ~= nil },
        { "Remote:" .. GamePaths.ShopPurchaseRemote,    GetRemote(GamePaths.ShopPurchaseRemote) ~= nil },
    }
    local found, missing = 0, {}
    for _, c in ipairs(checks) do
        if c[2] then
            found = found + 1
        else
            table.insert(missing, c[1])
        end
    end
    local summary = string.format("Найдено: %d/%d", found, #checks)
    if #missing > 0 then
        warn("[BSS Диагностика] Не найдено: " .. table.concat(missing, ", "))
        summary = summary .. " (см. F9)"
    else
        print("[BSS Диагностика] Все пути найдены!")
    end
    State.DiagStatus = summary
    return summary
end

--// Поиск ближайшего активного ростка (Sprout)
function WorldQuery.FindNearestSprout()
    local folder = GetFolder(Workspace, GamePaths.SproutsFolder)
    if not folder or not IsAlive() then return nil end

    local best, bestPos, bestDist = nil, nil, math.huge
    for _, obj in ipairs(folder:GetChildren()) do
        local part = nil
        if obj:IsA("BasePart") then
            part = obj
        elseif obj:IsA("Model") then
            part = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
        end
        if part and part.Parent then
            local d = (part.Position - State.RootPart.Position).Magnitude
            if d < bestDist then
                best, bestPos, bestDist = part, part.Position, d
            end
        end
    end
    if not best then return nil end
    return { part = best, pos = bestPos, dist = bestDist }
end

--// Авто-расходники на поле
function Actions.UseFieldConsumables(pollenRatio)
    local remote = GetRemote(GamePaths.UseItemRemote)
    if not remote then return end
    for itemName, enabled in pairs(Config.ConsumablesList) do
        if enabled then
            local allow = true
            if itemName == "Micro-Converter" then
                allow = (pollenRatio >= 0.90)
            end
            if allow then
                pcall(function()
                    if remote:IsA("RemoteEvent") then
                        remote:FireServer({ Name = itemName })
                    elseif remote:IsA("RemoteFunction") then
                        remote:InvokeServer({ Name = itemName })
                    end
                end)
                task.wait(0.18)
            end
        end
    end
end

--// Auto-Reconnect при кике / обрыве
if GuiService and TeleportService then
    TrackConnection(GuiService.ErrorMessageChanged:Connect(function(msg)
        if Config.AutoReconnect and msg and msg ~= "" then
            task.wait(2.0)
            pcall(function()
                TeleportService:Teleport(game.PlaceId, LocalPlayer)
            end)
        end
    end))
end

TrackConnection(LocalPlayer.Idled:Connect(function()
    if Config.AntiAFK and VirtualUser then
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end
end))

--// =========================================================================
--// СИСТЕМА АВТО-КВЕСТОВ (ЧТЕНИЕ UI + ПАРСИНГ + РЕАЛЬНОЕ ВЫПОЛНЕНИЕ)
--// =========================================================================
local QuestSystem = {}

local KnownQuestNPCs = {
    "Black Bear", "Mother Bear", "Brown Bear", "Panda Bear",
    "Science Bear", "Polar Bear", "Onett", "Spirit Bear",
    "Bucko Bee", "Riley Bee", "Dapper Bear", "Bee Bear",
    "Sun Bear", "Gummy Bear", "Robo Bear",
}

local KnownMobTargets = {
    { match = "ladybug",        monster = "Ladybug",        fields = { "Mushroom Field", "Strawberry Field", "Clover Field" } },
    { match = "rhino beetle",   monster = "Rhino Beetle",   fields = { "Blue Flower Field", "Bamboo Field", "Clover Field", "Pineapple Patch" } },
    { match = "spider",         monster = "Spider",         fields = { "Spider Field" } },
    { match = "mantis",         monster = "Mantis",         fields = { "Pine Tree Forest", "Pineapple Patch" } },
    { match = "scorpion",       monster = "Scorpion",       fields = { "Rose Field" } },
    { match = "werewolf",       monster = "Werewolf",       fields = { "Cactus Field", "Pumpkin Patch", "Pine Tree Forest" } },
    { match = "king beetle",    monster = "King Beetle",    fields = {} },
    { match = "tunnel bear",    monster = "Tunnel Bear",    fields = {} },
    { match = "mondo chick",    monster = "Mondo Chick",    fields = { "Mountain Top Field" } },
    { match = "coconut crab",   monster = "Coconut Crab",   fields = { "Coconut Field" } },
    { match = "stump snail",    monster = "Stump Snail",    fields = { "Stump Field" } },
    { match = "vicious",        monster = "Vicious Bee",    fields = {} },
    { match = "commando",       monster = "Commando Chick", fields = {} },
    { match = "aphid",          monster = "Aphid",          fields = {} },
}

local ColorFieldsMap = {
    red   = { "Mushroom Field", "Strawberry Field", "Rose Field", "Pepper Patch" },
    blue  = { "Blue Flower Field", "Bamboo Field", "Pine Tree Forest", "Stump Field" },
    white = { "Dandelion Field", "Spider Field", "Pineapple Patch", "Coconut Field" },
}

local function CleanNumberStr(s)
    if not s then return nil end
    -- Убираем разделители разрядов: пробелы, запятые и точки в формате 9.287 / 25.000
    local stripped = string.gsub(s, "[,.%s]", "")
    return tonumber(stripped)
end

local function ParseProgressFromText(text)
    if not text then return nil, nil end
    local a, b = string.match(text, "([%d,.]+)%s*/%s*([%d,.]+)")
    if a and b then
        return CleanNumberStr(a), CleanNumberStr(b)
    end
    return nil, nil
end

local NPCAliasesRU = {
    { npc = "Brown Bear",   keys = { "бурый медведь", "бурому медведю", "brown bear" } },
    { npc = "Black Bear",   keys = { "черный медведь", "чёрный медведь", "black bear" } },
    { npc = "Mother Bear",  keys = { "мать медведь", "медведь-мама", "мама-медведь", "mother bear" } },
    { npc = "Panda Bear",   keys = { "панда", "panda bear" } },
    { npc = "Science Bear", keys = { "научный медведь", "science bear" } },
    { npc = "Polar Bear",   keys = { "полярный медведь", "polar bear" } },
    { npc = "Spirit Bear",  keys = { "дух медведь", "медведь-дух", "spirit bear" } },
}

local function MatchNPCName(text)
    if not text then return nil end
    local low = string.lower(text)
    for _, npc in ipairs(KnownQuestNPCs) do
        if string.find(low, string.lower(npc), 1, true) then
            return npc
        end
    end
    for _, entry in ipairs(NPCAliasesRU) do
        for _, key in ipairs(entry.keys) do
            if string.find(low, key, 1, true) then
                return entry.npc
            end
        end
    end
    return nil
end

-- Простые подстроки (plain=true): в Luau класс %w НЕ матчит кириллицу!
local FieldAliasesRU = {
    { field = "Sunflower Field",     keys = { "sunflower", "подсолнух" } },
    { field = "Dandelion Field",     keys = { "dandelion", "одуванчик" } },
    { field = "Mushroom Field",      keys = { "mushroom", "гриб" } },
    { field = "Blue Flower Field",   keys = { "blue flower", "синих цвет", "синие цвет", "синего цвет", "синий цвет", "голуб" } },
    { field = "Clover Field",        keys = { "clover", "клевер" } },
    { field = "Spider Field",        keys = { "spider field", "пауч", "поля паук", "паучье" } },
    { field = "Strawberry Field",    keys = { "strawberry", "клубни" } },
    { field = "Bamboo Field",        keys = { "bamboo", "бамбук" } },
    { field = "Pineapple Patch",     keys = { "pineapple", "ананас" } },
    { field = "Stump Field",         keys = { "stump field", "пень", "пенёк", "пне", "пня" } },
    { field = "Cactus Field",        keys = { "cactus", "кактус" } },
    { field = "Pumpkin Patch",       keys = { "pumpkin", "тыкв" } },
    { field = "Pine Tree Forest",    keys = { "pine tree", "pine forest", "соснов", "сосен" } },
    { field = "Rose Field",          keys = { "rose field", "розов", "поля роз", "с роз" } },
    { field = "Mountain Top Field",  keys = { "mountain top", "mountain", "горн", "вершин" } },
    { field = "Pepper Patch",        keys = { "pepper", "перц", "перец" } },
    { field = "Coconut Field",       keys = { "coconut", "кокос" } },
}

local function MatchFieldNameInText(text)
    if not text then return nil end
    local low = string.lower(text)
    -- 1. Русские и английские алиасы (plain=true, без ASCII-%w проблем)
    for _, entry in ipairs(FieldAliasesRU) do
        for _, key in ipairs(entry.keys) do
            if string.find(low, key, 1, true) then
                return entry.field
            end
        end
    end
    -- 2. Реальные имена из Workspace.FlowerZones
    local allFields = WorldQuery.GetAllFieldNames()
    table.sort(allFields, function(a, b) return #a > #b end)
    for _, field in ipairs(allFields) do
        local fLow = string.lower(field)
        if string.find(low, fLow, 1, true) then
            return field
        end
        local short = string.gsub(fLow, "%s+field$", "")
        if #short >= 4 and string.find(low, short, 1, true) then
            return field
        end
    end
    return nil
end

local function MatchMobTargetInText(text)
    if not text then return nil end
    local low = string.lower(text)
    if not (string.find(low, "defeat", 1, true) or string.find(low, "kill", 1, true) or string.find(low, "battle", 1, true) or string.find(low, "побед", 1, true) or string.find(low, "убей", 1, true) or string.find(low, "уничтож", 1, true)) then
        return nil
    end
    for _, info in ipairs(KnownMobTargets) do
        if string.find(low, info.match, 1, true) then
            return info
        end
    end
    return nil
end

local function PickColorField(colorKey)
    local list = ColorFieldsMap[colorKey]
    if not list then return Config.SelectedField end
    for _, f in ipairs(list) do
        if f == Config.SelectedField then return f end
    end
    for _, f in ipairs(list) do
        if WorldQuery.GetFieldPart(f) then return f end
    end
    return list[1]
end

local function FindQuestsContainer()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    local screenGui = pg:FindFirstChild("ScreenGui")
    if screenGui then
        local menus = screenGui:FindFirstChild("Menus")
        local children = menus and menus:FindFirstChild("Children")
        local quests = children and children:FindFirstChild("Quests")
        if quests then return quests end
    end
    -- Резервный поиск по PlayerGui, если иерархия изменится
    for _, desc in ipairs(pg:GetDescendants()) do
        if desc.Name == "Quests" and (desc:IsA("Frame") or desc:IsA("ScrollingFrame")) then
            return desc
        end
    end
    return nil
end

function QuestSystem.ClassifyObjective(text, cur, target, contextText)
    local low = string.lower(text or "")
    local ctxLow = string.lower(contextText or "")
    local combined = (ctxLow ~= "" and (low .. " " .. ctxLow)) or low
    local done = (target and target > 0 and cur and cur >= target)
        or string.find(low, "complete", 1, true) ~= nil
        or string.find(low, "завершено", 1, true) ~= nil
        or string.find(low, "задание выполнено", 1, true) ~= nil
        or string.find(low, "выполнено", 1, true) ~= nil

    local obj = {
        raw = text or "",
        cur = cur,
        target = target,
        done = done,
        kind = "pollen",
        field = nil,
        mobInfo = nil,
        useGoo = false,
        fieldMatched = false,
    }
    if done then return obj end

    local mobInfo = MatchMobTargetInText(low) or MatchMobTargetInText(combined)
    if mobInfo then
        obj.kind = "mob"
        obj.mobInfo = mobInfo
        return obj
    end

    if (string.find(low, "convert", 1, true) or string.find(low, "конверт", 1, true) or string.find(low, "перераб", 1, true))
        and (string.find(low, "pollen", 1, true) or string.find(low, "пыльц", 1, true)) then
        obj.kind = "convert"
        return obj
    end

    -- Задачи "покормить / дать пчёлам" (treats/fruits) — помечаем отдельно
    if string.find(low, "feed ", 1, true)
        or string.find(low, "покорм", 1, true)
        or string.find(low, "накорм", 1, true)
        or string.find(low, "дать пч", 1, true)
        or string.find(low, "дайте пч", 1, true) then
        obj.kind = "feed"
        return obj
    end

    -- Плантаторы (Planters) — требуют ручного выбора/сбора
    if string.find(low, "planter", 1, true) or string.find(low, "плантат", 1, true) or string.find(low, "нектар", 1, true) or string.find(low, "nectar", 1, true) then
        obj.kind = "manual"
        obj.manualTag = "плантатор/нектар"
        return obj
    end

    -- Memory Match — мини-игра вручную
    if string.find(low, "memory match", 1, true) or string.find(low, "памят", 1, true) or string.find(low, "совпад", 1, true) then
        obj.kind = "manual"
        obj.manualTag = "Memory Match"
        return obj
    end

    -- Share Jelly Beans
    if (string.find(low, "share", 1, true) or string.find(low, "подел", 1, true))
        and (string.find(low, "jelly bean", 1, true) or string.find(low, "боб", 1, true) or string.find(low, "мармелад", 1, true)) then
        obj.kind = "use_item"
        obj.itemName = "Jelly Beans"
        return obj
    end

    -- Use items / toys / boosters
    local usableItems = {
        { item = "Gumdrops",        keys = { "gumdrop", "жвач" } },
        { item = "Field Dice",      keys = { "field dice", "кубик" } },
        { item = "Magic Bean",      keys = { "magic bean", "волшебн" } },
        { item = "Glitter",         keys = { "glitter", "блест", "блёст" } },
        { item = "Stinger",         keys = { "stinger", "жал" } },
        { item = "Red Extract",     keys = { "red extract", "красный экстракт" } },
        { item = "Blue Extract",    keys = { "blue extract", "синий экстракт" } },
        { item = "Glue",            keys = { "glue", "клей" } },
        { item = "Oil",             keys = { "oil", "масло" } },
        { item = "Enzymes",         keys = { "enzyme", "фермент" } },
        { item = "Tropical Drink",  keys = { "tropical drink", "тропич" } },
        { item = "Micro-Converter", keys = { "micro-converter", "микро-конверт" } },
    }
    if string.find(low, "use ", 1, true) or string.find(low, "использ", 1, true) or string.find(low, "примен", 1, true) then
        for _, u in ipairs(usableItems) do
            for _, k in ipairs(u.keys) do
                if string.find(low, k, 1, true) then
                    obj.kind = "use_item"
                    obj.itemName = u.item
                    return obj
                end
            end
        end
        if string.find(low, "booster", 1, true) or string.find(low, "бустер", 1, true) or string.find(low, "диспенс", 1, true) or string.find(low, "dispenser", 1, true) then
            obj.kind = "dispenser"
            return obj
        end
    end

    -- Discover / Обнаружить виды пчёл — вручную (требует вылупления яиц/роял-желе)
    if string.find(low, "discover", 1, true) or string.find(low, "обнаруж", 1, true) then
        obj.kind = "manual"
        obj.manualTag = "новые пчёлы"
        return obj
    end

    -- Goo-задачи (применяем Gumdrops, если включено AutoUseQuestItems)
    if string.find(low, "goo", 1, true) or string.find(low, "слиз", 1, true) or string.find(low, "жвач", 1, true) then
        obj.useGoo = true
    end

    if string.find(combined, "goo", 1, true) then
        obj.useGoo = true
    end

    local field = MatchFieldNameInText(low) or MatchFieldNameInText(ctxLow)
    if field then
        obj.kind = "field"
        obj.field = field
        obj.fieldMatched = true
        return obj
    end

    if string.find(low, "token", 1, true) or string.find(low, "жетон", 1, true) or string.find(low, "токен", 1, true) then
        obj.kind = "token"
        return obj
    end

    if string.find(combined, "red pollen", 1, true) or string.find(combined, "красн", 1, true) then
        obj.kind = "field"
        obj.field = ColorFieldsMap.red[1]
        obj.fieldMatched = true
        return obj
    elseif string.find(combined, "blue pollen", 1, true) or string.find(combined, "син", 1, true) or string.find(combined, "голуб", 1, true) then
        obj.kind = "field"
        obj.field = ColorFieldsMap.blue[1]
        obj.fieldMatched = true
        return obj
    elseif string.find(combined, "white pollen", 1, true) or string.find(combined, "бел", 1, true) then
        obj.kind = "field"
        obj.field = ColorFieldsMap.white[1]
        obj.fieldMatched = true
        return obj
    end

    -- Поле в тексте задачи не указано — НЕ привязываемся скрыто к SelectedField
    obj.kind = "pollen"
    obj.field = nil
    return obj
end

local function StripRichText(s)
    if not s then return "" end
    return (string.gsub(s, "<[^>]+>", ""))
end

local function IsTaskLineText(txt)
    if not txt or #txt > 120 then return false end
    local low = string.lower(txt)
    -- Настоящая строка задачи в BSS почти всегда содержит прогресс "X/Y"
    if string.match(txt, "%d+[%d,]*%s*/%s*%d+[%d,]*") then
        return true
    end
    return string.find(low, "collect %d") ~= nil
        or string.find(low, "defeat %d") ~= nil
        or string.find(low, "convert %d") ~= nil
        or string.find(low, "gather %d") ~= nil
        or string.find(low, "share %d") ~= nil
        or string.find(low, "use %d") ~= nil
        or string.find(low, "собер", 1, true) ~= nil
        or string.find(low, "побед", 1, true) ~= nil
        or string.find(low, "конверт", 1, true) ~= nil
        or string.find(low, "использ", 1, true) ~= nil
end

-- Чтение активных квестов из PlayerGui (работает даже если вкладка Quests свернута)
function QuestSystem.ScanActiveQuests()
    local container = FindQuestsContainer()
    if not container then
        State.ActiveQuests = {}
        State.QuestSummaryText = "Панель Quests не найдена (нажми Дамп F9)"
        return {}
    end

    local quests = {}
    local holder = container:FindFirstChildWhichIsA("ScrollingFrame", true) or container

    -- Попытка 1: группировка по дочерним карточкам внутри ScrollingFrame
    for _, box in ipairs(holder:GetChildren()) do
        if box:IsA("GuiObject") then
            local labels = {}
            for _, d in ipairs(box:GetDescendants()) do
                if d:IsA("TextLabel") and d.Text and d.Text ~= "" then
                    local clean = StripRichText(d.Text)
                    if clean ~= "" then
                        table.insert(labels, clean)
                    end
                end
            end
            if #labels > 0 then
                local title = labels[1]
                local npcName = MatchNPCName(box.Name)
                local tasks = {}
                local allDone = true
                local hasTask = false

                local fullBoxText = table.concat(labels, " | ")
                for i, txt in ipairs(labels) do
                    if not npcName then npcName = MatchNPCName(txt) end
                    if IsTaskLineText(txt) then
                        hasTask = true
                        local cur, tgt = ParseProgressFromText(txt)
                        local obj = QuestSystem.ClassifyObjective(txt, cur, tgt, "")
                        if not obj.done then allDone = false end
                        table.insert(tasks, obj)
                    end
                end

                if hasTask then
                    table.insert(quests, {
                        title = title,
                        npc = npcName,
                        tasks = tasks,
                        complete = allDone,
                    })
                end
            end
        end
    end

    -- Попытка 2 (резервная): плоский скан всех TextLabel в container, если карточки глубже/иначе устроены
    if #quests == 0 then
        local fallbackTasks = {}
        local fallbackNPC = nil
        local allDone = true
        for _, d in ipairs(container:GetDescendants()) do
            if d:IsA("TextLabel") and d.Text and d.Text ~= "" then
                local clean = StripRichText(d.Text)
                if not fallbackNPC then fallbackNPC = MatchNPCName(clean) end
                if IsTaskLineText(clean) then
                    local cur, tgt = ParseProgressFromText(clean)
                    local obj = QuestSystem.ClassifyObjective(clean, cur, tgt, "")
                    if not obj.done then allDone = false end
                    table.insert(fallbackTasks, obj)
                end
            end
        end
        if #fallbackTasks > 0 then
            table.insert(quests, {
                title = fallbackNPC or "Активные задачи",
                npc = fallbackNPC,
                tasks = fallbackTasks,
                complete = allDone,
            })
        end
    end

    State.ActiveQuests = quests
    if #quests == 0 then
        State.QuestSummaryText = "Активных квестов не найдено"
    else
        local preview = {}
        for i = 1, math.min(3, #quests) do
            local q = quests[i]
            local mark = q.complete and "[ГОТОВ]" or "[В РАБОТЕ]"
            local detail = ""
            for _, t in ipairs(q.tasks) do
                if not t.done then
                    local prog = (t.cur and t.target) and string.format(" (%s/%s)", FormatNumber(t.cur), FormatNumber(t.target)) or ""
                    if t.kind == "mob" and t.mobInfo then
                        detail = " -> моб " .. t.mobInfo.monster .. prog
                    elseif t.field then
                        detail = " -> " .. t.field .. prog
                    elseif t.kind == "convert" then
                        detail = " -> конверт." .. prog
                    elseif t.kind == "feed" then
                        detail = " -> [кормёжка пчёл — вручную]" .. prog
                    elseif t.kind == "manual" then
                        detail = string.format(" -> [%s — вручную]%s", tostring(t.manualTag or "ручная задача"), prog)
                    elseif t.kind == "use_item" then
                        detail = string.format(" -> использовать %s%s", tostring(t.itemName), prog)
                    elseif t.kind == "dispenser" then
                        detail = " -> диспенсер/бустер" .. prog
                    else
                        detail = " -> [любое поле] " .. tostring(t.raw)
                    end
                    break
                end
            end
            table.insert(preview, string.format("%s %s%s", mark, q.npc or q.title, detail))
        end
        State.QuestSummaryText = table.concat(preview, " | ")
    end
    if State.QuestSummaryText ~= State.LastQuestLogText then
        State.LastQuestLogText = State.QuestSummaryText
        print("[BSS Quest Scan] " .. State.QuestSummaryText)
    end
    return quests
end

function QuestSystem.DumpDebugToConsole()
    local container = FindQuestsContainer()
    print("=== [BSS DEBUG] QUESTS & MONSTERS ===")
    if container then
        print("[Quests container]: " .. container:GetFullName())
        local count = 0
        for _, d in ipairs(container:GetDescendants()) do
            if d:IsA("TextLabel") and d.Text and d.Text ~= "" then
                count = count + 1
                if count <= 60 then
                    print(string.format("  [Q:%d] %s = %q", count, d.Name, StripRichText(d.Text)))
                end
            end
        end
        print("[Quests TextLabels total]: " .. tostring(count))
    else
        warn("[Quests container] NOT FOUND in PlayerGui")
    end
    local mFolder = GetFolder(Workspace, GamePaths.MonstersFolder)
    if mFolder then
        local names = {}
        for _, m in ipairs(mFolder:GetChildren()) do table.insert(names, m.Name) end
        print("[Workspace.Monsters (" .. #names .. ")]: " .. table.concat(names, ", "))
    else
        warn("[Workspace.Monsters] NOT FOUND")
    end
    local nFolder = GetFolder(Workspace, GamePaths.NPCsFolder)
    if nFolder then
        local names = {}
        for _, n in ipairs(nFolder:GetChildren()) do table.insert(names, n.Name) end
        print("[Workspace.NPCs (" .. #names .. ")]: " .. table.concat(names, ", "))
    else
        warn("[Workspace.NPCs] NOT FOUND")
    end
    print("=====================================")
end

function QuestSystem.FindNPCObject(npcName)
    if not npcName then return nil, nil end
    local lowTarget = string.lower(npcName)
    local folders = {
        GetFolder(Workspace, GamePaths.NPCsFolder),
        GetFolder(Workspace, "NPCBees"),
    }
    -- Сначала ищем точное совпадение в NPCs / NPCBees
    for _, folder in ipairs(folders) do
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local cLow = string.lower(child.Name)
                if cLow == lowTarget or string.find(cLow, lowTarget, 1, true) then
                    local part = (child:IsA("BasePart") and child)
                        or child:FindFirstChild("Circle")
                        or child:FindFirstChild("Platform")
                        or child:FindFirstChild("Pad")
                        or (child:IsA("Model") and child.PrimaryPart)
                        or child:FindFirstChildWhichIsA("BasePart")
                    if part then
                        return child, Movement.GetGroundPointNear(part.Position, 2)
                    end
                end
            end
        end
    end
    -- Резерв: только точное совпадение модели в Workspace (не цепляем случайные стены/части)
    local exact = Workspace:FindFirstChild(npcName)
    if exact and (exact:IsA("Model") or exact:IsA("BasePart")) then
        local part = (exact:IsA("BasePart") and exact)
            or exact:FindFirstChild("Circle")
            or exact:FindFirstChild("Platform")
            or (exact:IsA("Model") and exact.PrimaryPart)
            or exact:FindFirstChildWhichIsA("BasePart")
        if part then
            return exact, Movement.GetGroundPointNear(part.Position, 2)
        end
    end
    return nil, nil
end

function QuestSystem.FindNPCPosition(npcName)
    local _, pos = QuestSystem.FindNPCObject(npcName)
    return pos
end

local function IsNPCDialogOpen()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local sg = pg and pg:FindFirstChild("ScreenGui")
    local npcGui = sg and sg:FindFirstChild("NPC")
    return npcGui ~= nil and npcGui.Visible == true
end

local function TryTriggerInteract(npcModel)
    -- 1. ProximityPrompt (если есть на NPC)
    if npcModel and type(fireproximityprompt) == "function" then
        local pp = npcModel:FindFirstChildWhichIsA("ProximityPrompt", true)
        if pp then
            pcall(fireproximityprompt, pp)
        end
    end
    -- 2. Кнопка ActivateButton в ScreenGui (основной способ BSS для "Talk to ...")
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local sg = pg and pg:FindFirstChild("ScreenGui")
    if sg then
        local actBtn = sg:FindFirstChild("ActivateButton")
        if actBtn and actBtn.Visible then
            if type(firesignal) == "function" then
                pcall(firesignal, actBtn.MouseButton1Click)
                pcall(firesignal, actBtn.Activated)
            end
        else
            warn("[BSS Quest] ScreenGui.ActivateButton не виден рядом с NPC")
        end
    end
    -- 3. Клавиша E через VirtualInputManager
    if VirtualInputManager then
        pcall(function()
            VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
            task.wait(0.1)
            VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
        end)
    end
end

local function AdvanceNPCDialog(maxClicks)
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    local sg = pg and pg:FindFirstChild("ScreenGui")
    local npcGui = sg and sg:FindFirstChild("NPC")
    for _ = 1, (maxClicks or 22) do
        if npcGui and not npcGui.Visible then break end
        -- Кликаем оверлей/кнопки диалога через firesignal (если поддерживается экзекутором)
        if npcGui and type(firesignal) == "function" then
            for _, d in ipairs(npcGui:GetDescendants()) do
                if d:IsA("GuiButton") and d.Visible and (d.Name == "ButtonOverlay" or d.Name == "OptionFrame" or d.Name == "Button") then
                    pcall(firesignal, d.MouseButton1Click)
                end
            end
        end
        if VirtualInputManager then
            pcall(function()
                VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.E, false, game)
                task.wait(0.06)
                VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.E, false, game)
            end)
        end
        task.wait(0.38)
    end
end

function QuestSystem.InteractNPC(npcName, reasonLabel)
    local npcModel, pos = QuestSystem.FindNPCObject(npcName)
    if not pos then
        State.QuestStatus = "NPC не найден: " .. tostring(npcName)
        warn("[BSS Quest] NPC не найден: " .. tostring(npcName))
        return false
    end
    local dist = IsAlive() and math.floor((State.RootPart.Position - pos).Magnitude) or -1
    State.Status = string.format("%s -> %s (%d ст.)", reasonLabel or "Квест", tostring(npcName), dist)
    -- Подходим ПРЯМО на круг/платформу медведя (stopDist = 4.0 вместо 10.0)
    local arrived = Movement.PathfindTo(pos, function() return (not IsAnyModeActive()) or (not Config.AutoQuests) end, 4.0, 5)
    if not arrived then
        State.QuestStatus = "Не дошёл до " .. tostring(npcName)
        warn("[BSS Quest] Не дошёл до " .. tostring(npcName))
        return false
    end
    -- Дожимаем последние студы прямо к триггеру Circle/Platform
    Movement.MoveToPointDirect(pos, 2.5, 2.5)

    for attempt = 1, 3 do
        TryTriggerInteract(npcModel)
        task.wait(0.55)
        if IsNPCDialogOpen() then
            State.Status = "Читаю диалог: " .. tostring(npcName)
            AdvanceNPCDialog(22)
            State.QuestStatus = "Готово: " .. tostring(npcName)
            return true
        end
        -- Лёгкий шаг к центру круга перед повтором
        Movement.MoveToPointDirect(pos, 1.2, 2.0)
    end
    State.QuestStatus = "Диалог не открылся: " .. tostring(npcName)
    warn("[BSS Quest] Дошёл до " .. tostring(npcName) .. ", но диалог ScreenGui.NPC не открылся")
    return false
end

-- Возвращает приоритетное действие из активных квестов: claim | mob | field | convert | token | nil
function QuestSystem.GetNextAction()
    if not Config.AutoQuests then return nil end
    local now = os.clock()
    if (now - State.LastQuestScanTick) >= Config.QuestScanInterval then
        State.LastQuestScanTick = now
        QuestSystem.ScanActiveQuests()
    end

    -- 1. Сдаём только полностью выполненные квесты (с анти-спамом по NPC раз в 45 сек)
    if Config.AutoClaimQuests then
        for _, q in ipairs(State.ActiveQuests) do
            if q.complete and q.npc then
                local lastTry = State.LastNPCClaimTick[q.npc] or 0
                if (now - lastTry) >= 45 then
                    return { action = "claim", npc = q.npc, title = q.title }
                end
            end
        end
    end

    -- 2. Ищем невыполненную задачу по кругу медведей (сначала другой медведь, отличный от LastCompletedNPC)
    local ordered = {}
    for _, q in ipairs(State.ActiveQuests) do
        if not q.complete and (not State.LastCompletedNPC or q.npc ~= State.LastCompletedNPC) then
            table.insert(ordered, q)
        end
    end
    for _, q in ipairs(State.ActiveQuests) do
        if not q.complete and State.LastCompletedNPC and q.npc == State.LastCompletedNPC then
            table.insert(ordered, q)
        end
    end

    for _, q in ipairs(ordered) do
        for _, t in ipairs(q.tasks) do
            if not t.done and t.kind ~= "feed" and t.kind ~= "manual" then
                if t.kind == "use_item" and Config.AutoUseQuestItems and t.itemName then
                    return { action = "use_item", itemName = t.itemName, npc = q.npc, title = q.title, raw = t.raw }
                elseif t.kind == "dispenser" and Config.AutoUseQuestItems then
                    return { action = "dispenser", npc = q.npc, title = q.title, raw = t.raw }
                elseif t.kind == "mob" and t.mobInfo then
                    return { action = "mob", mobInfo = t.mobInfo, npc = q.npc, title = q.title, raw = t.raw }
                elseif t.kind == "convert" then
                    return { action = "convert", npc = q.npc, title = q.title, raw = t.raw }
                elseif t.field then
                    return { action = "field", field = t.field, useGoo = t.useGoo, npc = q.npc, title = q.title, raw = t.raw }
                elseif t.kind == "token" or t.kind == "pollen" then
                    return { action = "field", field = Config.SelectedField, useGoo = t.useGoo, npc = q.npc, title = q.title, raw = t.raw, anyField = true }
                end
            end
        end
    end
    -- 3. Если у выбранного NPC нет активного квеста — идём взять новый
    if Config.AutoTakeQuests then
        local activeByNPC = {}
        for _, q in ipairs(State.ActiveQuests) do
            if q.npc then activeByNPC[q.npc] = true end
        end
        local npcOrder = {
            "Black Bear", "Mother Bear", "Brown Bear", "Panda Bear",
            "Science Bear", "Polar Bear", "Spirit Bear", "Onett",
            "Bucko Bee", "Riley Bee",
        }
        for _, npcName in ipairs(npcOrder) do
            if Config.QuestNPCList[npcName] and not activeByNPC[npcName] then
                local lastTry = State.LastNPCTakeTick[npcName] or 0
                if (now - lastTry) >= 60 then
                    return { action = "take", npc = npcName }
                end
            end
        end
    end
    return nil
end

--// =========================================================================
--// СИСТЕМА ФАРМА БОССОВ И ЦЕЛЕВЫХ МОБОВ
--// =========================================================================
local BossSystem = {}

function BossSystem.FindAliveMonster(matchName)
    local folder = GetFolder(Workspace, GamePaths.MonstersFolder)
    if not folder or not matchName then return nil end
    local low = string.lower(matchName)
    local best, bestRoot, bestDist = nil, nil, math.huge
    for _, mob in ipairs(folder:GetChildren()) do
        if string.find(string.lower(mob.Name), low, 1, true) then
            local hum = mob:FindFirstChildOfClass("Humanoid")
            local alive = (not hum) or hum.Health > 0
            local root = mob:FindFirstChild("HumanoidRootPart") or (mob:IsA("Model") and mob.PrimaryPart) or mob:FindFirstChildWhichIsA("BasePart")
            if alive and root and root.Parent then
                local d = IsAlive() and (root.Position - State.RootPart.Position).Magnitude or 0
                if d < bestDist then
                    best, bestRoot, bestDist = mob, root, d
                end
            end
        end
    end
    if not best then return nil end
    return { model = best, root = bestRoot, name = best.Name, dist = bestDist }
end


-- Поиск входа/триггера пещеры босса (King Beetle / Tunnel Bear), без выдуманных координат
function BossSystem.TryEnterBossCave()
    if not Config.AutoBosses or not Config.AutoEnterBossCaves or not IsAlive() then return false end
    local now = os.clock()
    local targets = {
        { key = "King Beetle", keys = { "king beetle", "beetle lair" } },
        { key = "Tunnel Bear", keys = { "tunnel bear", "tunnel" } },
    }
    for _, t in ipairs(targets) do
        if Config.BossList[t.key] and now >= (State.BossCooldowns[t.key] or 0) then
            for _, child in ipairs(Workspace:GetChildren()) do
                local low = string.lower(child.Name)
                for _, k in ipairs(t.keys) do
                    if string.find(low, k, 1, true) then
                        local part = child:IsA("BasePart") and child or (child:IsA("Model") and (child.PrimaryPart or child:FindFirstChildWhichIsA("BasePart")))
                        if part then
                            State.BossStatus = "Вход в пещеру: " .. t.key
                            Movement.PathfindTo(part.Position, function() return not Config.AutoBosses end, 6.0, 3)
                            State.BossCooldowns[t.key] = os.clock() + 45
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

function BossSystem.FindTargetBoss()
    if not Config.AutoBosses then return nil end
    local folder = GetFolder(Workspace, GamePaths.MonstersFolder)
    local totalMobs = folder and #folder:GetChildren() or 0
    local now = os.clock()
    for bossName, enabled in pairs(Config.BossList) do
        if enabled then
            local cd = State.BossCooldowns[bossName] or 0
            if now >= cd then
                local found = BossSystem.FindAliveMonster(bossName)
                if found then
                    found.key = bossName
                    return found
                end
            end
        end
    end
    if not folder then
        State.BossStatus = "Папка Monsters не найдена (F9)"
    else
        State.BossStatus = string.format("Босс не заспавнен (мобов: %d)", totalMobs)
    end
    return nil
end

-- Бой с мобом/боссом по орбите без NoClip + сбор лута после смерти
function BossSystem.EngageMonster(target, labelPrefix)
    if not target or not target.model or not target.root or not IsAlive() then return false end
    local nLow = string.lower(target.name or "")
    local isChick = string.find(nLow, "mondo chick", 1, true) ~= nil or string.find(nLow, "commando chick", 1, true) ~= nil
    local orbitR = isChick and math.max(Config.BossOrbitRadius or 16, 26) or (Config.BossOrbitRadius or 16)
    local prefix = labelPrefix or "Босс"
    State.FightingMob = true
    local fightStart = os.clock()
    local maxFightTime = 90
    local lastPos = target.root.Position

    if (State.RootPart.Position - target.root.Position).Magnitude > (orbitR + 18) then
        State.Status = string.format("%s: путь к %s", prefix, target.name)
        Movement.PathfindTo(target.root.Position, function()
            return (not IsAnyModeActive()) or (not target.model.Parent)
        end, orbitR + 6, 4)
    end

    while State.Running and IsAnyModeActive() and IsAlive() and target.model.Parent and target.root.Parent do
        if (os.clock() - fightStart) > maxFightTime then break end
        if Config.LowHPRetreat and State.Humanoid.MaxHealth > 0 and (State.Humanoid.Health / State.Humanoid.MaxHealth) < Config.MinHealthPercent then
            break
        end
        lastPos = target.root.Position
        local ang = os.clock() * 2.4
        local orbitPos = lastPos + Vector3.new(math.cos(ang) * orbitR, 0, math.sin(ang) * orbitR)
        if not Movement.HasGroundAt(orbitPos) then
            orbitPos = lastPos + Vector3.new(-math.cos(ang) * orbitR, 0, -math.sin(ang) * orbitR)
        end
        State.Status = string.format("%s: бой с %s", prefix, target.name)
        local dBoss = (State.RootPart.Position - lastPos).Magnitude
        if dBoss < (isChick and 22 or (orbitR * 0.65)) then
            State.Humanoid.Jump = true
        end
        Movement.MoveToPointDirect(orbitPos, 0.55, 3.0, nil, 0.025)
        task.wait(0.02)
    end

    State.FightingMob = false

    -- Если цель погибла, собираем выпавший лут
    if not target.model.Parent then
        if target.key then
            State.BossCooldowns[target.key] = os.clock() + 30
        end
        local lootEnd = os.clock() + (Config.BossLootSeconds or 5.0)
        local fakeField = { Position = lastPos, Size = Vector3.new(40, 4, 40) }
        while State.Running and IsAnyModeActive() and IsAlive() and os.clock() < lootEnd do
            local token = WorldQuery.GetBestToken(fakeField, 42)
            if token then
                State.Status = string.format("%s: сбор лута (%s)", prefix, target.name)
                local got = Movement.MoveToPointDirect(
                    token.Position,
                    Config.FastTokenCollect and 1.1 or 1.5,
                    Config.FastTokenCollect and 4.2 or 3.0,
                                                            function()
                                            if (not token) or (not token.Parent) or token.Transparency >= 0.85 then return true end
                                            if Config.AvoidMonsters and (not State.FightingMob) and (os.clock() - (State.LastMobCheckTick or 0)) >= 0.08 then
                                                State.LastMobCheckTick = os.clock()
                                                if WorldQuery.GetMobEscapeVector(Config.MobSafeDistance) ~= nil then
                                                    return true
                                                end
                                            end
                                            return false
                                        end,
                    Config.FastTokenCollect and 0.02 or 0.06
                )
                if got or not token.Parent then
                    State.TokensCollected = State.TokensCollected + 1
                else
                    State.IgnoredTokens[token] = os.clock() + 3.0
                end
            else
                task.wait(0.25)
            end
        end
        return true
    end
    return false
end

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
        local cols, rows = 4, 4
        local idx = State.GridIndex % (cols * rows)
        State.GridIndex = idx + 1
        local r = math.floor(idx / cols)
        local c = idx % cols
        local xNorm = (c / (cols - 1)) * 2 - 1
        local zNorm = (r / (rows - 1)) * 2 - 1
        offset = Vector3.new(xNorm * halfX, 2.5, zNorm * halfZ)
    elseif Config.FarmPattern == "Змейка" then
        local cols, rows = 5, 4
        local idx = State.GridIndex % (cols * rows)
        State.GridIndex = idx + 1
        local r = math.floor(idx / cols)
        local c = idx % cols
        if r % 2 == 1 then c = (cols - 1) - c end
        local xNorm = (c / (cols - 1)) * 2 - 1
        local zNorm = (r / (rows - 1)) * 2 - 1
        offset = Vector3.new(xNorm * halfX, 2.5, zNorm * halfZ)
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
    if not Config.AvoidMonsters or State.FightingMob or not IsAlive() then return false end
    local escapeDir, count = WorldQuery.GetMobEscapeVector(Config.MobSafeDistance)
    if not escapeDir then return false end

    State.Status = string.format("Убегаю от мобов (%d)", count)
    local candidate = State.RootPart.Position + (escapeDir * 20)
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
        if IsAnyModeActive() and Config.AutoTool and IsAlive() then
            Actions.UseTool()
        end
        task.wait(Config.ToolDelay)
    end
end)

-- Основной цикл AutoFarm
task.spawn(function()
    while State.Running do
        if Config.AutoWealthClock and (os.clock() - State.LastWealthTick) >= Config.WealthClockInterval then
            State.LastWealthTick = os.clock()
            Actions.RunWealthClock()
        end

        if Config.AutoDispensers and (os.clock() - State.LastDispenserTick) >= Config.DispenserInterval then
            State.LastDispenserTick = os.clock()
            Actions.RunDispensers()
        end

        if Config.AutoBuyEnabled and (os.clock() - State.LastShopTick) >= Config.AutoBuyInterval then
            State.LastShopTick = os.clock()
            Actions.RunAutoBuy()
        end

        if Config.WebhookEnabled and (os.clock() - State.LastWebhookTick) >= Config.WebhookInterval then
            State.LastWebhookTick = os.clock()
            local wp, wc, wh = GetPollenAndCapacity()
            local wMin = math.max(0.05, (os.clock() - State.SessionStart) / 60)
            local wGain = math.max(0, wh - (State.StartHoney or wh))
            Actions.SendWebhook(string.format(
                "[BSS] Поле: %s | Пыльца: %s/%s | Мёд: +%s (%s/мин) | Конверт.: %d",
                tostring(Config.SelectedField), FormatNumber(wp), FormatNumber(wc),
                FormatNumber(wGain), FormatNumber(wGain / wMin), State.Conversions
            ))
        end

        -- Приоритет №1: Убегание от мобов
        if TryEvadeMobs() then
            task.wait(0.05)
            continue
        end

        if IsAnyModeActive() and IsAlive() then
            -- Сброс игнорируемых токенов при смене поля
            if State.LastFieldName ~= Config.SelectedField then
                State.LastFieldName = Config.SelectedField
                table.clear(State.IgnoredTokens)
                State.LastSprinklerPos = nil
            end

            -- Авто-занятие свободного улья при старте
            if Config.AutoClaimHive and (not WorldQuery.FindOwnedHive()) and (os.clock() - State.LastHiveTryTick) >= 15 then
                State.LastHiveTryTick = os.clock()
                Actions.TryClaimFreeHive()
            end

            -- Защита от смерти при низком HP (с гистерезисом: уходим при < MinHealthPercent, ждём до 78%)
            if Config.LowHPRetreat and State.Humanoid.MaxHealth > 0 then
                local hpRatio = State.Humanoid.Health / State.Humanoid.MaxHealth
                if hpRatio < Config.MinHealthPercent then
                    State.RetreatingLowHP = true
                elseif State.RetreatingLowHP and hpRatio >= 0.78 then
                    State.RetreatingLowHP = false
                end
                if State.RetreatingLowHP then
                    State.Status = string.format("Низкое HP (%d%%) — отхил у улья", math.floor(hpRatio * 100))
                    local hive = WorldQuery.FindOwnedHive()
                    local hivePos = WorldQuery.GetHiveStandPosition(hive)
                    if hivePos and (State.RootPart.Position - hivePos).Magnitude > 14 then
                        Movement.PathfindTo(hivePos, function() return not IsAnyModeActive() end, 9.0, 3)
                    end
                    task.wait(0.8)
                    continue
                end
            end

            local pollen, cap = GetPollenAndCapacity()

            local sweepingSproutLoot = Config.AutoSprouts and State.LastSproutPos ~= nil and os.clock() < State.LastSproutLootUntil and os.clock() < (State.LastSproutHardStop or 0)
            -- Авто-конвертация у улья (не уходим посреди лут-дождя от ростка!)
            if Config.AutoConvert and (not sweepingSproutLoot) and (pollen / cap) >= Config.ConvertThreshold then
                State.Status = "Путь к улью (конвертация)"
                local hive = WorldQuery.FindOwnedHive()
                local hivePos = WorldQuery.GetHiveStandPosition(hive)
                if hivePos then
                    local reached = Movement.PathfindTo(hivePos, function() return not IsAnyModeActive() end, 7.5, 4)
                    if reached and IsAlive() then
                        -- Ждём приземления, если прилетели с парашюта, чтобы не запускать конверт в воздухе
                        local landWait = os.clock()
                        while IsAlive() and State.Humanoid.FloorMaterial == Enum.Material.Air and (os.clock() - landWait) < 3.5 do
                            task.wait(0.08)
                        end
                        if (State.RootPart.Position - hivePos).Magnitude > 14 or math.abs(State.RootPart.Position.Y - hivePos.Y) > 10 then
                            State.Status = "Улей: уточняю позицию"
                            Movement.MoveToPointDirect(hivePos, 3.0, 5.0)
                        end
                        Actions.TriggerConvert()
                        local convStart = os.clock()
                        local lastPollen = pollen
                        local lastDropTime = convStart

                        while State.Running and IsAnyModeActive() and IsAlive() do
                            if TryEvadeMobs() then break end
                            local curP, curCap = GetPollenAndCapacity()
                            if curP <= 5 or (curP / curCap) < 0.02 then
                                -- Ждём ещё 3.5с, чтобы пчёлы полностью донесли и переработали остатки мёда
                                local finishWait = os.clock()
                                while State.Running and IsAnyModeActive() and IsAlive() and (os.clock() - finishWait) < 3.5 do
                                    if TryEvadeMobs() then
                                    gotAnyToken = true
                                    break
                                end
                                    local rem = math.max(0, 3.5 - (os.clock() - finishWait))
                                    State.Status = string.format("Улей: дожидаюсь пчёл (%.1fс)", rem)
                                    task.wait(0.15)
                                end
                                State.Conversions = State.Conversions + 1
                                State.LastSprinklerPos = nil
                                break
                            end
                            if (os.clock() - convStart) > 100 then break end
                            if curP < lastPollen then
                                lastPollen = curP
                                lastDropTime = os.clock()
                            elseif (os.clock() - lastDropTime) >= 10.0 then
                                -- Пыльца не падает 10с — вероятно, не дошли до пэда улья: выходим и перепрокладываем путь
                                break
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
                -- 1) Фарм боссов (Auto Bosses)
                local bossTarget = Config.AutoBosses and BossSystem.FindTargetBoss() or nil
                if bossTarget then
                    State.BossStatus = "Бой: " .. bossTarget.name
                    BossSystem.EngageMonster(bossTarget, "Босс")
                    State.BossStatus = "Ожидание"
                    task.wait(0.05)
                    continue
                end

                -- 2) Авто-квесты (чтение задач из UI и реальное выполнение)
                local questAction = Config.AutoQuests and QuestSystem.GetNextAction() or nil
                local activeFieldName = Config.SelectedField
                local questHandled = false
                if questAction then
                    if questAction.action == "claim" then
                        local bear = questAction.npc
                        State.QuestStatus = "Сдаю: " .. tostring(bear)
                        local claimed = QuestSystem.InteractNPC(bear, "Сдаю квест")
                        State.LastNPCClaimTick[bear] = os.clock()
                        if claimed then
                            -- Сразу берём новый квест у ЭТОГО ЖЕ медведя, пока стоим на его круге
                            if Config.AutoTakeQuests then
                                task.wait(0.65)
                                State.QuestStatus = "Беру новый квест: " .. tostring(bear)
                                QuestSystem.InteractNPC(bear, "Беру новый квест")
                                State.LastNPCTakeTick[bear] = os.clock()
                            end
                            -- Переходим к квесту ДРУГОГО медведя
                            State.LastCompletedNPC = bear
                            State.LastQuestScanTick = 0
                        end
                        questHandled = true
                    elseif questAction.action == "take" then
                        State.QuestStatus = "Беру квест: " .. tostring(questAction.npc)
                        local took = QuestSystem.InteractNPC(questAction.npc, "Беру квест")
                        State.LastNPCTakeTick[questAction.npc] = took and os.clock() or (os.clock() - 45)
                        if took then State.LastQuestScanTick = 0 end
                        questHandled = true
                    elseif questAction.action == "use_item" and questAction.itemName then
                        if (os.clock() - State.LastConsumableTick) >= 12 then
                            local r = GetRemote(GamePaths.UseItemRemote)
                            if r then
                                State.QuestStatus = "Юзаю: " .. tostring(questAction.itemName)
                                State.Status = "[Квест] Юзаю " .. tostring(questAction.itemName)
                                pcall(function()
                                    if r:IsA("RemoteEvent") then
                                        r:FireServer({ Name = questAction.itemName })
                                    elseif r:IsA("RemoteFunction") then
                                        r:InvokeServer({ Name = questAction.itemName })
                                    end
                                end)
                                State.LastConsumableTick = os.clock()
                                State.LastQuestScanTick = 0
                            end
                        end
                        task.wait(0.5)
                        questHandled = true
                    elseif questAction.action == "dispenser" then
                        if (os.clock() - State.LastDispenserTick) >= 20 then
                            State.QuestStatus = "Активирую диспенсеры/бустеры"
                            State.Status = "[Квест] Диспенсеры/бустеры"
                            Actions.RunDispensers()
                            State.LastDispenserTick = os.clock()
                            State.LastQuestScanTick = 0
                        end
                        task.wait(0.5)
                        questHandled = true
                    elseif questAction.action == "convert" then
                        State.QuestStatus = "Конвертация для квеста"
                        local hive = WorldQuery.FindOwnedHive()
                        local hivePos = WorldQuery.GetHiveStandPosition(hive)
                        if hivePos and Movement.PathfindTo(hivePos, function() return (not IsAnyModeActive()) or (not Config.AutoQuests) end, 8.5, 4) then
                            Actions.TriggerConvert()
                            task.wait(3.0)
                        end
                        questHandled = true
                    elseif questAction.action == "mob" and questAction.mobInfo then
                        local mobTarget = BossSystem.FindAliveMonster(questAction.mobInfo.monster)
                        if mobTarget then
                            State.QuestStatus = "Моб: " .. questAction.mobInfo.monster
                            BossSystem.EngageMonster(mobTarget, "Квест")
                            questHandled = true
                        elseif questAction.mobInfo.fields and #questAction.mobInfo.fields > 0 then
                            -- Идём на поле, где спавнится нужный моб
                            activeFieldName = questAction.mobInfo.fields[1]
                            State.QuestStatus = "Жду моба на " .. activeFieldName
                        end
                    elseif questAction.action == "field" and questAction.field then
                        activeFieldName = questAction.field
                        State.QuestStatus = "Фарм для квеста: " .. activeFieldName
                        State.Status = "[Квест] Поле: " .. activeFieldName
                        if questAction.useGoo and (os.clock() - State.LastConsumableTick) >= 20 then
                            local r = GetRemote(GamePaths.UseItemRemote)
                            if r and r:IsA("RemoteEvent") then
                                pcall(function() r:FireServer({ Name = "Gumdrops" }) end)
                                State.LastConsumableTick = os.clock()
                            end
                        end
                    end
                elseif Config.AutoQuests then
                    State.QuestStatus = "Нет активных задач"
                end

                if questHandled then
                    task.wait(0.05)
                    continue
                end

                -- Если включены только боссы (без AutoFarm и AutoQuests) — не уходим фармить поле
                if (not Config.AutoFarm) and (not Config.AutoQuests) and Config.AutoBosses then
                    if BossSystem.TryEnterBossCave() then
                        task.wait(0.2)
                        continue
                    end
                    State.Status = State.BossStatus
                    task.wait(0.5)
                    continue
                end

                -- Если включён AutoQuests и нет активной задачи (ждём квест / ретрай NPC) —
                -- НЕ сваливаемся молча в фарм SelectedField!
                if Config.AutoQuests and (not questAction) then
                    State.Status = "[Квест] " .. tostring(State.QuestStatus)
                    task.wait(0.5)
                    continue
                end

                -- 3) Охота на ростки (Auto Sprouts) + удержание позиции после взрыва ростка (пока есть токены!)
                local sprout = (Config.AutoSprouts and (not questAction)) and WorldQuery.FindNearestSprout() or nil
                local lootCenterPos = nil
                local isPostPopLoot = false
                if sprout then
                    local now = os.clock()
                    State.LastSproutPos = Movement.GetGroundPointNear(sprout.pos, 4)
                    State.LastSproutLootUntil = now + 12.0
                    State.LastSproutHardStop = now + 22.0
                    State.SproutPopTime = 0
                    State.LastSproutEmptyTicks = 0
                    lootCenterPos = State.LastSproutPos
                elseif Config.AutoSprouts and State.LastSproutPos
                    and os.clock() < State.LastSproutLootUntil
                    and os.clock() < (State.LastSproutHardStop or 0) then
                    lootCenterPos = State.LastSproutPos
                    isPostPopLoot = true
                    if State.SproutPopTime == 0 then
                        State.SproutPopTime = os.clock()
                        State.LastSproutEmptyTicks = 0
                    end
                else
                    State.LastSproutPos = nil
                    State.LastSproutLootUntil = 0
                    State.LastSproutHardStop = 0
                    State.SproutPopTime = 0
                    State.LastSproutEmptyTicks = 0
                end

                if lootCenterPos then
                    if (State.RootPart.Position - lootCenterPos).Magnitude > 24 then
                        State.Status = isPostPopLoot and "Лут ростка: возврат" or "Иду к ростку (Sprout)"
                        local okPath = Movement.PathfindTo(lootCenterPos, function() return (not IsAnyModeActive()) or (not Config.AutoSprouts) end, 10, 4)
                        if (not okPath) and isPostPopLoot then
                            State.LastSproutPos = nil
                            State.LastSproutLootUntil = 0
                            State.LastSproutHardStop = 0
                        end
                    else
                        if not isPostPopLoot then
                            Actions.TryPlaceSprinkler(lootCenterPos)
                            Actions.TryUseGumdrops()
                            if Config.AutoConsumables and (os.clock() - State.LastConsumableTick) >= Config.ConsumableInterval then
                                State.LastConsumableTick = os.clock()
                                Actions.UseFieldConsumables(pollen / cap)
                            end
                        end

                        -- Привязываем лут-зону ростка к РЕАЛЬНЫМ границам поля (не лезем через заборы на соседние поля!)
                        local sproutFieldPart = WorldQuery.GetFieldAtPosition(lootCenterPos)
                        local lootArea = sproutFieldPart or { Position = lootCenterPos, Size = Vector3.new(56, 4, 56) }
                        local lootRadius = sproutFieldPart and math.min(Config.TokenRadius or 55, 50) or 36
                        local gotAnyToken = false
                        if Config.CollectTokens then
                            -- Непрерывная цепочка лута без пауз (до 24 токенов / 4.0с за заход)
                            local chainStart = os.clock()
                            for _ = 1, 24 do
                                if not (State.Running and IsAnyModeActive() and Config.AutoSprouts and IsAlive()) then break end
                                if (os.clock() - chainStart) > 4.0 then break end
                                if TryEvadeMobs() then break end
                                Actions.TryUseGumdrops()
                                local token = WorldQuery.GetBestToken(lootArea, lootRadius)
                                if not token then break end
                                State.Status = isPostPopLoot and "Росток: добор лута" or "Росток: сбор лута"
                                local got = Movement.MoveToPointDirect(
                                    token.Position,
                                    Config.FastTokenCollect and 0.95 or 1.6,
                                    Config.FastTokenCollect and 2.6 or 3.0,
                                                                            function()
                                            if (not token) or (not token.Parent) or token.Transparency >= 0.85 then return true end
                                            if Config.AvoidMonsters and (not State.FightingMob) and (os.clock() - (State.LastMobCheckTick or 0)) >= 0.08 then
                                                State.LastMobCheckTick = os.clock()
                                                if WorldQuery.GetMobEscapeVector(Config.MobSafeDistance) ~= nil then
                                                    return true
                                                end
                                            end
                                            return false
                                        end,
                                    Config.FastTokenCollect and 0.015 or 0.05
                                )
                                State.IgnoredTokens[token] = os.clock() + (got and 1.3 or 2.5)
                                if got or not token.Parent then
                                    gotAnyToken = true
                                    State.TokensCollected = State.TokensCollected + 1
                                    -- Продлеваем добор только при РЕАЛЬНОМ подборе токена (не выше HardStop)
                                    State.LastSproutLootUntil = math.min(os.clock() + 5.0, State.LastSproutHardStop or (os.clock() + 5.0))
                                end
                                -- Без task.wait(): сразу бежим к следующему токену
                            end
                        end

                        if isPostPopLoot and gotAnyToken then
                            State.LastSproutEmptyTicks = 0
                        elseif isPostPopLoot and (not gotAnyToken) then
                            State.LastSproutEmptyTicks = (State.LastSproutEmptyTicks or 0) + 1
                            local sincePop = os.clock() - (State.SproutPopTime or os.clock())
                            -- В BSS жетоны ростка вылетают вверх и падают на поле 1–2.5с:
                            -- ждём минимум 3.2с после взрыва и 6 пустых проверок подряд!
                            if sincePop >= 3.2 and State.LastSproutEmptyTicks >= 6 then
                                State.LastSproutPos = nil
                                State.LastSproutLootUntil = 0
                                State.LastSproutHardStop = 0
                                State.SproutPopTime = 0
                                State.LastSproutEmptyTicks = 0
                            else
                                State.Status = string.format("Росток: жду выпадения жетонов (%.1fс)", math.max(0, 3.2 - sincePop))
                                task.wait(0.22)
                            end
                        elseif (not gotAnyToken) and (not isPostPopLoot) then
                            State.Status = "Росток: фарм"
                            local ang = os.clock() * 2.1
                            local orbit = lootCenterPos + Vector3.new(math.cos(ang) * 8, 0, math.sin(ang) * 8)
                            if sproutFieldPart then
                                local fc = sproutFieldPart.Position
                                local hx = math.max(4, (sproutFieldPart.Size.X * 0.5) - 4)
                                local hz = math.max(4, (sproutFieldPart.Size.Z * 0.5) - 4)
                                orbit = Vector3.new(
                                    math.clamp(orbit.X, fc.X - hx, fc.X + hx),
                                    orbit.Y,
                                    math.clamp(orbit.Z, fc.Z - hz, fc.Z + hz)
                                )
                            end
                            Movement.MoveToPointDirect(
                                orbit, 1.4, 3.0,
                                function()
                                    if Config.AvoidMonsters and (not State.FightingMob) and (os.clock() - (State.LastMobCheckTick or 0)) >= 0.08 then
                                        State.LastMobCheckTick = os.clock()
                                        return WorldQuery.GetMobEscapeVector(Config.MobSafeDistance) ~= nil
                                    end
                                    return false
                                end,
                                0.03
                            )
                        end
                    end
                else
                    -- Фарм выбранного поля (или поля из активного квеста)
                    local fieldPart = WorldQuery.GetFieldPart(activeFieldName)
                    if fieldPart then
                        local fieldPos = fieldPart.Position + Vector3.new(0, 2.5, 0)
                        local maxHalf = math.max(fieldPart.Size.X, fieldPart.Size.Z) * 0.62

                        local statusTag = (questAction and questAction.action == "field")
                            and string.format("[Квест: %s] ", tostring(questAction.npc or questAction.title or "активный"))
                            or ""
                        if (State.RootPart.Position - fieldPos).Magnitude > maxHalf then
                            State.Status = statusTag .. "Путь к полю: " .. activeFieldName
                            local arrived = Movement.PathfindTo(fieldPos, function() return not IsAnyModeActive() end, 10, 4)
                            if arrived then
                                Actions.TryPlaceSprinkler(fieldPart.Position)
                            end
                        else
                            if Config.AutoSprinkler and Config.SprinklerCenterFirst and (not State.LastSprinklerPos) then
                                local centerDist = (Vector3.new(fieldPart.Position.X, 0, fieldPart.Position.Z) - Vector3.new(State.RootPart.Position.X, 0, State.RootPart.Position.Z)).Magnitude
                                if centerDist > 6.5 then
                                    State.Status = statusTag .. "Центр поля для спринклера"
                                    Movement.MoveToPointDirect(fieldPart.Position, 3.0, 5.0)
                                end
                            end
                            Actions.TryPlaceSprinkler(fieldPart.Position)
                            Actions.TryUseGumdrops()
                            if Config.AutoConsumables and (os.clock() - State.LastConsumableTick) >= Config.ConsumableInterval then
                                State.LastConsumableTick = os.clock()
                                Actions.UseFieldConsumables(pollen / cap)
                            end

                            local movedToToken = false
                            if Config.CollectTokens then
                                -- Непрерывная цепочка токенов без возврата в главный цикл между каждым токеном
                                local chainLimit = Config.FastTokenCollect and 14 or 1
                                local chainStart = os.clock()
                                for _ = 1, chainLimit do
                                    if not (State.Running and IsAnyModeActive() and IsAlive()) then break end
                                    if Config.FastTokenCollect and (os.clock() - chainStart) > 2.2 then break end
                                    if TryEvadeMobs() then break end
                                    Actions.TryUseGumdrops()
                                    local token = WorldQuery.GetBestToken(fieldPart, Config.TokenRadius)
                                    if not token then break end
                                    movedToToken = true
                                    State.Status = statusTag .. "Сбор токена (" .. activeFieldName .. ")"
                                    local got = Movement.MoveToPointDirect(
                                        token.Position,
                                        Config.FastTokenCollect and 0.95 or 1.8,
                                        Config.FastTokenCollect and 2.6 or 3.0,
                                                                                function()
                                            if (not token) or (not token.Parent) or token.Transparency >= 0.85 then return true end
                                            if Config.AvoidMonsters and (not State.FightingMob) and (os.clock() - (State.LastMobCheckTick or 0)) >= 0.08 then
                                                State.LastMobCheckTick = os.clock()
                                                if WorldQuery.GetMobEscapeVector(Config.MobSafeDistance) ~= nil then
                                                    return true
                                                end
                                            end
                                            return false
                                        end,
                                        Config.FastTokenCollect and 0.015 or 0.06
                                    )
                                    -- Сразу помечаем токен в игнор, чтобы не стоять и не целиться в него повторно, пока сервер его удаляет
                                    State.IgnoredTokens[token] = os.clock() + (got and 1.4 or 2.5)
                                    if got or not token.Parent then
                                        State.TokensCollected = State.TokensCollected + 1
                                    end
                                    if Config.FastTokenCollect and Config.AutoConvert then
                                        local cp, ccap = GetPollenAndCapacity()
                                        if (cp / ccap) >= Config.ConvertThreshold then break end
                                    end
                                    -- Без task.wait(): сразу отдаём следующий MoveTo на текущем кадре
                                end
                            end

                            if not movedToToken then
                                local handledFeature = false
                                if Config.AutoBubblesFlames then
                                    local feat = WorldQuery.FindFieldFeature(fieldPart, "bubble_flame")
                                    if feat then
                                        State.Status = statusTag .. "Пузырь/Огонёк (" .. activeFieldName .. ")"
                                        Movement.MoveToPointDirect(
                                            feat.Position, 1.1, 2.8,
                                            function() return (not feat) or (not feat.Parent) end,
                                            0.02
                                        )
                                        handledFeature = true
                                    end
                                end
                                if (not handledFeature) and Config.StayInMarks then
                                    local mark = WorldQuery.FindFieldFeature(fieldPart, "mark")
                                    if mark then
                                        State.Status = statusTag .. "Стою в марке (" .. activeFieldName .. ")"
                                        Movement.MoveToPointDirect(mark.Position, 1.2, 3.5)
                                        handledFeature = true
                                    end
                                end
                                if not handledFeature then
                                    State.Status = statusTag .. "Фарм: " .. activeFieldName .. " (" .. Config.FarmPattern .. ")"
                                    Movement.MoveToPointDirect(
                                        GetNextFarmPoint(fieldPart), 2.0, 3.2,
                                        function()
                                            if Config.AvoidMonsters and (not State.FightingMob) and (os.clock() - (State.LastMobCheckTick or 0)) >= 0.08 then
                                                State.LastMobCheckTick = os.clock()
                                                return WorldQuery.GetMobEscapeVector(Config.MobSafeDistance) ~= nil
                                            end
                                            return false
                                        end,
                                        0.03
                                    )
                                end
                            end
                        end
                    else
                        State.Status = "Поле не найдено: " .. tostring(activeFieldName)
                        task.wait(1.0)
                    end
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

    local isMobile = UserInputService.TouchEnabled and (not UserInputService.KeyboardEnabled)

    local main = Instance.new("Frame")
    main.Size = UDim2.new(0, 540, 0, 420)
    main.AnchorPoint = Vector2.new(0.5, 0.5)
    main.Position = UDim2.new(0.5, 0, 0.5, 0)
    main.BackgroundColor3 = Theme.Bg
    main.BorderSizePixel = 0
    main.Active = true
    main.Parent = screen
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)
    local mainStroke = Instance.new("UIStroke", main)
    mainStroke.Color = Theme.Stroke
    mainStroke.Thickness = 1.2

    -- Автомасштабирование под экраны телефонов / планшетов
    local uiScale = Instance.new("UIScale")
    uiScale.Parent = main
    local function UpdateResponsiveScale()
        local cam = Workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local sx = (vp.X - 24) / 540
        local sy = (vp.Y - 64) / 420
        uiScale.Scale = math.clamp(math.min(sx, sy), 0.58, 1.0)
    end
    UpdateResponsiveScale()
    if Workspace.CurrentCamera then
        TrackConnection(Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(UpdateResponsiveScale))
    end

    -- Плавающая кнопка BSS для телефонов (работает и на ПК)
    local floatBtn = Instance.new("TextButton")
    floatBtn.Name = "BSS_MobileToggle"
    floatBtn.Size = UDim2.new(0, isMobile and 54 or 46, 0, isMobile and 54 or 46)
    floatBtn.Position = UDim2.new(0, 12, 0.35, 0)
    floatBtn.BackgroundColor3 = Theme.Header
    floatBtn.Text = "BSS"
    floatBtn.TextColor3 = Theme.Accent
    floatBtn.Font = Enum.Font.GothamBold
    floatBtn.TextSize = isMobile and 15 or 13
    floatBtn.Active = true
    floatBtn.Parent = screen
    Instance.new("UICorner", floatBtn).CornerRadius = UDim.new(1, 0)
    local floatStroke = Instance.new("UIStroke", floatBtn)
    floatStroke.Color = Theme.Accent
    floatStroke.Thickness = 1.6

    local fDragging, fMoved, fStart, fPos = false, false, nil, nil
    TrackConnection(floatBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            fDragging = true
            fMoved = false
            fStart = input.Position
            fPos = floatBtn.Position
        end
    end))
    TrackConnection(UserInputService.InputChanged:Connect(function(input)
        if fDragging and fStart and fPos and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - fStart
            if delta.Magnitude > 6 then fMoved = true end
            floatBtn.Position = UDim2.new(fPos.X.Scale, fPos.X.Offset + delta.X, fPos.Y.Scale, fPos.Y.Offset + delta.Y)
        end
    end))
    TrackConnection(UserInputService.InputEnded:Connect(function(input)
        if fDragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            fDragging = false
            if not fMoved then
                main.Visible = not main.Visible
            end
        end
    end))

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 42)
    header.BackgroundColor3 = Theme.Header
    header.BorderSizePixel = 0
    header.Active = true
    header.Parent = main
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 10)

    -- Современное перетаскивание окна через UserInputService (вместо Draggable)
    local dragging, dragInput, dragStart, startPos = false, nil, nil, nil
    TrackConnection(header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
        end
    end))
    TrackConnection(header.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end))
    TrackConnection(UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput and dragStart and startPos then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
    TrackConnection(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -170, 1, 0)
    title.Position = UDim2.new(0, 14, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "BSS AutoFarm Pro • Без NoClip"
    title.TextColor3 = Theme.Accent
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local minBtn = Instance.new("TextButton")
    minBtn.Size = UDim2.new(0, 28, 0, 26)
    minBtn.Position = UDim2.new(1, -130, 0.5, -13)
    minBtn.BackgroundColor3 = Theme.Inactive
    minBtn.Text = "_"
    minBtn.TextColor3 = Theme.Text
    minBtn.Font = Enum.Font.GothamBold
    minBtn.TextSize = 14
    minBtn.Parent = header
    Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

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
    statusLbl.Text = isMobile and "Статус: Ожидание | Кнопка BSS — скрыть" or "Статус: Ожидание | RightShift / BSS — скрыть"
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
        list.SortOrder = Enum.SortOrder.LayoutOrder
        local orderCounter = 0
        page.ChildAdded:Connect(function(ch)
            if ch:IsA("GuiObject") then
                orderCounter = orderCounter + 1
                ch.LayoutOrder = orderCounter
            end
        end)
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

    local function AddSlider(page, label, minVal, maxVal, tbl, key, suffix)
        suffix = suffix or ""
        local holder = Instance.new("Frame")
        holder.Size = UDim2.new(1, -4, 0, 44)
        holder.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
        holder.BorderSizePixel = 0
        holder.Parent = page
        Instance.new("UICorner", holder).CornerRadius = UDim.new(0, 6)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -16, 0, 18)
        lbl.Position = UDim2.new(0, 8, 0, 4)
        lbl.BackgroundTransparency = 1
        lbl.Text = string.format("%s: %d%s", label, math.floor(tbl[key] or minVal), suffix)
        lbl.TextColor3 = Theme.Text
        lbl.Font = Enum.Font.GothamSemibold
        lbl.TextSize = 12
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = holder

        local track = Instance.new("Frame")
        track.Size = UDim2.new(1, -16, 0, isMobile and 14 or 10)
        track.Position = UDim2.new(0, 8, 0, isMobile and 24 or 26)
        track.BackgroundColor3 = Theme.Inactive
        track.BorderSizePixel = 0
        track.Active = true
        track.Parent = holder
        Instance.new("UICorner", track).CornerRadius = UDim.new(0, 6)

        local initRatio = math.clamp(((tbl[key] or minVal) - minVal) / math.max(1, maxVal - minVal), 0, 1)
        local fill = Instance.new("Frame")
        fill.Size = UDim2.new(initRatio, 0, 1, 0)
        fill.BackgroundColor3 = Theme.Accent
        fill.BorderSizePixel = 0
        fill.Parent = track
        Instance.new("UICorner", fill).CornerRadius = UDim.new(0, 4)

        local sliding = false
        local function UpdateFromX(absX)
            local rel = math.clamp((absX - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X), 0, 1)
            local val = math.floor(minVal + (maxVal - minVal) * rel + 0.5)
            tbl[key] = val
            fill.Size = UDim2.new(rel, 0, 1, 0)
            lbl.Text = string.format("%s: %d%s", label, val, suffix)
        end

        TrackConnection(track.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                sliding = true
                UpdateFromX(input.Position.X)
            end
        end))
        TrackConnection(UserInputService.InputChanged:Connect(function(input)
            if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                UpdateFromX(input.Position.X)
            end
        end))
        TrackConnection(UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                sliding = false
            end
        end))
    end

    local function AddTextBox(page, placeholder, tbl, key)
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(1, -4, 0, 30)
        box.BackgroundColor3 = Color3.fromRGB(36, 40, 52)
        box.PlaceholderText = placeholder
        box.PlaceholderColor3 = Theme.Muted
        box.Text = tostring(tbl[key] or "")
        box.TextColor3 = Theme.Text
        box.Font = Enum.Font.Gotham
        box.TextSize = 12
        box.ClearTextOnFocus = false
        box.TextXAlignment = Enum.TextXAlignment.Left
        box.Parent = page
        Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)
        local p = Instance.new("UIPadding", box)
        p.PaddingLeft = UDim.new(0, 8)
        p.PaddingRight = UDim.new(0, 8)
        box.FocusLost:Connect(function()
            tbl[key] = box.Text
        end)
        return box
    end

    --// Вкладка 1: Фарм (Улучшенный)
    local farmPage = CreateTab("Фарм", 110)
    AddSectionLabel(farmPage, "Основные настройки авто-фарма (Без NoClip)")
    AddToggle(farmPage, "Авто-фарм", Config, "AutoFarm")
    AddToggle(farmPage, "Охота на ростки (Auto Sprouts)", Config, "AutoSprouts")
    AddCycle(farmPage, "Поле", WorldQuery.GetAllFieldNames, Config, "SelectedField")
    AddCycle(farmPage, "Маршрут", function() return {"Спираль", "Сетка", "Змейка", "Случайно"} end, Config, "FarmPattern")
    AddToggle(farmPage, "Авто-конвертация у улья", Config, "AutoConvert")
    AddCycle(farmPage, "Порог конвертации", function() return {0.85, 0.90, 0.95, 0.98, 1.00} end, Config, "ConvertThreshold", function(v) return math.floor(v * 100) .. "%" end)
    AddToggle(farmPage, "Авто-удар инструментом", Config, "AutoTool")
    AddToggle(farmPage, "Умный спринклер", Config, "AutoSprinkler")
    AddToggle(farmPage, "Авто-мармеладки (Gumdrops) на поле", Config, "AutoGumdrops", function(on)
        if on then
            State.LastGumdropsTick = 0
        end
    end)
    AddSlider(farmPage, "Интервал мармеладок", 4, 30, Config, "GumdropsInterval", "с")
    AddToggle(farmPage, "Умный сбор токенов", Config, "CollectTokens")
    AddToggle(farmPage, "Быстрая цепочка токенов", Config, "FastTokenCollect")
    AddCycle(farmPage, "Радиус токенов", function() return {35, 50, 55, 65, 80} end, Config, "TokenRadius", function(v) return v .. " ст." end)
    AddToggle(farmPage, "Приоритет редких токенов", Config, "PrioritizeRare")
    AddToggle(farmPage, "Спринклер в центре поля", Config, "SprinklerCenterFirst")
    AddToggle(farmPage, "Собирать пузыри / огоньки", Config, "AutoBubblesFlames")
    AddToggle(farmPage, "Стоять в марках (Marks)", Config, "StayInMarks")

    AddSectionLabel(farmPage, "Авто-расходники на поле")
    AddToggle(farmPage, "Включить авто-расходники", Config, "AutoConsumables")
    AddCycle(farmPage, "Интервал (сек)", function() return {60, 120, 180, 300, 600} end, Config, "ConsumableInterval", function(v) return v .. "с" end)
    for _, cname in ipairs({"Gumdrops", "Field Dice", "Red Extract", "Blue Extract", "Glue", "Oil", "Enzymes", "Micro-Converter"}) do
        AddToggle(farmPage, cname, Config.ConsumablesList, cname)
    end

    local statsHeader = AddSectionLabel(farmPage, "Статистика сессии")
    local statsLbl = AddSectionLabel(farmPage, "Мёд: +0 (0/мин) | Токены: 0 | Конверт.: 0", Theme.Muted)

    --// Вкладка 2: Квесты и Боссы
    local qbPage = CreateTab("Квесты/Боссы", 138)
    AddSectionLabel(qbPage, "Авто-квесты (чтение задач из UI)")
    AddToggle(qbPage, "Включить авто-квесты", Config, "AutoQuests", function(on)
        if on then
            State.LastQuestScanTick = 0
            table.clear(State.LastNPCTakeTick)
            table.clear(State.LastNPCClaimTick)
            State.QuestStatus = "Сканирую квесты..."
            State.Status = "Авто-квест: запуск..."
        end
    end)
    AddToggle(qbPage, "Авто-взятие новых квестов", Config, "AutoTakeQuests")
    AddToggle(qbPage, "Сдавать только готовые квесты", Config, "AutoClaimQuests")
    AddToggle(qbPage, "Авто-предметы/диспенсеры для квестов", Config, "AutoUseQuestItems")
    local questStatusLbl = AddSectionLabel(qbPage, "Квесты: " .. State.QuestSummaryText, Theme.Muted)
    AddSectionLabel(qbPage, "Медведи для авто-квестов")
    for _, npcName in ipairs({
        "Black Bear", "Mother Bear", "Brown Bear", "Panda Bear",
        "Science Bear", "Polar Bear", "Spirit Bear", "Onett",
        "Bucko Bee", "Riley Bee",
    }) do
        AddToggle(qbPage, npcName, Config.QuestNPCList, npcName)
    end

    AddSectionLabel(qbPage, "Фарм боссов (без NoClip)")
    AddToggle(qbPage, "Включить фарм боссов", Config, "AutoBosses")
    AddToggle(qbPage, "Искать входы в пещеры боссов", Config, "AutoEnterBossCaves")
    AddSlider(qbPage, "Радиус орбиты у босса", 10, 28, Config, "BossOrbitRadius", " ст.")
    local bossListOrder = {
        "Mondo Chick", "King Beetle", "Tunnel Bear",
        "Coconut Crab", "Vicious Bee", "Commando Chick",
    }
    for _, bName in ipairs(bossListOrder) do
        AddToggle(qbPage, bName, Config.BossList, bName)
    end
    local bossStatusLbl = AddSectionLabel(qbPage, "Боссы: " .. State.BossStatus, Theme.Muted)
    local scanBtn = Instance.new("TextButton")
    scanBtn.Size = UDim2.new(1, -4, 0, 30)
    scanBtn.BackgroundColor3 = Theme.Accent
    scanBtn.Text = "Перечитать квесты из UI"
    scanBtn.TextColor3 = Color3.fromRGB(20, 20, 20)
    scanBtn.Font = Enum.Font.GothamBold
    scanBtn.TextSize = 12
    scanBtn.Parent = qbPage
    Instance.new("UICorner", scanBtn).CornerRadius = UDim.new(0, 6)
    scanBtn.MouseButton1Click:Connect(function()
        QuestSystem.ScanActiveQuests()
        questStatusLbl.Text = "Квесты: " .. State.QuestSummaryText
    end)
    local dumpBtn = Instance.new("TextButton")
    dumpBtn.Size = UDim2.new(1, -4, 0, 30)
    dumpBtn.BackgroundColor3 = Theme.Inactive
    dumpBtn.Text = "Дамп квестов и мобов в консоль (F9)"
    dumpBtn.TextColor3 = Theme.Text
    dumpBtn.Font = Enum.Font.GothamBold
    dumpBtn.TextSize = 12
    dumpBtn.Parent = qbPage
    Instance.new("UICorner", dumpBtn).CornerRadius = UDim.new(0, 6)
    dumpBtn.MouseButton1Click:Connect(function()
        QuestSystem.DumpDebugToConsole()
        questStatusLbl.Text = "Квесты: дамп отправлен в консоль (F9)"
    end)

    --// Вкладка 3: Магазин
    local shopPage = CreateTab("Магазин", 110)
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

    local function AddActionButton(page, text, bgColor, textColor, onClick)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(1, -4, 0, 30)
        btn.BackgroundColor3 = bgColor
        btn.Text = text
        btn.TextColor3 = textColor or Theme.Text
        btn.Font = Enum.Font.GothamBold
        btn.TextSize = 12
        btn.Parent = page
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
        btn.MouseButton1Click:Connect(onClick)
        return btn
    end

    --// Вкладка 4: Движение
    local miscPage = CreateTab("Движение", 138)
    AddSectionLabel(miscPage, "Защита от мобов и движение (Без NoClip)")
    AddToggle(miscPage, "Убегать от мобов", Config, "AvoidMonsters")
    AddSlider(miscPage, "Дистанция от мобов", 12, 45, Config, "MobSafeDistance", " ст.")
    AddToggle(miscPage, "Прыжок при побеге от мобов", Config, "JumpOnEvade")
    AddToggle(miscPage, "Отходить к улью при низком HP", Config, "LowHPRetreat")
    AddToggle(miscPage, "Авто-занятие свободного улья", Config, "AutoClaimHive")
    AddToggle(miscPage, "Ускорение ходьбы", Config, "WalkSpeedEnabled", function(on)
        if not on and IsAlive() then State.Humanoid.WalkSpeed = State.OrigWalkSpeed end
    end)
    AddSlider(miscPage, "Скорость ходьбы (WalkSpeed)", 16, 60, Config, "WalkSpeed", "")
    AddToggle(miscPage, "Высокий прыжок", Config, "JumpPowerEnabled", function(on)
        if not on and IsAlive() then State.Humanoid.JumpPower = State.OrigJumpPower end
    end)
    AddSlider(miscPage, "Сила прыжка (JumpPower)", 50, 120, Config, "JumpPower", "")
    AddToggle(miscPage, "Парашют / глайдер в маршрутах", Config, "UseParachute")
    AddSlider(miscPage, "Мин. спуск для парашюта", 5, 35, Config, "ParachuteMinDrop", " ст.")
    AddToggle(miscPage, "Wealth Clock (раз в час)", Config, "AutoWealthClock")
    AddToggle(miscPage, "Авто-диспенсеры и бустеры", Config, "AutoDispensers")
    AddToggle(miscPage, "Анти-АФК", Config, "AntiAFK")
    AddToggle(miscPage, "Auto-Reconnect при кике", Config, "AutoReconnect")
    AddToggle(miscPage, "Discord Webhook", Config, "WebhookEnabled")
    AddTextBox(miscPage, "Вставь Discord Webhook URL...", Config, "WebhookUrl")

    AddSectionLabel(miscPage, "Конфиг и диагностика GamePaths")
    local cfgLbl = AddSectionLabel(miscPage, "Конфиг: " .. State.ConfigStatus, Theme.Muted)
    AddActionButton(miscPage, "Сохранить конфиг (bss_config.json)", Theme.Active, Theme.Text, function()
        SaveConfig()
        cfgLbl.Text = "Конфиг: " .. State.ConfigStatus
    end)
    local diagLbl = AddSectionLabel(miscPage, "Диагностика: " .. State.DiagStatus, Theme.Muted)
    AddActionButton(miscPage, "Проверить пути игры (F9)", Theme.Accent, Color3.fromRGB(20, 20, 20), function()
        diagLbl.Text = "Диагностика: " .. RunDiagnostics()
    end)

    -- Сворачивание / разворачивание окна
    local minimized = false
    minBtn.MouseButton1Click:Connect(function()
        minimized = not minimized
        tabBar.Visible = not minimized
        pagesHolder.Visible = not minimized
        statusLbl.Visible = not minimized
        main.Size = minimized and UDim2.new(0, 540, 0, 42) or UDim2.new(0, 540, 0, 420)
        minBtn.Text = minimized and "+" or "_"
    end)

    SelectTab("Фарм")

    -- Обновление статуса и статистики
    task.spawn(function()
        while State.Running and screen.Parent do
            local p, c, h = GetPollenAndCapacity()
            local elapsedMin = math.max(0.05, (os.clock() - State.SessionStart) / 60)
            local gained = math.max(0, h - (State.StartHoney or h))
            local hpm = gained / elapsedMin

            local hint = isMobile and "BSS" or "RightShift / BSS"
            statusLbl.Text = string.format("Статус: %s | Пыльца: %s/%s | %s — скрыть", State.Status, FormatNumber(p), FormatNumber(c), hint)
            statsLbl.Text = string.format(
                "Мёд: +%s (%s/мин) | Токены: %d | Конверт.: %d",
                FormatNumber(gained), FormatNumber(hpm), State.TokensCollected, State.Conversions
            )
            questStatusLbl.Text = "Квесты: " .. State.QuestSummaryText
            bossStatusLbl.Text = "Боссы: " .. State.BossStatus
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
    pcall(SaveConfig)
    State.Running = false
    Config.AutoFarm = false
    Config.AutoQuests = false
    Config.AutoBosses = false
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
