-- Unified server-only Night Camp & Shelter Service for non-colonist NPCs.
-- Zero global ModData bloat: all camp/room caches live in bounded ephemeral
-- server memory; temporary campfires use vanilla SCampfireSystem and are
-- cleanly removed at dawn, on group departure/demotion, or on expiry.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.NightCampService = PNC.NightCampService or {}

local Service = PNC.NightCampService
local SquareRules = require "PsychopatzCore/World/PsychopatzSquareRules"

Service.MAX_TEMP_CAMPFIRES = 24
Service.MAX_BUILDING_CACHE = 32
Service.BUILDING_CACHE_TTL_MS = 30000
Service.CAMPFIRE_FUEL_MINUTES = 240
Service.PRUNE_INTERVAL_MS = 30000
Service.CAMP_START_HOUR = 19
Service.SLEEP_CURFEW_HOUR = 23
Service.NIGHT_END_HOUR = 6
Service.CAMPFIRE_BUILD_DURATION_MS = 4500
Service.STORY_INTERVAL_MS = 38000
Service.PLAYER_INTERACT_INTERVAL_MS = 50000
Service.PLAYER_INTERACT_RADIUS = 10

-- Strictly in-memory ephemeral tables (never serialized to ModData).
Service.TempCampfires = Service.TempCampfires or {}
Service.TempCampfireCount = tonumber(Service.TempCampfireCount) or 0
Service.GroupCamps = Service.GroupCamps or {}
Service.BuildingCache = Service.BuildingCache or {}
Service.BuildingCacheOrder = Service.BuildingCacheOrder or {}
Service.NextPruneAt = tonumber(Service.NextPruneAt) or 0

local ROOM_PRIORITY = {
    bedroom = 100,
    livingroom = 60,
    lounge = 60,
    diningroom = 50,
    office = 45,
    hall = 40,
    kitchen = 30,
    bathroom = 10,
    closet = 10,
}

local CAMP_RING_OFFSETS = {
    { 2, 0, "W" }, { -2, 0, "E" }, { 0, 2, "N" }, { 0, -2, "S" },
    { 2, 1, "W" }, { -2, -1, "E" }, { 1, 2, "N" }, { -1, -2, "S" },
    { 2, -1, "W" }, { -2, 1, "E" }, { -1, 2, "N" }, { 1, -2, "S" },
}

local BUILD_STAND_OFFSETS = {
    { 1, 0, "W" }, { -1, 0, "E" }, { 0, 1, "N" }, { 0, -1, "S" },
}

local function currentTimeOfDay(override)
    if override ~= nil then return (tonumber(override) or 0) % 24 end
    local clock = PNC.WorldClock
    if clock and type(clock.GetTimeOfDay) == "function" then
        return clock.GetTimeOfDay()
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and gt.getTimeOfDay then
        local tod = tonumber(gt:getTimeOfDay())
        if tod ~= nil then return tod % 24 end
    end
    local roam = PNC.AutonomyExecutors and PNC.AutonomyExecutors.RoamAmbient or nil
    if roam and type(roam.GetTimeOfDay) == "function" then
        return roam.GetTimeOfDay()
    end
    return 0
end

function Service.IsNightTime(timeOfDayOverride)
    local clock = PNC.WorldClock
    if clock and type(clock.IsNightCampHour) == "function" then
        return clock.IsNightCampHour(timeOfDayOverride)
    end
    local tod = currentTimeOfDay(timeOfDayOverride)
    return tod >= Service.CAMP_START_HOUR or tod < Service.NIGHT_END_HOUR
end

function Service.IsSleepCurfew(timeOfDayOverride)
    local clock = PNC.WorldClock
    if clock and type(clock.IsSleepCurfewHour) == "function" then
        return clock.IsSleepCurfewHour(timeOfDayOverride)
    end
    local tod = currentTimeOfDay(timeOfDayOverride)
    return tod >= Service.SLEEP_CURFEW_HOUR or tod < Service.NIGHT_END_HOUR
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0
end

