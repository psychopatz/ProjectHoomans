-- Smoke test for unified Base Zone interior slot spreading, modular Room Zones
-- (living_room, dining_room, and custom room variants), RimWorld-style sleepable
-- object designations (communal / owned bedroom + mood boost / hospital), and
-- BaseZoneActivityService resource acquisition.

local T = require "tests/support/test"
T.addPackagePaths()

local function rect(x1, y1, x2, y2, z)
    local rows = {}
    for y = y1, y2 do rows[y] = { x1, x2 } end
    return { levels = { [z or 0] = { rows = rows } } }
end

local now = 10000
PNC = {
    Core = {
        Now = function() return now end,
        Distance = function(x1, y1, x2, y2)
            local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
            local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
            return math.sqrt(dx * dx + dy * dy)
        end,
        DeepCopy = function(v)
            if type(v) ~= "table" then return v end
            local out = {}
            for k, item in pairs(v) do out[k] = PNC.Core.DeepCopy(item) end
            return out
        end,
    },
    EventTypes = { BASE_ZONE_CHANGED = "PNC_BASE_ZONE_CHANGED" },
}

local Zones = require "PsychopatzCore/World/PC_ZoneRegistry"
require "PsychopatzCore/World/PC_GridRegion"

local RoomDefs = T.load("ProjectHoomans", "shared",
    "PNC/Core/Settlement/PNC_RoomZoneDefinitions.lua")
local SlotAnalyzer = T.load("ProjectHoomans", "shared",
    "PNC/Core/Settlement/PNC_InteriorSlotAnalyzer.lua")

