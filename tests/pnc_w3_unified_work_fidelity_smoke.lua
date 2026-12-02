local T = require "tests/support/test"

T.addPackagePaths()
T.addPackagePaths({
    { "ProjectHoomans", "common_lua" },
})

local clock = 10000
local worldHours = 50.0
local serial = 0
local squares = {}
local corpsesBySquare = {}
local removedCorpses = {}
local movedCorpses = {}
local storageDeposits = {}
local spawnedObjects = {}
local xpAwards = {}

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
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isSolid = function(self) return self.solid == true end,
        isSolidTrans = function() return false end,
        isFree = function(self) return not self.solid end,
        removeCorpse = function(self, body, isClient)
            removedCorpses[#removedCorpses + 1] = {
                body = body, isClient = isClient, key = key,
            }
            local list = corpsesBySquare[key] or {}
            for i = #list, 1, -1 do
                if list[i] == body then table.remove(list, i) end
            end
        end,
        AddSpecialObject = function(self, obj)
            spawnedObjects[#spawnedObjects + 1] = { square = self, obj = obj }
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
    LoadGridsquare = { Add = function() end },
    OnInitGlobalModData = { Add = function() end },
}

SandboxVars = {
    HoursForCorpseRemoval = 216.0,
}

-- Dedicated MP server environment: NO local players!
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

local records = {
    ["npc-1"] = {
        id = "npc-1",
        alive = true,
        x = 10, y = 10, z = 0,
        affiliation = { factionID = "fac-1", communityID = "col-1" },
        runtime = {},
    },
}

