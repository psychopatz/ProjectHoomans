-- Regression coverage for unified go-home + courier bulk deposit + multi-NPC abstract handoff.
local T = require "tests/support/test"

T.addPackagePaths()

local CoreInventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"

local nowMs = 1000
local worldHour = 0
local records = {}
local liveBodies = {}
local cancelledTasks = {}
local releasedWorkers = {}
local nearestByID = {}

getGameTime = function()
    return {
        getWorldAgeHours = function() return worldHour end,
    }
end

local function deepCopy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = deepCopy(v) end
    return out
end

local function makeNativeContainer()
    local items = {}
    local container = {}
    function container:getItems()
        return {
            size = function() return #items end,
            get = function(_, idx) return items[idx + 1] end,
        }
    end
    function container:AddItem(item)
        items[#items + 1] = item
        item._container = container
        return item
    end
    function container:DoRemoveItem(item)
        for i = 1, #items do
            if items[i] == item then
                table.remove(items, i)
                item._container = nil
                return true
            end
        end
        return false
    end
    function container:_raw() return items end
    return container
end

local function makeNativeItem(fullType, weight, nestedContainer)
    local item = {
        _fullType = fullType,
        _weight = weight or 1.0,
        _container = nil,
        _nested = nestedContainer,
    }
    function item:getFullType() return self._fullType end
    function item:getType() return self._fullType end
    function item:getActualWeight() return self._weight end
    function item:getWeight() return self._weight end
    function item:getContainer() return self._container end
    function item:getItemContainer() return self._nested end
    function item:getInventory() return self._nested end
    function item:isEquipped() return self._equipped == true end
    return item
end

local function makeBody(rootContainer, equippedSet)
    equippedSet = equippedSet or {}
    return {
        getInventory = function() return rootContainer end,
        isEquipped = function(_, item) return equippedSet[item] == true end,
        isAttachedItem = function() return false end,
    }
end

local baseRecord = {
    id = "base:1",
    communityID = "colony:1",
    baseZoneId = "zone:1",
    x = 500,
    y = 500,
    z = 0,
    radius = 6,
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
        TRAVEL_ARRIVAL_RADIUS = 1,
        TRAVEL_POSITION_REFRESH_MS = 250,
        TRAVEL_LIVE_MAX_DISTANCE = 64,
        TRAVEL_ABSTRACT_REENTRY_MARGIN = 8,
        MATERIALIZE_DISTANCE = 28,
        ABSTRACT_DISTANCE = 40,
        LIVE_BODY_RETIRE_DISTANCE = 40,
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
        ResolvePlayerByUsername = function(name) return tostring(name) == "psychopatz" and { getUsername = function() return "psychopatz" end, getOnlineID = function() return 1 end } or nil end,
    },
    Registry = {
        Get = function(id) return records[tostring(id)] end,
        ForEach = function(cb)
            for id, rec in pairs(records) do cb(rec, id) end
        end,
        MarkDirty = function() end,
        GetLiveZombie = function(id) return liveBodies[tostring(id)] end,
    },
    Network = {
        QueueRosterDelta = function() end,
        BroadcastRecord = function() end,
        SendCharacterPayload = function() end,
    },
    Scheduler = { SLOT_MS = 50, Schedule = function() end },
    SimulationClock = { Wake = function() end },
    SpatialIndex = { UpdateNPC = function() end },
    BehaviorCommon = {},
    OrderSystem = {
        Normalizers = { travel = true },
        SetOrder = function(record, order)
            record.orderSpec = order
            record.runtime = record.runtime or {}
            if order and order.kind == "follow" then
                record.runtime.followOrderActive = true
            else
                record.runtime.followOrderActive = nil
            end
        end,
    },
    TaskLeaseService = {
        ForNPC = function(id)
            local r = records[tostring(id)]
            return r and r.runtime and r.runtime.mockLease or nil
        end,
    },
    Tasking = {
        Commands = {
            CancelForNPC = function(id, reason)
                cancelledTasks[tostring(id)] = tostring(reason)
                local r = records[tostring(id)]
                if r and r.runtime then r.runtime.mockLease = nil end
                return true
            end,
        },
    },
    WorkService = {
        Commands = {
            ReleaseWorker = function(id, reason)
                releasedWorkers[tostring(id)] = tostring(reason)
                local r = records[tostring(id)]
                if r and r.runtime then r.runtime.workOrderId = nil end
                return true
            end,
        },
    },
    CompanionCommands = {
        IsOwnedByPlayer = function() return true end,
    },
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
                return { id = "stockpile:1", x = 500, y = 500, z = 0, radius = 6 }
            end
        end,
    },
    Inventory = {
        EnsureRecordInventory = function(record)
            record.inventory = record.inventory or {
                revision = 1,
                items = {},
                containers = { root = { id = "root", items = {} } },
            }
            return record.inventory
        end,
        RemoveItems = function(record, itemIDs)
            local inv = record.inventory
            for _, itemID in ipairs(itemIDs) do
                local item = inv.items[itemID]
                if item then
                    local cid = item.container or "root"
                    local c = inv.containers[cid]
                    if c and c.items then
                        for i = #c.items, 1, -1 do
                            if c.items[i] == itemID then table.remove(c.items, i) end
                        end
                    end
                    if item.bagContainer then
                        inv.containers[item.bagContainer] = nil
                    end
                    inv.items[itemID] = nil
                end
            end
            inv.revision = (tonumber(inv.revision) or 0) + 1
            return true
        end,
        ApplyDelta = function(record, ops)
            for _, op in ipairs(ops) do
                if op.op == "update" and record.inventory.items[op.itemID] then
                    record.inventory.items[op.itemID].stack = op.stack
                end
            end
            record.inventory.revision = (tonumber(record.inventory.revision) or 0) + 1
            return true
        end,
        RestoreSnapshot = function(record, snap)
            record.inventory = deepCopy(snap)
        end,
    },
}