-- 1. InteriorSlotAnalyzer spreads colonists away from edges
local baseRegion = rect(10, 10, 20, 20, 0)
local slots = SlotAnalyzer.AnalyzeRegion(baseRegion, { cacheKey = "base_zone:b1", revision = 1 })
T.truthy(#slots >= 4, "base zone produces multiple ranked interior slots")
T.truthy(slots[1].x > 10 and slots[1].x < 20 and slots[1].y > 10 and slots[1].y < 20,
    "top interior slot sits strictly inside the perimeter, not on the edge")

local slotA = SlotAnalyzer.PickSlotForNPC(baseRegion, "npc-alpha", { cacheKey = "base_zone:b1", revision = 1 })
local slotB = SlotAnalyzer.PickSlotForNPC(baseRegion, "npc-beta", { cacheKey = "base_zone:b1", revision = 1 })
T.truthy(slotA and slotB, "each colonist receives a valid interior slot")
T.truthy(slotA.x ~= slotB.x or slotA.y ~= slotB.y,
    "distinct colonists spread to different interior slots")

-- 2. Modular RoomZoneDefinitions + RoomZoneService
T.truthy(RoomDefs.Get("living_room"), "living_room registered by default")
T.truthy(RoomDefs.Get("dining_room"), "dining_room registered by default")
RoomDefs.Register({
    id = "study_room",
    order = 16,
    titleFallback = "Study",
    capabilities = { "recreation" },
    detectorIds = { "seat" },
})
T.truthy(RoomDefs.Get("study_room"), "future room variant registers declaratively")

local base = {
    id = "b1",
    colonyId = "col-1",
    factionId = "fac-1",
    baseZoneId = "base_zone_b1",
    roomZoneIds = {},
    objectDesignations = {},
    revision = 1,
}
Zones.register({
    schemaVersion = 1,
    id = base.baseZoneId,
    ownerType = "projecthoomans.base",
    ownerId = base.id,
    type = "base",
    subtype = "territory",
    geometry = baseRegion,
})

local records = {
    ["npc-1"] = { id = "npc-1", name = "Zack", alive = true, x = 15, y = 15, z = 0, moods = {} },
    ["npc-2"] = { id = "npc-2", name = "Heidi", alive = true, x = 15, y = 15, z = 0, moods = {} },
    ["npc-3"] = { id = "npc-3", name = "Bridgette", alive = true, x = 15, y = 15, z = 0,
        health = { bleeding = true, injurySeverity = 0.6 } },
}
local moodDeltas = {}
PNC.Mood = {
    Adjust = function(rec, stat, delta)
        moodDeltas[rec.id] = moodDeltas[rec.id] or {}
        moodDeltas[rec.id][stat] = (moodDeltas[rec.id][stat] or 0) + delta
    end,
}
PNC.Registry = {
    Get = function(id) return records[tostring(id)] end,
    GetLiveZombie = function() return nil end,
}
PNC.SettlementRepository = {
    State = { bases = { b1 = base } },
    MarkDirty = function() end,
}
PNC.BaseValidationService = {
    CanUse = function() return true end,
}
PNC.BaseService = {
    Get = function(id) return id == "b1" and base or nil end,
}

local RoomSvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_RoomZoneService.lua")
local DesigSvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_ObjectDesignationService.lua")
local ActivitySvc = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_BaseZoneActivityService.lua")

-- Room zone outside base is rejected
local badRoom = RoomSvc.SetZone({}, {
    baseId = "b1", roomType = "living_room", region = rect(1, 1, 4, 4, 0),
})
T.equal(badRoom.ok, false, "room zone outside base is rejected")
T.equal(badRoom.reason, "ROOM_OUTSIDE_BASE", "rejection reason is ROOM_OUTSIDE_BASE")

-- Valid living_room and dining_room inside base
local okLiving = RoomSvc.SetZone({}, {
    baseId = "b1", roomType = "living_room", region = rect(11, 11, 14, 14, 0),
})
T.equal(okLiving.ok, true, "living_room inside base succeeds")
local okDining = RoomSvc.SetZone({}, {
    baseId = "b1", roomType = "dining_room", region = rect(16, 11, 19, 14, 0),
})
T.equal(okDining.ok, true, "dining_room inside base succeeds")

-- 3. RimWorld-style sleepable object designations + mood boost
local bedOwnedKey = "bed:24:24:0"
local bedHospitalKey = "bed:26:24:0"
local bedCommunalKey = "bed:28:24:0"

T.equal(DesigSvc.GetRole(base, bedCommunalKey), "bedroom", "unset bed defaults to communal bedroom")
T.equal(DesigSvc.GetOwner(base, bedCommunalKey), nil, "unset bed has no owner")

local rOwn = DesigSvc.SetDesignation({}, {
    baseId = "b1", resourceKey = bedOwnedKey, role = "bedroom", ownerNpcId = "npc-1", x = 12, y = 12, z = 0,
})
T.equal(rOwn.ok, true, "assign bedroom owner succeeds")
T.equal(DesigSvc.GetOwner(base, bedOwnedKey), "npc-1", "bed owned by npc-1")

local rHosp = DesigSvc.SetDesignation({}, {
    baseId = "b1", resourceKey = bedHospitalKey, role = "hospital", x = 13, y = 12, z = 0,
})
T.equal(rHosp.ok, true, "assign hospital bed succeeds")
T.equal(DesigSvc.IsHospitalBed(base, bedHospitalKey), true, "hospital bed flagged")

local boosted = DesigSvc.ApplyOwnedBedMoodBoost(records["npc-1"], base, bedOwnedKey, true)
T.equal(boosted, true, "owned bed applies mood boost to owner")
T.truthy((moodDeltas["npc-1"].unhappiness or 0) < 0, "unhappiness decreases on owned bed")
T.equal(DesigSvc.ApplyOwnedBedMoodBoost(records["npc-2"], base, bedOwnedKey, true), false,
    "non-owner does not receive owned bed mood boost")

-- 4. Unified BaseZoneActivityService selection (Sleep, Living, Dining)
local reservedKeys = {}
local resSeq = 0
PNC.FacilityReservations = {
    ByResource = reservedKeys,
    IsResourceAvailable = function(res)
        return not reservedKeys[res.resourceKey]
    end,
    ReserveResource = function(_, res, npcId)
        resSeq = resSeq + 1
        reservedKeys[res.resourceKey] = npcId
        return true, { id = "res-" .. tostring(resSeq) }
    end,
}
PNC.FacilityInteractionTargets = {
    ResolveResource = function(res)
        return { {
            x = res.x, y = res.y, z = res.z or 0,
            validSpot = true,
            sleepSurface = res.sleepSurface,
            sceneId = res.sleepSurface and "facility.sleep.bed" or "facility.living.sit",
        } }
    end,
}
PNC.FacilityResources = {
    GetRegionScan = function(cacheKey)
        if cacheKey == "room:b1:living_room" then
            return { resources = {
                { resourceKey = "seat:living:1", resourceKind = "seating_surface", x = 12.5, y = 12.5, z = 0 },
            } }
        elseif cacheKey == "room:b1:dining_room" then
            return { resources = {
                { resourceKey = "seat:dining:plain", resourceKind = "seating_surface", x = 16.5, y = 12.5, z = 0 },
                { resourceKey = "seat:dining:table", resourceKind = "seating_surface", x = 18.5, y = 12.5, z = 0, hasAdjacentTable = true },
            } }
        end
        return { resources = {
            { resourceKey = bedOwnedKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 12.5, y = 12.5, z = 0 },
            { resourceKey = bedHospitalKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 13.5, y = 12.5, z = 0 },
            { resourceKey = bedCommunalKey, resourceKind = "sleep_surface", sleepSurface = "bed", x = 14.5, y = 12.5, z = 0 },
            { resourceKey = "seat:base:1", resourceKind = "seating_surface", x = 15.5, y = 15.5, z = 0 },
        } }
    end,
    IsValidSleepTarget = function() return true end,
}

-- Healthy owner gets their owned bed
local sleepOwner = ActivitySvc.AcquireSleep(records["npc-1"], base, { abstract = true })
T.truthy(sleepOwner and sleepOwner.ok, "owner acquires sleep")
T.equal(sleepOwner.resourceKey, bedOwnedKey, "owner chooses their own designated bed")
T.equal(sleepOwner.ownedBed, true, "ownedBed flag set")

-- Healthy non-owner never steals owned bed or hospital bed; takes communal bed
local sleepOther = ActivitySvc.AcquireSleep(records["npc-2"], base, { abstract = true })
T.truthy(sleepOther and sleepOther.ok, "non-owner acquires sleep")
T.equal(sleepOther.resourceKey, bedCommunalKey, "healthy non-owner gets communal bed, skips hospital/owned")

-- Injured colonist gets hospital bed first
local sleepInjured = ActivitySvc.AcquireSleep(records["npc-3"], base, { abstract = true })
T.truthy(sleepInjured and sleepInjured.ok, "injured colonist acquires sleep")
T.equal(sleepInjured.resourceKey, bedHospitalKey, "injured colonist prioritizes hospital bed")
T.equal(sleepInjured.sleepVariant, "HOME_HOSPITAL", "hospital sleep variant tagged")

-- Living prefers Living Room zone seat over general base seat
local livingRes = ActivitySvc.AcquireLiving(records["npc-1"], base, { abstract = true })
T.truthy(livingRes and livingRes.ok, "living seat acquired")
T.equal(livingRes.resourceKey, "seat:living:1", "living prioritizes Living Room zone seat")
T.equal(livingRes.roomType, "living_room", "roomType preserved for routine scoring")

-- Dining prefers Dining Room table-adjacent seat even if slightly farther
local diningRes = ActivitySvc.AcquireDining(records["npc-2"], base, { abstract = true })
T.truthy(diningRes and diningRes.ok, "dining seat acquired")
T.equal(diningRes.resourceKey, "seat:dining:table", "dining prioritizes table-adjacent seat in Dining Room")

-- Base shrink clips room zones automatically
local shrunkRegion = rect(10, 10, 15, 20, 0)
Zones.updateGeometry(base.baseZoneId, shrunkRegion, Zones.get(base.baseZoneId).revision)
RoomSvc.ClipToBase(base)
T.equal(RoomSvc.GetZone(base, "dining_room"), nil, "dining_room outside shrunk base is clipped/removed")
T.truthy(RoomSvc.GetZone(base, "living_room"), "living_room inside shrunk base survives")

-- 5. Shelter analysis (open_air, partial_shelter, enclosed_indoor)
local function makeCell(indoorFn)
    return {
        getGridSquare = function(_, x, y, z)
            local ind = indoorFn(x, y, z)
            return {
                getX = function() return x end,
                getY = function() return y end,
                getZ = function() return z end,
                getRoom = function() return ind and {} or nil end,
                isOutside = function() return not ind end,
            }
        end,
    }
end

local shelterOpen = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 14, 14, 0), {
    cell = makeCell(function() return false end),
})
T.equal(shelterOpen.state, "open_air", "all-outdoor base classifies as open_air")

