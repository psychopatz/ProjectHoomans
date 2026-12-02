-- UnifiedWorkSystemV2 Phase W5 End-to-End Scale & Adversarial Conflict Smoke:
-- 50 abstract + 10 live colonists, 30 corpses (incl. named NPC + player),
-- split-chunk load/unload at <= 4/tick, WorldAgeHours time leaps (frozen wall clock),
-- player conflicts (burned corpse, chopped/replaced tree, built-over tile, plowed/blocked plot),
-- P1..P4 preemption, DISPOSE vs MOVE safety, and zero legacy Tasking providers.

local T = require "tests/support/test"

T.addPackagePaths()
T.addPackagePaths({
    { "ProjectHoomans", "common_lua" },
})

local clock = 50000 -- intentionally frozen during WorldAgeHours time leaps
local worldHours = 200.0
local serial = 0
local loadSquareFn = nil
local squares = {}
local corpsesBySquare = {}
local movedCorpses = {}
local disposedCorpses = {}
local spawnedBuilds = {}
local storageDeposits = {}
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

local function makeSquare(x, y, z, opts)
    opts = opts or {}
    local key = sqKey(x, y, z)
    local sq = {
        x = x, y = y, z = z, key = key,
        solid = opts.solid == true,
        tree = opts.tree,
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isSolid = function(self) return self.solid == true end,
        isSolidTrans = function() return false end,
        isFree = function(self) return not self.solid end,
        getTree = function(self) return self.tree end,
        transmitRemoveItemFromSquare = function(self, obj)
            removedTrees[#removedTrees + 1] = obj
            self.tree = nil
            return 1
        end,
        removeCorpse = function(self, body, isClient)
            disposedCorpses[#disposedCorpses + 1] = {
                body = body, isClient = isClient, key = key,
            }
            local list = corpsesBySquare[key] or {}
            for i = #list, 1, -1 do
                if list[i] == body then table.remove(list, i) end
            end
        end,
        AddSpecialObject = function(self, obj)
            spawnedBuilds[#spawnedBuilds + 1] = { square = self, obj = obj }
        end,
        RecalcProperties = function() end,
    }
    squares[key] = sq
    return sq
end

PsychopatzCore = {
    RuntimeRole = { AllowsServerCode = function() return true end },
    Events = { emit = function() end },
    Util = require "PsychopatzCore/Collections/PC_Util",
}

Events = {
    OnTick = { Add = function() end },
    LoadGridsquare = { Add = function(fn) loadSquareFn = fn end },
    OnInitGlobalModData = { Add = function() end },
}

SandboxVars = { HoursForCorpseRemoval = 216.0 }

-- Dedicated MP server: 0 local players
_G.getSpecificPlayer = nil
_G.getPlayerByOnlineID = nil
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
_G.IsoThumpable = {
    new = function(_, sq, sprite, north)
        return {
            square = sq, sprite = sprite, north = north,
            setName = function(self, name) self.name = name end,
            transmitCompleteItemToClients = function(self) self.transmitted = true end,
        }
    end,
}

-- Build 50 abstract + 10 live colonists (60 total)
local records = {}
local liveBodies = {}
for i = 1, 60 do
    local id = string.format("npc-%02d", i)
    local isLive = i <= 10
    records[id] = {
        id = id,
        name = "Colonist " .. tostring(i),
        alive = true,
        homeBaseId = "base-scale",
        x = 50 + (i % 10), y = 50 + math.floor(i / 10), z = 0,
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        jobPriorities = {
            CorpseHaul = 1,
            Farmer = 2,
            Lumber = 3,
            Constructor = 3,
            Fishing = 4,
        },
        runtime = {},
    }
    if isLive then
        liveBodies[id] = {
            id = "body:" .. id,
            getX = function() return records[id].x end,
            getY = function() return records[id].y end,
            getZ = function() return 0 end,
        }
    end
end

local bases = {
    ["base-scale"] = {
        id = "base-scale",
        colonyId = "col-1",
        factionId = "fac-1",
        baseZoneId = "zone:base-scale",
    },
}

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
    OrderSystem = { SetOrder = function() return true end },
    Registry = {
        Get = function(id) return records[tostring(id or "")] end,
        GetLiveZombie = function(id) return liveBodies[tostring(id or "")] end,
        ForEach = function(cb)
            for _, r in pairs(records) do cb(r) end
        end,
    },
    Skills = {
        GetLevel = function() return 3 end,
        CanLearn = function() return true end,
        AddXP = function() return true end,
    },
    BaseService = { Get = function(id) return bases[tostring(id or "")] end },
    SettlementRepository = {
        Load = function() end,
        MarkDirty = function() end,
        Save = function() end,
        State = { bases = bases, facilities = {} },
    },
    ColonyStorageService = {
        DepositProductionItems = function(storageId, items, _, orderId, reason)
            storageDeposits[#storageDeposits + 1] = {
                storageId = storageId, items = items, orderId = orderId, reason = reason,
            }
            return true
        end,
    },
    WorkInputService = {
        Commit = function(order)
            order.payload = order.payload or {}
            order.payload.input = order.payload.input or {}
            order.payload.input.committed = true
            return true
        end,
        Cancel = function() return true end,
        RequiresCollection = function() return false end,
    },
    WorkOutputService = {
        EnsureOutputEffect = function(target, op)
            target.outputEffect = { kind = op, state = "PENDING" }
            return target.outputEffect
        end,
        FlushAbstractDelivery = function(_, _, effect, items, opts)
            effect.state = "APPLIED"
            storageDeposits[#storageDeposits + 1] = {
                storageId = "auto", items = items, reason = opts and opts.reason or "output",
            }
            return true, "COMPLETED"
        end,
        ReleaseOutputCapacity = function() return true end,
    },
    BodyLifecycle = {
        Corpses = {
            ForEach = function(square, fn)
                for _, c in ipairs(corpsesBySquare[square and square.key or ""] or {}) do
                    fn(c)
                end
            end,
            Move = function(corpse, destSq, x, y, z)
                local oldKey = corpse._sqKey
                if oldKey and corpsesBySquare[oldKey] then
                    for i = #corpsesBySquare[oldKey], 1, -1 do
                        if corpsesBySquare[oldKey][i] == corpse then
                            table.remove(corpsesBySquare[oldKey], i)
                        end
                    end
                end
                corpsesBySquare[destSq.key] = corpsesBySquare[destSq.key] or {}
                corpsesBySquare[destSq.key][#corpsesBySquare[destSq.key] + 1] = corpse
                corpse._sqKey = destSq.key
                movedCorpses[#movedCorpses + 1] = {
                    token = corpse._data.PNC_CorpseHaulToken,
                    deathMarkerId = corpse._data.PNC_DeathMarkerID,
                    isPlayer = corpse._isPlayer == true,
                    x = x, y = y, z = z,
                }
                return true
            end,
        },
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
package.preload["PNC/Core/Needs/PNC_WorkFatigueGate"] = function()
    return { Check = function() return true end }
end
package.preload["PNC/Tasking/PNC_TaskExecutors"] = function() return {} end
package.preload["PNC/Needs/NeedFacilityTriggers/PNC_NeedFacilityTriggers"] = function() return {} end

local WorldClock = T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_WorldClock.lua")
WorldClock.SetTestWorldAgeHours(worldHours)
local Definitions = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
local Policy = T.load("ProjectHoomans", "shared", "PNC/Core/Production/WorkDefinition/PNC_WorkPolicy.lua")
local WorkRepository = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)
local Claims = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking_Claims.lua")
local Tasking = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_Tasking.lua")
local Priority = PNC.TaskPriority
local Effects = T.load("ProjectHoomans", "server", "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
local WorkZone = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkZoneService.lua")
local Blackboard = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkBlackboard.lua")
local Givers = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkGivers.lua")
local Work = T.load("ProjectHoomans", "server", "PNC/Production/PNC_WorkService.lua")
local WorkProvider = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_WorkTaskProvider.lua")
local CorpseService = T.load("ProjectHoomans", "server", "PNC/Tasking/PNC_CorpseHaulService.lua")

-- Register base zone for BuildingService TargetValid
local CoreZones = require "PsychopatzCore/World/PC_ZoneRegistry"
CoreZones.register({
    id = "zone:base-scale",
    ownerType = "colony", ownerId = "col-1", type = "base",
    geometry = { levels = { [0] = { rows = { [500] = { 490, 520 } } } } },
    revision = 1,
})

-- ---------------------------------------------------------------------------
-- 1. 60 Colonists (50 Abstract + 10 Live) Contending Over 30 Corpses Atomically
-- ---------------------------------------------------------------------------
-- Configure real source & destination regions on base-scale and populate 30
-- physical corpses so real CorpseHaul AssignTicket resolves valid drop points.
local srcRows, dstRows = {}, {}
for y = 100, 103 do srcRows[y] = { 100, 107 } end
for y = 200, 207 do dstRows[y] = { 200, 207 } end
bases["base-scale"].corpseHaul = {
    schemaVersion = 1,
    revision = 1,
    sourceRegion = { levels = { [0] = srcRows } },
    destinationRegion = { levels = { [0] = dstRows } },
}
for y = 200, 207 do
    for x = 200, 207 do
        makeSquare(x, y, 0)
    end
end

for i = 1, 30 do
    local cx = 100 + ((i - 1) % 8)
    local cy = 100 + math.floor((i - 1) / 8)
    local tok = string.format("tok-scale-%02d", i)
    local sq = makeSquare(cx, cy, 0)
    local md = {
        PNC_CorpseHaulVersion = 1,
        PNC_CorpseHaulToken = tok,
        PNC_DeathMarkerID = i == 29 and "death:named:bob" or nil,
    }
    local c = {
        x = cx, y = cy, z = 0, square = sq,
        getX = function(self) return self.x end,
        getY = function(self) return self.y end,
        getZ = function(self) return self.z end,
        getSquare = function(self) return self.square end,
        getModData = function() return md end,
        isAnimal = function() return false end,
        isPlayer = function() return i == 30 end,
    }
    corpsesBySquare[sq.key] = { c }
    Blackboard.RecordCorpseObserved("base-scale", {
        key = string.format("scale-corpse-%02d", i),
        x = cx, y = cy, z = 0,
        haulToken = tok,
        deathMarkerId = i == 29 and "death:named:bob" or nil,
        isPlayer = i == 30,
    })
end
T.equal(#Blackboard.GetKnownCorpses("base-scale"), 30,
    "30 corpses tracked in WorkBlackboard")

local uniqueClaimed = {}
local claimCount = 0
local section1OrderIds = {}
for i = 1, 60 do
    local npcId = string.format("npc-%02d", i)
    local cands = WorkProvider.GetCandidates(npcId)
    if #cands > 0 then
        local assign = WorkProvider.Assign(cands[1])
        if assign then
            T.equal(uniqueClaimed[cands[1].claimKey], nil,
                "zero double-claims across 60 workers for " .. tostring(cands[1].claimKey))
            uniqueClaimed[cands[1].claimKey] = npcId
            claimCount = claimCount + 1
            if assign.orderId then
                section1OrderIds[#section1OrderIds + 1] = assign.orderId
            end
        end
    end
end
T.equal(claimCount, 30, "exactly 30 of 60 workers atomically claim the 30 unique corpses")
-- Clean Section 1 durable orders, worker claims, and squares before Section 2
for i = 1, #section1OrderIds do
    WorkRepository.Remove(section1OrderIds[i])
end
Work.ClaimsByWorker = {}
Work.ClaimsByStation = {}
for i = 1, 60 do
    local rec = records[string.format("npc-%02d", i)]
    if rec and rec.runtime then rec.runtime.workOrderId = nil end
end
squares = {}
corpsesBySquare = {}
bases["base-scale"].corpseHaul = nil
Claims.Reset()

-- ---------------------------------------------------------------------------
-- 2. Split-Chunk Load/Unload + 4/tick Drain Budget across 28 MOVE + DISPOSE Corpses
-- ---------------------------------------------------------------------------
-- Queue 28 CORPSE_TRANSFER effects: sources in chunk 12:12 (96..103), dumps in chunk 25:25 (200..207)
local transferOrders = {}
for i = 1, 28 do
    local sx, sy = 96 + (i - 1) % 8, 96 + math.floor((i - 1) / 8)
    local dx, dy = 200 + (i - 1) % 8, 200 + math.floor((i - 1) / 8)
    local tok = string.format("tok-mv-%02d", i)
    local isNamed = i == 27
    local isPlayer = i == 28
    local ord = {
        id = string.format("work:mv-%02d", i),
        baseId = "base-scale",
        operation = "CORPSE_HAUL",
        status = "WORLD_EFFECT_PENDING",
        priority = 40, requiredWork = 100, progress = 100, revision = 1,
        payload = {
            haulToken = tok,
            deathMarkerId = isNamed and "death:colonist:maya" or nil,
            sourceX = sx, sourceY = sy, sourceZ = 0,
            dropX = dx, dropY = dy, dropZ = 0,
        },
        worldEffect = {
            id = "eff:mv:" .. tostring(i),
            kind = "CORPSE_TRANSFER",
            state = "PENDING",
            sourceX = sx, sourceY = sy, sourceZ = 0,
            destinationX = dx, destinationY = dy, destinationZ = 0,
            haulToken = tok,
            deathMarkerId = isNamed and "death:colonist:maya" or nil,
            isPlayer = isPlayer,
            createdWorldHours = worldHours,
        },
    }
    transferOrders[i] = ord
    WorkRepository.Put(ord)
end
Effects.RebuildIndex()

-- Phase A: Load ONLY source chunk (12:12) while destination chunk (25:25) stays unloaded!
for i = 1, 28 do
    local sx, sy = 96 + (i - 1) % 8, 96 + math.floor((i - 1) / 8)
    local sq = makeSquare(sx, sy, 0)
    local isNamed = i == 27
    local isPlayer = i == 28
    local c = {
        _sqKey = sq.key,
        _isPlayer = isPlayer,
        _data = {
            PNC_CorpseHaulVersion = 1,
            PNC_CorpseHaulToken = string.format("tok-mv-%02d", i),
            PNC_DeathMarkerID = isNamed and "death:colonist:maya" or nil,
        },
        getModData = function(s) return s._data end,
        transmitModData = function() end,
        isPlayer = function(s) return s._isPlayer == true end,
    }
    corpsesBySquare[sq.key] = { c }
    loadSquareFn(sq)
end

-- In default MOVE mode with unloaded destination, Pump must apply 0 and keep ALL 28 PENDING!
local splitApplied = Effects.Pump(clock)
T.equal(splitApplied, 0, "split-chunk MOVE applies 0 when destination chunk is unloaded")
for i = 1, 28 do
    T.equal(transferOrders[i].worldEffect.state, "PENDING",
        "split-chunk RETRY_WAIT never marks effect APPLIED for order " .. i)
end

-- Switch to DISPOSE mode for half the batch (first 10 ordinary corpses -> no dest chunk needed!),
-- while keeping named (#27) and player (#28) protected!
CorpseService.SetHaulMode("base-scale", "DISPOSE")
-- Mark chunk 12:12 dirty again and drain 3 ticks (<= 4 per tick -> max 12 visited, 0 protected disposed!)
Effects.MarkChunkDirty(96, 96)
local d1 = Effects.Pump(clock + 1)
local d2 = Effects.Pump(clock + 2)
local d3 = Effects.Pump(clock + 3)
T.truthy(d1 <= 4 and d2 <= 4 and d3 <= 4, "chunk drain strictly obeys <= 4 effects/tick budget")
T.equal(d1 + d2 + d3, 12, "3 ticks in DISPOSE mode dispose 12 ordinary zombies without destination chunk")
for _, disp in ipairs(disposedCorpses) do
    T.equal(disp.isClient, false, "DISPOSE uses removeCorpse(corpse, false) for MP broadcast")
    T.equal(disp.body._data.PNC_DeathMarkerID, nil, "HARD SAFETY: no named NPC corpse ever disposed")
    T.equal(disp.body._isPlayer, false, "HARD SAFETY: no player corpse ever disposed")
end

-- Now load destination chunk (25:25) and switch back to MOVE -> remaining 16 (incl. named + player) drain at <= 4/tick!
CorpseService.SetHaulMode("base-scale", "MOVE")
for i = 1, 28 do
    local dx, dy = 200 + (i - 1) % 8, 200 + math.floor((i - 1) / 8)
    local dsq = makeSquare(dx, dy, 0)
    loadSquareFn(dsq)
end
local totalMovedDrained = 0
for tick = 1, 10 do
    local a = Effects.Pump(clock + 10 + tick)
    T.truthy(a <= 4, "MOVE chunk drain tick " .. tick .. " respects <= 4/tick")
    totalMovedDrained = totalMovedDrained + a
    if Effects.Runtime.dirtyChunkCount == 0 then break end
end
T.equal(totalMovedDrained, 16, "all remaining 16 corpses (including named NPC & player) moved")
for i = 1, 28 do
    T.equal(transferOrders[i].worldEffect, nil,
        "all 28 resolved CORPSE_TRANSFER effects pruned from ModData")
end

-- Verify named NPC & player corpses were MOVED cleanly
local sawNamedMoved, sawPlayerMoved = false, false
for _, m in ipairs(movedCorpses) do
    if m.deathMarkerId == "death:colonist:maya" then sawNamedMoved = true end
    if m.isPlayer == true then sawPlayerMoved = true end
end
T.equal(sawNamedMoved, true, "named NPC corpse moved intact to dump")
T.equal(sawPlayerMoved, true, "player corpse moved intact to dump")

-- ---------------------------------------------------------------------------
-- 3. WorldAgeHours Time Leap (Frozen Wall Clock) + Decay Expiry
-- ---------------------------------------------------------------------------
Work.CompletionHandlers["CRAFT"] = function()
    return true
end
local abstractCraft = {
    id = "work:leap-craft", baseId = "base-scale", colonyId = "col-1", factionId = "fac-1",
    operation = "CRAFT", status = "WORKING", workerId = "npc-15",
    executionMode = "ABSTRACT", requiredWork = 250, progress = 0,
    lastAbstractAt = clock, lastAbstractHours = worldHours,
    revision = 1, createdAt = clock,
}
WorkRepository.Put(abstractCraft)
Work.ClaimsByWorker["npc-15"] = abstractCraft.id

-- Leap +2.0 in-game hours with wall clock STILL frozen at 50000ms!
worldHours = worldHours + 2.0
WorldClock.SetTestWorldAgeHours(worldHours)
Work.Internal.ProcessOrder(abstractCraft, clock)
T.equal(abstractCraft.status, "COMPLETED",
    "2.0h WorldAgeHours time leap completes 250-work abstract order with frozen wall clock")

-- Decay expiry (+220h leap) drops stale corpse transfer
local staleCorpse = {
    id = "work:stale-decay", baseId = "base-scale", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100, revision = 1,
    payload = { haulToken = "tok-stale", sourceX = 700, sourceY = 700, sourceZ = 0, dropX = 710, dropY = 710, dropZ = 0 },
    worldEffect = {
        id = "eff:stale", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 700, sourceY = 700, sourceZ = 0, destinationX = 710, destinationY = 710, destinationZ = 0,
        haulToken = "tok-stale", createdWorldHours = worldHours,
    },
}
WorkRepository.Put(staleCorpse)
worldHours = worldHours + 220.0
WorldClock.SetTestWorldAgeHours(worldHours)
Effects.RebuildIndex()
Effects.Reconcile(clock, nil, 4, true)
T.equal(staleCorpse.status, "CANCELLED", "stale corpse transfer decays via WorldAgeHours")
T.equal(staleCorpse.worldEffect, nil, "decayed corpse effect pruned from ModData")

-- ---------------------------------------------------------------------------
-- 4. Player-Conflict Resolution Across All 4 Domains
-- ---------------------------------------------------------------------------
-- 4a. Burned corpse (source loaded, corpse missing in DISPOSE mode -> TERMINAL_DROP)
CorpseService.SetHaulMode("base-scale", "DISPOSE")
makeSquare(600, 600, 0) -- empty square (player burned corpse)
local burnedOrder = {
    id = "work:burned", baseId = "base-scale", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100, revision = 1,
    payload = { haulToken = "tok-burned", sourceX = 600, sourceY = 600, sourceZ = 0, dropX = 610, dropY = 610, dropZ = 0 },
    worldEffect = {
        id = "eff:burned", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 600, sourceY = 600, sourceZ = 0, destinationX = 610, destinationY = 610, destinationZ = 0,
        haulToken = "tok-burned", createdWorldHours = worldHours,
    },
}
WorkRepository.Put(burnedOrder)
Effects.RebuildIndex()
Effects.Reconcile(clock, nil, 4, true)
T.equal(burnedOrder.status, "CANCELLED", "player-burned corpse terminates cleanly")
T.equal(burnedOrder.worldEffect, nil, "burned corpse effect pruned")

-- 4b. Chopped tree (player already removed tree -> idempotent APPLIED; replaced tree -> CONFLICT)
PNC.LumberService = {
    Data = { trees = {} }, Runtime = { claims = {} },
    Internal = {
        Now = function() return clock end, MarkDirty = function() end,
        Integer = function(v) return math.floor(tonumber(v) or 0) end,
        ZoneContains = function() return true end,
        ZoneBounds = function() return { minX = 0, maxX = 10, minY = 0, maxY = 10, minZ = 0 } end,
        EnsureZoneRuntime = function() end,
    },
}
PNC.LumberWorkAdapter = { Internal = { Service = PNC.LumberService, WorldEffects = Effects } }
T.load("ProjectHoomans", "server", "PNC/Lumber/LumberService/PNC_LumberService_Trees_Access.lua")
T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberWorkAdapter_WorldEffects.lua")

makeSquare(620, 620, 0) -- tree already chopped by player
local choppedTree = {
    key = "620:620:0", x = 620, y = 620, z = 0, status = "DEPLETED", signature = "4:3",
    worldEffect = { id = "tree:chopped", kind = "TREE_REMOVE", state = "PENDING", x = 620, y = 620, z = 0, signature = "4:3" },
}
makeSquare(621, 621, 0, { tree = { getSize = function() return 1 end, getLogYield = function() return 1 end } })
local replacedTree = {
    key = "621:621:0", x = 621, y = 621, z = 0, status = "DEPLETED", signature = "4:3",
    worldEffect = { id = "tree:replaced", kind = "TREE_REMOVE", state = "PENDING", x = 621, y = 621, z = 0, signature = "4:3" },
}
PNC.LumberService.Data.trees["620:620:0"] = choppedTree
PNC.LumberService.Data.trees["621:621:0"] = replacedTree
Effects.RebuildIndex()
local treeRes = Effects.Reconcile(clock, nil, 4, true)
T.equal(treeRes, 1, "player-chopped tree resolves idempotently as APPLIED")
T.equal(choppedTree.worldEffect, nil, "chopped tree effect pruned")
T.equal(replacedTree.status, "INVALID", "player-replaced tree marks INVALID conflict")
T.equal(replacedTree.worldEffect, nil, "replaced tree conflict pruned")

-- 4c. Built-over tile (BUILD_OBJECT_SPAWN -> TERMINAL_DROP + 100% material refund)
PNC.BuildRecipeCatalog = {
    Get = function() return { objectInfoName = "Crate", sprite = "carpentry_01_16", xpAwards = {} } end,
}
package.preload["PNC/Core/Settlement/PNC_BuildingFootprint"] = function()
    return { FromObjectInfo = function(_, _, x, y, z) return { { x = x, y = y, z = z } } end, AllInside = function() return true end }
end
package.preload["PNC/Core/Settlement/PNC_BuildingQueueCollision"] = function()
    return { FootprintForBlueprint = function() return {} end, Find = function() return nil end }
end
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Context.lua")
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Placement.lua")
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Lifecycle.lua")

local blockedBuild = {
    id = "work:built-over", baseId = "base-scale", workerId = "npc-01",
    operation = "BUILD_OBJECT", status = "WORKING", requiredWork = 100, progress = 100, revision = 1,
    payload = {
        storageId = "stor-scale",
        materialRequirements = { { fullType = "Base.Plank", amount = 8 } },
        blueprint = { objectInfoName = "Crate", sprite = "carpentry_01_16", x = 500, y = 500, z = 0 },
    },
}
WorkRepository.Put(blockedBuild)
PNC.BuildingServiceInternal.Complete(blockedBuild)
makeSquare(500, 500, 0, { solid = true }) -- player built over tile!
local depBeforeBuild = #storageDeposits
Effects.RebuildIndex()
Effects.Reconcile(clock, nil, 4, true)
T.equal(blockedBuild.status, "CANCELLED", "built-over tile cancels build cleanly")
T.equal(blockedBuild.worldEffect, nil, "built-over effect pruned")
T.equal(storageDeposits[depBeforeBuild + 1].items[1].quantity, 8,
    "built-over conflict refunds 100% materials")

-- 4d. Plowed plot (already plowed by player -> idempotent APPLIED + bundled seed) & blocked plot -> seed refund
local sfPlants = {}
SFarmingSystem = {
    instance = {
        getLuaObjectAt = function(_, x, y, z) return sfPlants[sqKey(x, y, z)] end,
        plow = function(_, sq)
            sfPlants[sq.key] = { state = "plow", seed = function(s, c) s.state = "seeded"; s.typeOfSeed = c end, water = function(s) s.waterLvl = 100 end, saveData = function() end }
            return sfPlants[sq.key]
        end,
    },
}
PNC.Farming = {
    SCHEMA_VERSION = 1, NormalizeCrop = function(c) return c end,
    NormalizePolicy = function() return { autoPlow = true, autoPlant = true, autoWater = true, autoHarvest = true } end,
    ZoneInfo = function(a)
        local b = a.bounds or a.region or a
        return true, nil, { minX = b.minX, maxX = b.maxX, minY = b.minY, maxY = b.maxY, z = b.z or 0 }
    end,
}
PNC.FarmingCatalog = { Get = function() return { typeOfSeed = "Cabbages", seedTypes = { "Base.CabbageSeed" } } end }
PNC.PZFarmingAdapter = { FindSeed = function() return "s1" end, FindWater = function() return { item = {} } end, CanPlowSquare = function(sq) return not sq:isSolid() end }
PNC.SupplyInventory = { RemoveCoreItemIds = function() return true end }
PNC.FarmingService = { Internal = {} }
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Zones.lua")
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Snapshots.lua")
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_AbstractTicks.lua")

local conflictFarm = PNC.FarmingService.CreateZone({
    id = "farm:conflict", baseId = "base-scale", minX = 650, maxX = 651, minY = 650, maxY = 650, z = 0, desiredCrop = "Cabbages",
})
PNC.FarmingService.TickAbstract(records["npc-01"], nil, conflictFarm) -- queues FARM_PLOW (650,650)
PNC.FarmingService.TickAbstract(records["npc-01"], nil, conflictFarm) -- queues FARM_PLOW (651,650)
-- Player already plowed (650,650), and built solid wall on (651,650)!
makeSquare(650, 650, 0)
sfPlants[sqKey(650, 650, 0)] = { state = "plow", seed = function(s, c) s.state = "seeded"; s.typeOfSeed = c end, water = function(s) s.waterLvl = 100 end, saveData = function() end }
makeSquare(651, 650, 0, { solid = true })
local depBeforeFarm = #storageDeposits
Effects.RebuildIndex()
local farmApplied = Effects.Reconcile(clock, nil, 4, true)
T.equal(farmApplied, 1, "already-plowed plot applies idempotently with bundled seed")
T.equal(sfPlants[sqKey(650, 650, 0)].state, "seeded", "already-plowed plot receives bundled seed")
T.equal(#conflictFarm.worldEffects, 0, "both applied and blocked FARM_PLOW effects pruned")
T.equal(storageDeposits[depBeforeFarm + 1].reason, "farm_plow_conflict_refund",
    "blocked farm plot refunds bundled seed")

-- ---------------------------------------------------------------------------
-- 5. P1..P4 Preemption Verification + Zero Legacy Duplicate Providers
-- ---------------------------------------------------------------------------
local p3Active = { taskId = "work:p3", precedence = "HIGH_WORK", workPriority = 3, urgency = 0.9, phase = "WORKING" }
local p1Challenger = { taskId = "work:p1", precedence = "NORMAL_WORK", workPriority = 1, urgency = 0.2 }
local canPreempt, preemptWhy = Priority.CanPreempt(p3Active, p1Challenger)
T.equal(canPreempt, true, "P1 preempts P3 across autonomous colony work bands")
T.equal(preemptWhy, "HIGHER_WORK_PRIORITY", "preemption reports HIGHER_WORK_PRIORITY")

T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberExecutor.lua")
T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingExecutor.lua")
T.equal(PNC.Tasking.Providers.farming, nil, "0 legacy farming Tasking provider")
T.equal(PNC.Tasking.Providers.lumber, nil, "0 legacy lumber Tasking provider")
T.equal(PNC.Tasking.Providers.fishing, nil, "0 legacy fishing Tasking provider")

WorldClock.SetTestWorldAgeHours(nil)
T.finish("pnc_unified_work_v2_scale_smoke")