local bases = {
    ["base-1"] = {
        id = "base-1",
        colonyId = "col-1",
        factionId = "fac-1",
        baseZoneId = "zone:base-1",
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
    Registry = {
        Get = function(id) return records[tostring(id or "")] end,
        GetLiveZombie = function() return nil end,
        ForEach = function(cb)
            for _, r in pairs(records) do cb(r) end
        end,
    },
    Skills = {
        GetLevel = function() return 4 end,
        CanLearn = function() return true end,
        AddXP = function(rec, skillId, amount)
            xpAwards[#xpAwards + 1] = { npc = rec.id, skill = skillId, amount = amount }
            return true
        end,
    },
    BaseService = {
        Get = function(id) return bases[tostring(id or "")] end,
    },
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

local Definitions = T.load("ProjectHoomans", "shared",
    "PNC/Core/Production/WorkDefinition/PNC_WorkDefinitions.lua")
local WorkRepository = T.load("ProjectHoomans", "server",
    "PNC/Production/PNC_WorkRepository.lua")
WorkRepository.Import(nil)
local WorldEffects = T.load("ProjectHoomans", "server",
    "PNC/Production/WorldEffects/PNC_WorldEffectService.lua")
local Work = T.load("ProjectHoomans", "server",
    "PNC/Production/PNC_WorkService.lua")
local Runner = T.load("ProjectHoomans", "server",
    "PNC/Production/WorkService/PNC_WorkToilRunner.lua")

-- ---------------------------------------------------------------------------
-- 1. Compiled WorkScenario/Defs/Colony.lua wired into WorkDefinitions & WorkToilRunner
-- ---------------------------------------------------------------------------
for _, op in ipairs({ "FARMING", "LUMBER", "FISHING", "CORPSE_HAUL" }) do
    local def = Definitions.GetWorkDef(op)
    T.truthy(def ~= nil, "compiled WorkDef loaded for " .. op)
    T.equal(def.executionPolicy, "HYBRID", op .. " executionPolicy is HYBRID from Colony.lua")
    T.equal(def.usesFatigueGate, true, op .. " usesFatigueGate is true from Colony.lua")
    T.equal(Runner.ResolveWorkDef(op), def, "WorkToilRunner resolves compiled WorkDef for " .. op)
end

-- ---------------------------------------------------------------------------
-- 2. WorkToilRunner Live <-> Abstract Mid-Job Handoff Without Double-Accounting
-- ---------------------------------------------------------------------------
for _, op in ipairs({ "FARMING", "LUMBER", "FISHING", "CORPSE_HAUL" }) do
    local commits = 0
    local handoffOrder = {
        id = "order:handoff:" .. op,
        operation = op,
        workerId = "npc-1",
        executionMode = "LIVE",
        requiredWork = 100,
        progress = 0,
    }
    local adapter = {
        ensureTools = function() return true end,
        approachTarget = function() return "arrived" end,
        workTarget = function(ord)
            ord.stepProgress = (tonumber(ord.stepProgress) or 0) + 0.5
            ord.progress = math.min(100, (tonumber(ord.progress) or 0) + 50)
            if ord.stepProgress >= 1 then return "commit", "WORK_DONE" end
            return true, "HALF_DONE"
        end,
        commitMutation = function()
            commits = commits + 1
            return "completed", "MUTATED_ONCE"
        end,
    }
    -- Step 1 in LIVE mode: completes 50%
    local ok1 = Runner.RunToilStep(handoffOrder, { npcId = "npc-1", executionMode = "LIVE" }, adapter)
    T.equal(ok1, true, op .. " LIVE first half succeeds")
    T.equal(handoffOrder.progress, 50, op .. " reaches 50% in LIVE mode")
    T.equal(handoffOrder.workDefId, Definitions.GetWorkDef(op).id, op .. " stamps workDefId")
    T.equal(commits, 0, op .. " has not committed yet at 50%")

    -- Switch LIVE -> ABSTRACT mid-job!
    handoffOrder.executionMode = "ABSTRACT"
    local ok2 = Runner.RunToilStep(handoffOrder, { npcId = "npc-1", executionMode = "ABSTRACT" }, adapter)
    T.equal(ok2, true, op .. " ABSTRACT second half succeeds")
    T.equal(handoffOrder.progress, 100, op .. " completes to 100% seamlessly in ABSTRACT mode")
    T.equal(commits, 1, op .. " commits mutation EXACTLY ONCE across LIVE->ABSTRACT handoff")
end

-- ---------------------------------------------------------------------------
-- 3. Farming Fidelity: Real SFarmingSystem, Vanilla Yield Math, FARM_PLOW, Caps & Dead Cleanup
-- ---------------------------------------------------------------------------
local sfPlants = {}
local removedPlants = 0
SFarmingSystem = {
    instance = {
        getLuaObjectAt = function(_, x, y, z)
            return sfPlants[sqKey(x, y, z)]
        end,
        plow = function(_, sq)
            local k = sq.key
            local p = {
                state = "plow", waterLvl = 0, nbOfGrow = 0,
                hasVegetable = false, hasSeed = false,
                nextGrowing = 20.0,
                seed = function(self, cropType)
                    self.state = "seeded"
                    self.typeOfSeed = cropType
                end,
                water = function(self) self.waterLvl = 100 end,
                cureMildew = function(self) self.mildewLvl = 0 end,
                canHarvest = function(self) return self.hasVegetable == true end,
                saveData = function(self) self.saved = true end,
            }
            sfPlants[k] = p
            return p
        end,
        removePlant = function(_, plant)
            for k, v in pairs(sfPlants) do
                if v == plant then
                    sfPlants[k] = nil
                    removedPlants = removedPlants + 1
                end
            end
        end,
    },
}

farming_vegetableconf = {
    props = {
        Cabbages = { minVeg = 3, maxVeg = 5, maxVegAutorized = 6, seedPerVeg = 2, seedName = "Base.CabbageSeed" },
    },
    getVegetablesNumber = function() return 4 end,
}

PNC.Farming = {
    SCHEMA_VERSION = 1,
    NormalizeCrop = function(c) return c and string.lower(c) or "cabbages" end,
    NormalizePolicy = function(p)
        p = p or {}
        return {
            autoPlow = p.autoPlow ~= false,
            autoPlant = p.autoPlant ~= false,
            autoWater = p.autoWater ~= false,
            autoHarvest = p.autoHarvest ~= false,
        }
    end,
    ZoneInfo = function(args)
        local minX = args.minX or (args.bounds and args.bounds.minX) or 0
        local maxX = args.maxX or (args.bounds and args.bounds.maxX) or minX
        local minY = args.minY or (args.bounds and args.bounds.minY) or 0
        local maxY = args.maxY or (args.bounds and args.bounds.maxY) or minY
        local z = args.z or (args.bounds and args.bounds.minZ) or 0
        return true, nil, { minX = minX, maxX = maxX, minY = minY, maxY = maxY, z = z }
    end,
}
PNC.FarmingCatalog = {
    Get = function()
        return {
            typeOfSeed = "Cabbages",
            vegetableName = "Base.Cabbage",
            seedTypes = { "Base.CabbageSeed" },
            minVeg = 3, maxVeg = 5, seedPerVeg = 2,
        }
    end,
}
PNC.PZFarmingAdapter = {
    FindSeed = function() return "seed-item-1" end,
    FindWater = function() return { item = {} } end,
    CanPlowSquare = function(sq) return sq ~= nil and not sq:isSolid() end,
    InspectZone = function() return { available = false } end,
    InspectPlot = function() return { available = false } end,
}
PNC.SupplyInventory = { RemoveCoreItemIds = function() return true end }

PNC.FarmingService = { Internal = {} }
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Zones.lua")
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Snapshots.lua")
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_AbstractTicks.lua")

-- gos_farming.bin safety: >144 tiles/zone rejected!
local hugeZone, hugeReason = PNC.FarmingService.CreateZone({
    id = "farm:too-big", baseId = "base-1",
    minX = 0, maxX = 12, minY = 0, maxY = 12, z = 0, -- 13x13 = 169 > 144!
    desiredCrop = "cabbages",
})
T.equal(hugeZone, nil, "farming zone exceeding 144 tiles rejected")
T.equal(hugeReason, "FARM_ZONE_TILE_CAP_EXCEEDED", "reports FARM_ZONE_TILE_CAP_EXCEEDED")

-- Create valid 2x1 unloaded farm zone (zero shadow abstractTiles!)
local farmZone = PNC.FarmingService.CreateZone({
    id = "farm:real", baseId = "base-1",
    minX = 200, maxX = 201, minY = 200, maxY = 200, z = 0,
    desiredCrop = "cabbages",
})
T.truthy(farmZone, "valid 2-tile farm zone created")
T.equal(farmZone.abstractTiles, nil, "no shadow abstractTiles array created")

-- Tile (200,200,0): unloaded grass/dirt -> emits FARM_PLOW with bundled seed+water
local okPlow = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
T.equal(okPlow, true, "unloaded grass tile emits FARM_PLOW")
T.equal(#farmZone.worldEffects, 1, "1 FARM_PLOW WorldEffect queued")
T.equal(farmZone.worldEffects[1].seedConsumed, true, "bundled seed recorded on FARM_PLOW")

-- Advance 5 game hours, then load square (200,200,0) -> plows, seeds, waters, applies 5h catch-up, prunes!
worldHours = 55.0
WorldClock.SetTestWorldAgeHours(worldHours)
makeSquare(200, 200, 0)
WorldEffects.RebuildIndex()
local farmApplied = WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(farmApplied, 1, "FARM_PLOW applies cleanly when chunk loads")
T.equal(#farmZone.worldEffects, 0, "applied FARM_PLOW pruned from ModData")
local plowedPlant = sfPlants[sqKey(200, 200, 0)]
T.truthy(plowedPlant, "real SFarmingSystem:plow created SPlantGlobalObject")
T.equal(plowedPlant.state, "seeded", "bundled seed applied on chunk load")
T.equal(plowedPlant.waterLvl, 100, "bundled water applied on chunk load")
T.near(plowedPlant.nextGrowing, 15.0, 1e-6, "5h elapsed WorldAgeHours catch-up applied")

-- Unloaded CURE + HARVEST (with vanilla getVegetablesNumber=4 & seedPerVeg=2 -> 4 Cabbage + 8 Seeds!)
plowedPlant.mildewLvl = 25
squares[sqKey(200, 200, 0)] = nil -- unload chunk again!
local okCure, _, cureOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
T.equal(okCure, true, "unloaded CURE succeeds directly on SPlantGlobalObject")
T.equal(cureOp, "CURED", "reports CURED")
T.equal(plowedPlant.mildewLvl, 0, "mildew cured on SPlantGlobalObject")

plowedPlant.hasVegetable = true
plowedPlant.hasSeed = true
local beforeDeposits = #storageDeposits
local okHarv, _, harvOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
T.equal(okHarv, true, "unloaded HARVEST succeeds directly on SPlantGlobalObject")
T.equal(harvOp, "HARVESTED", "reports HARVESTED")
local lastDeposit = storageDeposits[beforeDeposits + 1]
T.equal(lastDeposit.items[1].fullType, "Base.Cabbage", "harvested vegetable matches catalog")
T.equal(lastDeposit.items[1].quantity, 4, "uses vanilla getVegetablesNumber (4)")
T.equal(lastDeposit.items[2].fullType, "Base.CabbageSeed", "harvested seeds included")
T.equal(lastDeposit.items[2].quantity, 8, "uses vanilla seedPerVeg (4 * 2 = 8)")

-- Dead plot cleanup on tile (201,200,0)
sfPlants[sqKey(201, 200, 0)] = { state = "rotten", health = 0 }
local okDead, _, deadOp = PNC.FarmingService.TickAbstract(records["npc-1"], nil, farmZone)
T.equal(okDead, true, "dead plot cleanup succeeds")
T.equal(deadOp, "CLEANED_DEAD_PLOT", "reports CLEANED_DEAD_PLOT")
T.equal(sfPlants[sqKey(201, 200, 0)], nil, "dead SPlantGlobalObject removed via system:removePlant")

-- ---------------------------------------------------------------------------
-- 4. CorpseHaul Fidelity: Auto-Retarget Dump, Decay Expiry, Opt-In DISPOSE Safety
-- ---------------------------------------------------------------------------
local CorpseService = T.load("ProjectHoomans", "server",
    "PNC/Tasking/PNC_CorpseHaulService.lua")

-- 4a. Auto-retarget when dump tile (300,300,0) is occupied -> retargets to (301,300,0)
local dumpRegion = { levels = { [0] = { rows = { [300] = { 300, 301 } } } } }
local srcSq = makeSquare(290, 290, 0)
local occDumpSq = makeSquare(300, 300, 0)
local freeDumpSq = makeSquare(301, 300, 0)

-- Put an unrelated corpse on (300,300,0) so it's occupied!
corpsesBySquare[occDumpSq.key] = {
    { _sqKey = occDumpSq.key, _data = {}, getModData = function(s) return s._data end },
}
local haulCorpse = {
    _sqKey = srcSq.key,
    _data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok-retarget" },
    getModData = function(s) return s._data end,
    transmitModData = function() end,
}
corpsesBySquare[srcSq.key] = { haulCorpse }

local retargetOrder = {
    id = "work:retarget", baseId = "base-1", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
    payload = {
        haulToken = "tok-retarget",
        sourceX = 290, sourceY = 290, sourceZ = 0,
        dropX = 300, dropY = 300, dropZ = 0,
        destinationRegion = dumpRegion,
    },
    worldEffect = {
        id = "eff:retarget", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 290, sourceY = 290, sourceZ = 0,
        destinationX = 300, destinationY = 300, destinationZ = 0,
        haulToken = "tok-retarget", createdWorldHours = worldHours,
    },
}
WorkRepository.Put(retargetOrder)
WorldEffects.RebuildIndex()
local retargetApplied = WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(retargetApplied, 1, "auto-retarget moves corpse despite occupied initial dump tile")
T.equal(movedCorpses[#movedCorpses].x, 301, "corpse moved to alternate free dump tile (301,300,0)")

-- 4b. HoursForCorpseRemoval decay expiry -> TERMINAL_DROP (CORPSE_DECAYED)
local decayOrder = {
    id = "work:decay", baseId = "base-1", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
    revision = 1,
    payload = {
        haulToken = "tok-decay",
        sourceX = 500, sourceY = 500, sourceZ = 0,
        dropX = 510, dropY = 510, dropZ = 0,
    },
    worldEffect = {
        id = "eff:decay", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 500, sourceY = 500, sourceZ = 0,
        destinationX = 510, destinationY = 510, destinationZ = 0,
        haulToken = "tok-decay", createdWorldHours = worldHours - 220.0, -- > 216h!
    },
}
WorkRepository.Put(decayOrder)
WorldEffects.RebuildIndex()
WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(decayOrder.worldEffect, nil, "decayed corpse transfer pruned from ModData")
T.equal(decayOrder.status, "CANCELLED", "decayed corpse order cancelled cleanly")

-- 4c. Opt-in DISPOSE mode: removes ordinary zombie, HARD-PROTECTS named NPC & player corpses!
CorpseService.SetHaulMode("base-1", "DISPOSE")
T.equal(CorpseService.GetHaulMode("base-1"), "DISPOSE", "DISPOSE mode enabled for base-1")

local dispSrc = makeSquare(320, 320, 0)
local ordZombie = {
    _sqKey = dispSrc.key,
    _data = { PNC_CorpseHaulVersion = 1, PNC_CorpseHaulToken = "tok-zed" },
    getModData = function(s) return s._data end,
    transmitModData = function() end,
    isPlayer = function() return false end,
}
corpsesBySquare[dispSrc.key] = { ordZombie }
local zedOrder = {
    id = "work:dispose-zed", baseId = "base-1", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
    payload = {
        haulToken = "tok-zed",
        sourceX = 320, sourceY = 320, sourceZ = 0,
        dropX = 999, dropY = 999, dropZ = 0, -- destination NOT even loaded!
    },
    worldEffect = {
        id = "eff:dispose-zed", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 320, sourceY = 320, sourceZ = 0,
        destinationX = 999, destinationY = 999, destinationZ = 0,
        haulToken = "tok-zed", createdWorldHours = worldHours,
    },
}
WorkRepository.Put(zedOrder)
WorldEffects.RebuildIndex()
local dispApplied = WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(dispApplied, 1, "DISPOSE mode completes ordinary zombie without destination chunk")
T.equal(#removedCorpses, 1, "ordinary zombie removed via source:removeCorpse(corpse, false)")
T.equal(removedCorpses[1].isClient, false, "removeCorpse passes isClient=false for dedicated server MP broadcast")

-- Named NPC corpse (PNC_DeathMarkerID) MUST NEVER be disposed — must MOVE!
local npcSrc = makeSquare(330, 330, 0)
local npcDst = makeSquare(335, 335, 0)
local namedNpcCorpse = {
    _sqKey = npcSrc.key,
    _data = {
        PNC_CorpseHaulVersion = 1,
        PNC_CorpseHaulToken = "tok-named",
        PNC_DeathMarkerID = "death:colonist:alice",
    },
    getModData = function(s) return s._data end,
    transmitModData = function() end,
    isPlayer = function() return false end,
}
corpsesBySquare[npcSrc.key] = { namedNpcCorpse }
local namedOrder = {
    id = "work:named-npc", baseId = "base-1", operation = "CORPSE_HAUL",
    status = "WORLD_EFFECT_PENDING", priority = 40, requiredWork = 100, progress = 100,
    payload = {
        haulToken = "tok-named",
        deathMarkerId = "death:colonist:alice",
        sourceX = 330, sourceY = 330, sourceZ = 0,
        dropX = 335, dropY = 335, dropZ = 0,
    },
    worldEffect = {
        id = "eff:named-npc", kind = "CORPSE_TRANSFER", state = "PENDING",
        sourceX = 330, sourceY = 330, sourceZ = 0,
        destinationX = 335, destinationY = 335, destinationZ = 0,
        haulToken = "tok-named", deathMarkerId = "death:colonist:alice",
        createdWorldHours = worldHours,
    },
}
WorkRepository.Put(namedOrder)
WorldEffects.RebuildIndex()
local namedApplied = WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(namedApplied, 1, "named NPC corpse completes via MOVE even in DISPOSE mode")
T.equal(#removedCorpses, 1, "HARD SAFETY: named NPC corpse was NEVER passed to removeCorpse!")
T.equal(movedCorpses[#movedCorpses].deathMarkerId, "death:colonist:alice",
    "named NPC corpse was safely MOVED instead of disposed")

-- Player corpse check
T.equal(CorpseService.IsProtectedCorpse({ isPlayer = function() return true end }, {}), true,
    "HARD SAFETY: player corpse is always protected from auto-dispose")
CorpseService.SetHaulMode("base-1", "MOVE")

-- ---------------------------------------------------------------------------
-- 5. Dedicated MP Construction Fidelity (BUILD_OBJECT_SPAWN + Conflict Refund)
-- ---------------------------------------------------------------------------
PNC.BuildRecipeCatalog = {
    Get = function()
        return {
            objectInfoName = "WoodenCrate",
            sprite = "carpentry_01_16",
            xpAwards = { { skillId = "Woodwork", amount = 15 } },
        }
    end,
}
package.preload["PNC/Core/Settlement/PNC_BuildingFootprint"] = function()
    return {
        FromObjectInfo = function(_, _, x, y, z) return { { x = x, y = y, z = z } } end,
        AllInside = function() return true end,
    }
end
package.preload["PNC/Core/Settlement/PNC_BuildingQueueCollision"] = function()
    return { FootprintForBlueprint = function() return {} end, Find = function() return nil end }
end
local CoreZones = require "PsychopatzCore/World/PC_ZoneRegistry"
CoreZones.register({
    id = "zone:base-1",
    ownerType = "colony",
    ownerId = "col-1",
    type = "base",
    geometry = { levels = { [0] = { rows = { [410] = { 400, 430 }, [420] = { 400, 430 } } } } },
    revision = 1,
})

T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Context.lua")
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Placement.lua")
T.load("ProjectHoomans", "server", "PNC/Production/BuildingService/PNC_BuildingService_Lifecycle.lua")

-- Unloaded dedicated-MP abstract build (NO requesterOnlineID, NO getSpecificPlayer(0))
local buildOrder = {
    id = "work:build-mp-1",
    baseId = "base-1",
    workerId = "npc-1",
    operation = "BUILD_OBJECT",
    status = "WORKING",
    requiredWork = 100,
    progress = 100,
    payload = {
        storageId = "storage-1",
        materialRequirements = { { fullType = "Base.Plank", amount = 4 } },
        blueprint = {
            objectInfoName = "WoodenCrate",
            sprite = "carpentry_01_16",
            x = 410, y = 410, z = 0, north = true,
        },
    },
}
WorkRepository.Put(buildOrder)
local compOk, compState = PNC.BuildingServiceInternal.Complete(buildOrder)
T.equal(compOk, true, "dedicated MP unloaded build completes abstract phase without local player")
T.equal(compState, "WORLD_EFFECT_PENDING", "enqueues BUILD_OBJECT_SPAWN WorldEffect")
T.equal(buildOrder.payload.input.committed, true, "materials committed immediately")
T.equal(#xpAwards, 1, "build XP awarded immediately")
T.equal(buildOrder.worldEffect.kind, "BUILD_OBJECT_SPAWN", "WorldEffect kind is BUILD_OBJECT_SPAWN")

-- Load square (410,410,0) on dedicated MP server -> spawns IsoThumpable server-authoritatively!
makeSquare(410, 410, 0)
WorldEffects.RebuildIndex()
local buildApplied = WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(buildApplied, 1, "BUILD_OBJECT_SPAWN applies on chunk load without local player")
T.equal(#spawnedObjects, 1, "IsoThumpable spawned directly on server")
T.equal(spawnedObjects[1].obj.transmitted, true, "spawned object transmitted to MP clients")
T.equal(buildOrder.worldEffect, nil, "BUILD_OBJECT_SPAWN pruned from ModData after apply")

-- Player-conflict tile (solid wall built by player before chunk load) -> TERMINAL_DROP + full refund!
local conflictOrder = {
    id = "work:build-conflict",
    baseId = "base-1",
    workerId = "npc-1",
    operation = "BUILD_OBJECT",
    status = "WORKING",
    requiredWork = 100,
    progress = 100,
    revision = 1,
    payload = {
        storageId = "storage-1",
        materialRequirements = { { fullType = "Base.Plank", amount = 6 } },
        blueprint = {
            objectInfoName = "WoodenCrate",
            sprite = "carpentry_01_16",
            x = 420, y = 420, z = 0, north = true,
        },
    },
}
WorkRepository.Put(conflictOrder)
PNC.BuildingServiceInternal.Complete(conflictOrder)
makeSquare(420, 420, 0, { solid = true }) -- player built over tile!
WorldEffects.RebuildIndex()
local preRefundCount = #storageDeposits
WorldEffects.Reconcile(clock, nil, 4, true)
T.equal(conflictOrder.worldEffect, nil, "conflict BUILD_OBJECT_SPAWN pruned from ModData")
T.equal(conflictOrder.status, "CANCELLED", "conflicted build order cancelled")
local refund = storageDeposits[preRefundCount + 1]
T.truthy(refund, "conflicted build refunded materials to ColonyStorageService")
T.equal(refund.items[1].fullType, "Base.Plank", "refunded exact material type")
T.equal(refund.items[1].quantity, 6, "refunded 100% of committed materials")

-- ---------------------------------------------------------------------------
-- 6. Zero Legacy Duplicate Tasking Providers
-- ---------------------------------------------------------------------------
PNC.Tasking = { Providers = { work = {} }, Commands = {} }
T.load("ProjectHoomans", "server", "PNC/Farming/FarmingService/PNC_FarmingService_Provider.lua")
T.load("ProjectHoomans", "server", "PNC/Lumber/PNC_LumberExecutor.lua")
T.load("ProjectHoomans", "server", "PNC/Fishing/PNC_FishingExecutor.lua")
T.equal(PNC.Tasking.Providers.farming, nil, "legacy farming provider is retired")
T.equal(PNC.Tasking.Providers.lumber, nil, "legacy lumber provider is retired")
T.equal(PNC.Tasking.Providers.fishing, nil, "legacy fishing provider is retired")

WorldClock.SetTestWorldAgeHours(nil)
T.finish("pnc_w3_unified_work_fidelity_smoke")