local function worldAgeHours()
    local clock = PNC.WorldClock
    if clock and type(clock.GetWorldAgeHours) == "function" then
        return clock.GetWorldAgeHours()
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and gt.getWorldAgeHours then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function squareKey(x, y, z)
    return tostring(math.floor(tonumber(x) or 0)) .. ":"
        .. tostring(math.floor(tonumber(y) or 0)) .. ":"
        .. tostring(math.floor(tonumber(z) or 0))
end

local function groupKeyFor(record)
    if type(record) ~= "table" then return "solo" end
    local key = record.factionID or record.groupId or record.mobileGroupId
    if key ~= nil and tostring(key) ~= "" then
        return "grp:" .. tostring(key)
    end
    return "npc:" .. tostring(record.id or "solo")
end

local function isWalkableSpot(square)
    if not square then return false end
    if square.isSolid and square:isSolid() == true then return false end
    if square.isSolidTrans and square:isSolidTrans() == true then return false end
    if square.haveFire and square:haveFire() == true then return false end
    if square.isFree and square:isFree(false) ~= true then return false end
    return true
end

local function isOutdoorCampfireSquare(square)
    if not square then return false end
    if square.isOutside and square:isOutside() ~= true then return false end
    if square.getBuilding and square:getBuilding() ~= nil then return false end
    return isWalkableSpot(square)
end

local function getSquare(cell, x, y, z)
    if not cell or not cell.getGridSquare then return nil end
    return cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
end

local function findExistingCampfireNear(cell, ox, oy, oz, radius)
    local r = math.min(6, math.max(1, tonumber(radius) or 4))
    for dx = -r, r do
        for dy = -r, r do
            local sq = getSquare(cell, ox + dx, oy + dy, oz)
            if sq and sq.getCampfire and sq:getCampfire() ~= nil then
                return sq
            end
        end
    end
    return nil
end

local function spawnTemporaryCampfire(square, groupKey, wakeAt, at)
    if not square or not SCampfireSystem or not SCampfireSystem.instance then
        return nil
    end
    if Service.TempCampfireCount >= Service.MAX_TEMP_CAMPFIRES then
        return nil
    end
    local sys = SCampfireSystem.instance
    local existing = sys.getLuaObjectOnSquare and sys:getLuaObjectOnSquare(square)
    local luaObj = existing
    if not luaObj and type(sys.addCampfire) == "function" then
        local ok, created = pcall(sys.addCampfire, sys, square)
        if ok then luaObj = created end
    end
    if not luaObj then return nil end
    local isoObj = luaObj.getIsoObject and luaObj:getIsoObject() or nil
    if not existing then
        if luaObj.addFuel then
            pcall(luaObj.addFuel, luaObj, Service.CAMPFIRE_FUEL_MINUTES)
        end
        if luaObj.lightFire then
            pcall(luaObj.lightFire, luaObj)
        end
        if luaObj.saveData then
            pcall(luaObj.saveData, luaObj)
        end
        if isoObj and isoObj.getModData then
            local md = isoObj:getModData()
            if md then
                md.PNC_TempCampfire = true
                md.PNC_TempCampfireOwner = groupKey
                md.PNC_TempCampfireExpiresAt = tonumber(wakeAt) or (worldAgeHours() + 8)
            end
        end
    end
    local cx, cy, cz = square:getX(), square:getY(), square:getZ()
    local key = squareKey(cx, cy, cz)
    if not Service.TempCampfires[key] then
        Service.TempCampfireCount = Service.TempCampfireCount + 1
    end
    Service.TempCampfires[key] = {
        key = key,
        x = cx, y = cy, z = cz,
        groupKey = groupKey,
        expiresAt = tonumber(wakeAt) or (worldAgeHours() + 8),
        createdAt = nowMs(at),
        members = {},
    }
    return Service.TempCampfires[key]
end

