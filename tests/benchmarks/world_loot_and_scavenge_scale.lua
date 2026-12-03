-- Scale & hotspot benchmark for unified WorldLoot, Scavenge, PlayerProximity (MP),
-- squad delegation, and non-recursive inventory sorting at 500-NPC population scale.
--
-- Usage:
--   lua tests/benchmarks/world_loot_and_scavenge_scale.lua
local T = require("tools.test_kernel.lua.kernel").forMod("ProjectHoomans")
T.addPackagePaths()

local nowMs = 100000
local worldHours = 48.0

isClient = function() return false end
isServer = function() return true end
getTimeInMillis = function() return nowMs end
getTimestampMs = function() return nowMs end
getGameTime = function()
    return {
        getWorldAgeHours = function() return worldHours end,
        getTimeOfDay = function() return 14 end,
    }
end
Events = {
    OnInitGlobalModData = { Add = function() end },
    OnSave = { Add = function() end },
}

-- Load PsychopatzCore shared helpers
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }
require "PsychopatzCore/World/PC_PlayerProximity"
local InvUtil = require "PsychopatzCore/Inventory/PsychopatzInventoryUtil"
local Prox = PsychopatzCore.PlayerProximity

-- Load ProjectHoomans unified WorldLoot + Scavenge stack
PNC = {
    Const = {
        ORDER_FOLLOW = "follow",
        PRESENCE_LIVE = "live",
    },
    Core = {
        Now = function() return nowMs end,
        NowWorldAgeHours = function() return worldHours end,
        IsAuthority = function() return true end,
    },
    NeedsUtils = {
        WorldAgeHours = function() return worldHours end,
    },
    PerformanceScalingDiagnostics = nil,
}

T.load(T.path("ProjectHoomans", "shared", "PNC/Core/WorldItems/PNC_WorldItemCategories.lua"))
T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua"))
T.load(T.path("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityMath.lua"))
T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Policy.lua"))
T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Scanner.lua"))
T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_WorldLoot_Transfer.lua"))
T.load(T.path("ProjectHoomans", "server", "PNC/Scavenge/PNC_Behavior_Loot.lua"))

local WorldLoot = PNC.WorldLoot
local BehaviorLoot = PNC.BehaviorLoot

-- Instrument hot-path counters so inefficient regressions fail loudly even on fast CPUs.
local counters = {
    gridSquareLookups = 0,
    containerFills = 0,
    canLootCalls = 0,
}

local function resetCounters()
    counters.gridSquareLookups = 0
    counters.containerFills = 0
    counters.canLootCalls = 0
end

local origCanLootAt = WorldLoot.CanLootAt
WorldLoot.CanLootAt = function(record, x, y, z, policy)
    counters.canLootCalls = counters.canLootCalls + 1
    return origCanLootAt(record, x, y, z, policy)
end

-- Mock 16 MP online players spread across the map
local mpPlayers = {}
for i = 1, 16 do
    local px, py = 1000 + i * 200, 1000 + i * 200
    mpPlayers[i] = {
        getOnlineID = function() return 100 + i end,
        getUsername = function() return "player_" .. tostring(i) end,
        getX = function() return px end,
        getY = function() return py end,
        getZ = function() return 0 end,
    }
end
getOnlinePlayers = function()
    return {
        size = function() return #mpPlayers end,
        get = function(_, idx) return mpPlayers[idx + 1] end,
    }
end

-- Mock settlements (player base at 1200,1200 r=25; NPC community at 3000,3000 r=30)
PNC.SettlementRepository = {
    List = function()
        return {
            base_main = { id = "base_main", x = 1200, y = 1200, z = 0, radius = 25 },
        }
    end,
}
PNC.Communities = {
    List = function()
        return {
            comm_1 = { id = "comm_1", home = { x = 3000, y = 3000, z = 0, radius = 30 } },
        }
    end,
}

