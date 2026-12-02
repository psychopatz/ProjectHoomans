local T = require "tests/support/test"

T.addPackagePaths()

local clock = 1000
local worldHours = 10.0
local serial = 0
local loadSquareFn = nil
local squares = {}
local removedTrees = {}

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

local function sqKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
end

PsychopatzCore = {
    RuntimeRole = { AllowsServerCode = function() return true end },
    Events = { emit = function() end },
    Util = require "PsychopatzCore/Collections/PC_Util",
}

Events = {
    LoadGridsquare = { Add = function(fn) loadSquareFn = fn end },
    OnTick = { Add = function() end },
    OnInitGlobalModData = { Add = function() end },
}

_G.getGameTime = function()
    return {
        getWorldAgeHours = function() return worldHours end,
        getTimeOfDay = function() return worldHours % 24 end,
    }
end

_G.getCell = function()
    return {
        getGridSquare = function(_, x, y, z)
            return squares[sqKey(x, y, z)]
        end,
    }
end

PNC = {
    Core = {
        Now = function() return clock end,
        DeepCopy = copy,
        GenerateID = function(prefix)
            serial = serial + 1
            return tostring(prefix or "id") .. ":" .. tostring(serial)
        end,
        Log = function() end,
        LogInfo = function() end,
        LogWarn = function() end,
    },
    EventTypes = {},
    Registry = {
        Get = function(id)
            return {
                id = id,
                alive = true,
                name = "Worker",
                affiliation = { factionID = "f1", communityID = "c1" },
                runtime = {},
            }
        end,
    },
}

package.preload["PNC/Core/Persistence/PNC_ModDataStore"] = function()
    return {
        Read = function() return nil end,
        Check = function() return "empty_state" end,
        Mark = function() end,
        Write = function() return true end,
    }
end

local WorldClock = T.load("ProjectHoomans", "shared",
    "PNC/Core/Base/PNC_WorldClock.lua")