PNC.Presence = PNC.Presence or {}
PNC.Presence.Internal = PNC.Presence.Internal or {}
PNC.Presence.Internal.FindNearestPlayer = function(record)
    return nearestByID[record.id]
end

local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
local SERVER = T.path("ProjectHoomans", "server", "PNC/")

-- Load real Travel + Presence Decisions
T.load(SHARED .. "Travel/PNC_Travel_Route.lua")
T.load(SHARED .. "Travel/PNC_Travel_Providers.lua")
T.load(SHARED .. "Travel/PNC_Travel_Arrivals.lua")
T.load(SHARED .. "Travel/PNC_Travel_Model.lua")
T.load(SHARED .. "Travel/PNC_Travel_Projection.lua")
T.load(SHARED .. "Travel/PNC_Travel_Service.lua")
T.load(SHARED .. "Presence/PNC_Presence/PNC_Presence_Decisions.lua")

-- Load real HomeDutyService
package.preload["PsychopatzCore/World/PC_ZoneRegistry"] = function()
    return {
        get = function(id)
            if tostring(id) == "zone:1" then
                return {
                    geometry = {
                        levels = { [0] = { rows = {
                            [495] = { 495, 505 },
                            [500] = { 495, 505 },
                            [505] = { 495, 505 },
                        } } },
                        minX = 495, maxX = 505, minY = 495, maxY = 505,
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
T.load(SERVER .. "Production/PNC_HomeDutyService.lua")

-- Minimal Storage Repository + Definitions for real ColonyStorageService
local storageCapacity = 100
local storageObj = {
    id = "storage:1",
    tier = 1,
    revision = 1,
    ownerFactionId = "faction:1",
    inventory = CoreInventory.createVirtualInventory({ maxWeight = 100 }),
}

PNC.ColonyStorageDefinitions = {
    GetCapacity = function() return storageCapacity end,
}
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
            local typeId = CoreInventory.getItemTypeId(item.type, true)
            local rec = {}
            rec[C.TYPE_ID] = typeId
            rec[C.QUANTITY] = qty or 1
            rec[C.UNIT_WEIGHT] = tonumber(item.weight) or 1.0
            return rec
        end,
    }
end

PNC.ColonyStorageService = PNC.ColonyStorageService or { Internal = {} }
PNC.ColonyStorageService.Internal = PNC.ColonyStorageService.Internal or {}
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
-- TEST 1: Following NPC ordered to Deposit All to Storage overrides follow
--         via unified HomeDutyService.DispatchReturnHome and completes on arrival
-- =========================================================================
local follower = {
    id = "npc:alta",
    name = "Alta patz",
    alive = true,
    x = 100,
    y = 100,
    z = 0,
    presenceState = "abstract",
    affiliation = { communityID = "colony:1" },
    orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
    runtime = {
        followOrderActive = true,
        mockLease = { id = "lease:1" },
        workOrderId = "work:1",
    },
    inventory = {
        revision = 1,
        items = {
            worn_bag = {
                id = "worn_bag", type = "Base.Bag_Schoolbag", stack = 1,
                weight = 1.0, wornSlot = "Back", bagContainer = "bag_1",
                container = "root",
            },
            canned = {
                id = "canned", type = "Base.TinnedBeans", stack = 2,
                weight = 0.8, container = "bag_1",
            },
            paper_bag = {
                id = "paper_bag", type = "Base.PaperBag", stack = 1,
                weight = 0.1, bagContainer = "bag_2", container = "root",
            },
            chips = {
                id = "chips", type = "Base.Crisps", stack = 1,
                weight = 0.2, container = "bag_2",
            },
            id_card = {
                id = "id_card", type = "Base.IDcard", stack = 1,
                weight = 0.01, container = "root",
            },
        },
        containers = {
            root = { id = "root", items = { "worn_bag", "paper_bag", "id_card" } },
            bag_1 = { id = "bag_1", items = { "canned" } },
            bag_2 = { id = "bag_2", items = { "chips" } },
        },
    },
}
records[follower.id] = follower

local ok, reason = StorageService.RequestNPCCourierDeposit(player, {
    requestId = "req:1",
    npcId = follower.id,
    storageId = "storage:1",
})
T.equal(ok, true, "following NPC accepts Deposit All to Storage")
T.equal(reason, "courier_returning_home", "courier enters RETURNING_HOME")
T.equal(cancelledTasks[follower.id], "storage_courier_requested",
    "unified DispatchReturnHome cancelled active task")
T.equal(releasedWorkers[follower.id], "storage_courier_requested",
    "unified DispatchReturnHome released active work order")
T.equal(follower.orderSpec.kind, "travel", "follow order replaced by durable travel")
T.falsy(follower.runtime.followOrderActive, "followOrderActive cleared")

-- Advance abstract travel to arrival
worldHour = worldHour + 10
PNC.Travel.Service.Advance(follower, worldHour)
T.equal(follower.runtime.storageCourier.state, "COMPLETED",
    "arrival at home automatically completes courier deposit")
T.equal(follower.inventory.items.canned, nil, "bagged food deposited")
T.equal(follower.inventory.items.chips, nil, "unequipped paper bag contents deposited")
T.equal(follower.inventory.items.paper_bag, nil, "emptied unequipped paper bag deposited")
T.truthy(follower.inventory.items.worn_bag, "worn backpack preserved")
T.truthy(follower.inventory.items.id_card, "forbidden ID card preserved")

-- =========================================================================
-- TEST 2: Live NPC with nested bags removes physical items recursively
--         without touching worn items of the same fullType
-- =========================================================================
local rootPhys = makeNativeContainer()
local backpackPhys = makeNativeContainer()
local paperBagPhys = makeNativeContainer()

local physWornBackpack = makeNativeItem("Base.Bag_Schoolbag", 1.0, backpackPhys)
physWornBackpack._equipped = true
local physWornSneakers = makeNativeItem("Base.Shoes_TrainerTINT", 1.0)
physWornSneakers._equipped = true
local physSpareSneakers = makeNativeItem("Base.Shoes_TrainerTINT", 1.0)
local physRadish = makeNativeItem("Base.RedRadish", 0.3)
local physPaperBag = makeNativeItem("Base.PaperBag", 0.1, paperBagPhys)
local physCherry = makeNativeItem("Base.Cherry", 0.2)

rootPhys:AddItem(physWornBackpack)
rootPhys:AddItem(physWornSneakers)
rootPhys:AddItem(physPaperBag)
backpackPhys:AddItem(physSpareSneakers)
backpackPhys:AddItem(physRadish)
paperBagPhys:AddItem(physCherry)

local liveNPC = {
    id = "npc:live1",
    name = "Live Courier",
    alive = true,
    x = 500,
    y = 500,
    z = 0,
    presenceState = "live",
    affiliation = { communityID = "colony:1" },
    runtime = {},
    inventory = {
        revision = 1,
        items = {
            worn_pack = {
                id = "worn_pack", type = "Base.Bag_Schoolbag", stack = 1,
                weight = 1.0, wornSlot = "Back", bagContainer = "b_pack",
                container = "root",
            },
            worn_shoes = {
                id = "worn_shoes", type = "Base.Shoes_TrainerTINT", stack = 1,
                weight = 1.0, wornSlot = "Shoes", container = "root",
            },
            spare_shoes = {
                id = "spare_shoes", type = "Base.Shoes_TrainerTINT", stack = 1,
                weight = 1.0, container = "b_pack",
            },
            radish = {
                id = "radish", type = "Base.RedRadish", stack = 1,
                weight = 0.3, container = "b_pack",
            },
            unequip_bag = {
                id = "unequip_bag", type = "Base.PaperBag", stack = 1,
                weight = 0.1, bagContainer = "b_paper", container = "root",
            },
            cherry = {
                id = "cherry", type = "Base.Cherry", stack = 1,
                weight = 0.2, container = "b_paper",
            },
        },
        containers = {
            root = { id = "root", items = { "worn_pack", "worn_shoes", "unequip_bag" } },
            b_pack = { id = "b_pack", items = { "spare_shoes", "radish" } },
            b_paper = { id = "b_paper", items = { "cherry" } },
        },
    },
}
records[liveNPC.id] = liveNPC
liveBodies[liveNPC.id] = makeBody(rootPhys, {
    [physWornBackpack] = true,
    [physWornSneakers] = true,
})

local liveOk, liveReason, liveDetails = StorageService.RequestNPCCourierDeposit(player, {
    requestId = "req:2",
    npcId = liveNPC.id,
    storageId = "storage:1",
})
T.equal(liveOk, true, "live NPC at home completes deposit immediately")
T.equal(liveReason, "deposited", "live deposit succeeded")
T.equal(liveDetails and liveDetails.liveMirrorShortfall, nil,
    "recursive physical scan removes nested bag items with zero mirror shortfall")
T.equal(#backpackPhys:_raw(), 0, "physical backpack emptied of spare shoes and radish")
T.equal(#paperBagPhys:_raw(), 0, "physical paper bag emptied of cherry")
T.equal(#rootPhys:_raw(), 2, "physical root keeps only worn backpack and worn sneakers")
T.truthy(liveNPC.inventory.items.worn_pack, "compact worn backpack kept")
T.truthy(liveNPC.inventory.items.worn_shoes, "compact worn sneakers kept")
T.equal(liveNPC.inventory.items.spare_shoes, nil, "compact spare sneakers deposited")
T.equal(liveNPC.inventory.items.unequip_bag, nil, "compact unequipped paper bag deposited")

-- =========================================================================
-- TEST 3: Unequipped bag containing a favorite item keeps bag + favorite,
--         still deposits non-favorite items inside it
-- =========================================================================
local favNPC = {
    id = "npc:fav",
    name = "Fav Holder",
    alive = true,
    x = 500,
    y = 500,
    z = 0,
    presenceState = "abstract",
    affiliation = { communityID = "colony:1" },
    runtime = {},
    inventory = {
        revision = 1,
        items = {
            plastic_bag = {
                id = "plastic_bag", type = "Base.Plasticbag", stack = 1,
                weight = 0.1, bagContainer = "b_plas", container = "root",
            },
            fav_item = {
                id = "fav_item", type = "Base.WaterBottleFull", stack = 1,
                weight = 1.0, fav = true, container = "b_plas",
            },
            loose_food = {
                id = "loose_food", type = "Base.Apple", stack = 1,
                weight = 0.2, container = "b_plas",
            },
        },
        containers = {
            root = { id = "root", items = { "plastic_bag" } },
            b_plas = { id = "b_plas", items = { "fav_item", "loose_food" } },
        },
    },
}
records[favNPC.id] = favNPC
local favOk = StorageService.RequestNPCCourierDeposit(player, {
    requestId = "req:3",
    npcId = favNPC.id,
    storageId = "storage:1",
})
T.equal(favOk, true, "deposit with favorite inside unequipped bag succeeds")
T.equal(favNPC.inventory.items.loose_food, nil, "non-favorite item inside bag deposited")
T.truthy(favNPC.inventory.items.fav_item, "favorite item preserved")
T.truthy(favNPC.inventory.items.plastic_bag, "unequipped bag holding favorite preserved")

-- =========================================================================
-- TEST 4: Nearly-full storage deposits what fits (partial deposit)
-- =========================================================================
storageCapacity = storageObj.inventory:getWeight() + 2.5
local partialNPC = {
    id = "npc:partial",
    name = "Hauler",
    alive = true,
    x = 500,
    y = 500,
    z = 0,
    presenceState = "abstract",
    affiliation = { communityID = "colony:1" },
    runtime = {},
    inventory = {
        revision = 1,
        items = {
            a_item = { id = "a_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
            b_item = { id = "b_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
            c_item = { id = "c_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
            d_item = { id = "d_item", type = "Base.Plank", stack = 1, weight = 1.0, container = "root" },
        },
        containers = {
            root = { id = "root", items = { "a_item", "b_item", "c_item", "d_item" } },
        },
    },
}
records[partialNPC.id] = partialNPC
local partOk, _, partDetails = StorageService.RequestNPCCourierDeposit(player, {
    requestId = "req:4",
    npcId = partialNPC.id,
    storageId = "storage:1",
})
T.equal(partOk, true, "partial deposit succeeds when storage has partial room")
T.equal(partialNPC.runtime.storageCourier.reason, "deposited_partial",
    "courier records deposited_partial reason")
T.equal(partDetails and partDetails.skippedCount, 2, "2 items skipped due to capacity")
local remaining = 0
for _ in pairs(partialNPC.inventory.items) do remaining = remaining + 1 end
T.equal(remaining, 2, "exact 2 remaining items kept on NPC")

-- =========================================================================
-- TEST 5: Multi-NPC squad (4 companions) sent home together stay abstract
--         across the 28-tile handoff ring without bouncing back to LIVE
-- =========================================================================
local squad = {}
for i = 1, 4 do
    local rec = {
        id = "npc:squad_" .. tostring(i),
        name = "Squad " .. tostring(i),
        alive = true,
        x = 100 + i,
        y = 100,
        z = 0,
        presenceState = "live",
        affiliation = { communityID = "colony:1" },
        orderSpec = { kind = "follow", ownerUsername = "psychopatz" },
        runtime = { followOrderActive = true },
    }
    records[rec.id] = rec
    squad[i] = rec
    local sent = PNC.HomeDutyService.DispatchReturnHome(
        rec, "base:1", "companion_command", { allowFollowOverride = true })
    T.equal(sent, true, "squad member " .. i .. " sent home")
    -- At 29 tiles from player, all 4 hand off to abstract
    nearestByID[rec.id] = { distSq = 29 * 29 }
    T.equal(PNC.Presence.ShouldAbstract(rec, nearestByID[rec.id]), true,
        "squad member " .. i .. " abstracts at 29 tiles")
    rec.presenceState = "abstract"
    PNC.Travel.Service.OnAbstracted(rec, nil)
    -- Player shifts slightly so dist is 25 tiles (inside 28, outside 20 hysteresis):
    -- none of the 4 should bounce back to LIVE!
    nearestByID[rec.id] = { distSq = 25 * 25 }
    local mat = PNC.Presence.ShouldMaterialize(rec, nearestByID[rec.id])
    T.equal(mat, false, "squad member " .. i .. " stays abstract at 25 tiles (hysteresis)")
end

worldHour = worldHour + 10
local advanced = PNC.Travel.Service.RefreshAbstractPositions(nowMs + 1000, true)
T.truthy(advanced >= 4, "RefreshAbstractPositions advanced all 4 squad members")
for i = 1, 4 do
    T.equal(squad[i].travel.state, "arrived",
        "squad member " .. i .. " reached home")
end


-- =========================================================================
-- TEST 6: Survival reserve keeps 1 water + 1 clean bandage + equipped ammo,
--         still deposits surplus water, dirty bandages, and loot
-- =========================================================================
storageCapacity = 500
storageObj.inventory.maxWeight = 500
local radioNotices = {}
PNC.AbstractAftermathService = {
    BroadcastRadioNotice = function(kind, x, y, msg)
        radioNotices[#radioNotices + 1] = { kind = kind, x = x, y = y, msg = msg }
    end,
}

local survivorNPC = {
    id = "npc:surv",
    name = "Rick",
    alive = true,
    x = 500,
    y = 500,
    z = 0,
    presenceState = "abstract",
    affiliation = { communityID = "colony:1" },
    runtime = {},
    inventory = {
        revision = 1,
        items = {
            pistol = {
                id = "pistol", type = "Base.Pistol", stack = 1,
                weight = 1.5, equipSlot = "primary", ammoType = "Base.Bullets9mm",
                container = "root",
            },
            ammo_9mm = {
                id = "ammo_9mm", type = "Base.Bullets9mm", stack = 15,
                weight = 0.02, container = "root",
            },
            water_1 = {
                id = "water_1", type = "Base.WaterBottleFull", stack = 1,
                weight = 0.8, container = "root",
            },
            water_2 = {
                id = "water_2", type = "Base.WaterBottleFull", stack = 1,
                weight = 0.8, container = "root",
            },
            bandage_1 = {
                id = "bandage_1", type = "Base.Bandage", stack = 1,
                weight = 0.1, container = "root",
            },
            bandage_2 = {
                id = "bandage_2", type = "Base.Bandage", stack = 1,
                weight = 0.1, container = "root",
            },
            dirty_rag = {
                id = "dirty_rag", type = "Base.BandageDirty", stack = 1,
                weight = 0.1, container = "root",
            },
            loot_can = {
                id = "loot_can", type = "Base.TinnedSoup", stack = 1,
                weight = 0.8, container = "root",
            },
        },
        containers = {
            root = {
                id = "root",
                items = { "pistol", "ammo_9mm", "water_1", "water_2", "bandage_1", "bandage_2", "dirty_rag", "loot_can" },
            },
        },
    },
}
records[survivorNPC.id] = survivorNPC

local survOk = StorageService.RequestNPCCourierDeposit(player, {
    requestId = "req:6",
    npcId = survivorNPC.id,
    storageId = "storage:1",
    returnAfterDeposit = true,
    keepSurvivalReserve = true,
})
T.equal(survOk, true, "round-trip courier with survival reserve succeeds")
T.truthy(survivorNPC.inventory.items.pistol, "equipped pistol preserved")
T.truthy(survivorNPC.inventory.items.ammo_9mm, "ammo for equipped pistol preserved")
T.truthy(survivorNPC.inventory.items.water_1, "first water bottle preserved as survival reserve")
T.equal(survivorNPC.inventory.items.water_2, nil, "surplus water bottle deposited")
T.truthy(survivorNPC.inventory.items.bandage_1, "first clean bandage preserved as survival reserve")
T.equal(survivorNPC.inventory.items.bandage_2, nil, "surplus bandage deposited")
T.equal(survivorNPC.inventory.items.dirty_rag, nil, "dirty bandage not treated as reserve and deposited")
T.equal(survivorNPC.inventory.items.loot_can, nil, "loot can deposited")
T.equal(survivorNPC.orderSpec and survivorNPC.orderSpec.kind, "follow",
    "returnAfterDeposit automatically sends courier back to follow player")
T.truthy(#radioNotices >= 1, "radio completion notice emitted on deposit")
T.equal(radioNotices[#radioNotices].kind, "COURIER_DEPOSIT_COMPLETE",
    "radio notice uses COURIER_DEPOSIT_COMPLETE event type")
T.truthy(string.find(radioNotices[#radioNotices].msg, "heading back to you", 1, true) ~= nil,
    "radio notice mentions round-trip return to player")

T.finish("pnc_courier_unified_home_deposit_smoke")