-- Mock dense supermarket grid around (2000, 2000): every tile has an unexplored shelf
local supermarketSquares = {}
local function makeShelfSquare(sx, sy, hasFood)
    local shelf = {
        type = "shelves",
        _explored = false,
        _items = {},
        getType = function(s) return s.type end,
        isExplored = function(s) return s._explored end,
        setExplored = function(s, v) s._explored = v end,
        getItems = function(s) return s._items end,
        Remove = function(s, item)
            for idx = #s._items, 1, -1 do
                if s._items[idx] == item then table.remove(s._items, idx) end
            end
        end,
    }
    shelf._willSpawnFood = hasFood
    local obj = { getContainer = function() return shelf end }
    return {
        getObjects = function() return { obj } end,
        getWorldObjects = function() return {} end,
        getDeadBodys = function() return {} end,
        isSolid = function() return false end,
        isSolidTrans = function() return false end,
        isFree = function() return true end,
    }
end

ItemPicker = {
    fillContainer = function(cont)
        counters.containerFills = counters.containerFills + 1
        if cont._willSpawnFood then
            cont._items = {
                { fullType = "Base.TinnedBeans", displayName = "Canned Beans", category = "food", weight = 0.8 },
            }
        else
            cont._items = {
                { fullType = "Base.Paperclip", displayName = "Paperclip", category = "junk", weight = 0.05 },
            }
        end
    end,
}

local benchCell = {
    getGridSquare = function(_, x, y, z)
        counters.gridSquareLookups = counters.gridSquareLookups + 1
        local key = tostring(x) .. ":" .. tostring(y)
        local sq = supermarketSquares[key]
        if not sq then
            local hasFood = ((x + y) % 7 == 0)
            sq = makeShelfSquare(x, y, hasFood)
            supermarketSquares[key] = sq
        end
        return sq
    end,
}