local shelterPartial = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 15, 14, 0), {
    cell = makeCell(function(x) return x <= 11 end),
})
T.equal(shelterPartial.state, "partial_shelter", "mixed indoor/yard base classifies as partial_shelter")

local shelterIndoor = SlotAnalyzer.AnalyzeShelter(rect(10, 10, 14, 14, 0), {
    cell = makeCell(function(x) return x <= 13 end),
})
T.equal(shelterIndoor.state, "enclosed_indoor", "mostly-indoor base with porch edge classifies as enclosed_indoor")

-- 6. PruneOutsideBase removes designations left outside a shrunk base
local pruneBedKey = "bed:38:24:0"
local rOut = DesigSvc.SetDesignation({}, {
    baseId = "b1", resourceKey = pruneBedKey, role = "hospital",
    x = 12, y = 12, z = 0,
    footprintTiles = { { x = 12, y = 12, z = 0 }, { x = 13, y = 12, z = 0 } },
})
T.equal(rOut.ok, true, "bed inside shrunk base can be designated")
local tinyRegion = rect(10, 10, 12, 12, 0)
Zones.updateGeometry(base.baseZoneId, tinyRegion, Zones.get(base.baseZoneId).revision)
local pruned = DesigSvc.PruneOutsideBase(base)
T.truthy(pruned >= 1, "shrinking base prunes designations whose footprint extends outside")
T.equal(DesigSvc.Get(base, pruneBedKey), nil, "pruned hospital bed designation is removed")