function Service.RemoveTemporaryCampfire(key)
    local entry = Service.TempCampfires[key]
    if not entry then return false end
    Service.TempCampfires[key] = nil
    Service.TempCampfireCount = math.max(0, Service.TempCampfireCount - 1)
    if entry.groupKey and Service.GroupCamps[entry.groupKey]
        and Service.GroupCamps[entry.groupKey].fireKey == key
    then
        Service.GroupCamps[entry.groupKey] = nil
    end
    local sys = SCampfireSystem and SCampfireSystem.instance or nil
    local cell = type(getCell) == "function" and getCell() or nil
    local sq = cell and getSquare(cell, entry.x, entry.y, entry.z) or nil
    if sys and sq and sys.getLuaObjectOnSquare then
        local luaObj = sys:getLuaObjectOnSquare(sq)
        local isoObj = luaObj and luaObj.getIsoObject and luaObj:getIsoObject() or nil
        local md = isoObj and isoObj.getModData and isoObj:getModData() or nil
        if luaObj and md and md.PNC_TempCampfire == true then
            if type(sys.removeCampfire) == "function" then
                pcall(sys.removeCampfire, sys, luaObj)
            elseif type(sys.putOut) == "function" then
                pcall(sys.putOut, sys, luaObj)
            end
        end
    end
    return true
end