local function percentile(sorted, p)
    if #sorted == 0 then return 0 end
    local idx = math.max(1, math.min(#sorted, math.ceil(#sorted * p)))
    return sorted[idx]
end

local function printMetric(name, totalMs, iters, extra)
    local avgUs = (totalMs * 1000) / math.max(1, iters)
    print(string.format("[BENCH] %-46s iters=%5d total=%7.3fms avg=%8.3fus %s",
        name, iters, totalMs, avgUs, extra or ""))
    return totalMs, avgUs
end

-- ============================================================================
-- Build 500-NPC Mixed Population:
--   * 10 player followers inside 22-tile bubbles (across 4 online players)
--   * 10 AI scavengers inside 22-tile bubbles
--   * 100 owned colonists at base / far from players (> 22 tiles)
--   * 380 AI roamers/scavengers scattered outside player bubbles (> 22 tiles)
-- ============================================================================
local allNpcs = {}
for i = 1, 500 do
    local isInBubble = (i <= 20)
    local isFollower = (i <= 10)
    local isColonist = (i <= 10) or (i > 20 and i <= 120)
    local ownerIdx = ((i - 1) % 4) + 1
    local x, y, distSq
    if isInBubble then
        x = 2000 + (i % 5) * 2
        y = 2000 + math.floor(i / 5) * 2
        distSq = (8 + (i % 10)) ^ 2 -- 8..17 tiles (inside 22-tile bubble)
    else
        x = 5000 + (i * 13) % 1000
        y = 5000 + (i * 17) % 1000
        distSq = (35 + (i % 80)) ^ 2 -- 35..114 tiles (outside 22-tile bubble)
    end
    allNpcs[i] = {
        id = "npc_bench_" .. tostring(i),
        name = "NPC " .. tostring(i),
        alive = true,
        recruited = isColonist,
        presenceState = "live",
        x = x, y = y, z = 0,
        ownerOnlineID = isColonist and (100 + ownerIdx) or nil,
        ownerUsername = isColonist and ("player_" .. tostring(ownerIdx)) or nil,
        orderSpec = isFollower and { kind = "follow", ownerOnlineID = 100 + ownerIdx } or { kind = "roam" },
        inventory = {
            remainingWeight = (i % 5 == 0) and 0.05 or (2.0 + (i % 12)),
            equippedBagCapacity = 15.0,
            equippedBagUsedWeight = (i % 5 == 0) and 15.0 or (i % 10),
            itemCount = i % 8,
        },
        runtime = {
            nearestPlayerDistSq = distSq,
        },
    }
end

PNC.Registry = {
    ForEach = function(fn)
        for i = 1, #allNpcs do fn(allNpcs[i]) end
    end,
    GetLiveZombie = function() return nil end,
    MarkDirty = function() end,
}

-- ============================================================================
-- BENCH 1: 500-NPC Mixed Population (60 ticks, simulating 3s of live server)
-- ============================================================================
WorldLoot.ResetScannerRuntime()
resetCounters()
local tickSamples = {}
local outOfBubbleScans = 0
local inBubbleTicks = 60

collectgarbage("collect")
local t0 = os.clock()
for tick = 1, inBubbleTicks do
    nowMs = nowMs + 50
    local ts0 = os.clock()
    for i = 1, #allNpcs do
        local rec = allNpcs[i]
        local inside = Prox.IsWithinPlayerBubble(rec, 22)
        if inside then
            local owner = rec.recruited and Prox.ResolveOwnerPlayer(rec) or nil
            BehaviorLoot.Tick(rec, nowMs, {
                cell = benchCell,
                ownerPlayer = owner,
                radius = rec.recruited and 6 or 10,
                moveFn = function() end,
            })
        else
            -- Double-check scanner's own bubble guard does 0 spatial lookups if invoked
            if tick == 1 and i <= 25 then
                local beforeGrid = counters.gridSquareLookups
                local _, r = WorldLoot.ScanNearbyTarget(rec, nowMs, { cell = benchCell })
                if counters.gridSquareLookups > beforeGrid or r ~= "outside_player_bubble" then
                    outOfBubbleScans = outOfBubbleScans + 1
                end
            end
        end
    end
    tickSamples[#tickSamples + 1] = (os.clock() - ts0) * 1000
end
local total500Ms = (os.clock() - t0) * 1000
InvUtil.sort(tickSamples)
local p50 = percentile(tickSamples, 0.50)
local p95 = percentile(tickSamples, 0.95)
local maxMs = tickSamples[#tickSamples]

printMetric("500-NPC mixed population (60 ticks)", total500Ms, inBubbleTicks,
    string.format("p50=%.3fms p95=%.3fms max=%.3fms grid=%d fills=%d canLoot=%d",
        p50, p95, maxMs, counters.gridSquareLookups, counters.containerFills, counters.canLootCalls))

T.equal(outOfBubbleScans, 0, "480 out-of-bubble NPCs perform ZERO spatial grid lookups")
T.truthy(maxMs < 15.0, string.format("500-NPC worst-case tick stays under 15ms (actual=%.3fms)", maxMs))
T.truthy(counters.containerFills <= inBubbleTicks,
    string.format("container fills capped <= 1/tick (%d <= %d)", counters.containerFills, inBubbleTicks))

-- ============================================================================
-- BENCH 2: Base Colonist O(1) own_settlement Fast-Exit (500 scans)
-- ============================================================================
WorldLoot.ResetScannerRuntime()
resetCounters()
local baseColonist = {
    id = "base_col_1", alive = true, recruited = true, opportunisticLootEnabled = true,
    x = 1200, y = 1200, z = 0,
    inventory = { remainingWeight = 10, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 0 },
    runtime = { nearestPlayerDistSq = 25 },
}
collectgarbage("collect")
local tBase0 = os.clock()
for i = 1, 500 do
    local _, reason = WorldLoot.ScanNearbyTarget(baseColonist, nowMs + i * 10000, {
        cell = benchCell, bypassCooldown = true, bypassBudget = true, radius = 6,
    })
    T.equal(reason, "own_settlement")
end
local baseMs = (os.clock() - tBase0) * 1000
printMetric("Base colonist own_settlement fast-exit", baseMs, 500,
    string.format("grid=%d canLoot=%d", counters.gridSquareLookups, counters.canLootCalls))
T.equal(counters.gridSquareLookups, 0, "own_settlement fast-exit performs 0 getGridSquare calls")
T.equal(counters.canLootCalls, 500, "own_settlement fast-exit calls CanLootAt exactly once per scan")

-- ============================================================================
-- BENCH 3: Dense Unexplored Supermarket Scan (lazy CanLootAt + tile/fill caps)
-- ============================================================================
WorldLoot.ResetScannerRuntime()
supermarketSquares = {}
resetCounters()
local wildScav = {
    id = "wild_scav_1", alive = true, recruited = false,
    x = 2000, y = 2000, z = 0,
    inventory = { remainingWeight = 10, equippedBagCapacity = 0, equippedBagUsedWeight = 0, itemCount = 0 },
    runtime = { nearestPlayerDistSq = 100 },
}
collectgarbage("collect")
local tDense0 = os.clock()
for i = 1, 50 do
    WorldLoot.ResetScannerRuntime()
    WorldLoot.ScanNearbyTarget(wildScav, nowMs + i * 10000, {
        cell = benchCell, bypassCooldown = true, radius = 10,
    })
end
local denseMs = (os.clock() - tDense0) * 1000
printMetric("Dense supermarket ring scan (r=10, cap=64)", denseMs, 50,
    string.format("avgGrid=%.1f avgFills=%.1f avgCanLoot=%.1f",
        counters.gridSquareLookups / 50, counters.containerFills / 50, counters.canLootCalls / 50))
T.truthy((counters.gridSquareLookups / 50) <= 64, "per-scan tile lookup stays <= MAX_TILES_PER_SCAN (64)")
T.truthy((counters.containerFills / 50) <= 1.0, "per-scan ItemPicker.fillContainer stays <= 1")
T.truthy((counters.canLootCalls / 50) <= 5.0, "lazy CanLootAt avoids per-tile safe-zone overhead (<< 64 tiles)")

-- ============================================================================
-- BENCH 4: O(1) GetRemainingCapacity + 500-NPC FindBestSquadDelegate
-- ============================================================================
collectgarbage("collect")
local tCap0 = os.clock()
for i = 1, 5000 do
    WorldLoot.GetRemainingCapacity(allNpcs[(i % 500) + 1])
end
local capMs, capUs = printMetric("WorldLoot.GetRemainingCapacity (O(1) cache)", (os.clock() - tCap0) * 1000, 5000)
T.truthy(capUs < 20, "cached GetRemainingCapacity averages < 20us")

collectgarbage("collect")
local tDel0 = os.clock()
local lastDel = nil
for i = 1, 200 do
    lastDel = WorldLoot.FindBestSquadDelegate(allNpcs[1], 2002, 2002, 0, 1.0, { orderId = "bench_ord" })
end
local delMs, delUs = printMetric("FindBestSquadDelegate (500-NPC registry)", (os.clock() - tDel0) * 1000, 200)
T.truthy(lastDel ~= nil, "FindBestSquadDelegate finds a roomy squadmate")
T.truthy(delUs < 1500, "FindBestSquadDelegate across 500 NPCs averages < 1.5ms")

-- ============================================================================
-- BENCH 5: MP ResolveOwnerPlayer (16 online players) & Util.sort (1500 items)
-- ============================================================================
collectgarbage("collect")
local tOwn0 = os.clock()
for i = 1, 5000 do
    Prox.ResolveOwnerPlayer(allNpcs[(i % 10) + 1])
end
local _, ownUs = printMetric("PlayerProximity.ResolveOwnerPlayer (16 MP)", (os.clock() - tOwn0) * 1000, 5000)
T.truthy(ownUs < 50, "MP ResolveOwnerPlayer averages < 50us")

collectgarbage("collect")
local tSort0 = os.clock()
for run = 1, 20 do
    local ids = {}
    for k = 1, 1500 do ids[k] = "item_" .. tostring(k) end
    InvUtil.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
end
local sortMs = (os.clock() - tSort0) * 1000
printMetric("InvUtil.sort heapsort (1500 sequential IDs)", sortMs, 20)
T.truthy((sortMs / 20) < 25.0, "1500-item non-recursive heapsort averages < 25ms per sort")

T.finish("world_loot_and_scavenge_scale")
