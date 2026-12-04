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

if #failures > 0 then
    print(string.format("\nSUMMARY: %d failures (BASELINE_MODE=%s)", #failures, tostring(BASELINE_MODE)))
    if not BASELINE_MODE then os.exit(1) end
else
    print("\nSUMMARY: ALL INDOOR COMBAT, BITE PARITY & ZOMBIE REACTION BENCHMARK CHECKS PASSED")
end