T.load("ProjectHoomans", "shared",
    "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
local WorkRepository = T.load("ProjectHoomans", "server",
    "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)

local Effects = T.load("ProjectHoomans", "server",
    "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")

-- ---------------------------------------------------------------------------
-- 1. 8x8 Chunk Indexing + Coalesced LoadGridsquare + 4/tick Drain Budget
-- ---------------------------------------------------------------------------
T.equal(Effects.CHUNK_SIZE, 8, "chunk index uses 8x8 chunks")
T.equal(Effects.MAX_EFFECTS_PER_TICK, 4, "chunk drain budget is 4 effects/tick")
T.equal(Effects.ChunkKey(16, 24), "2:3", "ChunkKey maps (16,24) -> 2:3")
T.equal(Effects.ChunkKey(23, 31), "2:3", "ChunkKey maps (23,31) -> 2:3")
T.equal(Effects.ChunkKey(24, 32), "3:4", "ChunkKey maps (24,32) -> 3:4")

local appliedOrderIds = {}
Effects.Register("BATCH_TEST", {
    Apply = function(order, effect)
        appliedOrderIds[#appliedOrderIds + 1] = order.id
        order.status = "COMPLETED"
        return { status = "APPLIED", reason = "BATCH_APPLIED" }
    end,
})

-- Create 10 pending effects all inside chunk 2:3 (x=16..23, y=24..31)
local orders = {}
for i = 1, 10 do
    local id = string.format("work:batch-%02d", i)
    local ord = {
        id = id,
        operation = "CORPSE_HAUL",
        status = "WORLD_EFFECT_PENDING",
        priority = 40,
        requiredWork = 100,
        progress = 100,
        worldEffect = {
            id = "eff:" .. id,
            kind = "BATCH_TEST",
            state = "PENDING",
            x = 16 + (i - 1) % 8,
            y = 24 + math.floor((i - 1) / 8),
            z = 0,
        },
    }
    orders[i] = ord
    WorkRepository.Put(ord)
end
Effects.RebuildIndex()

-- Fire 64 LoadGridsquare events for chunk 2:3 — must coalesce O(1) and apply 0 synchronously!
T.truthy(type(loadSquareFn) == "function", "LoadGridsquare hook registered")
for dx = 0, 7 do
    for dy = 0, 7 do
        loadSquareFn({
            getX = function() return 16 + dx end,
            getY = function() return 24 + dy end,
            getZ = function() return 0 end,
        })
    end
end
T.equal(#appliedOrderIds, 0,
    "64 LoadGridsquare calls perform zero synchronous reconciliations")
T.equal(Effects.Runtime.dirtyChunkCount, 1,
    "64 squares in one 8x8 chunk coalesce into 1 dirty chunk")

-- Unrelated empty chunk load must NOT add dirty chunk once indexed
loadSquareFn({
    getX = function() return 800 end,
    getY = function() return 800 end,
    getZ = function() return 0 end,
})
T.equal(Effects.Runtime.dirtyChunkCount, 1,
    "empty chunk LoadGridsquare does not dirty chunk queue")

-- Tick 1: drain <= 4 effects
local a1 = Effects.Pump(clock)
T.equal(a1, 4, "Tick 1 drains exactly 4 effects")
T.equal(Effects.Runtime.dirtyChunkCount, 1,
    "chunk remains dirty while 6 effects remain")

-- Tick 2 (even 1ms later, before PUMP_INTERVAL_MS!): drain next 4 effects
local a2 = Effects.Pump(clock + 1)
T.equal(a2, 4, "Tick 2 drains next 4 effects immediately on finish")
T.equal(Effects.Runtime.dirtyChunkCount, 1,
    "chunk remains dirty while 2 effects remain")

-- Tick 3: drain remaining 2 effects and clear dirty chunk
local a3 = Effects.Pump(clock + 2)
T.equal(a3, 2, "Tick 3 drains final 2 effects")
T.equal(Effects.Runtime.dirtyChunkCount, 0,
    "dirty chunk cleared after all pending effects visited")

-- ---------------------------------------------------------------------------
-- 2. Immediate ModData Pruning + 20-Entry In-Memory Debug Ring Buffer
-- ---------------------------------------------------------------------------
for i = 1, 10 do
    T.equal(orders[i].worldEffect, nil,
        "APPLIED effect pruned immediately from ModData order " .. orders[i].id)
end
local history = Effects.GetRecentHistory()
T.equal(#history, 10, "10 applied effects recorded in in-memory ring buffer")

-- Push 15 TERMINAL_DROP effects (total 25 terminal -> ring buffer must cap at 20!)
Effects.Register("DROP_TEST", {
    Apply = function()
        return { status = "TERMINAL_DROP", state = "CONFLICT", reason = "PLAYER_CONFLICT" }
    end,
})
for i = 1, 15 do
    local id = string.format("work:drop-%02d", i)
    local ord = {
        id = id,
        operation = "CORPSE_HAUL",
        status = "WORLD_EFFECT_PENDING",
        worldEffect = {
            id = "eff:" .. id,
            kind = "DROP_TEST",
            state = "PENDING",
            x = 80, y = 80, z = 0,
            nextRetryAt = 0,
        },
    }
    WorkRepository.Put(ord)
end
Effects.RebuildIndex()
Effects.Reconcile(clock + 1000, nil, 20, true)
for i = 1, 15 do
    local ord = WorkRepository.Get(string.format("work:drop-%02d", i))
    T.equal(ord.worldEffect, nil,
        "TERMINAL_DROP effect pruned immediately from ModData")
end
T.equal(#Effects.GetRecentHistory(), 20,
    "in-memory debug ring buffer capped at 20 entries")

local snap = Effects.BuildSnapshot({ state = "ALL", limit = 50 })
T.equal(snap.summary.pending, 0, "no pending effects remain")
T.equal(snap.summary.conflict, 15, "snapshot exposes pruned conflict entries via ring buffer")
T.equal(snap.summary.applied, 5, "snapshot retains 5 most recent applied entries in ring buffer")

-- ---------------------------------------------------------------------------
-- 3. TREE_REMOVE Strict 3-State Contract + ModData Pruning
-- ---------------------------------------------------------------------------
PNC.LumberService = {
    Data = { trees = {} },
    Runtime = { claims = {} },
    Internal = {
        Now = function() return clock end,
        MarkDirty = function() PNC.LumberService.Dirty = true end,
        Integer = function(v) return math.floor(tonumber(v) or 0) end,
        ZoneContains = function() return true end,
        ZoneBounds = function() return { minX = 0, maxX = 10, minY = 0, maxY = 10, minZ = 0 } end,
        EnsureZoneRuntime = function() end,
    },
}
PNC.LumberWorkAdapter = {
    Internal = { Service = PNC.LumberService, WorldEffects = Effects },
}
T.load("ProjectHoomans", "server",
    "PNC/Lumber/LumberService/PNC_LumberService_Trees_Access.lua")
T.load("ProjectHoomans", "server",
    "PNC/Lumber/PNC_LumberWorkAdapter_WorldEffects.lua")

local treeObj = {
    key = "32:32:0", x = 32, y = 32, z = 0,
    status = "DEPLETED", signature = "4:3",
    worldEffect = {
        id = "tree_remove:32:32:0",
        kind = "TREE_REMOVE",
        state = "PENDING",
        treeKey = "32:32:0", x = 32, y = 32, z = 0,
        signature = "4:3",
    },
}
PNC.LumberService.Data.trees["32:32:0"] = treeObj
Effects.RebuildIndex()

-- Unloaded tree returns RETRY_WAIT and stays PENDING
Effects.Reconcile(clock + 2000, nil, 4, true)
T.equal(treeObj.worldEffect.state, "PENDING",
    "unloaded TREE_REMOVE returns RETRY_WAIT and stays PENDING")
T.equal(treeObj.worldEffect.waitReason, "TREE_CHUNK_LOADING",
    "unloaded TREE_REMOVE records TREE_CHUNK_LOADING")

-- Load square with matching tree -> APPLIED and pruned from tree.worldEffect
local mockTree = {
    getSize = function() return 4 end,
    getLogYield = function() return 3 end,
}
squares[sqKey(32, 32, 0)] = {
    getX = function() return 32 end,
    getY = function() return 32 end,
    getZ = function() return 0 end,
    getTree = function() return mockTree end,
    transmitRemoveItemFromSquare = function(_, obj)
        removedTrees[#removedTrees + 1] = obj
        return 1
    end,
}
loadSquareFn(squares[sqKey(32, 32, 0)])
local treeApplied = Effects.Pump(clock + 2001)
T.equal(treeApplied, 1, "loaded TREE_REMOVE applies via dirty-chunk drain")
T.equal(#removedTrees, 1, "engine tree removed via transmitRemoveItemFromSquare")
T.equal(treeObj.worldEffect, nil,
    "applied TREE_REMOVE pruned immediately from LumberService ModData")

-- ---------------------------------------------------------------------------
-- 4. WorldAgeHours Deterministic Time-Leap Convergence (Wall-Clock Frozen)
-- ---------------------------------------------------------------------------
-- Freeze wall clock at clock = 5000 while leaping worldHours!
clock = 5000
WorldClock.SetTestWorldAgeHours(100.0)
local h0, avail0 = WorldClock.GetWorldAgeHours(clock, true)
T.equal(avail0, true, "WorldClock test seam reports available")
T.near(h0, 100.0, 1e-6, "WorldClock starts at 100.0h")

-- Retry backoff driven by WorldAgeHours even when wall clock is frozen!
local retryRuns = 0
local retryOrder = {
    id = "work:retry-hours",
    operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING",
    worldEffect = {
        id = "eff:retry-hours",
        kind = "HOURS_RETRY_TEST",
        state = "PENDING",
        x = 120, y = 120, z = 0,
    },
}
Effects.Register("HOURS_RETRY_TEST", {
    Apply = function()
        retryRuns = retryRuns + 1
        if retryRuns == 1 then
            return { status = "RETRY_WAIT", reason = "WAITING_FOR_HOURS" }
        end
        return { status = "APPLIED", reason = "APPLIED_ON_TIME_LEAP" }
    end,
})
WorkRepository.Put(retryOrder)
Effects.RebuildIndex()

Effects.Reconcile(clock, nil, 4, false)
T.equal(retryRuns, 1, "first attempt runs immediately")
T.truthy(retryOrder.worldEffect.nextRetryHours > 100.0,
    "retry backoff scheduled in WorldAgeHours")

-- Still at 100.0h -> not due
Effects.Reconcile(clock, nil, 4, false)
T.equal(retryRuns, 1, "retry does not fire before nextRetryHours")

-- Leap +1.0 in-game hour (wall clock STILL frozen at 5000ms!)
WorldClock.SetTestWorldAgeHours(101.0)
local appliedLeap = Effects.Reconcile(clock, nil, 4, false)
T.equal(appliedLeap, 1, "WorldAgeHours time-leap triggers retry & applies with frozen wall clock")
T.equal(retryOrder.worldEffect, nil, "time-leap applied effect pruned from ModData")

-- Abstract work progress time-leap via WorldClock.ElapsedWorkSeconds
local sec0, newH0, used0 = WorldClock.ElapsedWorkSeconds(nil, 100.0, 5000, 5000, 10)
T.equal(sec0, 0, "initial sample establishes WorldAgeHours baseline")
T.equal(used0, true, "uses WorldAgeHours clock")
T.near(newH0, 100.0, 1e-6, "returns baseline hour")

local secLeap, newH1, used1 = WorldClock.ElapsedWorkSeconds(100.0, 102.0, 5000, 5000, 10)
T.equal(used1, true, "time leap uses WorldAgeHours clock")
T.near(secLeap, 300.0, 1e-6, "2.0 game hours -> 300 abstract work seconds even with frozen wall clock")
T.near(newH1, 102.0, 1e-6, "advances stored hour")

WorldClock.SetTestWorldAgeHours(nil)
T.finish("pnc_w1_world_effect_journal_clock_smoke")
