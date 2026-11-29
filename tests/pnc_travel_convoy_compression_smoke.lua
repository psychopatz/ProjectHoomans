-- Regression coverage for unified PNC.Travel.Convoys compression,
-- O(1) route planning, unison abstract progression, arrival boundary tolerance,
-- and PsychopatzCore corridor detour pruning.
local T = require "tests/support/test"

T.addPackagePaths()

local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"

local nowMs = 1000
local worldHour = 0
local records = {}
local planCalls = 0
local routeBroadcasts = 0

getGameTime = function()
    return { getWorldAgeHours = function() return worldHour end }
end

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepCopy(val) end
    return out
end

local baseRecord = {
    id = "base:1",
    communityID = "colony:1",
    baseZoneId = "zone:1",
    x = 500, y = 500, z = 0, radius = 6,
}

PNC = {
    Const = {
        PRESENCE_LIVE = "live",
        PRESENCE_ABSTRACT = "abstract",
        PRESENCE_CORPSE = "corpse",
        ORDER_TRAVEL = "travel",
        ORDER_FOLLOW = "follow",
        ORDER_ROAM = "roam",
        ORDER_GUARD = "guard",
        ROAM_MODE_AREA = "area",
        ROAM_DEFAULT_RADIUS = 6,
        TRAVEL_SCHEMA_VERSION = 2,
        TRAVEL_DEFAULT_ARRIVAL_ACTION = "roam",
        TRAVEL_ROUTE_MAX_POINTS = 128,
        TRAVEL_METADATA_MAX_DEPTH = 3,
        TRAVEL_METADATA_MAX_ENTRIES = 64,
        TRAVEL_SPEED_WALK_TILES_PER_HOUR = 300,
        TRAVEL_SPEED_RUN_TILES_PER_HOUR = 480,
        TRAVEL_ARRIVAL_RADIUS = 2,
        TRAVEL_POSITION_REFRESH_MS = 250,
        TRAVEL_LIVE_MAX_DISTANCE = 64,
        MATERIALIZE_DISTANCE = 28,
        ABSTRACT_DISTANCE = 40,
    },
    Core = {
        Now = function() return nowMs end,
        IsAuthority = function() return true end,
        GenerateID = function(prefix)
            nowMs = nowMs + 1
            return tostring(prefix) .. ":" .. tostring(nowMs)
        end,
        DeepCopy = deepCopy,
        LogWarn = function() end,
        LogInfo = function() end,
        ResolvePlayerByUsername = function() return nil end,
    },
    Registry = {
        Get = function(id) return records[tostring(id)] end,
        ForEach = function(cb)
            for id, rec in pairs(records) do cb(rec, id) end
        end,
        MarkDirty = function() end,
        GetLiveZombie = function() return nil end,
    },
    Network = {
        QueueRosterDelta = function(_, _, _, includeRoute)
            if includeRoute == true then
                routeBroadcasts = routeBroadcasts + 1
            end
        end,
        BroadcastRecord = function() end,
        SendCharacterPayload = function() end,
    },
    Scheduler = { SLOT_MS = 50, Schedule = function() end },
    SimulationClock = { Wake = function() end },
    SpatialIndex = { UpdateNPC = function() end },
    OrderSystem = {
        Normalizers = { travel = true },
        SetOrder = function(rec, order)
            rec.orderSpec = order
            rec.runtime = rec.runtime or {}
            rec.runtime.followOrderActive = (order and order.kind == "follow") or nil
        end,
    },
    CompanionCommands = { IsOwnedByPlayer = function() return true end },
    BaseService = {
        Get = function(id) return tostring(id) == "base:1" and baseRecord or nil end,
        GetByCommunity = function() return baseRecord end,
        GetForColony = function() return baseRecord end,
        GetForFaction = function() return baseRecord end,
        GetForPlayer = function() return baseRecord end,
    },
    StockpileAccessService = {
        FindNearest = function(baseId)
            if tostring(baseId) == "base:1" then
                return { id = "stockpile:1", x = 500, y = 500, z = 0, radius = 3 }
            end
        end,
    },
    Inventory = {
        EnsureRecordInventory = function(rec) return rec.inventory end,
        RemoveItems = function(rec, ids)
            for _, id in ipairs(ids) do rec.inventory.items[id] = nil end
            rec.inventory.revision = (tonumber(rec.inventory.revision) or 0) + 1
            return true
        end,
        ApplyDelta = function() return true end,
        RestoreSnapshot = function(rec, snap) rec.inventory = deepCopy(snap) end,
    },
}