local function compareStringAsc(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return tostring(a.name) < tostring(b.name)
end

local function cachedBuildingRooms(building, at)
    local def = building and building.getDef and building:getDef() or nil
    local bId = def and def.getID and tostring(def:getID()) or tostring(building)
    local now = nowMs(at)
    local cached = Service.BuildingCache[bId]
    if cached and now < cached.expiresAt then
        return cached.rooms
    end
    local rooms = {}
    local list = def and def.getRooms and def:getRooms() or nil
    local count = list and list.size and list:size() or 0
    for i = 0, count - 1 do
        local roomDef = list:get(i)
        if roomDef then
            local name = string.lower(tostring(
                roomDef.getName and roomDef:getName() or ""))
            local prio = ROOM_PRIORITY[name] or 25
            rooms[#rooms + 1] = {
                roomDef = roomDef,
                name = name,
                priority = prio,
                x = roomDef.getX and roomDef:getX() or nil,
                y = roomDef.getY and roomDef:getY() or nil,
                w = roomDef.getW and roomDef:getW() or 1,
                h = roomDef.getH and roomDef:getH() or 1,
                z = roomDef.getZ and roomDef:getZ() or 0,
            }
        end
    end
    PC_Util.sort(rooms, compareStringAsc)
    if not Service.BuildingCache[bId] then
        Service.BuildingCacheOrder[#Service.BuildingCacheOrder + 1] = bId
        while #Service.BuildingCacheOrder > Service.MAX_BUILDING_CACHE do
            local oldest = table.remove(Service.BuildingCacheOrder, 1)
            Service.BuildingCache[oldest] = nil
        end
    end
    Service.BuildingCache[bId] = {
        rooms = rooms,
        expiresAt = now + Service.BUILDING_CACHE_TTL_MS,
    }
    return rooms
end

local function sceneIdForCampRole(role)
    if role == "builder" then return "ambient.roam.camp.build" end
    if role == "fireside" then return "ambient.roam.camp.fireside" end
    if role == "sentry" then return "ambient.roam.camp.sentry" end
    return "ambient.roam.sleep.floor"
end

local function makeFloorSleepCandidate(record, x, y, z, facing, role, fireKey)
    local sceneId = sceneIdForCampRole(role)
    local resourceKind = role == "builder" and "camp_builder"
        or (role == "fireside" and "camp_fireside"
            or (role == "sentry" and "camp_sentry" or "floor_sleep"))
    local resourceKey = (fireKey and ("nightcamp:" .. fireKey) or "nightroom")
        .. ":" .. tostring(record and record.id or "npc")
    local resource = {
        kind = "virtual",
        detectorId = "virtual",
        resourceKind = resourceKind,
        sleepSurface = "floor",
        resourceKey = resourceKey,
        x = x + 0.5, y = y + 0.5, z = z,
        originX = x, originY = y, originZ = z,
        exclusive = false,
        available = true,
        virtual = true,
        campRole = role or "sleeper",
        tempCampfireKey = fireKey,
    }
    local target = {
        x = x + 0.5, y = y + 0.5, z = z,
        sleepSurface = "floor",
        sleepFacing = facing or "S",
        sceneId = sceneId,
        resourceKey = resourceKey,
        resourceKind = resource.resourceKind,
        validSpot = true,
        campRole = role or "sleeper",
        tempCampfireKey = fireKey,
    }
    return {
        object = nil,
        resource = resource,
        target = target,
        targets = { target },
        role = role or "sleeper",
        tempCampfireKey = fireKey,
    }
end

local function pickIndoorRoomFloorSpot(record, cell, building, originZ, at)
    local rooms = cachedBuildingRooms(building, at)
    if #rooms == 0 then return nil end
    local seed = math.abs(tonumber(record and record.identitySeed) or 1)
    for i = 1, #rooms do
        local room = rooms[i]
        if room.x and room.y and math.floor(room.z) == math.floor(originZ) then
            local cx = math.floor(room.x + (seed % math.max(1, room.w)))
            local cy = math.floor(room.y + ((seed + i) % math.max(1, room.h)))
            local sq = getSquare(cell, cx, cy, originZ)
            if isWalkableSpot(sq) then
                return makeFloorSleepCandidate(record, cx, cy, originZ, "S", "sleeper", nil)
            end
        end
    end
    return nil
end


local I = Service.Internal or {}
Service.Internal = I
I.SquareRules = SquareRules
I.CAMP_RING_OFFSETS = CAMP_RING_OFFSETS
I.BUILD_STAND_OFFSETS = BUILD_STAND_OFFSETS
I.nowMs = nowMs
I.currentTimeOfDay = currentTimeOfDay
I.worldAgeHours = worldAgeHours
I.squareKey = squareKey
I.groupKeyFor = groupKeyFor
I.isWalkableSpot = isWalkableSpot
I.isOutdoorCampfireSquare = isOutdoorCampfireSquare
I.getSquare = getSquare
I.findExistingCampfireNear = findExistingCampfireNear
I.spawnTemporaryCampfire = spawnTemporaryCampfire
I.sceneIdForCampRole = sceneIdForCampRole
I.makeFloorSleepCandidate = makeFloorSleepCandidate
I.pickIndoorRoomFloorSpot = pickIndoorRoomFloorSpot

require "PNC/World/PNC_NightCampService_Runtime"

function Service.ReleaseMember(record)
    if not record then return end
    local npcId = tostring(record.id or "")
    local gKey = groupKeyFor(record)
    local groupCamp = Service.GroupCamps[gKey]
    if not groupCamp then return end
    groupCamp.members[npcId] = nil
    if groupCamp.slots then
        groupCamp.slots[npcId] = nil
    end
    if groupCamp.builderNpcId == npcId then
        groupCamp.builderNpcId = nil
        if groupCamp.fireBuilt ~= true then
            groupCamp.buildPhase = "pending"
            groupCamp.buildStartedAt = nil
            groupCamp.buildFinishAt = nil
        end
    end
    if groupCamp.sentryNpcId == npcId then
        groupCamp.sentryNpcId = nil
    end
    local fireEntry = Service.TempCampfires[groupCamp.fireKey]
    if fireEntry then
        fireEntry.members[npcId] = nil
    end
    local remaining = 0
    for _ in pairs(groupCamp.members) do
        remaining = remaining + 1
        break
    end
    if remaining == 0 then
        Service.RemoveTemporaryCampfire(groupCamp.fireKey)
        Service.GroupCamps[gKey] = nil
    end
end

function Service.Prune(now, currentHours)
    now = nowMs(now)
    if now < Service.NextPruneAt then return 0 end
    Service.NextPruneAt = now + Service.PRUNE_INTERVAL_MS
    local hours = tonumber(currentHours) or worldAgeHours()
    local toRemove = {}
    for key, entry in pairs(Service.TempCampfires) do
        local hasMembers = false
        for _ in pairs(entry.members) do
            hasMembers = true
            break
        end
        if not hasMembers or hours >= (tonumber(entry.expiresAt) or 0) then
            toRemove[#toRemove + 1] = key
        end
    end
    for i = 1, #toRemove do
        Service.RemoveTemporaryCampfire(toRemove[i])
    end
    return #toRemove
end

function Service.Reset()
    Service.TempCampfires = {}
    Service.TempCampfireCount = 0
    Service.GroupCamps = {}
    Service.BuildingCache = {}
    Service.BuildingCacheOrder = {}
    Service.NextPruneAt = 0
end

return Service