-- 7. Multi-tile bed context menu at real world coords (10722, 10188, 0) with local gridX/gridY
package.preload["ISUI/ISContextMenu"] = function()
    local M = {}
    function M:getNew()
        local sub = { options = {}, submenus = {} }
        function sub:addOption(name, target, fn)
            local opt = { name = name, target = target, fn = fn }
            self.options[#self.options + 1] = opt
            return opt
        end
        function sub:addSubMenu(opt, child)
            self.submenus[opt.name] = child
        end
        return sub
    end
    ISContextMenu = M
    return M
end
package.preload["PsychopatzCore/World/PsychopatzSquareRules"] = function()
    return {
        ClassifySleepSurface = function(obj) return obj and obj._bedKind or nil end,
        DescribeSleepSurface = function(sq, obj)
            return {
                object = obj,
                x = sq:getX() + 0.5,
                y = sq:getY() + 0.5,
                z = sq:getZ(),
                gridX = obj._gridX,
                gridY = obj._gridY,
                gridWidth = obj._gridW,
                gridHeight = obj._gridH,
            }
        end,
    }
end
local GridRegion = require "PsychopatzCore/World/PC_GridRegion"
local bedBaseRegion = rect(10718, 10186, 10726, 10194, 0)
PNC.ColonyManagementContext = {
    GetOwnedSettlement = function()
        return {
            id = "b-real",
            factionId = "fac-1",
            geometry = { region = bedBaseRegion },
            objectDesignations = {},
        }
    end,
    ContainsSquare = function(settlement, sq)
        return GridRegion.containsPoint(settlement.geometry.region, sq:getX(), sq:getY(), sq:getZ()) == true
    end,
}
PNC.Network = {
    ClientState = {
        colonyManagement = {
            people = { { id = "npc-1", name = "Zack", alive = true } },
        },
    },
}
local DesigCtx = T.load("ProjectHoomans", "client",
    "PNC/UI/Context/PNC_WorldObjectDesignationContext.lua")

local function makeContextMock()
    local ctx = { options = {}, submenus = {} }
    function ctx:addOption(name, target, fn)
        local opt = { name = name, target = target, fn = fn }
        self.options[#self.options + 1] = opt
        return opt
    end
    function ctx:addSubMenu(opt, child)
        self.submenus[opt.name] = child
    end
    return ctx
end

local bedSqInside = {
    getX = function() return 10722 end,
    getY = function() return 10188 end,
    getZ = function() return 0 end,
}
local bedObjInside = {
    _bedKind = "bed", _gridX = 0, _gridY = 1, _gridW = 1, _gridH = 2,
    getSquare = function() return bedSqInside end,
}
local ctxInside = makeContextMock()
local addedInside = DesigCtx.Add(ctxInside, { bedObjInside }, bedSqInside)
T.equal(addedInside, true, "multi-tile bed fully inside base shows Bed Assignment context menu")
T.truthy(#ctxInside.options == 1 and string.find(ctxInside.options[1].name, "Bed Assignment", 1, true),
    "Bed Assignment root option added")

local bedSqHalfOut = {
    getX = function() return 10726 end,
    getY = function() return 10188 end,
    getZ = function() return 0 end,
}
local bedObjHalfOut = {
    _bedKind = "bed", _gridX = 0, _gridY = 0, _gridW = 2, _gridH = 1,
    getSquare = function() return bedSqHalfOut end,
}
local ctxHalfOut = makeContextMock()
local addedHalfOut = DesigCtx.Add(ctxHalfOut, { bedObjHalfOut }, bedSqHalfOut)
T.equal(addedHalfOut, false, "multi-tile bed extending outside base does not show Bed Assignment")

-- 8. Base Setup immersion beats (open_air -> walls_added & room_designated)
local firedBeats = {}
PNC.Semantics = {
    DialogueBeats = {
        BuildWorldThread = function(anchor, partner, spec)
            return { anchor = anchor, partner = partner, spec = spec }
        end,
        StartThread = function(plan)
            firedBeats[#firedBeats + 1] = plan.spec.openRole
            return "thread-" .. tostring(#firedBeats), true
        end,
    },
}
PNC.Const = { PRESENCE_LIVE = "live" }
PNC.Registry.Records = {
    ["npc-1"] = { id = "npc-1", alive = true, presenceState = "live", affiliation = { communityID = "col-1" } },
    ["npc-2"] = { id = "npc-2", alive = true, presenceState = "live", affiliation = { communityID = "col-1" } },
}
local BaseBeats = T.load("ProjectHoomans", "server",
    "PNC/Semantics/Beats/PNC_SemanticBeats_BaseSetup.lua")
local b1Ok = BaseBeats.OnBaseCreated({ baseId = "b1", colonyId = "col-1", shelterState = "open_air" }, 100000)
T.equal(b1Ok, true, "open_air base creation triggers base setup beat")
T.equal(firedBeats[1], "open_air_open", "open_air beat uses open_air_open role")
local b2Ok = BaseBeats.OnBaseZoneChanged({
    baseId = "b1", colonyId = "col-1",
    previousShelterState = "open_air", shelterState = "enclosed_indoor",
}, 160000)
T.equal(b2Ok, true, "expanding open_air base into indoor shelter triggers walls_added beat")
T.equal(firedBeats[2], "walls_added_open", "walls_added beat uses walls_added_open role")
local b3Ok = BaseBeats.OnBaseZoneChanged({
    baseId = "b1", colonyId = "col-1", roomType = "living_room",
}, 160000)
T.equal(b3Ok, true, "designating a room zone triggers room_designated beat")
T.equal(firedBeats[3], "room_designated_open", "room_designated beat uses room_designated_open role")

-- 9. Shared bed quality (goodBed > averageBed > badBed > floor) & occupant eviction
local stoppedNpcs = {}
local releasedIds = {}
PNC.FacilityJobs = {
    Stop = function(rec, reason)
        stoppedNpcs[#stoppedNpcs + 1] = { id = rec.id, reason = reason }
        return true
    end,
}
PNC.FacilityReservations = {
    ByID = {
        ["res-sleep-1"] = { id = "res-sleep-1", npcId = "npc-1", resourceKey = "bed:30:30:0" },
        ["res-sleep-2"] = { id = "res-sleep-2", npcId = "npc-2", resourceKey = "bed:30:30:0" },
    },
    ByResource = { ["bed:30:30:0"] = "res-sleep-1" },
    ByResourceSlot = { ["bed:30:30:0:slot2"] = "res-sleep-2" },
    Release = function(id)
        releasedIds[#releasedIds + 1] = id
        PNC.FacilityReservations.ByID[id] = nil
        return true
    end,
}
Zones.updateGeometry(base.baseZoneId, rect(10, 10, 20, 20, 0), Zones.get(base.baseZoneId).revision)
local activeUsers = DesigSvc.GetActiveUsers("bed:30:30:0")
T.equal(#activeUsers, 2, "GetActiveUsers finds both single and multi-slot occupants")

-- Switching to Hospital evicts healthy sleepers cleanly
local evRes = DesigSvc.SetDesignation({}, {
    baseId = "b1", resourceKey = "bed:30:30:0", role = "hospital", x = 15, y = 15, z = 0,
})
T.equal(evRes.ok, true, "switching occupied bed to hospital succeeds")
T.equal(evRes.details.evictedCount, 2, "both healthy sleepers evicted when bed becomes hospital")
T.equal(#stoppedNpcs, 2, "FacilityJobs.Stop called for both evicted sleepers")
T.equal(#releasedIds, 2, "FacilityReservations.Release called for both evicted sleepers")

-- Verify shared bed quality profile hierarchy (goodBed > averageBed > badBed > floor)
PNC.FacilityResources = { Register = function() end }
local Det = T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_FacilityResources_Detectors.lua")
local qGood = Det.GetBedQualityProfile("goodBed", "bed")
local qAvg = Det.GetBedQualityProfile("averageBed", "bed")
local qBad = Det.GetBedQualityProfile("badBed", "bed")
local qFloor = Det.GetBedQualityProfile("floor", "floor")
T.truthy(qGood.multiplier > qAvg.multiplier and qAvg.multiplier > qBad.multiplier and qBad.multiplier > qFloor.multiplier,
    "bed quality recovery multipliers strictly order good > average > bad > floor")
T.truthy(qGood.unhappiness < 0 and qFloor.unhappiness > qBad.unhappiness,
    "good bed improves mood while floor sleep has the worst discomfort penalty")

-- 10. Wall-safe, room-matched sleep approach & RetrySleepApproach
local bedroomRoom = { name = "kidsbedroom" }
local hallwayRoom = { name = "hallway" }
local function makeSquare(x, y, z, opts)
    opts = opts or {}
    return {
        getX = function() return x end,
        getY = function() return y end,
        getZ = function() return z end,
        isFree = function() return opts.free ~= false end,
        isOutside = function() return opts.outside == true end,
        getRoom = function() return opts.room end,
        isBlockedTo = function(_, other)
            if not other then return false end
            local ox, oy = other:getX(), other:getY()
            if opts.blockedTo and opts.blockedTo[tostring(ox) .. ":" .. tostring(oy)] then
                return true
            end
            return false
        end,
    }
end

-- Mirror Glenda's bedroom: 1x2 bed at (10722, 10187..10188),
-- N (10722,10186) is outside wall, W (10721,10187..10188) is hallway behind wall,
-- E (10723,10187) is nightstand (blocked), E (10723,10188) & S (10722,10189) are open bedroom floor.
local worldSquares = {
    ["10722:10187:0"] = makeSquare(10722, 10187, 0, {
        free = false, room = bedroomRoom,
        blockedTo = { ["10722:10186"] = true, ["10721:10187"] = true },
    }),
    ["10722:10188:0"] = makeSquare(10722, 10188, 0, {
        free = false, room = bedroomRoom,
        blockedTo = { ["10721:10188"] = true },
    }),
    ["10722:10186:0"] = makeSquare(10722, 10186, 0, { free = true, outside = true, room = nil }),
    ["10721:10187:0"] = makeSquare(10721, 10187, 0, { free = true, room = hallwayRoom }),
    ["10721:10188:0"] = makeSquare(10721, 10188, 0, { free = true, room = hallwayRoom }),
    ["10723:10187:0"] = makeSquare(10723, 10187, 0, { free = false, room = bedroomRoom }),
    ["10723:10188:0"] = makeSquare(10723, 10188, 0, { free = true, room = bedroomRoom }),
    ["10722:10189:0"] = makeSquare(10722, 10189, 0, { free = true, room = bedroomRoom }),
}

package.loaded["PsychopatzCore/World/PsychopatzSquareRules"] = {
    GetSquare = function(x, y, z)
        return worldSquares[tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))]
    end,
    FindBed = function(sq)
        if sq and sq:getX() == 10722 and (sq:getY() == 10187 or sq:getY() == 10188) then
            return { _bed = true }
        end
        return nil
    end,
    ClassifySleepSurface = function(obj) return obj and obj._bed and "bed" or nil end,
    DescribeSleepSurface = function(sq, obj)
        return {
            object = obj,
            x = 10722.5, y = 10188.0, z = 0,
            facing = "S", axis = "y",
            gridX = 0, gridY = (sq:getY() == 10187) and 0 or 1,
            gridWidth = 1, gridHeight = 2,
        }
    end,
}

PNC.FacilityInteractionTargets = {
    Internal = {
        isApproachSquare = function(sq) return sq ~= nil and sq:isFree(false) == true end,
    },
    Register = function() end,
    RegisterResource = function(_, fn) PNC._testBedResolver = fn end,
}
T.load("ProjectHoomans", "server", "PNC/Settlement/PNC_InteractionTargetResolver_Sleep.lua")

local glendaChar = {
    getX = function() return 10723.4 end,
    getY = function() return 10188.6 end,
}
local bedTargets = PNC._testBedResolver({
    resourceKey = "bed:21445:20376:0",
    resourceKind = "sleep_surface",
    sleepSurface = "bed",
    detectorId = "bed",
    originX = 10722, originY = 10188, originZ = 0,
    x = 10722.5, y = 10188.0, z = 0,
    gridX = 0, gridY = 1, gridWidth = 1, gridHeight = 2,
}, { abstract = false, character = glendaChar })

T.truthy(bedTargets and #bedTargets >= 1, "wall-adjacent bed resolves valid same-room targets")
local primaryTarget = bedTargets[1]
T.equal(primaryTarget.x, 10723.5, "nearest open same-room side x selected (not wall/nightstand)")
T.equal(primaryTarget.y, 10188.5, "nearest open same-room side y selected")
T.truthy(primaryTarget.approachCandidates and #primaryTarget.approachCandidates == 2,
    "all 2 valid same-room open sides preserved as approachCandidates")

-- Verify RetrySleepApproach pivots to the second open side when the first is blocked
T.load("ProjectHoomans", "shared",
    "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Approach.lua")
local sleepRec = {
    id = "npc-glenda",
    runtime = { pathing = { phase = "blocked" } },
}
local sleepOrder = { x = 10723.5, y = 10188.5, z = 0, approachKey = "10723:10188:0" }
local sleepRt = {
    capability = "sleep",
    sleepSurface = "bed",
    positioned = false,
    approachIndex = 1,
    approachCandidates = primaryTarget.approachCandidates,
    failedApproaches = {},
}
local retried = PNC.FacilityJobsBehaviorInternal.RetrySleepApproach(
    sleepRec, nil, sleepOrder, sleepRt)
T.equal(retried, true, "RetrySleepApproach succeeds while fallback side exists")
T.equal(sleepOrder.x, 10722.5, "RetrySleepApproach pivots to fallback south side x")
T.equal(sleepOrder.y, 10189.5, "RetrySleepApproach pivots to fallback south side y")
T.equal(sleepRt.approachIndex, 2, "approachIndex advances to 2")

-- 11. Single vs double bed capacity, lateral double-bed offsets, dynamic height & orientation
T.equal(#bedTargets, 1, "1x2 single bed resolves capacity=1 (never 2)")
T.truthy(primaryTarget.interactionZ and primaryTarget.interactionZ > 0.30 and primaryTarget.interactionZ < 0.45,
    "bed with missing Surface property falls back to mattress height (~32px / 96)")

-- 2x2 double bed with explicit getSurfaceOffsetNoTable() = 28 -> lateral side-by-side slots
local doubleBedObj = {
    _bed = true,
    getSurfaceOffsetNoTable = function() return 28 end,
}
package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].FindBed = function() return doubleBedObj end
package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].DescribeSleepSurface = function(sq, obj)
    return {
        object = obj,
        x = 10723.0, y = 10188.0, z = 0,
        facing = "S", axis = "y",
        gridX = 0, gridY = 0,
        gridWidth = 2, gridHeight = 2,
    }
end
local doubleTargets = PNC._testBedResolver({
    resourceKey = "bed:double:1",
    resourceKind = "sleep_surface",
    sleepSurface = "bed",
    detectorId = "bed",
    originX = 10722, originY = 10187, originZ = 0,
    x = 10723.0, y = 10188.0, z = 0,
    gridX = 0, gridY = 0, gridWidth = 2, gridHeight = 2,
}, { abstract = true })
T.equal(#doubleTargets, 2, "2x2 double bed resolves capacity=2")
T.truthy(doubleTargets[1].interactionX ~= doubleTargets[2].interactionX
    and doubleTargets[1].interactionY == doubleTargets[2].interactionY,
    "2x2 double bed offsets sleepers laterally side-by-side instead of head-to-foot")
T.truthy(math.abs(doubleTargets[1].interactionZ - (29 / 96)) < 0.001,
    "dynamic surface offset reads getSurfaceOffsetNoTable() / 96")

-- Axis-validated SleepDirection
IsoDirections = { N = "DIR_N", S = "DIR_S", E = "DIR_E", W = "DIR_W" }
T.load("ProjectHoomans", "shared",
    "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Helpers.lua")
local alignedDir = PNC.FacilityJobsBehaviorInternal.SleepDirection({
    sleepFacing = "E", sleepGridWidth = 1, sleepGridHeight = 2,
})
T.equal(alignedDir, "DIR_S", "1x2 bed clamps lateral facing E to lengthwise S")

-- ForceCompleteSleepWake relocates via shared materialization resolver and restores collidability & integer Z
T.load("ProjectHoomans", "shared",
    "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Surfaces_Sleep.lua")
T.load("ProjectHoomans", "shared",
    "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_SleepPlacement.lua")
T.load("ProjectHoomans", "shared",
    "PNC/Core/Facilities/FacilityJobsBehavior/PNC_FacilityJobsBehavior_Lifecycle_SleepWake.lua")

local collidableState = false
local bodyX, bodyY, bodyZ = 10722.5, 10188.0, 0.34
local fakeZombie = {
    getX = function() return bodyX end,
    getY = function() return bodyY end,
    getZ = function() return bodyZ end,
    setZ = function(_, v) bodyZ = v end,
    setCollidable = function(_, v) collidableState = v end,
    setOnBed = function() end,
    setBed = function() end,
}
PNC.LiveBodyControl = {
    SetAuthoritativePosition = function(_, x, y, z)
        bodyX, bodyY, bodyZ = x, y, z
        return true
    end,
}
-- Force bedside squares to fail ValidateSleepSquare while the materialization target (10724,10190,0) is free
package.loaded["PsychopatzCore/World/PsychopatzSquareRules"].GetSquare = function(x, y)
    if math.floor(tonumber(x) or 0) == 10724 and math.floor(tonumber(y) or 0) == 10190 then
        return { isFree = function() return true end, isSolid = function() return false end }
    end
    return { isFree = function() return false end, isSolid = function() return true end }
end
PNC.TraversalQuery = {
    FindNearestMaterializationSquare = function()
        return 10724.5, 10190.5, 0
    end,
}
PNC.FacilityJobsBehaviorInternal.LiveSleepObject = function() return nil end
PNC.FacilityJobsBehaviorInternal.State = function(rec) return rec.runtime.facilityActivity end
local finishCalled = false
PNC.FacilityJobsBehaviorInternal.Finish = function() finishCalled = true; return true end
local stuckRec = {
    id = "npc-glenda-stuck", x = 10722.5, y = 10188.0, z = 0.34,
    orderSpec = { kind = "facility_activity", capability = "sleep", x = 10722.5, y = 10188.0, z = 0 },
    runtime = {
        facilityActivity = {
            capability = "sleep", sleepSurface = "bed", positioned = true,
            sleepWakePending = true, phase = "WAKING",
        },
    },
}
PNC.FacilityJobsBehaviorInternal.ForceCompleteSleepWake(stuckRec, fakeZombie, "wake_deadline_exceeded")
T.equal(collidableState, true, "ForceCompleteSleepWake restores setCollidable(true)")
T.equal(bodyZ, 0, "ForceCompleteSleepWake restores integer floor Z")
T.equal(bodyX, 10724.5, "ForceCompleteSleepWake relocates via shared materialization resolver X")
T.equal(bodyY, 10190.5, "ForceCompleteSleepWake relocates via shared materialization resolver Y")
T.equal(finishCalled, true, "ForceCompleteSleepWake cleanly finishes the sleep activity")

-- 12. Agnostic bed orientation: Facing priority over SeatingManager, 4 cardinal axes,
--     setTargetAndCurrentDirection(dx, dy), and replaced-orderSpec fallback
do
    local function makeDir(name, dx, dy)
        return {
            name = name,
            dx = function() return dx end,
            dy = function() return dy end,
        }
    end
    IsoDirections = {
        N = makeDir("N", 0, -1),
        S = makeDir("S", 0, 1),
        E = makeDir("E", 1, 0),
        W = makeDir("W", -1, 0),
    }

    -- Verify PsychopatzSquareRules prioritizes Facing property over SeatingManager sit-edge entry
    local prevSeatingMgr = SeatingManager
    SeatingManager = {
        getInstance = function()
            return { getFacingDirection = function() return "W" end }
        end,
    }
    local RealSquareRules = T.load("PsychopatzCore", "common",
        "PsychopatzCore/World/PsychopatzSquareRules.lua")
    local props = {
        get = function(_, k)
            if k == "CustomName" then return "Blue Single Bed" end
            if k == "BedType" then return "goodBed" end
            if k == "Facing" then return "S" end
            return nil
        end,
    }
    local grid = {
        getSpriteGridPosX = function() return 0 end,
        getSpriteGridPosY = function() return 0 end,
        getWidth = function() return 1 end,
        getHeight = function() return 2 end,
    }
    local sprite = {
        getName = function() return "furniture_bedding_01_9" end,
        getProperties = function() return props end,
        getSpriteGrid = function() return grid end,
    }
    local bedObj = {
        getSprite = function() return sprite end,
        getProperties = function() return props end,
        getSurfaceOffsetNoTable = function() return 32 end,
    }
    local sq = {
        getX = function() return 10722 end,
        getY = function() return 10187 end,
        getZ = function() return 0 end,
    }
    local described = RealSquareRules.DescribeSleepSurface(sq, bedObj)
    T.equal(described.facing, "S",
        "DescribeSleepSurface prioritizes Facing property (S) over SeatingManager edge (W)")
    SeatingManager = prevSeatingMgr

    -- Verify all 4 cardinal orientations map to the exact lengthwise IsoDirections
    T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
        sleepFacing = "N", sleepGridWidth = 1, sleepGridHeight = 2,
    }).name, "N", "1x2 bed facing N stays N")
    T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
        sleepFacing = "S", sleepGridWidth = 1, sleepGridHeight = 2,
    }).name, "S", "1x2 bed facing S stays S")
    T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
        sleepFacing = "E", sleepGridWidth = 2, sleepGridHeight = 1,
    }).name, "E", "2x1 bed facing E stays E")
    T.equal(PNC.FacilityJobsBehaviorInternal.SleepDirection({
        sleepFacing = "W", sleepGridWidth = 2, sleepGridHeight = 1,
    }).name, "W", "2x1 bed facing W stays W")

    -- Verify MaintainSleepPresentation calls setTargetAndCurrentDirection(dx, dy)
    -- and falls back to runtime.activityOrder when record.orderSpec was replaced
    local appliedDx, appliedDy
    local maintZombie = {
        setTargetAndCurrentDirection = function(_, dx, dy)
            appliedDx, appliedDy = dx, dy
        end,
        setCollidable = function() end,
        setbFalling = function() end,
        setFallTime = function() end,
        setSittingOnFurniture = function() end,
        setOnBed = function() end,
        setOnFloor = function() end,
        setIsResting = function() end,
        setVariable = function() end,
        getZ = function() return 0 end,
        setZ = function() end,
    }
    local replacedOrder = { kind = "follow" }
    local sleepRuntime = {
        capability = "sleep",
        sleepSurface = "bed",
        activityOrder = {
            sleepFacing = "W",
            sleepGridWidth = 2,
            sleepGridHeight = 1,
            z = 0,
        },
    }
    PNC.FacilityJobsBehaviorInternal.MaintainSleepPresentation(
        { id = "npc-orient" }, maintZombie, sleepRuntime, replacedOrder)
    T.equal(appliedDx, -1, "MaintainSleepPresentation applies activityOrder W dx=-1 despite replaced orderSpec")
    T.equal(appliedDy, 0, "MaintainSleepPresentation applies activityOrder W dy=0 despite replaced orderSpec")
end

T.finish("pnc_base_zone_rooms_and_bed_designations_smoke")