-- Mock SurvivorWorld RoutePlanner to count exact A* PlanRoute calls
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SurvivorWorld = {
    RoutePlanner = {
        PlanRoute = function(origin, dest)
            planCalls = planCalls + 1
            return {
                { x = origin.x, y = origin.y, z = 0 },
                { x = (origin.x + dest.x) * 0.5, y = (origin.y + dest.y) * 0.5, z = 0 },
                { x = dest.x, y = dest.y, z = 0 },
            }, "corridor_planned"
        end,
    },
}

package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
    return {
        get = function(id)
            if tostring(id) == "zone:1" then
                return {
                    geometry = {
                        levels = { [0] = { rows = { [500] = { 498, 502 } } } },
                        minX = 498, maxX = 502, minY = 498, maxY = 502,
                    },
                }
            end
        end,
    }
end
package.preload["PsychopatzCore/World/PC_GridRegion"] = function()
    return {
        containsXY = function(region, x, y)
            return x >= region.minX and x <= region.maxX
                and y >= region.minY and y <= region.maxY
        end,
    }
end

local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SERVER = T.path("ProjectHoomans", "server", "PNC/")

T.load(SHARED .. "Travel/PNC_Travel.lua")
T.load(SERVER .. "Production/PNC_HomeDutyService.lua")

local storageObj = {
    id = "storage:1", tier = 1, revision = 1, ownerFactionId = "faction:1",
    inventory = CoreInventory.createVirtualInventory({ maxWeight = 500 }),
}
PNC.ColonyStorageDefinitions = { GetCapacity = function() return 500 end }
PNC.ColonyStorageRepository = {
    Get = function(id) return tostring(id) == "storage:1" and storageObj or nil end,
    MarkDirty = function() end,
}
package.preload["PNC/Core/Colony/Storage/PNC_ColonyStorageDefinitions"] = function()
    return PNC.ColonyStorageDefinitions
end
package.preload["PNC/Colony/Storage/PNC_ColonyStorageRepository"] = function()
    return PNC.ColonyStorageRepository
end
package.preload["PNC/Core/Inventory/PNC_InventoryItemState"] = function()
    return {
        Encode = function(item, qty)
            local rec = {}
            rec[C.TYPE_ID] = CoreInventory.getItemTypeId(item.type, true)
            rec[C.QUANTITY] = qty or 1
            rec[C.UNIT_WEIGHT] = tonumber(item.weight) or 1.0
            return rec
        end,
    }
end

PNC.ColonyStorageService = { Internal = {} }
T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Internal.lua")
T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_SourceAdapters.lua")
T.load(SERVER .. "Colony/Storage/ColonyStorageService/PNC_ColonyStorageService_Deposits.lua")

local StorageService = PNC.ColonyStorageService
StorageService.Metrics = { deposits = 0, transferFailures = 0, capacityRejects = 0 }
StorageService.ProcessedRequests = {}
StorageService.ResolveForPlayer = function() return storageObj end
StorageService.BuildPlayerAccess = function()
    return { hasStockpile = true, baseId = "base:1" }
end

local player = { getUsername = function() return "psychopatz" end }

