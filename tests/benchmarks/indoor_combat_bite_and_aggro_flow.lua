-- Repeatable CPU micro-benchmark and indoor combat / bite / reaction / log-hygiene verifier.
-- Simulates the exact high-pressure indoor combat scenarios observed in live SP/MP play:
--   1. Dense indoor brawl (15 live NPCs vs 180 zombies across walled rooms/doors):
--      measures ZombieAggro tick cost, A* path-request capping, closeBlocked backoff,
--      and ZOMBIE_AGGRO_MAX_TICK_MS wall-clock yielding.
--   2. Indoor staircase + furniture kiting & log-hygiene stress:
--      verifies zero stair teleport loops, working non-stair fractional-Z recovery,
--      per-NPC warning throttling across recreated kiting lanes, zero routine
--      human_safety_repaired/fence/door_open/traversal_owner warning storms.
--   3. Unified SP / Listen-Host / Dedicated MP zombie-bite lifecycle stress:
--      verifies zero read-only bMovingNetwork writes, zero PNCActor leakage,
--      soundName audio parity, single-shove parry (no double-shove), eventSeq dedup,
--      and clean NPC bite release without Watchdog orphaned_bumped_state triggers.
--   4. Rapid gunfire + shove storm & wedged-zombie recovery stress:
--      verifies Build 42 floor/knockdown/ragdoll/hitForce/angle invariants, zero
--      premature HitReaction("") wipes, and 100% PumpAll stuck-state recovery.
--
-- Usage:
--   lua5.1 tests/benchmarks/indoor_combat_bite_and_aggro_flow.lua [--baseline]

local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")
local BASELINE_MODE = false
for i = 1, #(arg or {}) do
    if arg[i] == "--baseline" then BASELINE_MODE = true end
end

T.addPackagePaths({
    { "ProjectHoomans", "shared" },
    { "ProjectHoomans", "client" },
    { "ProjectHoomans", "server" },
    { "PsychopatzCore", "common" },
})