-- =========================================================================
-- TEST 1: 6 companions ordered to deposit_storage coalesce into 1 convoy,
--         plan route ONCE (O(1)), broadcast full route ONCE, move in unison,
--         and all 6 complete CompleteNPCCourier on arrival
-- =========================================================================
local squad = {}
for i = 1, 6 do
    local rec = {
        id = "npc:convoy_" .. tostring(i),
        name = "Member " .. tostring(i),
        alive = true,
        x = 100 + i, y = 100, z = 0,
        presenceState = "abstract",
        affiliation = { communityID = "colony:1" },
        orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
        runtime = { followOrderActive = true },
        inventory = {
            revision = 1,
            items = {
                loot = { id = "loot", type = "Base.TinnedBeans", stack = 1, weight = 0.8, container = "root" },
            },
            containers = { root = { id = "root", items = { "loot" } } },
        },
    }
    records[rec.id] = rec
    squad[i] = rec
    local ok, reason = StorageService.RequestNPCCourierDeposit(player, {
        requestId = "convoy_req:" .. tostring(i),
        npcId = rec.id,
        storageId = "storage:1",
    })
    T.equal(ok, true, "member " .. i .. " courier accepted")
    T.equal(reason, "courier_returning_home", "member " .. i .. " returning home")
end

T.equal(planCalls, 1, "6-NPC batch called RoutePlanner.PlanRoute exactly ONCE")
T.equal(routeBroadcasts, 1, "6-NPC batch sent includeRoute=true delta only ONCE (leader)")
local sharedConvoyId = squad[1].travel.convoyId
T.truthy(sharedConvoyId, "leader assigned a convoyId")
for i = 2, 6 do
    T.equal(squad[i].travel.convoyId, sharedConvoyId, "member " .. i .. " joined same convoy")
    T.equal(squad[i].travel.route, squad[1].travel.route, "member " .. i .. " shares exact immutable route table")
end

-- Advance mid-way: all 6 advance in unison within tight formation
worldHour = worldHour + 0.5
local midAdv = PNC.Travel.Service.RefreshAbstractPositions(nowMs + 1000, true)
T.equal(midAdv, 6, "RefreshAbstractPositions advanced all 6 convoy members")
for i = 2, 6 do
    local dx = math.abs(squad[i].x - squad[1].x)
    local dy = math.abs(squad[i].y - squad[1].y)
    T.truthy(dx <= 3.0 and dy <= 3.0, "member " .. i .. " moving in tight unison with leader")
end

-- Advance to arrival: all 6 arrive and complete courier deposit
worldHour = worldHour + 5.0
PNC.Travel.Service.RefreshAbstractPositions(nowMs + 2000, true)
for i = 1, 6 do
    T.equal(squad[i].travel.state, "arrived", "member " .. i .. " arrived")
    T.equal(squad[i].runtime.storageCourier.state, "COMPLETED",
        "member " .. i .. " completed courier deposit")
    T.equal(squad[i].inventory.items.loot, nil, "member " .. i .. " deposited loot")
end

-- =========================================================================
-- TEST 2: Edge-of-base arrival (1.5 tiles outside polygon) completes cleanly
--         without courier_not_home loop
-- =========================================================================
local edgeNPC = {
    id = "npc:edge",
    name = "Edge Arrival",
    alive = true,
    x = 503.5, y = 500, z = 0, -- 1.5 tiles outside maxX=502 polygon
    presenceState = "live",
    affiliation = { communityID = "colony:1" },
    runtime = {
        storageCourier = {
            id = "c:edge", state = "RETURNING_HOME",
            storageId = "storage:1", baseId = "base:1",
            requestedBy = "psychopatz", revision = 1,
        },
    },
    inventory = {
        revision = 1,
        items = {
            loot = { id = "loot", type = "Base.Apple", stack = 1, weight = 0.2, container = "root" },
        },
        containers = { root = { id = "root", items = { "loot" } } },
    },
}
records[edgeNPC.id] = edgeNPC
local edgeOk, edgeReason = StorageService.CompleteNPCCourier(edgeNPC, {
    arrivedAtHome = true,
    homePoint = { x = 500, y = 500, z = 0, radius = 3 },
})
T.equal(edgeOk, true, "edge-of-base arrival completes without courier_not_home")
T.equal(edgeReason, "deposited", "edge arrival deposited cleanly")
T.equal(edgeNPC.runtime.storageCourier.state, "COMPLETED", "edge courier COMPLETED")

T.finish("pnc_travel_convoy_compression_smoke")