local failures = {}
local function check(cond, msg)
    if not cond then
        failures[#failures + 1] = tostring(msg)
        print("[FAIL] " .. tostring(msg))
    end
end

local function msSince(t0)
    return (os.clock() - t0) * 1000.0
end

local function percentile(sorted, p)
    local n = #sorted
    if n == 0 then return 0 end
    local idx = math.ceil(n * p)
    if idx < 1 then idx = 1 end
    if idx > n then idx = n end
    return sorted[idx]
end

local function sortAscending(list)
    local i, j, key
    for i = 2, #list do
        key = list[i]
        j = i - 1
        while j >= 1 and list[j] > key do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function makeJavaList(items)
    return {
        size = function() return #items end,
        get = function(_, idx) return items[idx + 1] end,
    }
end

local nowMs = 50000
local wallMs = 50000
local localClientFlag = true
local remoteClientsFlag = false
local readOnlyVarWrites = 0
local pathRequestsIssued = 0

local READ_ONLY_ENGINE_VARS = {
    bmovingnetwork = true,
}

isClient = function() return localClientFlag and remoteClientsFlag end
isServer = function() return remoteClientsFlag end
getTimeInMillis = function() return nowMs end
getTimestampMs = function() return wallMs end
getOnlinePlayers = function() return nil end
getText = function(k) return k end
getCurrentSaveName = function() return "bench-indoor-combat" end
ZombRand = function(n) return 0 end
ZombRandFloat = function(a, b) return a or 0.1 end

local classLookup = setmetatable({}, { __mode = "k" })
instanceof = function(obj, className)
    return obj ~= nil and (obj.__class == className or classLookup[obj] == className)
end

Events = Events or {}
for _, evName in ipairs({
    "OnTick", "OnResetLua", "OnZombieUpdate",
    "OnServerStarted", "OnClientCommand", "OnServerCommand",
}) do
    Events[evName] = Events[evName] or {
        Add = function() end,
        Remove = function() end,
    }
end

ZombieIdleState = { instance = function() return "idle" end }
PathFindState = { instance = function() return "pathfind" end }
StaggerBackState = { instance = function() return "staggerback" end }
WalkTowardState = { instance = function() return "walktoward" end }
WalkTowardNetworkState = { instance = function() return "walktoward-network" end }
LungeState = { instance = function() return "lunge" end }
LungeNetworkState = { instance = function() return "lunge-network" end }
ClimbThroughWindowState = { instance = function() return "climbwindow" end }
ClimbOverFenceState = { instance = function() return "climbfence" end }
ClimbOverWallState = { instance = function() return "climbwall" end }

local function makeBenchZombie(opts)
    opts = opts or {}
    local z = {
        __class = "IsoZombie",
        x = opts.x or 0,
        y = opts.y or 0,
        z = opts.z or 0,
        roomId = opts.roomId or "room_a",
        onlineID = opts.onlineID or 1000,
        health = opts.health or 1.0,
        dead = opts.dead == true,
        onFloor = opts.onFloor == true,
        crawling = opts.crawling == true,
        prone = opts.prone == true,
        knockedDown = opts.knockedDown == true,
        staggerBack = opts.staggerBack == true,
        useless = opts.useless == true,
        noTeeth = opts.noTeeth == true,
        hitReaction = opts.hitReaction or "",
        hitForce = 0,
        staggerTimeMod = 1.0,
        playerAttackPosition = "",
        hitFromBehind = false,
        usePhysicHitReaction = opts.usePhysicHitReaction == true,
        bumpType = opts.bumpType or "",
        bumpDone = true,
        bumpFall = false,
        bumpedChr = nil,
        actionState = opts.actionState or "idle",
        currentState = opts.actionState or "idle",
        stateEventDelayTimer = 0,
        target = nil,
        attackedBy = nil,
        targetSeenTime = 0,
        path2 = nil,
        modData = {},
        vars = {
            bPathfind = opts.bPathfind == true,
            bMoving = opts.bMoving == true,
        },
        sounds = {},
        events = {},
        bumpHistory = {},
        pfbCancelCount = 0,
        pfbPathCount = 0,
        dotSide = opts.dotSide or "FRONT",
        behind = opts.behind == true,
        simulatedAStarMs = opts.simulatedAStarMs or 0,
        _squareProvider = opts.squareProvider,
    }
    function z:getX() return self.x end
    function z:getY() return self.y end
    function z:getZ() return self.z end
    function z:setX(v) self.x = v end
    function z:setY(v) self.y = v end
    function z:setZ(v) self.z = v end
    function z:getOnlineID() return self.onlineID end
    function z:getPersistentOutfitID() return self.onlineID end
    function z:getHealth() return self.health end
    function z:setHealth(v) self.health = v end
    function z:isDead() return self.dead end
    function z:isOnFloor() return self.onFloor end
    function z:setOnFloor(v) self.onFloor = v == true end
    function z:isCrawling() return self.crawling end
    function z:isProne() return self.prone end
    function z:isKnockedDown() return self.knockedDown end
    function z:setKnockedDown(v) self.knockedDown = v == true end
    function z:isStaggerBack() return self.staggerBack end
    function z:setStaggerBack(v) self.staggerBack = v == true end
    function z:isUseless() return self.useless end
    function z:setUseless(v) self.useless = v == true end
    function z:isNoTeeth() return self.noTeeth end
    function z:setNoTeeth(v) self.noTeeth = v == true end
    function z:getHitReaction() return self.hitReaction end
    function z:setHitReaction(v) self.hitReaction = tostring(v or "") end
    function z:setHitForce(v) self.hitForce = v end
    function z:setStaggerTimeMod(v) self.staggerTimeMod = v end
    function z:setPlayerAttackPosition(v) self.playerAttackPosition = tostring(v or "") end
    function z:setHitFromBehind(v) self.hitFromBehind = v == true end
    function z:setUsePhysicHitReaction(v) self.usePhysicHitReaction = v == true end
    function z:getBumpType() return self.bumpType end
    function z:setBumpType(v)
        self.bumpType = tostring(v or "")
        self.bumpHistory[#self.bumpHistory + 1] = self.bumpType
    end
    function z:setBumpDone(v) self.bumpDone = v == true end
    function z:setBumpFall(v) self.bumpFall = v == true end
    function z:setBumpedChr(v) self.bumpedChr = v end
    function z:getActionStateName() return self.actionState end
    function z:getCurrentState() return self.currentState end
    function z:isCurrentState(st) return self.currentState == st end
    function z:changeState(st)
        self.currentState = st
        self.actionState = tostring(st or "idle")
    end
    function z:setStateEventDelayTimer(v) self.stateEventDelayTimer = v end
    function z:getModData() return self.modData end
    function z:setVariable(k, v)
        if READ_ONLY_ENGINE_VARS[string.lower(tostring(k or ""))] then
            readOnlyVarWrites = readOnlyVarWrites + 1
            return
        end
        self.vars[k] = v
    end
    function z:getVariableBoolean(k) return self.vars[k] == true end
    function z:getVariableString(k) return tostring(self.vars[k] or "") end
    function z:clearVariable(k) self.vars[k] = nil end
    function z:reportEvent(ev) self.events[#self.events + 1] = ev end
    function z:getTarget() return self.target end
    function z:setTarget(v) self.target = v end
    function z:getAttackedBy() return self.attackedBy end
    function z:setAttackedBy(v) self.attackedBy = v end
    function z:getTargetSeenTime() return self.targetSeenTime end
    function z:setTargetSeenTime(v) self.targetSeenTime = tonumber(v) or 0 end
    function z:clearAggroList() end
    function z:getPath2() return self.path2 end
    function z:setPath2(v) self.path2 = v end
    function z:faceThisObject() end
    function z:faceLocation() end
    function z:isFacingObject() return true end
    function z:setZombiesDontAttack() end
    function z:isZombiesDontAttack() return true end
    function z:setCollidable() end
    function z:setIgnoreMovement() end
    function z:isRunning() return self.running == true end
    function z:setRunning(v) self.running = v == true end
    function z:isSprinting() return self.sprinting == true end
    function z:setSprinting(v) self.sprinting = v == true end
    function z:playSound(s) self.sounds[#self.sounds + 1] = s end
    function z:setCriticalHit() end
    function z:testDotSide() return self.dotSide end
    function z:isBehind() return self.behind end
    function z:getSquare()
        if self._squareProvider then
            return self._squareProvider(math.floor(self.x), math.floor(self.y), math.floor(self.z))
        end
        return nil
    end
    function z:getPathFindBehavior2()
        if not self._pfb then
            self._pfb = {
                tx = nil, ty = nil, tz = nil,
                cancel = function() z.pfbCancelCount = z.pfbCancelCount + 1 end,
                reset = function() end,
                pathToLocationF = function(pfb, tx, ty, tz)
                    pfb.tx, pfb.ty, pfb.tz = tx, ty, tz
                    z.pfbPathCount = z.pfbPathCount + 1
                    pathRequestsIssued = pathRequestsIssued + 1
                    z.path2 = { tx = tx, ty = ty, tz = tz }
                    if z.simulatedAStarMs > 0 then
                        wallMs = wallMs + z.simulatedAStarMs
                    end
                end,
                getTargetX = function(pfb) return pfb.tx end,
                getTargetY = function(pfb) return pfb.ty end,
                getTargetZ = function(pfb) return pfb.tz end,
            }
        end
        return self._pfb
    end
    function z:Hit(weapon, wielder, dmg)
        if weapon and weapon.isRanged and weapon:isRanged() then
            self.usePhysicHitReaction = true
        end
        self.health = self.health - dmg
        self.actionState = "hitreaction"
        self.currentState = "hitreaction"
        self.hitReaction = wielder and wielder:getVariableString("ZombieHitReaction") or ""
        return dmg
    end
    return z
end

print("=== INDOOR COMBAT, BITE PARITY & ZOMBIE REACTION BENCHMARK ===")

--------------------------------------------------------------------------------
-- SCENARIO 1: Dense Indoor Brawl (15 Live NPCs vs 180 Zombies, Walled Rooms)
--------------------------------------------------------------------------------
do
    print("\n[Scenario 1] Dense Indoor Brawl: 15 NPCs vs 180 Zombies (Walled Rooms + 2ms A* Cost)")
    nowMs = 100000
    wallMs = 100000
    localClientFlag = true
    remoteClientsFlag = false
    pathRequestsIssued = 0

    local squareCache = {}
    local function getIndoorSquare(x, y, z)
        local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        local sq = squareCache[key]
        if not sq then
            local roomId = (x < 10755) and "room_west" or "room_east"
            sq = {
                x = x, y = y, z = z, roomId = roomId,
                isSomethingTo = function(self, other)
                    return other ~= nil and self.roomId ~= other.roomId
                end,
                isFree = function() return true end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isOutside = function() return false end,
                getRoom = function(self) return self.roomId end,
                isBlockedTo = function(self, other)
                    return other ~= nil and self.roomId ~= other.roomId
                end,
                HasStairs = function() return false end,
            }
            squareCache[key] = sq
        end
        return sq
    end

    local liveNPCs = {}
    local liveByID = {}
    local managedSet = {}
    local zombies = {}

    for i = 1, 15 do
        local id = "indoor_npc_" .. i
        local x = 10752.5 + (i % 3) * 0.8
        local y = 10205.5 + math.floor((i - 1) / 3) * 1.2
        local body = makeBenchZombie({
            x = x, y = y, z = 0,
            onlineID = 100 + i,
            squareProvider = getIndoorSquare,
        })
        body.modData.PNC_UUID = id
        local rec = {
            id = id,
            name = "Colonist " .. i,
            alive = true,
            presenceState = "live",
            x = x, y = y, z = 0,
            health = { state = "normal" },
            runtime = {},
        }
        liveNPCs[i] = { record = rec, body = body }
        liveByID[id] = body
        managedSet[body] = rec
    end

    -- 180 zombies: 30 in the same room (unblocked), 150 in the adjacent room across the wall (closeBlocked)
    for i = 1, 180 do
        local sameRoom = i <= 30
        local x = sameRoom and (10751.0 + (i % 4) * 0.9) or (10755.5 + (i % 6) * 0.9)
        local y = 10204.0 + ((i % 15) * 0.8)
        zombies[i] = makeBenchZombie({
            x = x, y = y, z = 0,
            onlineID = 1000 + i,
            simulatedAStarMs = 2,
            squareProvider = getIndoorSquare,
        })
    end

    getCell = function()
        return {
            getGridSquare = function(_, x, y, z) return getIndoorSquare(x, y, z) end,
            getZombieList = function() return makeJavaList(zombies) end,
        }
    end

    local diagCounts = {}
    PsychopatzCore = {
        RuntimeRole = {
            HasLocalClient = function() return true end,
            HasRemoteClients = function() return false end,
        },
    }
    local nextGeneratedId = 0
    PNC = {
        Const = {},
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsManagedNPCBody = function(z) return managedSet[z] ~= nil end,
            GenerateID = function(prefix)
                nextGeneratedId = nextGeneratedId + 1
                return tostring(prefix or "z") .. "_" .. tostring(nextGeneratedId)
            end,
            Distance = function(x1, y1, x2, y2)
                local dx, dy = x2 - x1, y2 - y1
                return math.sqrt(dx * dx + dy * dy)
            end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = x2 - x1, y2 - y1
                return dx * dx + dy * dy
            end,
            LogRecordDebug = function() end,
            LogInfo = function() end,
            LogWarn = function() end,
        },
        Registry = {
            LiveByID = liveByID,
            Get = function(id)
                local body = liveByID[id]
                return body and managedSet[body] or nil
            end,
            GetLiveZombie = function(id) return liveByID[id] end,
            FindRecordByZombie = function(z) return managedSet[z] end,
            ForEachLive = function(fn)
                for i = 1, #liveNPCs do
                    fn(liveNPCs[i].record, liveNPCs[i].body)
                end
            end,
        },
        SpatialIndex = {
            QueryZombies = function(qx, qy, radius, buf)
                local out = buf or {}
                for k = #out, 1, -1 do out[k] = nil end
                local rSq = radius * radius
                for i = 1, #zombies do
                    local z = zombies[i]
                    local dx, dy = z.x - qx, z.y - qy
                    if (dx * dx + dy * dy) <= rSq then
                        out[#out + 1] = z
                    end
                end
                return out
            end,
        },
        Sandbox = {
            CanZombieTargetRecord = function() return true end,
        },
        PerformanceScalingDiagnostics = {
            IsZombieAggroAuditEnabled = function() return false end,
            Increment = function(k, n)
                diagCounts[k] = (diagCounts[k] or 0) + (n or 1)
            end,
        },
        CombatZombieReaction = {
            Pump = function() return false end,
            PumpAll = function() return 0 end,
            IsEngineHitSettling = function() return false end,
            IsDamageReactionStateName = function() return false end,
        },
        ZombieAggro = {
            State = { bites = {} },
            Internal = {
                ensureZombieID = function(z) return tostring(z.onlineID) end,
                canZombieAttack = function() return false end,
                rememberZombieAttacker = function() end,
                findNearestLiveNPC = function(zombie, radius)
                    local bestRec, bestBody, bestSq = nil, nil, radius * radius
                    for i = 1, #liveNPCs do
                        local entry = liveNPCs[i]
                        local dx = entry.body.x - zombie.x
                        local dy = entry.body.y - zombie.y
                        local dsq = dx * dx + dy * dy
                        if dsq < bestSq then
                            bestSq = dsq
                            bestRec = entry.record
                            bestBody = entry.body
                        end
                    end
                    return bestRec, bestBody, bestSq
                end,
                findNearestLivePlayer = function() return nil, math.huge end,
            },
            BiteInternal = {},
            UpdateBiteState = function() return false end,
            TryStartBite = function() return false end,
            ClearBiteEntryForZombie = function() end,
            PumpBiteRecovery = function() end,
        },
    }

    T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_PathPolicy.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State_Identity.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State_Pursuit.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State_Targets.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_State_Actions.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_ActiveSet.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Update.lua")

    local ticks = 120
    local tickWallCosts = {}
    local maxPathsPerTick = 0
    local benchT0 = os.clock()
    for tick = 1, ticks do
        nowMs = nowMs + 50
        -- NPCs shift slightly every tick (simulating indoor combat kiting)
        for i = 1, #liveNPCs do
            local jitter = ((tick % 4) - 1.5) * 0.15
            liveNPCs[i].body.x = 10752.5 + (i % 3) * 0.8 + jitter
        end
        local wallBefore = wallMs
        local pathsBefore = pathRequestsIssued
        PNC.ZombieAggro.Pump(nowMs)
        local tickWall = wallMs - wallBefore
        local tickPaths = pathRequestsIssued - pathsBefore
        tickWallCosts[tick] = tickWall
        if tickPaths > maxPathsPerTick then maxPathsPerTick = tickPaths end
        wallMs = wallMs + 1
    end
    local realElapsedMs = msSince(benchT0)
    sortAscending(tickWallCosts)
    local p95Wall = percentile(tickWallCosts, 0.95)
    local maxWall = tickWallCosts[#tickWallCosts] or 0

    print(string.format(
        "  120 ticks: cpu=%.3f ms/tick | simWall p95=%dms max=%dms | paths=%d max/tick=%d | deferred=%d | timeYields=%d",
        realElapsedMs / ticks,
        p95Wall,
        maxWall,
        pathRequestsIssued,
        maxPathsPerTick,
        diagCounts["ZombieAggro.PathRequestsDeferred"] or 0,
        diagCounts["ZombieAggro.TimeBudgetYields"] or 0
    ))

    check(maxPathsPerTick <= (PNC.Const.ZOMBIE_AGGRO_PATH_REQUESTS_PER_TICK or 4),
        "indoor per-tick A* path requests exceeded cap: " .. tostring(maxPathsPerTick))
    check(maxWall <= 12,
        "indoor ZombieAggro simulated tick wall cost spiked past budget: " .. tostring(maxWall) .. "ms")
    check((realElapsedMs / ticks) < 3.0,
        string.format("indoor ZombieAggro Lua CPU %.3f ms/tick exceeded 3.0ms", realElapsedMs / ticks))
end

--------------------------------------------------------------------------------
-- SCENARIO 2: Indoor Staircase Kiting, Safety & Log-Hygiene Stress
--------------------------------------------------------------------------------
do
    print("\n[Scenario 2] Indoor Staircase Kiting & Log-Hygiene Stress (15 NPCs x 120 Ticks)")
    nowMs = 200000
    local warnLogs = {}
    local diagCounts = {}
    local stairTiles = {
        ["10754:10211:0"] = true,
        ["10754:10212:0"] = true,
        ["10754:10213:0"] = true,
    }
    local function makeIndoorTile(x, y, z)
        local key = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z)
        return {
            HasStairs = function() return stairTiles[key] == true end,
            isOutside = function() return false end,
            getRoom = function() return "hallway" end,
            isBlockedTo = function() return false end,
            isFree = function() return true end,
        }
    end
    getCell = function()
        return {
            getGridSquare = function(_, x, y, z) return makeIndoorTile(x, y, z) end,
        }
    end

    PNC = {
        Const = {},
        Core = {
            Now = function() return nowMs end,
            LogWarn = function(msg) warnLogs[#warnLogs + 1] = tostring(msg) end,
            Log = function() end,
            IsManagedNPCBody = function() return true end,
        },
        PerformanceScalingDiagnostics = {
            Increment = function(k, n)
                diagCounts[k] = (diagCounts[k] or 0) + (n or 1)
            end,
        },
        TraversalQuery = {
            GetOccupancyReason = function() return "free" end,
            FindNearestOccupable = function(x, y, z)
                return math.floor(x) + 0.5, math.floor(y) + 0.5, z
            end,
        },
        PathService = {
            Internal = {
                POSITION_RECOVERY_LOG_INTERVAL_MS = 5000,
                INTERACTION_STALL_MS = 200,
                syncRecordPosition = function() end,
                clearBlockedStep = function() end,
                getActionStateName = function(z) return z:getActionStateName() end,
                hasPath2 = function() return false end,
                describeGoal = function(g) return tostring(g and g.x or 0) .. "," .. tostring(g and g.y or 0) .. ",0" end,
                describeZombieTarget = function() return "nil" end,
                isMovementDebugEnabled = function() return false end,
                setWalkAnim = function() end,
                tryDoorOrWindowInteraction = function() return true, "door_open" end,
            },
        },
        LiveBodyControl = {
            Internal = {
                VANILLA_PASSAGE_GUARD_LOGGED = setmetatable({}, { __mode = "k" }),
                passageMovementState = function() return true end,
                isClosedPassageDoor = function() return false end,
                openPassageDoorAhead = function() return false end,
                isClientState = function() return false end,
                clearVanillaIntent = function() end,
            },
            GetVanillaPassageAhead = function() return { id = "fence" }, "fence" end,
            IsHoppableLowDoor = function() return false end,
            IsNativeMoving = function() return true end,
            GetActionStateName = function(z) return z:getActionStateName() end,
            IsTraversalBumpType = function() return false end,
            ResetNativeMovementState = function() end,
            SuppressZombieState = function() return true, "walktoward" end,
            IsSuppressedActionState = function() return false end,
            MaintainHumanizedBody = function() end,
            EnforceManagedNativeIntent = function() end,
            ApplyHumanizedBodyFlags = function() end,
            TrySilenceEmitter = function() end,
            IsPresentationNativeResetState = function() return false end,
            ReleasePresentationMovement = function() end,
            ResetPresentationNativeMovementState = function() end,
            IsNativePassageState = function() return false end,
        },
    }
    PNC.PathService.Internal.Core = PNC.Core
    PNC.PathService.Internal.LiveBodyControl = PNC.LiveBodyControl

    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/PNC_PathService_Logging.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Context/PNC_PathService_Context_PositionRecovery.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionRecovery.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Motion/PNC_PathService_MotionNativePassage.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Passage_Guard.lua")

    local npcs = {}
    for i = 1, 15 do
        npcs[i] = {
            record = {
                id = "stair_npc_" .. i,
                name = "Stair Colonist " .. i,
                activeBehavior = "CombatGuard:engaged",
                runtime = {},
            },
            body = makeBenchZombie({
                x = 10754.5,
                y = 10211.5 + (i % 3),
                z = 0.2 + (i % 5) * 0.14,
                onlineID = 500 + i,
                actionState = "walktoward",
            }),
        }
    end

    local stairTeleports = 0
    local benchT0 = os.clock()
    for tick = 1, 120 do
        nowMs = nowMs + 100
        for i = 1, #npcs do
            local item = npcs[i]
            -- Fresh lane every 10 ticks simulates indoor kiting re-goals
            local lane = {
                phase = "active",
                ownerMode = "engine_path",
                goal = { x = 10755.5, y = 10212.5, z = 0 },
                lastGoalProgressAt = nowMs - 500,
                recoveryCount = 0,
            }
            local recov = PNC.PathService.Internal.repairInvalidBodyPosition(
                item.record, item.body, lane, nowMs
            )
            if recov then stairTeleports = stairTeleports + 1 end
            PNC.PathService.Internal.recoverScriptedBodyState(item.body, item.record, lane, nowMs)
            PNC.PathService.Internal.tryNativeStallPassage(
                item.record, item.body, lane, { Invalidate = function() end }, nowMs, nil
            )
            PNC.LiveBodyControl.BlockVanillaPassage(item.body, lane, nowMs)
        end
    end
    local elapsedMs = msSince(benchT0)

    -- Confirm genuine off-stair fractional-Z furniture recovery still works
    local stuckBedNpc = makeBenchZombie({ x = 10770.5, y = 10230.5, z = 0.48, onlineID = 699 })
    local bedRecov, bedReason = PNC.PathService.Internal.repairInvalidBodyPosition(
        { id = "bed_npc", name = "Bed NPC", runtime = {} }, stuckBedNpc, {}, nowMs
    )

    print(string.format(
        "  15 NPCs x 120 ticks: %.3f ms/tick | stairTeleports=%d | warnLogs=%d | fenceBlocked=%d | bedRecov=%s(%s)",
        elapsedMs / 120,
        stairTeleports,
        #warnLogs,
        diagCounts["LiveBodyControl.VanillaFenceBlocked"] or 0,
        tostring(bedRecov),
        tostring(bedReason)
    ))

    check(stairTeleports == 0, "indoor staircase NPCs must have 0 fractional_furniture_z teleports")
    check(#warnLogs <= 1, "routine indoor kiting (stair/door_open/fence/suppress_state<3) should emit <= 1 warning (only bedRecov), got " .. tostring(#warnLogs))
    check(bedRecov == true and bedReason == "fractional_furniture_z",
        "genuine off-stair fractional_furniture_z recovery must still trigger")
end

--------------------------------------------------------------------------------
-- SCENARIO 3: Unified SP / Listen-Host / Dedicated MP Bite Lifecycle Stress
--------------------------------------------------------------------------------
do
    print("\n[Scenario 3] Unified SP / Listen-Host / Dedicated MP Bite Parity Stress (60 Exchanges)")
    nowMs = 300000
    readOnlyVarWrites = 0
    local sentPackets = {}
    local npcPlayBumps = 0
    local npcFinishBumps = 0
    local watchdogRecoveries = 0
    local parryStarts = 0
    local doubleShoves = 0
    local cellList = {}
    local handlers = {}

    getCell = function()
        return {
            getZombieList = function() return makeJavaList(cellList) end,
        }
    end

    PsychopatzCore = {
        RuntimeRole = {
            HasLocalClient = function() return localClientFlag end,
            HasRemoteClients = function() return remoteClientsFlag end,
        },
    }

    PNC = {
        Const = {
            PRESENCE_LIVE = "live",
            CMD_ZOMBIE_BITE = "ZombieBite",
            CMD_ZOMBIE_REACTION = "ZombieReaction",
            CMD_FIREARM_SHOT = "FirearmShot",
            ZOMBIE_BITE_APPLY_DELAY_MS = 450,
            BITE_RELEASE_TIMEOUT_MS = 650,
            NPC_ZOMBIE_DEFENSE_PUSH_CHANCE = 1.0,
        },
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = x2 - x1, y2 - y1
                return dx * dx + dy * dy
            end,
            LogRecordDebug = function() end,
        },
        Network = {
            ClientState = { snapshots = {} },
            Internal = {
                SendToInterestedNPC = function(npcId, cmd, payload)
                    sentPackets[#sentPackets + 1] = { npcId = npcId, cmd = cmd, payload = payload }
                    return 1
                end,
            },
        },
        Animation = {
            PlayBump = function(body, _, bumpType, opts)
                npcPlayBumps = npcPlayBumps + 1
                body.bumpType = bumpType
                body.actionState = "bumped"
                body.modData.PNC_BumpActionLease = true
                body.modData.PNC_BumpActionLeaseUntil = opts and opts.leaseUntil or (nowMs + 1500)
                body.modData.PNC_BumpRequestedType = bumpType
                return true, "played"
            end,
            FinishBump = function(body)
                npcFinishBumps = npcFinishBumps + 1
                body.bumpType = ""
                body.actionState = "idle"
                body.modData.PNC_BumpReleasePending = true
                body.modData.PNC_BumpActionLease = nil
                body.modData.PNC_BumpRequestedType = nil
            end,
            IsBumpActionActive = function(body, ts)
                if body.modData.PNC_BumpActionLease ~= true then
                    return false
                end
                if ts <= (tonumber(body.modData.PNC_BumpActionLeaseUntil) or 0) then
                    return true
                end
                -- Mirror real PNC_Animation_BumpState.lua: expired lease hands off
                -- to FinishBump (arming PNC_BumpReleasePending) and returns false.
                if body.modData.PNC_BumpReleasePending ~= true
                    and (body.actionState == "bumped" or body.bumpType ~= "")
                then
                    PNC.Animation.FinishBump(body, true)
                end
                return false
            end,
            ForceRecoverBumped = function(body)
                body.bumpType = ""
                body.actionState = "idle"
                return true
            end,
        },
        Watchdog = {
            Record = function() watchdogRecoveries = watchdogRecoveries + 1 end,
        },
        CombatZombieReaction = {
            Start = function(_, zombie)
                parryStarts = parryStarts + 1
                zombie.staggerBack = true
                return true
            end,
        },
        CombatUnarmed = {
            ApplyZombieShove = function()
                doubleShoves = doubleShoves + 1
                return true
            end,
        },
        CombatDefense = {
            ResolveZombieAttack = function(rec, body, z, ts)
                local pushRoll, pushed =
                    PNC.CombatDefense.Internal.ResolveNearMiss(rec, body, z, ts, 1.0)
                return true, { outcome = "avoided_push", pushed = pushed, roll = pushRoll }
            end,
            Internal = {
                RandomUnit = function() return 0.0 end,
                SettingNumber = function(_, default) return default end,
            },
        },
        Registry = { Get = function() return nil end },
        Sandbox = { CanZombieTargetRecord = function() return true end },
        ZombieAggro = {
            State = { bites = {} },
            Internal = { rememberZombieAttacker = function() end },
            BiteInternal = {},
        },
        Client = {
            Internal = {
                RegisterServerCommand = function(cmd, fn) handlers[cmd] = fn end,
            },
        },
    }

    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Lane.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Diagnostics.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Grapple.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Damage.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Defense/PNC_Combat_Defense_NearMiss.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Networking/PNC_Network_CombatEvents.lua")
    T.load("ProjectHoomans", "client", "PNC/Networking/PNC_ClientCombatCommands.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Watchdog/PNC_Watchdog_Pose.lua")

    local pncActorLeaks = 0
    local remoteSoundsPlayed = 0
    local benchT0 = os.clock()

    -- Run 20 SP exchanges, 20 Listen-Host (with loopback), 20 Remote MP client exchanges
    for round = 1, 60 do
        nowMs = nowMs + 100
        local mode = round <= 20 and "SP" or (round <= 40 and "HOST" or "MP_CLIENT")
        localClientFlag = (mode ~= "MP_CLIENT")
        remoteClientsFlag = (mode ~= "SP")

        local wild = makeBenchZombie({ x = 0, y = 0, onlineID = 2000 + round, bPathfind = true })
        local npc = makeBenchZombie({ x = 0.7, y = 0, onlineID = 3000 + round, dotSide = "FRONT" })
        local rec = {
            id = "bite_npc_" .. round,
            alive = true,
            presenceState = "live",
            health = { state = "normal" },
            runtime = {},
        }
        cellList = { wild, npc }
        PNC.Network.ClientState.snapshots[rec.id] = rec

        -- Start phase
        local sentBefore = #sentPackets
        PNC.Network.BroadcastZombieBite(
            wild, npc, rec.id, "start", "PNC_ZombieBiteStart", nil, "PNC_NPCBiteDefended",
            { record = rec, attackSide = "front", now = nowMs }
        )
        if mode == "HOST" and sentPackets[#sentPackets] then
            handlers.ZombieBite(sentPackets[#sentPackets].payload)
        elseif mode == "MP_CLIENT" and sentPackets[#sentPackets] then
            handlers.ZombieBite(sentPackets[#sentPackets].payload)
        end

        -- Impact or defended phase
        nowMs = nowMs + 450
        if round % 3 == 0 then
            -- Defended near-miss parry
            local entry = {
                zombieId = "z_" .. round,
                npcId = rec.id,
                zombie = wild,
                npcBody = npc,
                bumpType = "Bite",
                phase = "windup",
                attackSide = "front",
            }
            PNC.ZombieAggro.BiteInternal.ApplyBiteDamage(entry, rec, wild, npc, nowMs)
            if mode == "MP_CLIENT" and #sentPackets > sentBefore then
                handlers.ZombieBite(sentPackets[#sentPackets].payload)
            end
        else
            -- Impact bite with soundName
            PNC.Network.BroadcastZombieBite(
                wild, npc, rec.id, "impact", "PNC_Bite", "bite", "PNC_NPCBiteReactFront",
                { record = rec, attackSide = "front", soundName = "ZombieBite", now = nowMs }
            )
            if mode == "HOST" and sentPackets[#sentPackets] then
                handlers.ZombieBite(sentPackets[#sentPackets].payload)
            elseif mode == "MP_CLIENT" and sentPackets[#sentPackets] then
                handlers.ZombieBite(sentPackets[#sentPackets].payload)
                if #wild.sounds > 0 then remoteSoundsPlayed = remoteSoundsPlayed + 1 end
            end
        end

        -- Watchdog during active bite must NOT orphan-recover the NPC
        PNC.Watchdog.RecoverBodyPose(rec, npc, nowMs + 200)

        -- Clear phase releases both wild zombie and NPC cleanly
        nowMs = nowMs + 1000
        PNC.Network.BroadcastZombieBite(
            wild, npc, rec.id, "clear", "PNC_Bite", nil, nil,
            { record = rec, attackSide = "front", now = nowMs }
        )
        if mode == "MP_CLIENT" and sentPackets[#sentPackets] then
            handlers.ZombieBite(sentPackets[#sentPackets].payload)
        end
        PNC.Watchdog.RecoverBodyPose(rec, npc, nowMs + 50)

        if wild.vars.PNCActor ~= nil then
            pncActorLeaks = pncActorLeaks + 1
        end
    end
    local biteElapsedMs = msSince(benchT0)

    print(string.format(
        "  60 exchanges (SP+HOST+MP): %.3f ms total | readOnlyWrites=%d | pncActorLeaks=%d | doubleShoves=%d | watchdogOrphans=%d | mpSounds=%d",
        biteElapsedMs,
        readOnlyVarWrites,
        pncActorLeaks,
        doubleShoves,
        watchdogRecoveries,
        remoteSoundsPlayed
    ))

    check(readOnlyVarWrites == 0, "must have 0 writes to read-only bMovingNetwork")
    check(pncActorLeaks == 0, "must have 0 PNCActor leaks onto wild zombies")
    check(doubleShoves == 0, "defended near-miss parry must never double-shove")
    check(watchdogRecoveries == 0, "active/cleared bite NPCs must trigger 0 orphaned_bumped_state warnings")
    check(remoteSoundsPlayed >= 13, "MP client bite replicas must play replicated soundName")
end

--------------------------------------------------------------------------------
-- SCENARIO 4: Rapid Gunfire + Shove Storm & Stuck-Zombie Watchdog (120 Zombies)
--------------------------------------------------------------------------------
do
    print("\n[Scenario 4] Rapid Gunfire + Shove Storm & Watchdog Recovery (120 Zombies x 100 Ticks)")
    nowMs = 400000
    localClientFlag = true
    remoteClientsFlag = false

    getCell = function()
        return {
            getFakeZombieForHit = function() return nil end,
            getGridSquare = function()
                return {
                    isFree = function() return true end,
                    isSolid = function() return false end,
                    isSolidTrans = function() return false end,
                }
            end,
        }
    end

    PNC = {
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsManagedNPCBody = function() return false end,
        },
        Const = {},
        Skills = { GetLevel = function() return 6 end },
        ZombieAggro = { OnZombieProvoked = function() end },
    }

    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
    local ZR = PNC.CombatZombieReaction

    local attacker = makeBenchZombie({ x = 0, y = 0, onlineID = 9001 })
    local attackerRec = { id = "gunner_1", traits = { "Strong" } }
    local shotgun = {
        getFullType = function() return "Base.Shotgun" end,
        getSubCategory = function() return "Firearm" end,
        getCategory = function() return "Weapon" end,
        getDamageCategory = function() return "" end,
        isRanged = function() return true end,
        isTwoHandWeapon = function() return true end,
        getPushBackMod = function() return 0.8 end,
        getKnockdownMod = function() return 1.5 end,
        isAlwaysKnockdown = function() return false end,
        getCriticalChance = function() return 30 end,
    }

    local targets = {}
    for i = 1, 120 do
        targets[i] = makeBenchZombie({
            x = 2.0 + (i % 6) * 0.5,
            y = (i % 10) * 0.5,
            onlineID = 5000 + i,
            health = 5.0,
            onFloor = (i <= 30),
            crawling = (i <= 15),
            usePhysicHitReaction = (i % 2 == 0),
            dotSide = (i % 3 == 0) and "BEHIND" or "FRONT",
            behind = (i % 3 == 0),
        })
    end

    local badFloorReactions = 0
    local ragdollLeaks = 0
    local forceGapHits = 0
    local prematureWipes = 0

    local benchT0 = os.clock()
    -- Apply rapid gun hits (1..80) and shoves (81..120)
    for i = 1, 120 do
        local z = targets[i]
        if i <= 80 then
            local prof = ZR.ResolveReactionProfile(
                attackerRec, attacker, z,
                { attackType = "ranged", attackKind = "ranged", weaponItem = shotgun },
                { roll = (i % 10) / 10.0 }
            )
            ZR.ApplyWeaponHit(attacker, z, shotgun, 0.25, prof)
            if i <= 30 and z.hitReaction ~= "Floor" then
                badFloorReactions = badFloorReactions + 1
            end
        else
            local prof = ZR.ResolveReactionProfile(
                attackerRec, attacker, z,
                { attackType = "melee", attackKind = "shove" },
                { attackKind = "shove", heavy = (i % 2 == 0), roll = 0.05 }
            )
            ZR.Start(attacker, z, prof)
            z.actionState = "staggerback"
        end
        if z.usePhysicHitReaction == true then ragdollLeaks = ragdollLeaks + 1 end
        if z.hitForce >= 0.39 and z.hitForce <= 0.41 then forceGapHits = forceGapHits + 1 end
    end

    -- Pump mid-clip (at +600ms, past settleMs for firearms): standing hitreactions must NOT wipe HitReaction("")
    nowMs = nowMs + 600
    ZR.PumpAll(nowMs)
    for i = 31, 80 do
        if targets[i].actionState == "hitreaction" and targets[i].hitReaction == "" then
            prematureWipes = prematureWipes + 1
        end
    end

    -- Simulate 100 ticks advancing through the hard stuck-state watchdog (every 50ms -> +5000ms)
    for tick = 1, 100 do
        nowMs = nowMs + 50
        ZR.PumpAll(nowMs)
    end
    local reactionElapsedMs = msSince(benchT0)

    local stillStuck = 0
    for i = 31, 120 do
        if targets[i].actionState ~= "idle"
            or targets[i].staggerBack == true
            or targets[i].knockedDown == true
        then
            stillStuck = stillStuck + 1
        end
    end

    print(string.format(
        "  120 hits + 100 PumpAll ticks: %.3f ms total | badFloor=%d | ragdollLeaks=%d | forceGap=%d | prematureWipes=%d | stillStuck=%d",
        reactionElapsedMs,
        badFloorReactions,
        ragdollLeaks,
        forceGapHits,
        prematureWipes,
        stillStuck
    ))

    check(badFloorReactions == 0, "floored/crawling zombies shot by guns must always receive Floor")
    check(ragdollLeaks == 0, "usePhysicHitReaction must be cleared after ranged hits and shoves")
    check(forceGapHits == 0, "hitForce must never land in the 0.4 AnimSet dead gap")
    check(prematureWipes == 0, "active hitreaction zombies must never have HitReaction('') wiped early")
    check(stillStuck == 0, "PumpAll watchdog must recover 100% of wedged hitreaction/staggerback zombies")
end

--------------------------------------------------------------------------------
-- SCENARIO 5: Walled Indoor Teammate Assist, Bandaging Fence Guard & 15x170 Load
--------------------------------------------------------------------------------
do
    print("\n[Scenario 5] Walled Teammate Assist + Doorway Crowd + Bandaging Fence Guard + 15x170 Perception")
    nowMs = 500000
    wallMs = 500000
    localClientFlag = true
    remoteClientsFlag = false

    local losCalls = 0
    LosUtil = {
        lineClear = function(_, x1, y1, z1, x2, y2, z2)
            losCalls = losCalls + 1
            -- Wall at x == 100 separates room A (x < 100) from room B (x >= 100)
            if (x1 < 100 and x2 >= 100) or (x1 >= 100 and x2 < 100) then
                return "Blocked"
            end
            return "Clear"
        end,
    }

    local liveBodies = {}
    local npcRecords = {}
    local wildZombies = {}
    local spatialRebuildCount = 0

    getCell = function()
        return {
            getZombieList = function()
                return makeJavaList(wildZombies)
            end,
            getGridSquare = function(_, x, y, z)
                return {
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return z end,
                    getObjects = function() return makeJavaList({}) end,
                }
            end,
        }
    end

    PNC = {
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsManagedNPCBody = function(b) return b and b._isNPC == true or false end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                return dx * dx + dy * dy
            end,
            GenerateID = function(prefix)
                return tostring(prefix or "id") .. "_" .. tostring(math.random(100000, 999999))
            end,
            ForEachPlayer = function() end,
            LogWarn = function() end,
            LogInfo = function() end,
        },
        Const = {
            SPATIAL_CELL_SIZE = 12,
            SPATIAL_REBUILD_MS = 100,
            PRESENCE_LIVE = "live",
            ATTACK_TYPE_AUTO = "auto",
            ATTACK_TYPE_NONE = "none",
            INDOOR_ASSIST_RANGE = 12,
            ZOMBIE_TARGET_RADIUS = 12,
            ROAM_TARGET_RADIUS = 12,
            COMBAT_HORDE_RADIUS = 5.5,
            PERCEPTION_LOS_MAX_CANDIDATES = 6,
            PERCEPTION_LOS_TICK_BUDGET = 24,
            PERCEPTION_LOS_CACHE_MS = 250,
            PERCEPTION_FRAME_MS = 400,
        },
        Registry = {
            LiveByID = liveBodies,
            Get = function(id) return npcRecords[id] end,
            GetLiveZombie = function(id) return liveBodies[id] end,
            ForEach = function(fn)
                for _, rec in pairs(npcRecords) do fn(rec) end
            end,
            ForEachLive = function(fn)
                for id, body in pairs(liveBodies) do
                    if npcRecords[id] then fn(npcRecords[id], body) end
                end
            end,
        },
        PerformanceScalingDiagnostics = {
            Increment = function() end,
            SetGauge = function() end,
            BeginTiming = function() return nil, 0 end,
            EndTiming = function() end,
        },
    }

    T.load("ProjectHoomans", "shared", "PNC/Core/Spatial/PNC_SpatialIndex.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception_Frame.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/Visibility.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatEligibility.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ImmediateEnemy.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ZombieRanking.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/AllyThreatAlert.lua")

    -- Populate 15 indoor NPCs (some in room A at x=97..99, some in room B at x=101..103)
    -- NPCs 1..12 belong to colonist team (same owner); NPCs 13..15 are unrelated neutral roamers.
    for i = 1, 15 do
        local id = "indoor_npc_" .. tostring(i)
        local nx = (i <= 8) and (97 + (i % 3)) or (101 + (i % 3))
        local ny = 50 + (i % 4)
        local body = makeBenchZombie({ x = nx, y = ny, z = 0, onlineID = 7000 + i })
        body._isNPC = true
        liveBodies[id] = body
        local isNeutral = i >= 13
        npcRecords[id] = {
            id = id,
            x = nx,
            y = ny,
            z = 0,
            alive = true,
            presenceState = "live",
            tacticalClass = isNeutral and "neutral" or "colonist",
            factionID = isNeutral and "neutral" or "colonist",
            ownerUsername = (not isNeutral) and "owner_player" or nil,
            attackType = (i == 2) and "none" or "auto",
            runtime = {},
        }
    end

    -- Populate 170 indoor zombies clustered in room B (x=101..108, y=48..56)
    for i = 1, 170 do
        local z = makeBenchZombie({
            x = 101 + (i % 8),
            y = 48 + (i % 9),
            z = 0,
            onlineID = 8000 + i,
        })
        z.modData.PNC_ZombieID = "indoor_z_" .. tostring(i)
        wildZombies[i] = z
    end

    PNC.SpatialIndex.Rebuild(nowMs, true)
    PNC.Perception.ResetSharedLOSCache()

    -- 5A.0: Cross-faction isolation — neutral roamer's PublishZombieGroupAlert must NOT bleed onto colonists
    local combatNpc = npcRecords["indoor_npc_1"] -- room A (x=98, y=51), walled off from room B
    local pacifistNpc = npcRecords["indoor_npc_2"] -- room A, attackType="none"
    local roomBZombie = wildZombies[1] -- room B (x=102, y=49), dist ~4.5 tiles behind wall
    local neutralRoamer = npcRecords["indoor_npc_13"] -- faction="neutral", no owner
    local colonistAlly = npcRecords["indoor_npc_9"]   -- faction="colonist", same owner as combatNpc
    local colonistB = npcRecords["indoor_npc_3"]      -- faction="colonist", room A
    neutralRoamer.runtime.zombieAlert = nil
    colonistB.runtime.zombieAlert = nil
    combatNpc.runtime.zombieAlert = nil
    PNC.Perception.PublishZombieGroupAlert(neutralRoamer, roomBZombie, nowMs, 12)
    check(combatNpc.runtime.zombieAlert == nil and colonistB.runtime.zombieAlert == nil,
        "neutral roamer zombie group alert must NEVER bleed onto unrelated colonist followers")
    check(neutralRoamer.runtime.zombieAlert == nil,
        "PublishZombieGroupAlert must not self-alert the publishing NPC")

    -- Same-team colonist ally alert DOES propagate to colonists (and NOT to neutral roamers)
    PNC.Perception.PublishZombieGroupAlert(colonistAlly, roomBZombie, nowMs + 2000, 12)
    check(combatNpc.runtime.zombieAlert ~= nil and combatNpc.runtime.zombieAlert.sourceId == colonistAlly.id,
        "same-team colonist alert must propagate to allied colonist teammates")
    check(neutralRoamer.runtime.zombieAlert == nil,
        "colonist zombie group alert must NEVER bleed onto unrelated neutral roamers")

    -- Even a stale cross-faction alert already sitting on runtime.zombieAlert must be discarded cleanly
    colonistB.runtime.zombieAlert = {
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x, y = roomBZombie.y, z = 0,
        observedAt = nowMs + 2000, expiresAt = nowMs + 6000,
        sequence = 99, sourceId = neutralRoamer.id, distSq = 20,
    }
    local crossFactionRes = PNC.Perception.FindProximityZombieAlert(colonistB, 12)
    check(crossFactionRes == nil and colonistB.runtime.zombieAlert == nil,
        "stale cross-faction zombieAlert from unrelated neutral roamer must be rejected and cleared")

    -- 5A: Walled indoor teammate assist vs non-combatant / ambient alertOnly
    combatNpc.runtime.zombieAlert = {
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x,
        y = roomBZombie.y,
        z = 0,
        observedAt = nowMs,
        expiresAt = nowMs + 1800,
        sequence = 1,
        sourceId = "indoor_npc_9",
        distSq = 20,
    }
    pacifistNpc.runtime.zombieAlert = {
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x,
        y = roomBZombie.y,
        z = 0,
        observedAt = nowMs,
        expiresAt = nowMs + 1800,
        sequence = 1,
        sourceId = "indoor_npc_9",
        distSq = 20,
    }
    local assistTarget = PNC.Perception.FindProximityZombieAlert(combatNpc, 12)
    local pacifistTarget = PNC.Perception.FindProximityZombieAlert(pacifistNpc, 12)

    check(assistTarget ~= nil and assistTarget.indoorAssist == true and assistTarget.alertOnly == false,
        "combat-capable NPC with confirmed walled group alert <=12 tiles must route to indoor assist (not alertOnly)")
    check(pacifistTarget ~= nil and pacifistTarget.alertOnly == true,
        "non-combatant NPC (attackType='none') must stay in alertOnly stationary hold")

    -- Verify ThreatGuard.Internal.ShouldHoldAlertOnly + AllyThreatAlert unseen indoor assist
    PNC.Perception.CanAllyEngageThreat = function(_, alert)
        return true, roomBZombie, "ok"
    end
    PNC.Perception.Internal.AllyWarningCoord = function(obj, method, fallback)
        if obj and obj[method] then return obj[method](obj) end
        return fallback
    end
    combatNpc.runtime.allyThreatAlert = {
        kind = "zombie",
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x,
        y = roomBZombie.y,
        z = 0,
        expiresAt = nowMs + 6000,
        viaAllyWarning = true,
        alertRadius = 16,
    }
    combatNpc.runtime.allyThreatAlertCheckAt = 0
    local allyAssist = PNC.Perception.FindAllyThreatAlert(combatNpc, 12, true)
    local allyStrict = PNC.Perception.FindAllyThreatAlert(combatNpc, 12, false)
    check(allyAssist ~= nil and allyAssist.indoorAssist == true and allyAssist.visible == false and allyAssist.alertOnly == false,
        "FindAllyThreatAlert(allowUnseen=true) must return indoorAssist target for combat-capable NPC <=12 tiles")
    check(allyStrict == nil,
        "FindAllyThreatAlert(allowUnseen=false) must preserve strict LOS gating")

    -- 5B: Doorway threshold stall relaxation when angled against closed unlocked door
    PNC.PathService = { Internal = {} }
    PNC.TraversalQuery = { IsDoor = function(o) return o and o.__class == "IsoDoor" end }
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_PathService/Interactions/PNC_PathService_PassageDoors.lua")
    local PI = PNC.PathService.Internal
    local doorOpened = false
    local doorFaced = false
    PI.INTERACTION_STALL_MS = 350
    PI.passageObstacleSquareKey = function() return "100,51,0" end
    PI.describeSquare = function() return "100,51,0" end
    PI.describePoint = function() return "102,49,0" end
    PI.shouldSuppressSpecialAction = function() return false end
    PI.rememberSpecialAction = function() end
    PI.logMoveDebug = function() end
    PI.logTraversalReject = function() end
    PI.passageIsObstacleAhead = function() return false end -- off-angle crowd member
    PI.passageImprovesGoalDistance = function() return false end
    PI.openDoorForNPC = function()
        doorOpened = true
        return true
    end
    local doorSq = { getX = function() return 100 end, getY = function() return 51 end, getZ = function() return 0 end }
    local closedDoor = {
        __class = "IsoDoor",
        IsOpen = function() return false end,
        isLocked = function() return false end,
        isLockedByKey = function() return false end,
        isBarricaded = function() return false end,
        getSquare = function() return doorSq end,
    }
    local crowdedBody = makeBenchZombie({ x = 99.6, y = 51.2, z = 0, onlineID = 7099 })
    crowdedBody.isFacingObject = function(_, _, threshold)
        return (threshold or 0.5) <= -0.2 -- angled sideways in doorway crowd
    end
    crowdedBody.faceThisObject = function() doorFaced = true end
    local doorCtx = {
        record = combatNpc,
        zombie = crowdedBody,
        lane = { noProgressCount = 1, lastGoalProgressAt = nowMs - 400 },
        now = nowMs,
        collided = false,
        blockedPassage = nil,
        fromX = 99.6,
        fromY = 51.2,
        fromPoint = "99.6,51.2,0",
        goalX = 102,
        goalY = 49,
        goalZ = 0,
    }
    local handledDoor, doorReason, doorDecided = PI.tryDoorPassageCandidate(
        doorCtx, closedDoor, { index = 2, x = 100, y = 51, z = 0 }
    )
    check(handledDoor == true and doorReason == "door_open" and doorDecided == true and doorOpened == true,
        "crowded NPC angled against closed unlocked door blocking goal must open it instead of stalling")

    -- Locked (unbarricaded) door must also enter the relaxed lane so OpenDoorForNPC can open it inside-out
    doorOpened = false
    local lockedHouseDoor = {
        __class = "IsoDoor",
        IsOpen = function() return false end,
        isLocked = function() return true end,
        isLockedByKey = function() return true end,
        isBarricaded = function() return false end,
        getSquare = function() return doorSq end,
    }
    local handledLocked, lockedReason = PI.tryDoorPassageCandidate(
        doorCtx, lockedHouseDoor, { index = 2, x = 100, y = 51, z = 0 }
    )
    check(handledLocked == true and lockedReason == "door_open" and doorOpened == true,
        "crowded indoor NPC angled against locked (unbarricaded) door must reach OpenDoorForNPC for inside-out unlock")

    -- 5A.2: Active ThreatGuard tick promotes alertOnly confirmed group alert via ShouldHoldAlertOnly
    local tickActiveAlerted = 0
    local tickActiveEngaged = 0
    PNC.BehaviorCommon = {
        ClearCombatTarget = function() end,
        SetCombatTarget = function() return true end,
        SetCombatDebug = function() end,
        HaltMovement = function() end,
    }
    PNC.BehaviorThreatGuard = { Internal = {} }
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_Transitions_Combat.lua")
    local tgInternal = PNC.BehaviorThreatGuard.Internal
    tgInternal.ResolveContext = function()
        return { token = "ctx_1", radius = 12 }
    end
    local activeAlertTarget = {
        kind = "zombie",
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x,
        y = roomBZombie.y,
        z = 0,
        distSq = 20,
        visible = false,
        groupAlert = true,
        alertOnly = true,
    }
    tgInternal.RefreshTarget = function() return activeAlertTarget end
    tgInternal.AlertTarget = function()
        tickActiveAlerted = tickActiveAlerted + 1
        return true
    end
    tgInternal.EngageTarget = function()
        tickActiveEngaged = tickActiveEngaged + 1
        return true
    end
    tgInternal.LogTransition = function() end
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_Lifecycle.lua")
    local activeState = { active = true, token = "ctx_1", phase = "alerted", lastThreatAt = nowMs }
    PNC.BehaviorThreatGuard.Internal.ActiveTick.Run(
        combatNpc, liveBodies["indoor_npc_1"], activeState, nowMs
    )
    check(tickActiveEngaged == 1 and tickActiveAlerted == 0
        and activeState.phase == "engaged"
        and combatNpc.activeBehavior == "CombatGuard:engaged",
        "ThreatGuard TickActive must promote confirmed <=12-tile alertOnly target via ShouldHoldAlertOnly instead of staying alerted")

    -- 5A.3: Unreachable unseen indoorAssist bailout — if PathService hits phase="blocked" on
    -- investigating_last_seen, ThreatGuard releases cleanly and suppresses that unseen zombie
    -- so the NPC returns to its squad instead of wall-grinding forever.
    local clearStateReason = nil
    tgInternal.ClearState = function(rec, _, reason)
        clearStateReason = reason
        rec.runtime.threatGuard = nil
    end
    PNC.BehaviorThreatGuard.Internal.ActiveTick.ClearState = tgInternal.ClearState
    combatNpc.runtime.threatGuard = activeState
    combatNpc.runtime.pathing = { phase = "blocked", intentReason = "investigating_last_seen" }
    combatNpc.runtime.zombieAlert = {
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x, y = roomBZombie.y, z = 0,
        observedAt = nowMs, expiresAt = nowMs + 1800,
        sequence = 2, sourceId = colonistAlly.id, distSq = 20,
    }
    local activeContinue = PNC.BehaviorThreatGuard.Internal.ActiveTick.Run(
        combatNpc, liveBodies["indoor_npc_1"], activeState, nowMs
    )
    check(activeContinue == false and clearStateReason == "unseen_target_unreachable"
        and combatNpc.runtime.threatGuard == nil and combatNpc.runtime.zombieAlert == nil,
        "blocked unseen indoorAssist must release ThreatGuard and clear matching alert instead of wall-grinding")
    check(PNC.Perception.IsAssistTargetSuppressed(combatNpc, "zombie", roomBZombie.modData.PNC_ZombieID, nowMs) == true,
        "unreachable unseen assist target must enter per-NPC backoff")
    -- Re-receiving the same unseen alert behind the wall during backoff must stay suppressed
    combatNpc.runtime.zombieAlert = {
        zombieId = roomBZombie.modData.PNC_ZombieID,
        x = roomBZombie.x, y = roomBZombie.y, z = 0,
        observedAt = nowMs, expiresAt = nowMs + 1800,
        sequence = 3, sourceId = colonistAlly.id, distSq = 20,
    }
    check(PNC.Perception.FindProximityZombieAlert(combatNpc, 12) == nil,
        "suppressed unreachable zombie behind wall must not re-trigger indoorAssist")
    check(PNC.Perception.FindAllyThreatAlert(combatNpc, 12, true) == nil,
        "suppressed unreachable zombie behind wall must not re-trigger FindAllyThreatAlert indoorAssist")
    combatNpc.runtime.pathing = nil
    combatNpc.runtime.unreachableAssistUntil = nil

    -- 5C: Central ClimbOverFenceState guard during SelfBandage + clears setRunning/setSprinting
    PNC.LiveBodyControl = {
        Internal = {
            VANILLA_PASSAGE_GUARD_LOGGED = {},
            passageMovementState = function(s) return s == "pathfind" or s == "walktoward" end,
            isClosedPassageDoor = function() return false end,
            openPassageDoorAhead = function() return false end,
            isClientState = function() return false end,
            clearVanillaIntent = function(z)
                z:setVariable("bPathfind", false)
                z:setVariable("bMoving", false)
            end,
        },
        GetVanillaPassageAhead = function() return nil, nil end, -- rotated away from fence during bandage
        GetActionStateName = function(z) return string.lower(tostring(z:getActionStateName() or "")) end,
        GetActionContextStateName = function(z) return string.lower(tostring(z:getActionStateName() or "")) end,
        IsTraversalBumpType = function() return false end,
        IsNativeMoving = function() return false end,
        IsHoppableLowDoor = function() return false end,
        ResetNativePassageActionContext = function(z) z.actionState = "idle" return true end,
        ResetNativeMovementState = function(z) z:changeState(ZombieIdleState.instance()) return true end,
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Passage_Guard.lua")

    local bandagingNpc = makeBenchZombie({ x = 98, y = 52, z = 0, onlineID = 7100, actionState = "climbfence" })
    bandagingNpc.currentState = ClimbOverFenceState.instance()
    bandagingNpc.modData.PNC_BumpRequestedType = "PNC_BandageRightLeg"
    bandagingNpc.modData.PNC_BumpActionLease = true
    bandagingNpc:setRunning(true)
    bandagingNpc:setSprinting(true)
    bandagingNpc:setVariable("ClimbingFence", true)
    bandagingNpc:setVariable("VaultOverRun", true)
    local fenceBlocked, fenceKind = PNC.LiveBodyControl.BlockVanillaPassage(bandagingNpc, {}, nowMs)
    check(fenceBlocked == true and fenceKind == "fence",
        "central passage guard must intercept active/pending climbfence during SelfBandage")
    check(bandagingNpc:getVariableBoolean("ClimbingFence") == false
        and bandagingNpc:getVariableBoolean("VaultOverRun") == false
        and bandagingNpc:isRunning() == false
        and bandagingNpc:isSprinting() == false
        and bandagingNpc:getCurrentState() == ZombieIdleState.instance(),
        "central passage guard must clear ClimbingFence/VaultOverRun/running/sprinting and return shell to ZombieIdleState")

    -- 5D: 15-NPC x 170-zombie indoor perception load benchmark (opt-in speculative budget + authoritative immunity)
    PNC.Perception.ResetSharedLOSCache()
    losCalls = 0
    local loadT0 = os.clock()
    for i = 1, 15 do
        local rec = npcRecords["indoor_npc_" .. tostring(i)]
        rec.runtime.perceptionFrame = nil
        PNC.Perception.GetVisibleZombieEntries(rec, 12)
        PNC.Perception.FindImmediateEnemyZombie(rec, 6)
        PNC.Perception.FindZombieByID("nonexistent_stale_z_" .. tostring(i))
    end
    local loadElapsedMs = msSince(loadT0)
    local sharedCache = PNC.Perception.SharedLOSCache
    local perCallerCaches = 0
    for i = 1, 15 do
        local rec = npcRecords["indoor_npc_" .. tostring(i)]
        if rec.runtime.perceptionVisibilityCache ~= nil then
            perCallerCaches = perCallerCaches + 1
        end
    end

    -- Speculative budget is now exhausted (24 probes used):
    -- (a) A fresh NPC on an uncached room B tile gets deferred cleanly with an
    --     UNSEALED perceptionFrame (visibleEntries == nil) so the very next tick
    --     (50ms later, still within the 400ms frame TTL) immediately sees threats.
    local freshBody = makeBenchZombie({ x = 110, y = 55, z = 0, onlineID = 7116 })
    freshBody._isNPC = true
    liveBodies["indoor_npc_deferred"] = freshBody
    local deferredNpc = {
        id = "indoor_npc_deferred",
        x = 110, y = 55, z = 0,
        alive = true, presenceState = "live", attackType = "auto",
        runtime = {},
    }
    npcRecords["indoor_npc_deferred"] = deferredNpc
    local deferredEntries = PNC.Perception.GetVisibleZombieEntries(deferredNpc, 12)
    local deferredFrameUnsealed = deferredNpc.runtime.perceptionFrame ~= nil
        and deferredNpc.runtime.perceptionFrame.visibleEntries == nil
    check(#deferredEntries == 0 and deferredFrameUnsealed == true,
        "budget-deferred empty frame must stay unsealed so next tick retries instead of blinding NPC for 400ms")

    -- (b) While budget is still exhausted on the same tick, authoritative LOS
    --     (HasBiteLane / isActionTargetVisible / WorldTargetResolver) MUST still resolve.
    local authTarget = makeBenchZombie({ x = 109, y = 59, z = 0, onlineID = 8999 })
    local authVis, authKind = PNC.Perception.CanSeeWorldObject(npcRecords["indoor_npc_9"], authTarget)
    check(authVis == true and authKind == "clear",
        "authoritative CanSeeWorldObject (HasBiteLane / attack visibility) must never fail with los_budget_deferred")

    -- (c) Advance 50ms (new tick, still inside 400ms frame TTL): deferred NPC now sees room B zombies.
    local specLosCalls = losCalls - 1
    nowMs = nowMs + 50
    local nextTickEntries = PNC.Perception.GetVisibleZombieEntries(deferredNpc, 12)
    check(#nextTickEntries > 0,
        "deferred NPC must immediately resolve visible zombies on the next tick without waiting 400ms")

    print(string.format(
        "  15 NPCs x 170 zombies perception: %.3f ms | specLosCalls=%d (budget=24) | cacheHits=%d | deferred=%d | unsealed=%s | nextTickVis=%d | authLOS=%s(%s)",
        loadElapsedMs,
        specLosCalls,
        sharedCache.hitsThisTick or 0,
        sharedCache.deferredThisTick or 0,
        tostring(deferredFrameUnsealed),
        #nextTickEntries,
        tostring(authVis),
        tostring(authKind)
    ))

    check(specLosCalls <= 24, "15-NPC x 170-zombie speculative scans must cap uncached LosUtil.lineClear probes at <= 24")
    check(perCallerCaches == 0, "must have 0 per-caller perceptionVisibilityCache tables")
    check(loadElapsedMs < 25.0, "15-NPC x 170-zombie perception load must stay well under 25ms")
end

--------------------------------------------------------------------------------
-- SCENARIO 6: Event-Driven Stamina Shield, Immersion, SP/MP Sync & 500-NPC Cost
--------------------------------------------------------------------------------
do
    print("\n[Scenario 6] Event-Driven Stamina Shield, Immersion, SP/MP Delta Parity & 500-NPC Cost")
    nowMs = 600000
    wallMs = 600000
    localClientFlag = true
    remoteClientsFlag = false

    local fixedRandom = 0.05
    ZombRand = function(n)
        return math.floor(fixedRandom * (tonumber(n) or 10000))
    end

    local dirtyEvents = {}
    local function makeStaminaEnv()
        for modName in pairs(package.loaded) do
            if string.sub(tostring(modName), 1, 4) == "PNC/" then
                package.loaded[modName] = nil
            end
        end
        PNC = {
            Const = {},
            Core = {
                Now = function() return nowMs end,
                IsAuthority = function() return true end,
                IsManagedNPCBody = function() return false end,
                DistanceSq = function(x1, y1, x2, y2)
                    local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                    return dx * dx + dy * dy
                end,
                LogWarn = function() end,
                Log = function() end,
            },
            Skills = {
                GetLevel = function(rec, skill)
                    return rec and rec.skills and tonumber(rec.skills[skill]) or 0
                end,
                GetAverage = function(rec, list)
                    local sum = 0
                    for i = 1, #list do
                        sum = sum + (rec and rec.skills and tonumber(rec.skills[list[i]]) or 0)
                    end
                    return #list > 0 and (sum / #list) or 0
                end,
            },
            Registry = {
                MarkDirty = function(rec, reason)
                    dirtyEvents[#dirtyEvents + 1] = { id = rec and rec.id, reason = reason }
                end,
            },
            Sandbox = {
                NPCZombieDamageModelEnabled = function() return true end,
                NPCZombieDamageStaminaStartRatio = function() return 0.30 end,
                NPCZombieDamageBaseChance = function() return 0 end,
                NPCZombieDamageHitRadius = function() return 2.2 end,
                NPCZombieDamageCrowdChancePerExtra = function() return 15 end,
                NPCZombieDamageCrowdEscalation = function() return 4 end,
                NPCZombieDamageCrowdChanceCap = function() return 100 end,
                NPCZombieDamageMinimumSkillMitigation = function() return 15 end,
                NPCZombieDamageFitnessMitigationScale = function() return 45 end,
                NPCZombieDamageMaximumSkillMitigation = function() return 60 end,
                NPCDamageDealtMultiplier = function() return 1.0 end,
                NPCWeaponDamageEnabled = function() return true end,
            },
            NPCWounds = {
                ChooseZombieAttackPart = function() return { id = "ForeArm_L" } end,
                RollZombieAttackType = function() return "scratch" end,
                BuildSnapshot = function() return { parts = {}, wounds = {} } end,
            },
            CombatZombieReaction = {
                Start = function() return true end,
            },
            CombatTactics = {
                MarkZombieNearMiss = function() end,
            },
            Perception = {
                CountZombiesInFrame = function() return 5 end,
            },
            Equipment = {
                IsUsingTwoHandedOneHanded = function() return false end,
            },
            Network = {
                Internal = {
                    SnapshotParts = {},
                    PresencePayload = {},
                },
            },
            CombatResolution = {
                IsWeaponDamageEnabled = function() return true end,
            },
        }
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Stamina/PNC_Stamina.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Defense.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_Weapon.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatResolution/PNC_CombatResolution_MeleeOutcome.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
        PNC.CombatZombieReaction.Start = function() return true end
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_DomainDeltas.lua")
        -- Wire PresencePayload_Build helper for BuildCombatDamageDelta check
        PNC.Network.Internal.PresencePayload.Stamina = PNC.Stamina
        PNC.Network.Internal.PresencePayload.Core = PNC.Core
        PNC.Network.Internal.PresencePayload.Const = PNC.Const
        T.load("ProjectHoomans", "shared", "PNC/Core/Networking/NetworkSnapshots/PNC_NetworkSnapshots_PresencePayload_Build.lua")
    end

    makeStaminaEnv()

    -- 6A: Event-driven swarm shield erosion (Isiah vs 5 zombies)
    local isiah = {
        id = "npc_isiah_swarm",
        x = 10, y = 10, z = 0,
        alive = true, presenceState = "live",
        skills = { Fitness = 3, Strength = 3, LongBlunt = 2 },
        health = { current = 100, max = 100, state = "normal" },
        runtime = {},
    }
    local isiahBody = makeBenchZombie({ x = 10, y = 10, z = 0, onlineID = 9101 })
    local attackerZ = makeBenchZombie({ x = 10.6, y = 10, z = 0, onlineID = 9102 })
    local initSnap = PNC.Stamina.BuildSnapshot(isiah)
    local startStamina = initSnap.current

    -- Front vs behind defensive cost check
    local frontRec = { id = "front_test", x = 0, y = 0, z = 0, skills = { Fitness = 2 }, runtime = {} }
    local behindRec = { id = "behind_test", x = 0, y = 0, z = 0, skills = { Fitness = 2 }, runtime = {} }
    local _, frontDrain = PNC.Stamina.SpendAction(frontRec, "defend_evade", { nearbyCount = 3, attackSide = "front", now = nowMs })
    local _, behindDrain = PNC.Stamina.SpendAction(behindRec, "defend_evade", { nearbyCount = 3, attackSide = "behind", now = nowMs })
    check(behindDrain > frontDrain * 1.30,
        string.format("behind deflection drain (%.2f) must be ~1.35x front drain (%.2f)", behindDrain, frontDrain))

    -- Simulate staggered zombie attack rolls from a 5-zombie swarm every 500ms
    local rollsUntilWound = 0
    local woundLanded = false
    local blockedRegenVerified = false
    local syncEventsQueued = 0
    for step = 1, 15 do
        nowMs = nowMs + 500
        local ratioBefore = PNC.Stamina.GetRatio(isiah)
        local avoided, defense = PNC.CombatDefense.ResolveZombieAttack(
            isiah, isiahBody, attackerZ, nowMs, { attackSide = (step % 3 == 0) and "behind" or "front" }
        )
        if isiah.runtime.forceSyncEvent == "health_wounds" then
            syncEventsQueued = syncEventsQueued + 1
            isiah.runtime.forceSyncEvent = nil
        end
        if ratioBefore >= 0.30 then
            check(avoided == true and defense.outcome == "stamina_safe",
                "deterministic stamina shield must keep NPC immune while stamina >= 30% (step=" .. step .. ")")
            check((defense.staminaSpent or 0) > 0,
                "every deflected attack roll must visibly spend stamina (step=" .. step .. ")")
        end
        -- Tick Stamina.Update 250ms later: regenBlockedUntil must pause recovery cleanly
        local afterRollCurrent = isiah.stamina.current
        nowMs = nowMs + 250
        PNC.Stamina.Update(isiah, isiahBody, nowMs)
        if avoided and isiah.stamina.current == afterRollCurrent then
            blockedRegenVerified = true
        end
        if not avoided then
            woundLanded = true
            rollsUntilWound = step
            break
        end
    end
    check(blockedRegenVerified == true,
        "regenBlockedUntil must pause stamina recovery between swarm attack rolls without polling")
    check(woundLanded == true and rollsUntilWound >= 4 and rollsUntilWound <= 10,
        "5-zombie swarm must drain deterministic stamina shield below 30% and land wounds cleanly (rolls=" .. tostring(rollsUntilWound) .. ")")
    check(syncEventsQueued >= 3,
        "quantized 5% bucket sync must emit health_wounds deltas as stamina drops (queued=" .. tostring(syncEventsQueued) .. ")")

    -- 6B: SP/MP domain delta parity (staminaVisibleUntil present on both health_wounds and combat_damage)
    local hwDelta = PNC.Network.BuildHealthWoundsDelta(isiah)
    local cdDelta = PNC.Network.BuildCombatDamageDelta(isiah)
    check(hwDelta.staminaCurrent ~= nil and hwDelta.staminaMax ~= nil
        and hwDelta.staminaState ~= nil and (tonumber(hwDelta.staminaVisibleUntil) or 0) > nowMs,
        "BuildHealthWoundsDelta must replicate staminaCurrent/Max/State/VisibleUntil")
    check(cdDelta.staminaCurrent ~= nil and cdDelta.staminaMax ~= nil
        and cdDelta.staminaState ~= nil and (tonumber(cdDelta.staminaVisibleUntil) or 0) > nowMs,
        "BuildCombatDamageDelta must replicate staminaCurrent/Max/State/VisibleUntil")

    -- 6C: Weapon-weighted attack cost, lighter ranged cost & progressive exhaustion combat degradation
    local heavyAxe = {
        getActualWeight = function() return 3.5 end,
        getEnduranceMod = function() return 1.2 end,
        getMinDamage = function() return 1.0 end,
        getMaxDamage = function() return 1.0 end,
    }
    local lightKnife = {
        getActualWeight = function() return 0.4 end,
        getEnduranceMod = function() return 0.8 end,
        getMinDamage = function() return 1.0 end,
        getMaxDamage = function() return 1.0 end,
    }
    local fighter = { id = "fighter_1", skills = { Fitness = 4, Strength = 4, Axe = 2 }, runtime = {} }
    local axeDrain = PNC.Stamina.GetAttackDrain(fighter, "melee", "Axe", heavyAxe)
    local knifeDrain = PNC.Stamina.GetAttackDrain(fighter, "melee", "ShortBlade", lightKnife)
    local pistolDrain = PNC.Stamina.GetAttackDrain(fighter, "ranged", "Aiming", nil)
    check(axeDrain > knifeDrain * 1.8,
        string.format("heavy axe drain (%.2f) must significantly exceed light knife drain (%.2f)", axeDrain, knifeDrain))
    check(pistolDrain <= 4.0,
        string.format("ranged pistol drain (%.2f) must remain light (<= 4.0)", pistolDrain))

    fighter.stamina = { current = 120, max = 120, state = "fresh" }
    local freshDmg = PNC.CombatResolution.GetAttackDamage(fighter, "melee", heavyAxe, 10, 2)
    local freshCd = PNC.CombatResolution.GetMeleeCooldown(fighter, 900, nil, { actionDurationMs = 500 })
    local freshProf = PNC.CombatZombieReaction.ResolveReactionProfile(fighter, nil, attackerZ, { attackType = "melee", weaponItem = heavyAxe }, { roll = 0.9 })
    fighter.stamina = { current = 10, max = 120, state = "exhausted" }
    local exhDmg = PNC.CombatResolution.GetAttackDamage(fighter, "melee", heavyAxe, 10, 2)
    local exhCd = PNC.CombatResolution.GetMeleeCooldown(fighter, 900, nil, { actionDurationMs = 500 })
    local exhProf = PNC.CombatZombieReaction.ResolveReactionProfile(fighter, nil, attackerZ, { attackType = "melee", weaponItem = heavyAxe }, { roll = 0.9 })
    check(exhDmg < freshDmg * 0.65, "exhausted melee damage must degrade progressively vs fresh")
    check(exhCd > freshCd * 1.20, "exhausted melee cooldown must slow down progressively vs fresh")
    check(exhProf.hitForce < freshProf.hitForce, "exhausted melee hitForce must degrade vs fresh")

    -- 6D: Mutual-exclusion running vs walking vs sitting/sleeping + torso wound & fatigue coupling
    local runner = {
        id = "runner_1", skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 80, max = 100, state = "fresh", lastUpdatedAt = nowMs },
        runtime = { pathing = { phase = "active", mode = "run", lastPhysicalMoveAt = nowMs } },
    }
    local runBody = makeBenchZombie({ x = 0, y = 0, onlineID = 9201 })
    runBody:setRunning(true)
    PNC.Stamina.Update(runner, runBody, nowMs + 1000)
    check(runner.stamina.current <= 70.5,
        string.format("running must drain cleanly with 0 simultaneous regen (cur=%.2f)", runner.stamina.current))

    local walker = {
        id = "walker_1", skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 60, max = 100, state = "working", lastUpdatedAt = nowMs },
        runtime = { pathing = { phase = "active", mode = "walk", lastPhysicalMoveAt = nowMs } },
    }
    local walkBody = makeBenchZombie({ x = 0, y = 0, onlineID = 9202 })
    PNC.Stamina.Update(walker, walkBody, nowMs + 1000)
    check(walker.stamina.current > 60.5,
        string.format("unencumbered normal walking must gently recover instead of draining (cur=%.2f)", walker.stamina.current))

    local stander = {
        id = "stander_1", skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 40, max = 100, state = "winded", lastUpdatedAt = nowMs },
        runtime = {},
    }
    local sitter = {
        id = "sitter_1", skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 40, max = 100, state = "winded", lastUpdatedAt = nowMs },
        runtime = { roamingSeat = { phase = "SEATED", seatEntered = true } },
    }
    local sleeper = {
        id = "sleeper_1", skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 40, max = 100, state = "winded", lastUpdatedAt = nowMs },
        runtime = { facilityActivity = { phase = "SLEEPING", sleepSurfaceEntered = true } },
    }
    local torsoWounded = {
        id = "wounded_1", skills = { Fitness = 2, Strength = 2 },
        needs = { fatigue = 0.8 },
        bodyHealth = { wounds = { Torso_Upper = { type = "laceration", damage = 12, bandaged = false } } },
        stamina = { current = 40, max = 100, state = "winded", lastUpdatedAt = nowMs },
        runtime = {},
    }
    PNC.Stamina.Update(stander, nil, nowMs + 1000)
    PNC.Stamina.Update(sitter, nil, nowMs + 1000)
    PNC.Stamina.Update(sleeper, nil, nowMs + 1000)
    PNC.Stamina.Update(torsoWounded, nil, nowMs + 1000)
    check(sitter.stamina.current > stander.stamina.current + 4.0,
        "sitting must boost stamina recovery (~2x) over standing")
    check(sleeper.stamina.current > sitter.stamina.current + 3.0,
        "sleeping must boost stamina recovery (~2.8x) over sitting")
    check(torsoWounded.stamina.max < stander.stamina.max
        and torsoWounded.stamina.current < stander.stamina.current,
        "torso breathing wound + high fatigue must reduce max stamina and throttle recovery")

    -- Verify Stamina.InvalidateDerivedCache refreshes torso penalty immediately (no 5s lag)
    local cachedMaxBeforeHeal = torsoWounded.stamina.max
    torsoWounded.bodyHealth.wounds = {}
    torsoWounded.needs.fatigue = 0
    PNC.Stamina.InvalidateDerivedCache(torsoWounded)
    PNC.Stamina.Update(torsoWounded, nil, nowMs + 1250)
    check(torsoWounded.stamina.max > cachedMaxBeforeHeal,
        "Stamina.InvalidateDerivedCache must lift torso max-stamina penalty immediately on wound heal")

    -- Verify CombatDefense.Refresh reuses 200ms cache in classic Avoidance mode too
    local avoidanceQueries = 0
    PNC.Sandbox.NPCZombieDamageModelEnabled = function() return false end
    PNC.Perception.CountZombiesInFrame = function()
        avoidanceQueries = avoidanceQueries + 1
        return 3
    end
    local avoidRec = { id = "avoid_cache_1", x = 5, y = 5, z = 0, runtime = {} }
    local avoidBody = makeBenchZombie({ x = 5, y = 5, z = 0, onlineID = 9299 })
    PNC.CombatDefense.Refresh(avoidRec, avoidBody, nowMs)
    PNC.CombatDefense.Refresh(avoidRec, avoidBody, nowMs + 100)
    check(avoidanceQueries == 1,
        "CombatDefense.Refresh must reuse 200ms nearby-zombie cache in classic Avoidance mode (queries=" .. tostring(avoidanceQueries) .. ")")
    PNC.Sandbox.NPCZombieDamageModelEnabled = function() return true end

    -- 6E: 500-NPC Stamina.Update scale micro-benchmark (450 stationary full + 50 active)
    local scaleNpcs = {}
    local scaleBodies = {}
    for i = 1, 500 do
        local isActive = i <= 50
        scaleNpcs[i] = {
            id = "scale_stamina_" .. i,
            skills = { Fitness = i % 10, Strength = i % 10 },
            health = { current = 100, max = 100, state = "normal" },
            runtime = isActive and {
                pathing = { phase = "active", mode = (i <= 20) and "run" or "walk", lastPhysicalMoveAt = nowMs },
            } or {},
        }
        PNC.Stamina.Update(scaleNpcs[i], nil, nowMs)
        if isActive then
            scaleNpcs[i].stamina.current = 55
            scaleBodies[i] = makeBenchZombie({ x = i, y = 0, onlineID = 9500 + i })
            if i <= 20 then scaleBodies[i]:setRunning(true) end
        end
    end
    local idleForceSyncs = 0
    local scaleT0 = os.clock()
    local scaleTicks = 60
    for tick = 1, scaleTicks do
        nowMs = nowMs + 250
        for i = 1, 500 do
            if i <= 50 then
                scaleNpcs[i].runtime.pathing.lastPhysicalMoveAt = nowMs
            end
            PNC.Stamina.Update(scaleNpcs[i], scaleBodies[i], nowMs)
            if i > 50 and scaleNpcs[i].runtime.forceSyncEvent ~= nil then
                idleForceSyncs = idleForceSyncs + 1
            end
        end
    end
    local scaleMsPerTick = msSince(scaleT0) / scaleTicks
    print(string.format(
        "  Swarm rollsToBreak=%d (start=%.0f->%.0f) | axe=%.1f knife=%.1f pistol=%.1f | 500-NPC update=%.3f ms/tick | idleSyncs=%d",
        rollsUntilWound,
        startStamina,
        isiah.stamina.current,
        axeDrain,
        knifeDrain,
        pistolDrain,
        scaleMsPerTick,
        idleForceSyncs
    ))
    check(idleForceSyncs == 0, "450 stationary full-stamina NPCs must emit 0 sync events")
    check(scaleMsPerTick < 1.0,
        string.format("500-NPC Stamina.Update %.3f ms/tick must stay < 1.0 ms/tick", scaleMsPerTick))

    -- 6F: Exhausted recovery-retreat regression guard (melee + ranged + recovery_walk + stall no-reapproach + nameplate)
    local retreatWalkRec = {
        id = "retreat_walk_1",
        skills = { Fitness = 3, Strength = 3 },
        stamina = { current = 12, max = 120, state = "exhausted", lastUpdatedAt = nowMs },
        runtime = {
            moveExhausted = true,
            staminaRecoveryMode = "retreat",
            pathing = {
                phase = "active",
                mode = "walk",
                profileKey = "recovery_walk",
                staminaMode = "combat_retreat",
                lastPhysicalMoveAt = nowMs,
            },
        },
    }
    local retreatWalkBody = makeBenchZombie({ x = 0, y = 0, onlineID = 9601 })
    PNC.Stamina.Update(retreatWalkRec, retreatWalkBody, nowMs + 1000)
    check(retreatWalkRec.stamina.current > 13.5,
        string.format("exhausted recovery_walk retreat must recover stamina instead of draining (cur=%.2f)", retreatWalkRec.stamina.current))

    local moveReqCount = 0
    local holdReqCount = 0
    local meleeApproachCalls = 0
    PNC.BehaviorMoveIntent = {
        RequestMove = function()
            moveReqCount = moveReqCount + 1
            return true
        end,
        Hold = function()
            holdReqCount = holdReqCount + 1
            return true
        end,
        ReleaseLock = function() end,
    }
    PNC.TraversalQuery = {
        CanStep = function(fx, fy, _, tx, ty)
            -- Block forward-away +X escape (simulating hedge/fence) so fallback angle/short step is exercised
            return (tx - fx) < 0.5
        end,
        CanOccupy = function() return true end,
    }
    PNC.CombatUnarmed = { IsGroundTarget = function() return false end }
    PNC.Perception.GetZombieCandidatesAt = function()
        return {
            makeBenchZombie({ x = 1.0, y = 0, z = 0, onlineID = 9611 }),
            makeBenchZombie({ x = 1.2, y = 0.4, z = 0, onlineID = 9612 }),
            makeBenchZombie({ x = 0.8, y = -0.5, z = 0, onlineID = 9613 }),
        }
    end
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Activities/PNC_ActivityStatus.lua")

    local trainedRec = {
        id = "trained_shield_thresh",
        x = 0, y = 0, z = 0,
        alive = true, presenceState = "live",
        skills = { Fitness = 5, Strength = 5 },
        stamina = { current = 33, max = 120, state = "winded" }, -- 27.5% <= 28% shield threshold
        runtime = {},
    }
    check(PNC.CombatTactics.NeedsRecoveryRetreat(trainedRec) == true,
        "trained NPC at 27.5% stamina (33/120) must trigger NeedsRecoveryRetreat before/at 30% shield break")
    check(PNC.CombatTactics.CanReengage(trainedRec) == false,
        "trained NPC at 27.5% stamina must NOT re-engage yet")
    trainedRec.stamina.current = 43 -- 35.8% >= 35%
    check(PNC.CombatTactics.CanReengage(trainedRec) == true,
        "trained NPC at 35.8% stamina (43/120) must be eligible to re-engage above 30% shield")

    -- Exhausted ranged shooter enters recovery retreat instead of staying in Engaging
    local rangedExhausted = {
        id = "ranged_exhausted_1",
        x = 0, y = 0, z = 0,
        alive = true, presenceState = "live",
        skills = { Fitness = 3, Strength = 3, Aiming = 4 },
        stamina = { current = 8, max = 120, state = "exhausted" },
        runtime = { target = { kind = "zombie", zombieId = "z_9611", x = 1, y = 0, z = 0, distSq = 1, visible = true } },
    }
    local rangedBody = makeBenchZombie({ x = 0, y = 0, onlineID = 9620 })
    local rMoved, rReason = PNC.CombatTactics.PreAttackDecision(
        rangedExhausted, rangedBody, rangedExhausted.runtime.target, "ranged", { hasWeapon = true }
    )
    check(rMoved == true and (rReason == "recovering_stamina" or rReason == "recovering_stamina_safe"),
        "exhausted ranged NPC must transition into recovery retreat/hold (got " .. tostring(rReason) .. ")")
    local rangedRecSnap = PNC.CombatTactics.BuildStaminaRecoverySnapshot(rangedExhausted)
    check(rangedRecSnap.active == true
        and type(rangedRecSnap.emoteKey) == "string"
        and string.find(rangedRecSnap.emoteKey, "UI_PNC_Recovery_", 1, true) == 1,
        "canonical staminaRecovery nameplate emote must activate during recovery retreat (got " .. tostring(rangedRecSnap.emoteKey) .. ")")
    local rangedAct = PNC.ActivityStatus.Build(rangedExhausted)
    check(rangedAct == nil or (rangedAct.fallback ~= "Retreating" and rangedAct.fallback ~= "Recovering"),
        "ActivityStatus must not duplicate staminaRecovery with a split Retreating/Recovering label (got " .. tostring(rangedAct and rangedAct.fallback) .. ")")

    -- Stalled/exhausted melee must NEVER march forward via moveToMelee
    PNC.Combat = {
        TryMelee = function() return false, "stamina_exhausted" end,
        FaceTarget = function() end,
    }
    PNC.BehaviorCommon = {
        SetCombatDebug = function() end,
        HaltMovement = function() holdReqCount = holdReqCount + 1 end,
        MoveRecord = function()
            meleeApproachCalls = meleeApproachCalls + 1
            return true
        end,
        ResolveCombatApproachMode = function(_, m) return m or "walk" end,
    }
    PNC.Equipment.Describe = function() return { combatModeResolved = "melee", weaponStatus = "ready" } end
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_Engagement.lua")
    local meleeExhausted = {
        id = "melee_exhausted_1",
        x = 0, y = 0, z = 0,
        alive = true, presenceState = "live",
        skills = { Fitness = 2, Strength = 2 },
        stamina = { current = 4, max = 100, state = "exhausted" },
        runtime = {
            combatRetreat = { retryAt = nowMs + 5000 }, -- simulate post-stall retry backoff
        },
    }
    local meleeFarTarget = { kind = "zombie", zombieId = "z_9611", x = 1.6, y = 0, z = 0, distSq = 2.56, visible = true }
    meleeApproachCalls = 0
    PNC.CombatEngagement.Internal.HandleMelee({
        record = meleeExhausted,
        zombie = makeBenchZombie({ x = 0, y = 0, onlineID = 9621 }),
        target = meleeFarTarget,
        distance = 1.6,
        mode = "melee",
        equipment = { combatModeResolved = "melee", weaponStatus = "ready" },
    }, "melee", true)
    check(meleeApproachCalls == 0,
        "exhausted melee NPC during retreat stall cooldown must NEVER call moveToMelee toward zombies (calls=" .. tostring(meleeApproachCalls) .. ")")
end

--------------------------------------------------------------------------------
-- SCENARIO 7: FPS Raycast Elimination, Frozen-Bite Watchdog & Hedge Retreat
--------------------------------------------------------------------------------
do
    print("\n[Scenario 7] 15x130 ImmediateThreat FPS Fix + Frozen-Bite Watchdog + Hedge Retreat Ownership")
    nowMs = 700000
    wallMs = 700000
    localClientFlag = true
    remoteClientsFlag = false

    for modName in pairs(package.loaded) do
        if string.sub(tostring(modName), 1, 4) == "PNC/" then
            package.loaded[modName] = nil
        end
    end

    -- 7A: ImmediateThreat.findThreatInFrame must run 0 LosUtil.lineClear raycasts
    -- when 130 zombies use PNC coordinate pursuit (target == nil) across 15 NPCs.
    local raycasts7A = 0
    LosUtil = {
        lineClear = function()
            raycasts7A = raycasts7A + 1
            return "Clear"
        end,
    }
    local bodies7A = {}
    local records7A = {}
    local zombies7A = {}
    for i = 1, 130 do
        local z = makeBenchZombie({
            x = 200 + (i % 8) * 0.5,
            y = 200 + math.floor(i / 8) * 0.4,
            z = 0,
            onlineID = 9700 + i,
        })
        z.modData.PNC_ZombieID = "s7_z_" .. tostring(i)
        zombies7A[i] = z
    end
    for i = 1, 15 do
        local id = "s7_npc_" .. tostring(i)
        local b = makeBenchZombie({ x = 200, y = 200, z = 0, onlineID = 9900 + i })
        b._isNPC = true
        bodies7A[id] = b
        records7A[i] = {
            id = id,
            x = 200, y = 200, z = 0,
            alive = true, presenceState = "live",
            runtime = {},
        }
    end
    getCell = function()
        return {
            getFakeZombieForHit = function() return nil end,
            getZombieList = function() return makeJavaList(zombies7A) end,
            getGridSquare = function(_, x, y, z)
                return {
                    getX = function() return x end,
                    getY = function() return y end,
                    getZ = function() return z end,
                    isSomethingTo = function() return false end,
                    isFree = function() return true end,
                    isSolid = function() return false end,
                    isSolidTrans = function() return false end,
                }
            end,
        }
    end
    PNC = {
        Const = {
            SPATIAL_CELL_SIZE = 12,
            SPATIAL_REBUILD_MS = 100,
            PRESENCE_LIVE = "live",
            TARGET_IMMEDIATE_THREAT_RADIUS = 6,
            ZOMBIE_TARGET_RADIUS = 12,
            ROAM_TARGET_RADIUS = 12,
            COMBAT_HORDE_RADIUS = 5.5,
            PERCEPTION_LOS_MAX_CANDIDATES = 6,
            PERCEPTION_LOS_TICK_BUDGET = 24,
            PERCEPTION_LOS_CACHE_MS = 250,
            PERCEPTION_FRAME_MS = 400,
            ZOMBIE_BITE_DISTANCE = 1.2,
            ZOMBIE_BITE_APPLY_DELAY_MS = 450,
            BITE_RELEASE_TIMEOUT_MS = 650,
            COMBAT_RETREAT_STALL_MS = 900,
            COMBAT_RETREAT_RETRY_MS = 800,
            COMBAT_RETREAT_PROGRESS_DISTANCE = 0.18,
            COMBAT_KITE_RETREAT_LOCK_MS = 1100,
        },
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsManagedNPCBody = function(b) return b and b._isNPC == true or false end,
            Distance = function(x1, y1, x2, y2)
                local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                return math.sqrt(dx * dx + dy * dy)
            end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                return dx * dx + dy * dy
            end,
            ForEachPlayer = function() end,
            LogWarn = function() end,
            LogRecordDebug = function() end,
        },
        Registry = {
            LiveByID = bodies7A,
            Get = function(id)
                for i = 1, #records7A do
                    if records7A[i].id == id then return records7A[i] end
                end
                return nil
            end,
            GetLiveZombie = function(id) return bodies7A[id] end,
            ForEach = function(fn)
                for i = 1, #records7A do fn(records7A[i]) end
            end,
        },
        Sandbox = {
            CanZombieTargetRecord = function() return true end,
        },
        PerformanceScalingDiagnostics = {
            Increment = function() end,
            SetGauge = function() end,
            BeginTiming = function() return nil, 0 end,
            EndTiming = function() end,
        },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Spatial/PNC_SpatialIndex.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception_Frame.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/Visibility.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ThreatHistory.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ZombieRanking.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ImmediateThreat.lua")
    PNC.SpatialIndex.Rebuild(nowMs, true)
    PNC.Perception.ResetSharedLOSCache()

    local t7a0 = os.clock()
    for i = 1, 15 do
        local threat = PNC.Perception.FindImmediateZombieThreat(records7A[i], 6)
        check(threat == nil, "coordinate-pursuit zombies with target==nil must not trigger false immediate threats")
    end
    local cold7AMs = msSince(t7a0)
    -- Warm-frame pass (steady state within 400ms frame TTL)
    local t7w0 = os.clock()
    for i = 1, 15 do
        local threat = PNC.Perception.FindImmediateZombieThreat(records7A[i], 6)
        check(threat == nil, "warm-frame coordinate-pursuit zombies with target==nil must stay nil")
    end
    local warm7AMs = msSince(t7w0)
    check(raycasts7A == 0,
        "15 NPCs x 130 zombies FindImmediateZombieThreat with target==nil must perform 0 LosUtil.lineClear raycasts (got " .. tostring(raycasts7A) .. ")")

    -- When 1 zombie actually sets native target = npcBody, it resolves cleanly in 1 raycast
    zombies7A[3]:setTarget(bodies7A["s7_npc_1"])
    local nativeThreat = PNC.Perception.FindImmediateZombieThreat(records7A[1], 6)
    check(nativeThreat ~= nil and nativeThreat.zombieId == zombies7A[3].modData.PNC_ZombieID and raycasts7A == 1,
        "FindImmediateZombieThreat must resolve real native-targeted zombie in 1 raycast (got raycasts=" .. tostring(raycasts7A) .. ")")
    zombies7A[3]:setTarget(nil)

    -- 7B: Frozen-zombie bite watchdog (PumpBiteRecovery pumps windup/impact + atomic defended handoff + close-lunge HitReaction clear)
    PNC.ZombieAggro = {
        State = { bites = {} },
        Internal = {
            ensureZombieID = function(z) return z and z.modData and z.modData.PNC_ZombieID or "z_missing" end,
        },
        BiteInternal = {},
        HasBiteLane = function() return true, "clear" end,
    }
    local defendedZ = makeBenchZombie({ x = 200, y = 200, z = 0, onlineID = 9803, actionState = "bumped", bumpType = "PNC_ZombieBiteStart" })
    defendedZ.modData.PNC_ZombieID = "defended_atomic_z"
    defendedZ:setVariable("PNCZombieBitingNPC", true)
    local closeNpcBody = makeBenchZombie({ x = 200.6, y = 200, z = 0, onlineID = 9804 })
    closeNpcBody._isNPC = true
    bodies7A["s7_npc_2"] = closeNpcBody

    PNC.CombatDefense = {
        ResolveZombieAttack = function()
            PNC.CombatZombieReaction.Start(closeNpcBody, defendedZ, { kind = "npc_zombie_parry", stagger = true, hitForce = 0.92 })
            defendedZ.actionState = "staggerback"
            return true, { outcome = "stamina_safe", pushed = true }
        end,
    }
    PNC.CombatZombieReaction = nil
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/PNC_Combat_ZombieReaction.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Lane.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Diagnostics.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Presentation.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Grapple.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Release.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Damage.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_Bite/PNC_ZombieAggro_Bite_Update.lua")

    -- Simulate a zombie stranded in windup (PNC_ZombieBiteStart, bumped) after NPC retreated out of range/ActiveSet
    local strandedZ = makeBenchZombie({ x = 200, y = 200, z = 0, onlineID = 9801, actionState = "bumped", bumpType = "PNC_ZombieBiteStart" })
    strandedZ.modData.PNC_ZombieID = "stranded_windup_z"
    strandedZ:setVariable("PNCZombieBitingNPC", true)
    local retreatedNpcBody = makeBenchZombie({ x = 206, y = 200, z = 0, onlineID = 9802 })
    retreatedNpcBody._isNPC = true
    bodies7A["s7_npc_1"] = retreatedNpcBody
    records7A[1].x = 206
    PNC.ZombieAggro.State.bites["stranded_windup_z"] = {
        zombieId = "stranded_windup_z",
        npcId = "s7_npc_1",
        zombie = strandedZ,
        npcBody = retreatedNpcBody,
        bumpType = "Bite",
        phase = "windup",
        startedAt = nowMs,
        applyAt = nowMs + 450,
        clearAt = nowMs + 1100,
        appliedDamage = false,
        broadcastClear = false,
    }
    -- PumpBiteRecovery alone (even without ActiveSet visiting the zombie) must advance release and unfreeze it!
    PNC.ZombieAggro.PumpBiteRecovery(nowMs + 50)
    PNC.ZombieAggro.PumpBiteRecovery(nowMs + 750)
    check(PNC.ZombieAggro.State.bites["stranded_windup_z"] == nil
        and strandedZ:getVariableBoolean("PNCZombieBitingNPC") == false
        and strandedZ.bumpType == ""
        and strandedZ.actionState == "idle",
        "PumpBiteRecovery must recover stranded windup bite zombies to idle even after NPC retreats out of ActiveSet")

    -- Defended bite handoff must finalize atomically without firing a conflicting trailing clear phase
    local clearDispatches = 0
    local origDispatch = PNC.ZombieAggro.BiteInternal.DispatchBitePhase
    PNC.ZombieAggro.BiteInternal.DispatchBitePhase = function(z, nb, rec, phase, ...)
        if phase == "clear" then clearDispatches = clearDispatches + 1 end
        return origDispatch(z, nb, rec, phase, ...)
    end
    local defEntry = {
        zombieId = "defended_atomic_z",
        npcId = "s7_npc_2",
        zombie = defendedZ,
        npcBody = closeNpcBody,
        bumpType = "Bite",
        phase = "windup",
        startedAt = nowMs,
        applyAt = nowMs,
        clearAt = nowMs + 650,
        appliedDamage = false,
        broadcastClear = false,
    }
    PNC.ZombieAggro.State.bites["defended_atomic_z"] = defEntry
    PNC.ZombieAggro.BiteInternal.ApplyBiteDamage(defEntry, records7A[2], defendedZ, closeNpcBody, nowMs + 100)
    check(PNC.ZombieAggro.State.bites["defended_atomic_z"] == nil
        and clearDispatches == 0
        and defendedZ.actionState == "staggerback"
        and defendedZ:getVariableBoolean("PNCZombieBitingNPC") == false,
        "defended bite handoff must finalize atomically without racing a trailing clear phase over staggerback")
    PNC.ZombieAggro.BiteInternal.DispatchBitePhase = origDispatch

    -- Close-lunge ApplyWeaponHit must strip HitReaction("") before forcing StaggerBackState
    local lungeZ = makeBenchZombie({ x = 200.6, y = 200, z = 0, onlineID = 9805, actionState = "lunge", health = 3.0 })
    lungeZ.Hit = function(self, _, wielder, dmg)
        self.health = self.health - dmg
        self.hitReaction = "HeadLeft"
        return dmg
    end
    local bat = { isRanged = function() return false end }
    PNC.CombatZombieReaction.ApplyWeaponHit(closeNpcBody, lungeZ, bat, 0.3, {
        hitReaction = "HeadLeft",
        hitForce = 0.9,
        stagger = true,
    })
    check(lungeZ.currentState == StaggerBackState.instance() and lungeZ.hitReaction == "",
        "close-lunge StaggerBack interrupt must clear HitReaction('') so StaggerBackState.exit leaves no stale hitreaction")

    -- 7C: Hedge-ray retreat check + single-owner FollowOwner/ThreatGuard deduplication
    local hedgeMoveCalls = 0
    local hedgeTickEngageCalls = 0
    PNC.BehaviorMoveIntent = {
        RequestMove = function()
            hedgeMoveCalls = hedgeMoveCalls + 1
            return true
        end,
        Hold = function() return true end,
        ReleaseLock = function() end,
    }
    PNC.TraversalQuery = {
        -- Hedge along x == 1.5 blocks stepping from x < 1.5 to x >= 1.5
        CanStep = function(fx, _, _, tx)
            if (fx < 1.5 and tx >= 1.5) or (fx >= 1.5 and tx < 1.5) then
                return false
            end
            return true
        end,
        CanOccupy = function() return true end,
    }
    PNC.Stamina = { GetRatio = function() return 0.15 end }
    T.load("ProjectHoomans", "shared", "PNC/Core/Combat/CombatTactics/PNC_Combat_Tactics.lua")
    local vanceRec = {
        id = "vance_hedge_1",
        x = 0.5, y = 0, z = 0,
        alive = true, presenceState = "live",
        stamina = { current = 10, max = 100, state = "exhausted" },
        runtime = {},
    }
    -- Zombie at x=-0.5 pushes Vance toward +X (directly into the hedge at x=1.5)
    local retreatPt = PNC.CombatTactics.Internal.BuildRetreatFromSource(
        vanceRec, { x = -0.5, y = 0, z = 0 }, 3.0, -0.5, 0, 0, {}
    )
    check(retreatPt ~= nil and retreatPt.x < 1.5,
        "BuildRetreatFromSource must step tile-by-tile and never pick a retreat goal across a hedge (got x=" .. tostring(retreatPt and retreatPt.x) .. ")")

    -- Same-tick FollowOwnerCombatRetreat must deduplicate without double-writing MoveIntent
    PNC.BehaviorCompanion = {
        Internal = {
            FollowOwnerCombatRetreat = {
                Const = PNC.Const,
                CombatTactics = PNC.CombatTactics,
                BehaviorCombat = {
                    TickEngage = function()
                        hedgeTickEngageCalls = hedgeTickEngageCalls + 1
                        return true
                    end,
                },
                SetFollowMode = function() end,
            },
        },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/BehaviorCompanion/PNC_BehaviorCompanion_FollowOwner_CombatRetreat.lua")
    local vanceBody = makeBenchZombie({ x = 0.5, y = 0, z = 0, onlineID = 9806 })
    local zTarget = { kind = "zombie", zombieId = "s7_z_1", x = -0.5, y = 0, z = 0, distSq = 1 }
    local rState = PNC.CombatTactics.Internal.EnsureRetreatState(vanceRec)
    rState.phase = "retreat"
    rState.reason = "recovering_stamina"
    rState.goalX = -1.5
    rState.goalY = 2.0
    rState.goalZ = 0
    rState.refreshAt = 0
    rState.lastProgressAt = nowMs
    rState.lastX = 0.5
    rState.lastY = 0
    hedgeMoveCalls = 0
    PNC.CombatTactics.Internal.ContinueLockedRetreat(vanceRec, vanceBody, zTarget, rState, nowMs + 500)
    local foHandled = PNC.BehaviorCompanion.Internal.FollowOwnerCombatRetreat.TryHandle(vanceRec, vanceBody, nowMs + 500)
    check(foHandled == true and hedgeMoveCalls == 1,
        "same-tick ThreatGuard + FollowOwner retreat pump must issue only 1 RequestMove (got " .. tostring(hedgeMoveCalls) .. ")")

    -- FollowOwnerCombatRetreat must also hold lowStaminaPhase == "recover" without calling TickEngage
    rState.phase = nil
    rState.lowStaminaPhase = "recover"
    vanceRec.runtime.target = zTarget
    local recoverHandled = PNC.BehaviorCompanion.Internal.FollowOwnerCombatRetreat.TryHandle(vanceRec, vanceBody, nowMs + 750)
    check(recoverHandled == true and hedgeTickEngageCalls == 0,
        "FollowOwnerCombatRetreat must honor lowStaminaPhase='recover' without calling TickEngage")

    print(string.format(
        "  15x130 ImmediateThreat cold=%.3f ms warm=%.3f ms (raycasts=%d) | strandedBiteRecovered=true | atomicDefended=true | hedgeRetreatX=%.2f | dupMoves=%d",
        cold7AMs,
        warm7AMs,
        0,
        retreatPt and retreatPt.x or -999,
        hedgeMoveCalls - 1
    ))
    check(cold7AMs < 12.0,
        string.format("15x130 ImmediateThreat cold frame build %.3f ms must stay < 12.0 ms", cold7AMs))
    check(warm7AMs < 2.0,
        string.format("15x130 ImmediateThreat warm scan %.3f ms must stay < 2.0 ms", warm7AMs))
end

--------------------------------------------------------------------------------
-- SCENARIO 8: Friendly-NPC Raycast Elimination, Roam Dedup & Background Budgets
--------------------------------------------------------------------------------
do
    print("\n[Scenario 8] Friendly-NPC Zero-Raycast + Roam Dedup + Combat Deferral + Wall-Clock Caps")
    nowMs = 800000
    wallMs = 800000
    localClientFlag = true
    remoteClientsFlag = false

    for modName in pairs(package.loaded) do
        if string.sub(tostring(modName), 1, 4) == "PNC/" then
            package.loaded[modName] = nil
        end
    end

    -- 8A: ActorSearch must perform 0 LOS raycasts on friendly NPCs & non-hostile players
    local actorSearchLOSCalls = 0
    LosUtil = {
        lineClear = function()
            actorSearchLOSCalls = actorSearchLOSCalls + 1
            return "Clear"
        end,
    }
    local friendlyBodies = {}
    local friendlyRecords = {}
    for i = 1, 12 do
        local id = "s8_ally_" .. tostring(i)
        local b = makeBenchZombie({ x = 300 + (i % 4), y = 300 + math.floor(i / 4), z = 0, onlineID = 8800 + i })
        b._isNPC = true
        friendlyBodies[id] = b
        friendlyRecords[i] = {
            id = id,
            x = 300 + (i % 4),
            y = 300 + math.floor(i / 4),
            z = 0,
            alive = true,
            presenceState = "live",
            runtime = {},
        }
    end
    local friendlyPlayer = {
        isAlive = function() return true end,
        getX = function() return 301 end,
        getY = function() return 301 end,
        getZ = function() return 0 end,
        getOnlineID = function() return 1 end,
        getUsername = function() return "owner" end,
    }
    PNC = {
        Const = {
            ZOMBIE_TARGET_RADIUS = 12,
            ROAM_TARGET_RADIUS = 12,
            TARGET_IMMEDIATE_THREAT_RADIUS = 6,
            RANGED_RANGE = 8,
            ZOMBIE_AGGRO_PATH_REQUESTS_PER_TICK = 4,
            ZOMBIE_AGGRO_MAX_TICK_MS = 8,
            ZOMBIE_AGGRO_ASTAR_INFLIGHT_MAX = 4,
            ZOMBIE_AGGRO_ASTAR_PER_SEC = 16,
            ZOMBIE_AGGRO_ASTAR_BURST = 8,
            ZOMBIE_AGGRO_ASTAR_EXPIRE_MS = 8000,
            PERCEPTION_LOS_CACHE_MS = 250,
            PERCEPTION_LOS_TICK_BUDGET = 24,
        },
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            IsManagedNPCBody = function(b) return b and b._isNPC == true or false end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                return dx * dx + dy * dy
            end,
        },
        Registry = {
            LiveByID = friendlyBodies,
            Get = function(id)
                for i = 1, #friendlyRecords do
                    if friendlyRecords[i].id == id then return friendlyRecords[i] end
                end
                return nil
            end,
            GetLiveZombie = function(id) return friendlyBodies[id] end,
        },
        SpatialIndex = {
            QueryNPCs = function() return friendlyRecords end,
            QueryPlayers = function() return { friendlyPlayer } end,
        },
        Relationships = {
            AreNPCsEnemies = function() return false end,
        },
        Factions = {
            CanNPCTargetPlayer = function() return false end,
        },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/Visibility.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Perception/PNC_Perception/ActorSearch.lua")
    PNC.Perception.ResetSharedLOSCache()
    for i = 1, #friendlyRecords do
        check(PNC.Perception.FindImmediateNPCThreat(friendlyRecords[i], 8) == nil,
            "friendly squadmates must not be reported as immediate NPC threats")
        check(PNC.Perception.FindNearestEnemyNPC(friendlyRecords[i], 12) == nil,
            "friendly squadmates must not be reported as enemy NPCs")
        check(PNC.Perception.FindNearestEnemyPlayer(friendlyRecords[i], 12) == nil,
            "non-hostile player must not be reported as enemy player")
    end
    check(actorSearchLOSCalls == 0,
        "ActorSearch on 12 friendly NPCs + 1 non-hostile player must run 0 LOS raycasts (got " .. tostring(actorSearchLOSCalls) .. ")")

    -- 8B: Roaming Context deduplicates threat scan when ThreatGuard just scanned empty
    local roamTargetCalls = 0
    PNC.BehaviorRoaming = {
        Internal = {
            Context = {
                Core = PNC.Core,
                Const = PNC.Const,
                Targeting = {
                    ResolveRoamingEngageTarget = function()
                        roamTargetCalls = roamTargetCalls + 1
                        return nil
                    end,
                },
                Common = { ClearCombatTarget = function() end, HaltMovement = function() end },
            },
        },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/PNC_Behavior_Roaming_Context.lua")
    local roamRec = friendlyRecords[1]
    roamRec.runtime.threatGuardLastEmptyScanAt = nowMs
    roamRec.runtime.threatGuardLastEmptyScanRadius = 12
    roamRec.runtime.threatGuardNextScanAt = nowMs + 500
    local roamState = {}
    PNC.BehaviorRoaming.Internal.Context.ResolveRoamingThreat(roamRec, roamState, 12, nowMs)
    check(roamTargetCalls == 0,
        "Roam:shelter must skip duplicate ResolveRoamingEngageTarget when ThreatGuard just scanned empty at same tick (got " .. tostring(roamTargetCalls) .. ")")

    -- 8C: ZombieAggro PathPolicy enforces maxInflight even on closeSameFloor + ConsumePathRequestBudget honors wall clock
    PNC.ZombieAggro = { Internal = {} }
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_PathPolicy.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Zombies/PNC_ZombieAggro_ActiveSet.lua")
    PNC.ZombieAggro.PathPolicy.Reset()
    for i = 1, 4 do
        PNC.ZombieAggro.PathPolicy.NotePathIssued(makeBenchZombie({ x = i, y = 0, onlineID = 8700 + i }), nowMs, true)
    end
    local admitClose, admitReason = PNC.ZombieAggro.PathPolicy.CanAdmitAStar(
        makeBenchZombie({ x = 9, y = 0, onlineID = 8799 }), nowMs, true, true
    )
    check(admitClose == false and admitReason == "inflight_capped",
        "PathPolicy.CanAdmitAStar must enforce maxInflight even for closeSameFloor (got " .. tostring(admitReason) .. ")")

    PNC.ZombieAggro.ActiveSet.pathRequestsThisPump = 0
    PNC.ZombieAggro.ActiveSet.pumpStartedWallMs = wallMs
    check(PNC.ZombieAggro.ConsumePathRequestBudget() == true, "first path request within wall budget allowed")
    wallMs = wallMs + 6 -- > 0.5 * 8ms
    check(PNC.ZombieAggro.ConsumePathRequestBudget() == false,
        "second path request must defer once ZombieAggro wall budget crosses 50%")

    -- 8D: SocialEncounterTracker.Pump defers pending pair drains while Registry.LiveByID has an NPC in combat
    local drainedInCombat = 0
    PsychopatzCore = {
        RuntimeRole = {
            AllowsServerCode = function() return true end,
        },
    }
    friendlyRecords[1].runtime.target = { kind = "zombie", zombieId = "z_1" }
    PNC.EntityRef = { IsNPC = function() return true end }
    PNC.SocialEncounterTracker = {
        END_GRACE_HOURS = 0.5,
        PUMP_INTERVAL_HOURS = 0.1,
        ABANDON_DISTANCE = 18,
        Encounters = {},
        PendingPairHead = 1,
        PendingPairTail = 5,
        DrainPendingPairs = function()
            drainedInCombat = drainedInCombat + 1
            return 1
        end,
        Internal = {
            finite = function(v) return tonumber(v) end,
            npcRecordForKey = function() return nil end,
            participantCapable = function() return true end,
            targetInSeriousDanger = function() return false end,
            emit = function() end,
        },
    }
    T.load("ProjectHoomans", "server", "PNC/Social/SocialEncounterTracker/PNC_SocialEncounterTracker_Pump.lua")
    PNC.SocialEncounterTracker.Pump(10.0)
    check(drainedInCombat == 0,
        "SocialEncounterTracker.Pump must defer pending drains via Registry.LiveByID while an NPC is in combat")

    -- 8E: Diagnostics TickSpike records every NPC during sampled Server.Update ticks
    PNC.PerformanceScalingDiagnostics = nil
    T.load("ProjectHoomans", "shared", "PNC/Core/Diagnostics/PNC_PerformanceScalingDiagnostics.lua")
    local D = PNC.PerformanceScalingDiagnostics
    D.RuntimeLogEnabled = false
    D.TimingLastSampleAt = {}
    local tok, tStart = D.BeginTiming("Server.Update", nowMs)
    check(tok == "Server.Update" and D.TickSpike.samplingActive == true,
        "BeginTiming('Server.Update') must activate TickSpike sampling")
    D.RecordProcessRecordSample("npc_a", 12)
    D.RecordProcessRecordSample("npc_b", 64)
    check(D.TickSpike.recordCount == 2 and D.TickSpike.recordTotalMs == 76 and D.TickSpike.slowestNpcId == "npc_b",
        "RecordProcessRecordSample must accumulate all NPCs in sampled tick so stutter_spike has no hidden gaps")
    D.EndTiming(tok, tStart)
    check(D.TickSpike.samplingActive == false, "EndTiming('Server.Update') must clear TickSpike.samplingActive")

    -- 8F: Stale runtime.zombieAttacker (>1500ms) must expire cleanly and NOT force urgent ThreatGuard scans
    local staleTgRefreshes = 0
    PNC.Const.ZOMBIE_ATTACKER_OBSERVATION_MS = 1500
    PNC.BehaviorThreatGuard = {
        Internal = {
            Lifecycle = {
                SCAN_MS = 350,
                nowValue = function(v) return tonumber(v) or nowMs end,
            },
            ActiveTick = { Run = function() return false end },
            ResolveContext = function() return { radius = 6, source = "follow", ownerKind = "follow", token = "t" } end,
            RefreshTarget = function()
                staleTgRefreshes = staleTgRefreshes + 1
                return nil
            end,
            Engage = function() return false end,
        },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Behaviors/ThreatGuard/PNC_BehaviorThreatGuard_Tick.lua")
    local staleRec = {
        id = "s8_stale_attacker",
        x = 0, y = 0, z = 0,
        alive = true, presenceState = "live",
        runtime = {
            threatGuardNextScanAt = nowMs + 400,
            zombieAttacker = { zombieId = "old_z", observedAt = nowMs - 5000 },
        },
    }
    PNC.BehaviorThreatGuard.Tick(staleRec, makeBenchZombie({ x = 0, y = 0, onlineID = 8899 }), nowMs)
    check(staleTgRefreshes == 0 and staleRec.runtime.zombieAttacker == nil,
        "stale runtime.zombieAttacker (>1500ms) must expire and NOT bypass threatGuardNextScanAt (refreshes=" .. tostring(staleTgRefreshes) .. ")")

    print(string.format(
        "  FriendlyActorLOS=%d | RoamDupScans=%d | AStarInflightCapped=%s | SocialCombatDeferred=%s | MultiNpcSpikeCount=%d | StaleAttackerBypass=%d",
        actorSearchLOSCalls,
        roamTargetCalls,
        tostring(admitClose == false),
        tostring(drainedInCombat == 0),
        D.TickSpike.recordCount,
        staleTgRefreshes
    ))
end

--------------------------------------------------------------------------------
-- SCENARIO 9: Door-First Entry Staging, Broken-Window Shortcut & Perimeter Detour
--------------------------------------------------------------------------------
do
    print("\n[Scenario 9] Door-First Threshold Staging + Broken Window + O(1) Window-Block Detour")
    nowMs = 900000
    wallMs = 900000
    localClientFlag = true
    remoteClientsFlag = false

    for modName in pairs(package.loaded) do
        if string.sub(tostring(modName), 1, 4) == "PNC/" then
            package.loaded[modName] = nil
        end
    end

    -- Build a 30x30 grid with a house at (10..17, 10..17):
    --   Front door (South wall): in=(15,17) -> out=(15,18)
    --   Intact front window (South wall): in=(12,17) -> out=(12,18)
    --   Intact west window (West wall): in=(10,13) -> out=(9,13)
    --   Broken/smashed west window (West wall): in=(10,11) -> out=(9,11)
    local s9Squares = {}
    local function s9Key(x, y, z)
        return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))
    end
    local houseDef = {
        getID = function() return 901 end,
        getX = function() return 10 end, getX2 = function() return 17 end,
        getY = function() return 10 end, getY2 = function() return 17 end,
    }
    local houseBld = { getDef = function() return houseDef end }
    local livingRoom = { getID = function() return "living_901" end }
    for x = 0, 29 do
        for y = 0, 29 do
            local indoor = (x >= 10 and x <= 17 and y >= 10 and y <= 17)
            local sq = {
                _x = x, _y = y, _z = 0,
                _indoor = indoor,
                _bld = indoor and houseBld or nil,
                _room = indoor and livingRoom or nil,
                doors = {},
                windows = {},
                getX = function(self) return self._x end,
                getY = function(self) return self._y end,
                getZ = function(self) return self._z end,
                isInARoom = function(self) return self._indoor end,
                getRoom = function(self) return self._room end,
                getBuilding = function(self) return self._bld end,
                isSolid = function() return false end,
                isSolidTrans = function() return false end,
                isFree = function() return true end,
                hasFloor = function() return true end,
                TreatAsSolidFloor = function() return true end,
                getDoorTo = function(self, o) return self.doors[o] end,
                getWindowTo = function(self, o) return self.windows[o] end,
                getWindowThumpableTo = function() return nil end,
            }
            s9Squares[s9Key(x, y, 0)] = sq
        end
    end

    local function makeS9Window(opts)
        opts = opts or {}
        return {
            _class = "IsoWindow",
            _sq = opts.sq,
            _oppSq = opts.oppSq,
            _open = opts.open == true,
            _smashed = opts.smashed == true,
            _glassRemoved = opts.glassRemoved == true,
            IsOpen = function(self) return self._open end,
            isOpen = function(self) return self._open end,
            isSmashed = function(self) return self._smashed end,
            isDestroyed = function(self) return self._smashed end,
            isGlassRemoved = function(self) return self._glassRemoved end,
            setGlassRemoved = function(self, v) self._glassRemoved = v == true end,
            isBarricaded = function() return false end,
            isPermaLocked = function() return false end,
            isInvincible = function() return false end,
            getSquare = function(self) return self._sq end,
            getOppositeSquare = function(self) return self._oppSq end,
        }
    end

    local frontDoor = {
        _class = "IsoDoor",
        isBarricaded = function() return false end,
        isLocked = function() return false end,
        isLockedByKey = function() return false end,
        couldBeOpen = function() return true end,
        IsOpen = function() return false end,
    }
    local intactFrontWin = makeS9Window({
        sq = s9Squares[s9Key(12, 17, 0)],
        oppSq = s9Squares[s9Key(12, 18, 0)],
    })
    local intactWestWin = makeS9Window({
        sq = s9Squares[s9Key(10, 13, 0)],
        oppSq = s9Squares[s9Key(9, 13, 0)],
    })
    local brokenWestWin = makeS9Window({
        sq = s9Squares[s9Key(10, 11, 0)],
        oppSq = s9Squares[s9Key(9, 11, 0)],
        smashed = true,
    })

    -- Simulate porch railing/column solidtrans on exterior front door tile (15,18)
    -- where IsoGridSquare.isFree(false) returns false in Build 42.
    s9Squares[s9Key(15, 18, 0)].isSolidTrans = function() return true end
    s9Squares[s9Key(15, 18, 0)].isFree = function() return false end

    s9Squares[s9Key(15, 17, 0)].doors[s9Squares[s9Key(15, 18, 0)]] = frontDoor
    s9Squares[s9Key(12, 17, 0)].windows[s9Squares[s9Key(12, 18, 0)]] = intactFrontWin
    s9Squares[s9Key(10, 13, 0)].windows[s9Squares[s9Key(9, 13, 0)]] = intactWestWin
    s9Squares[s9Key(10, 11, 0)].windows[s9Squares[s9Key(9, 11, 0)]] = brokenWestWin

    getCell = function()
        return {
            getGridSquare = function(_, x, y, z)
                return s9Squares[s9Key(x, y, z)]
            end,
        }
    end
    local pathReqs9 = {}
    local mockBeh9 = {
        pathToLocationF = function(_, px, py, pz)
            pathReqs9[#pathReqs9 + 1] = { x = px, y = py, z = pz }
        end,
        pathToLocation = function(_, px, py, pz)
            pathReqs9[#pathReqs9 + 1] = { x = px, y = py, z = pz }
        end,
        update = function() return "Working" end,
        cancel = function() end,
        reset = function() end,
        isGoalNone = function() return true end,
    }
    PNC = {
        Const = {
            PRESENCE_LIVE = "live",
            ENGINE_PATH_REPLAN_MS = 250,
            ENGINE_PATH_REQUEST_BUDGET_WINDOW_MS = 100,
            ENGINE_PATH_REQUEST_BUDGET_PER_WINDOW = 8,
            ENGINE_PATH_PASSAGE_HANDOFF_DISTANCE = 1.35,
        },
        Core = {
            Now = function() return nowMs end,
            IsAuthority = function() return true end,
            DistanceSq = function(x1, y1, x2, y2)
                local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
                return dx * dx + dy * dy
            end,
            LogWarn = function() end,
        },
        LiveBodyControl = {
            IsMultiplayer = function() return false end,
            Internal = {
                VANILLA_PASSAGE_GUARD_LOGGED = {},
                passageMovementState = function() return true end,
                isClosedPassageDoor = function() return false end,
                openPassageDoorAhead = function() return false end,
                isClientState = function() return false end,
                clearVanillaIntent = function() end,
            },
            GetActionStateName = function() return "walktoward" end,
            GetActionContextStateName = function() return "walktoward" end,
            IsNativeMoving = function() return true end,
            IsHoppableLowDoor = function() return false end,
            GetVanillaPassageAhead = function() return intactWestWin, "window" end,
            ResetNativeMovementState = function() end,
            SuppressZombieState = function() return true end,
        },
        PerformanceScalingDiagnostics = { Increment = function() end },
    }
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_TraversalQuery.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_IndoorEgressResolver.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner_Context.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_EnginePathPlanner.lua")
    T.load("ProjectHoomans", "shared", "PNC/Core/Pathing/PNC_LiveBodyControl/PNC_LiveBodyControl_State_Passage_Guard.lua")

    local Egress9 = PNC.IndoorEgressResolver
    local Planner9 = PNC.EnginePathPlanner
    Egress9.ResetCache()

    local function makeBody9(x, y)
        return {
            x = x, y = y, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
            getSquare = function(self) return s9Squares[s9Key(self.x, self.y, 0)] end,
            getCurrentSquare = function(self) return s9Squares[s9Key(self.x, self.y, 0)] end,
            getPathFindBehavior2 = function() return mockBeh9 end,
            getPath2 = function() return nil end,
            setPath2 = function() end,
            getActionStateName = function() return "idle" end,
            getModData = function() return {} end,
            changeState = function() end,
            setRunning = function() end,
            setSprinting = function() end,
            getForwardDirection = function() return { getX = function() return 0 end, getY = function() return -1 end } end,
            pathToLocationF = function(_, px, py, pz)
                pathReqs9[#pathReqs9 + 1] = { x = px, y = py, z = pz }
            end,
        }
    end

    -- 9A: Angled outdoor entry near front window (2.0 tiles laterally offset from front door)
    -- MUST stay in exterior approach stage (15.5, 18.5) instead of switching prematurely to indoor (15.5, 17.5).
    local recFront = { id = "s9_front_entry", presenceState = "live", runtime = { pathing = { phase = "active" } } }
    local bodyFront = makeBody9(13.5, 18.8) -- right near intact front window (12,18), 2.0t left of door (15,18)
    local stFront1 = Planner9.GetSteeringTarget(recFront, bodyFront, { x = 13.5, y = 14.5, z = 0, mode = "walk" })
    check(stFront1.steeringKind == "indoor_entry_door"
        and stFront1.egressStage == "approach"
        and math.abs(stFront1.x - 15.5) < 0.01
        and math.abs(stFront1.y - 18.5) < 0.01,
        "angled outdoor entry near front window must stage on exterior doorstep (15.5,18.5) instead of cutting into window")

    -- Once aligned at doorstep (15.3, 18.6), advances cleanly to cross (15.5, 17.5)
    bodyFront.x, bodyFront.y = 15.3, 18.6
    Planner9.Invalidate(recFront, "at_doorstep", bodyFront)
    local stFront2 = Planner9.GetSteeringTarget(recFront, bodyFront, { x = 13.5, y = 14.5, z = 0, mode = "walk" })
    check(stFront2.steeringKind == "indoor_entry_door"
        and stFront2.egressStage == "cross"
        and math.abs(stFront2.x - 15.5) < 0.01
        and math.abs(stFront2.y - 17.5) < 0.01,
        "aligned outdoor NPC at doorstep must switch cleanly to indoor cross stage (15.5,17.5)")

    -- 9B: Strict door priority over broken windows when door is reasonably close,
    -- and broken-window fallback when door is locked or >18 tiles farther.
    check(Egress9.IsWindowPassableBrokenOrOpen(brokenWestWin) == true
        and Egress9.IsWindowPassableBrokenOrOpen(intactWestWin) == false,
        "IsWindowPassableBrokenOrOpen must distinguish smashed windows from intact closed windows")
    local recDoorOverWin = { id = "s9_door_over_win", presenceState = "live", runtime = { pathing = { phase = "active" } } }
    local bodyInDoor = makeBody9(11.5, 12.5) -- indoor near broken West window (9,11), heading West (5,11); porch door at (15,18) is ~7t away
    local stDoorOverWin = Planner9.GetSteeringTarget(recDoorOverWin, bodyInDoor, { x = 5.5, y = 11.5, z = 0, mode = "walk" })
    check(stDoorOverWin.steeringKind == "indoor_egress_door"
        and math.abs(stDoorOverWin.egressOutX - 15) < 0.01
        and math.abs(stDoorOverWin.egressOutY - 18) < 0.01,
        "indoor NPC must prefer porch door (even with solidtrans porch tile) over nearby broken window")

    -- When the porch door is locked, NPC right outside broken West window uses the broken window cleanly
    frontDoor.isLocked = function() return true end
    frontDoor.couldBeOpen = function() return false end
    local recBroken = { id = "s9_broken_entry", presenceState = "live", runtime = { pathing = { phase = "active" } } }
    local bodyBroken = makeBody9(8.5, 11.5)
    local stBroken = Planner9.GetSteeringTarget(recBroken, bodyBroken, { x = 11.5, y = 11.5, z = 0, mode = "walk" })
    check(stBroken.steeringKind == "indoor_entry_window"
        and math.abs(stBroken.egressOutX - 9) < 0.01
        and math.abs(stBroken.egressOutY - 11) < 0.01,
        "NPC outside a broken window with a locked door must choose the broken window")
    frontDoor.isLocked = function() return false end
    frontDoor.couldBeOpen = function() return true end

    -- 9C: Outdoor -> Outdoor hitting intact side window triggers BlockVanillaPassage -> O(1) perimeter corner detour
    local recDetour = { id = "s9_perim_detour", presenceState = "live", runtime = { pathing = { phase = "active" } } }
    local bodyDetour = makeBody9(9.5, 13.5) -- outside intact West window, goal on North lawn (13.5, 7.5)
    local blockedWin, blockedKind = PNC.LiveBodyControl.BlockVanillaPassage(bodyDetour, recDetour.runtime.pathing, nowMs)
    check(blockedWin == true and blockedKind == "window"
        and recDetour.runtime.pathing.windowBlockedDetour ~= nil
        and recDetour.runtime.pathing.windowBlockedDetour.needsReplan == true,
        "BlockVanillaPassage on window must arm lane.windowBlockedDetour for immediate detour replan")
    local stDetour = Planner9.GetSteeringTarget(recDetour, bodyDetour, { x = 13.5, y = 7.5, z = 0, mode = "walk" })
    check(stDetour.steeringKind == "building_perimeter_detour"
        and math.abs(stDetour.x - 9.5) < 0.01
        and math.abs(stDetour.y - 9.5) < 0.01,
        "Outdoor->Outdoor window block must steer to O(1) exterior building corner (9.5,9.5) instead of re-grinding window")

    -- 9D: Indoor -> Indoor same building hitting exterior window steers inward (interior_window_detour)
    local recInDetour = { id = "s9_in_detour", presenceState = "live", runtime = { pathing = { phase = "active" } } }
    local bodyInDetour = makeBody9(10.5, 13.5)
    recInDetour.runtime.pathing.windowBlockedDetour = {
        x = 10, y = 13, z = 0, at = nowMs, expiresAt = nowMs + 4000, count = 1, needsReplan = true,
    }
    local stInDetour = Planner9.GetSteeringTarget(recInDetour, bodyInDetour, { x = 15.5, y = 15.5, z = 0, mode = "walk" })
    check(stInDetour.steeringKind == "interior_window_detour" and stInDetour.x >= 11.5,
        "Indoor->Indoor window block must route inward via interior_window_detour")

    -- 9E: 15-NPC O(1) steering + detour cost check
    local t90 = os.clock()
    for i = 1, 15 do
        local r = {
            id = "s9_bench_" .. i,
            presenceState = "live",
            runtime = {
                pathing = {
                    phase = "active",
                    windowBlockedDetour = (i % 2 == 0) and {
                        x = 10, y = 13, z = 0, at = nowMs, expiresAt = nowMs + 4000, count = 1,
                    } or nil,
                },
            },
        }
        local b = makeBody9(9.5, 13.5)
        Egress9.ResolveWindowDetour(r, b, { x = 13.5, y = 7.5, z = 0, mode = "walk" }, r.runtime.pathing.windowBlockedDetour, nowMs)
    end
    local s9Ms = msSince(t90)
    print(string.format(
        "  FrontEntryStage=%s | BrokenWinChosen=%s | PerimCorner=(%.1f,%.1f) | InDetour=%s | 15xDetour=%.3f ms",
        tostring(stFront1.egressStage),
        tostring(stBroken.steeringKind == "indoor_entry_window"),
        stDetour.x or -1, stDetour.y or -1,
        tostring(stInDetour.steeringKind),
        s9Ms
    ))
    check(s9Ms < 2.0, string.format("15-NPC O(1) window detour must stay < 2.0 ms (got %.3f ms)", s9Ms))
end

if #failures > 0 then
    print(string.format("\nSUMMARY: %d failures (BASELINE_MODE=%s)", #failures, tostring(BASELINE_MODE)))
    if not BASELINE_MODE then os.exit(1) end
else
    print("\nSUMMARY: ALL INDOOR COMBAT, BITE PARITY & ZOMBIE REACTION BENCHMARK CHECKS PASSED")
end
