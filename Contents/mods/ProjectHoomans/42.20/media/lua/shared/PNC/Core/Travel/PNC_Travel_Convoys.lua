-- Unified Convoy Coalescer inside PNC.Travel (zero split systems).
-- Compresses NPCs departing from the same area toward the same destination into
-- one shared immutable route and single-clock abstract progression, cutting A*
-- planning from O(N) to O(1) and keeping batch squads moving in unison.

PNC = PNC or {}
PNC.Travel = PNC.Travel or {}
PNC.Travel.Convoys = PNC.Travel.Convoys or {}

local Convoys = PNC.Travel.Convoys
local Core = PNC.Core
local Const = PNC.Const
local Model = PNC.Travel.Model
local Projection = PNC.Travel.Projection

Convoys.Active = Convoys.Active or {}       -- convoyId -> convoy
Convoys.ByBucket = Convoys.ByBucket or {}   -- bucketKey -> convoyId
Convoys.ByNPC = Convoys.ByNPC or {}         -- npcId -> convoyId

local DEST_CELL = 16
local ORIGIN_CELL = 32
local JOIN_WINDOW_MS = 15000

local function nowMs()
    return Core and Core.Now and tonumber(Core.Now()) or 0
end

local function cellOf(v, size)
    return math.floor((tonumber(v) or 0) / size)
end

function Convoys.BuildBucketKey(origin, destination, speedProfile, ownerRef)
    local ox = cellOf(origin and origin.x, ORIGIN_CELL)
    local oy = cellOf(origin and origin.y, ORIGIN_CELL)
    local oz = math.floor(tonumber(origin and origin.z) or 0)
    local dx = cellOf(destination and destination.x, DEST_CELL)
    local dy = cellOf(destination and destination.y, DEST_CELL)
    local dz = math.floor(tonumber(destination and destination.z) or 0)
    return table.concat({
        tostring(ownerRef or "generic"),
        tostring(speedProfile or "walk"),
        tostring(ox), tostring(oy), tostring(oz),
        tostring(dx), tostring(dy), tostring(dz),
    }, ":")
end

function Convoys.FormationOffset(slotIndex)
    local raw = math.max(0, math.floor(tonumber(slotIndex) or 1) - 1)
    if raw == 0 then return 0.0, 0.0 end
    local idx = ((raw - 1) % 4) + 1
    local gn = PNC.GroupNavigationService
    local internal = gn and gn.Internal or nil
    if internal and type(internal.ResolveFormationOffset) == "function" then
        return internal.ResolveFormationOffset(0, 1, idx)
    end
    local pairIndex = math.floor((idx - 1) / 2)
    local side = ((idx - 1) % 2 == 0) and 1 or -1
    return side * (1.2 + pairIndex * 0.3), -(1.6 + pairIndex * 0.9)
end

function Convoys.Reset()
    Convoys.Active = {}
    Convoys.ByBucket = {}
    Convoys.ByNPC = {}
end

function Convoys.GetForNPC(recordOrID)
    local npcId = type(recordOrID) == "table" and recordOrID.id or recordOrID
    if not npcId then return nil end
    local cid = Convoys.ByNPC[tostring(npcId)]
    return cid and Convoys.Active[cid] or nil
end

function Convoys.FindJoinable(origin, destination, speedProfile, ownerRef)
    local key = Convoys.BuildBucketKey(origin, destination, speedProfile, ownerRef)
    local cid = Convoys.ByBucket[key]
    local convoy = cid and Convoys.Active[cid] or nil
    if not convoy then return nil, key end
    if convoy.state ~= "en_route" or not convoy.route then
        Convoys.ByBucket[key] = nil
        return nil, key
    end
    local now = nowMs()
    local created = tonumber(convoy.createdAtMs) or 0
    if now > 0 and created > 0 and (now - created) > JOIN_WINDOW_MS then
        Convoys.ByBucket[key] = nil
        return nil, key
    end
    return convoy, key
end

function Convoys.RegisterOrJoin(record, journey, origin, destination, speedProfile, ownerRef)
    if not record or not record.id or not journey then return nil, true end
    local npcId = tostring(record.id)
    Convoys.Detach(npcId)

    local convoy, bucketKey = Convoys.FindJoinable(
        origin, destination, speedProfile, ownerRef)
    if convoy then
        local slot = #convoy.memberOrder + 1
        convoy.members[npcId] = {
            npcId = npcId,
            slot = slot,
        }
        convoy.memberOrder[slot] = npcId
        Convoys.ByNPC[npcId] = convoy.id
        journey.convoyId = convoy.id
        journey.convoySlot = slot
        journey.convoyLeaderId = convoy.leaderId
        if PNC.GroupNavigationService and PNC.GroupNavigationService.SyncMember then
            PNC.GroupNavigationService.SyncMember(record, nil, destination, nowMs())
        end
        return convoy, false
    end

    local cid = Core and Core.GenerateID and Core.GenerateID("convoy")
        or ("convoy:" .. npcId .. ":" .. tostring(nowMs()))
    convoy = {
        id = cid,
        bucketKey = bucketKey,
        leaderId = npcId,
        ownerRef = tostring(ownerRef or "generic"),
        speedProfile = tostring(speedProfile or "walk"),
        route = journey.route,
        destination = journey.destination,
        origin = journey.origin,
        state = journey.state or "en_route",
        distanceTotal = tonumber(journey.distanceTotal) or 0,
        distanceTravelled = tonumber(journey.distanceTravelled) or 0,
        segmentIndex = tonumber(journey.segmentIndex) or 1,
        segmentProgress = tonumber(journey.segmentProgress) or 0,
        speedTilesPerWorldHour = tonumber(journey.speedTilesPerWorldHour) or 300,
        lastAdvancedWorldHour = tonumber(journey.lastAdvancedWorldHour) or 0,
        etaWorldHour = journey.etaWorldHour,
        x = journey.x or record.x,
        y = journey.y or record.y,
        z = journey.z or record.z,
        createdAtMs = nowMs(),
        members = {
            [npcId] = { npcId = npcId, slot = 1 },
        },
        memberOrder = { npcId },
    }
    Convoys.Active[cid] = convoy
    Convoys.ByBucket[bucketKey] = cid
    Convoys.ByNPC[npcId] = cid
    journey.convoyId = cid
    journey.convoySlot = 1
    journey.convoyLeaderId = npcId
    if PNC.GroupNavigationService and PNC.GroupNavigationService.SyncMember then
        PNC.GroupNavigationService.SyncMember(record, nil, destination, nowMs())
    end
    return convoy, true
end

function Convoys.Detach(recordOrID)
    local npcId = type(recordOrID) == "table" and recordOrID.id or recordOrID
    if not npcId then return false end
    npcId = tostring(npcId)
    local rec = type(recordOrID) == "table" and recordOrID
        or (PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(npcId))
        or nil
    if rec and rec.runtime and rec.runtime.groupNavKey then
        local coord = PsychopatzCore and PsychopatzCore.Travel
            and PsychopatzCore.Travel.GroupCorridorCoordinator or nil
        local group = coord and coord.Get and coord.Get(rec.runtime.groupNavKey) or nil
        if group and coord.RemoveMember then
            coord.RemoveMember(group, npcId)
        end
        rec.runtime.groupNavKey = nil
    end
    local cid = Convoys.ByNPC[npcId]
    if not cid then return false end
    Convoys.ByNPC[npcId] = nil
    local convoy = Convoys.Active[cid]
    if not convoy then return true end
    convoy.members[npcId] = nil
    for i = #convoy.memberOrder, 1, -1 do
        if convoy.memberOrder[i] == npcId then
            table.remove(convoy.memberOrder, i)
        end
    end
    if #convoy.memberOrder == 0 then
        Convoys.Active[cid] = nil
        if Convoys.ByBucket[convoy.bucketKey] == cid then
            Convoys.ByBucket[convoy.bucketKey] = nil
        end
        return true
    end
    if convoy.leaderId == npcId then
        convoy.leaderId = convoy.memberOrder[1]
    end
    return true
end

function Convoys.GetLiveLeader(record)
    if not record or not record.id then return nil end
    local convoy = Convoys.GetForNPC(record.id)
    if not convoy or #convoy.memberOrder < 2 then return nil end
    local npcId = tostring(record.id)
    if convoy.leaderId == npcId then return nil end
    local reg = PNC.Registry
    if not reg or not reg.Get or not reg.GetLiveZombie then return nil end
    local leaderRec = reg.Get(convoy.leaderId)
    if not leaderRec or leaderRec.alive == false
        or leaderRec.presenceState ~= (Const and Const.PRESENCE_LIVE or "live")
    then
        return nil
    end
    local leaderBody = reg.GetLiveZombie(convoy.leaderId)
    if not leaderBody then return nil end
    return leaderRec, leaderBody, convoy
end

local function clearJourneyConvoyLink(journey)
    if type(journey) ~= "table" then return end
    journey.convoyId = nil
    journey.convoySlot = nil
    journey.convoyLeaderId = nil
end

-- Sync a live convoy member's position forward into its shared convoy (or
-- detach a solo/diverged off-corridor member on abstraction so callers can
-- rebase its individual route instead of snapping back to convoy origin).
function Convoys.SyncLivePosition(
    record,
    journey,
    x,
    y,
    z,
    nowHour,
    projectedDist,
    segIndex,
    segProgress,
    isAbstracting
)
    local npcId = record and record.id
    if not npcId then return false, "record_required" end
    local convoy = Convoys.GetForNPC(npcId)
    if not convoy or convoy.state ~= "en_route" then
        return false, "convoy_inactive"
    end
    x = tonumber(x)
    y = tonumber(y)
    if x == nil or y == nil then
        return false, "invalid_position"
    end
    z = tonumber(z) or tonumber(convoy.z) or 0
    local hour = tonumber(nowHour) or tonumber(convoy.lastAdvancedWorldHour) or 0
    local currentTravelled = tonumber(convoy.distanceTravelled) or 0
    local total = tonumber(convoy.distanceTotal) or 0
    local dist = tonumber(projectedDist)
        or (type(journey) == "table" and tonumber(journey.distanceTravelled))
        or currentTravelled
    local cx = tonumber(convoy.x) or x
    local cy = tonumber(convoy.y) or y
    local offSq = (x - cx) * (x - cx) + (y - cy) * (y - cy)
    local memberCount = #convoy.memberOrder

    if isAbstracting == true and memberCount > 1
        and dist < currentTravelled - 16 and offSq > (64 * 64)
    then
        Convoys.Detach(npcId)
        clearJourneyConvoyLink(journey)
        return false, "detached_diverged"
    end

    if dist > currentTravelled + 0.001 then
        convoy.distanceTravelled = total > 0 and math.min(total, dist) or dist
        convoy.segmentIndex = tonumber(segIndex)
            or (type(journey) == "table" and tonumber(journey.segmentIndex))
            or convoy.segmentIndex
        convoy.segmentProgress = tonumber(segProgress)
            or (type(journey) == "table" and tonumber(journey.segmentProgress))
            or convoy.segmentProgress
        convoy.x = x
        convoy.y = y
        convoy.z = z
        convoy.lastAdvancedWorldHour = hour
        Projection.UpdateETA(convoy, hour)
        return true, "synced"
    end

    if isAbstracting == true then
        if memberCount == 1 then
            convoy.lastAdvancedWorldHour = math.max(
                tonumber(convoy.lastAdvancedWorldHour) or 0,
                hour
            )
            if offSq > (8 * 8) then
                Convoys.Detach(npcId)
                clearJourneyConvoyLink(journey)
                return false, "detached_single_detour"
            end
        elseif offSq > (64 * 64)
            or (currentTravelled <= 0.001 and offSq > (16 * 16))
        then
            Convoys.Detach(npcId)
            clearJourneyConvoyLink(journey)
            return false, "detached_diverged"
        end
    end

    return false, "unchanged"
end

-- Advance a convoy's canonical progress once and project all abstract members
-- in unison with compact formation offsets. Returns count of members advanced.
function Convoys.AdvanceAbstractConvoy(convoy, atWorldHour, service)
    if not convoy or convoy.state ~= "en_route" then return 0 end
    local reg = PNC.Registry
    if not reg or not reg.Get then return 0 end

    -- Collect active abstract members first (snapshot list because arrival may detach).
    local abstractMembers = {}
    local anyLive = false
    for i = 1, #convoy.memberOrder do
        local mid = convoy.memberOrder[i]
        local rec = reg.Get(mid)
        if rec and rec.alive ~= false and rec.travel
            and Model.IsActive(rec.travel)
            and not (service.IsFollowOwned and service.IsFollowOwned(rec))
        then
            if rec.presenceState == (Const and Const.PRESENCE_ABSTRACT or "abstract") then
                abstractMembers[#abstractMembers + 1] = {
                    record = rec,
                    slot = (convoy.members[mid] and convoy.members[mid].slot) or i,
                }
            elseif rec.presenceState == (Const and Const.PRESENCE_LIVE or "live") then
                anyLive = true
            end
        end
    end
    if #abstractMembers == 0 then return 0 end

    -- Advance the convoy's single shared projection once.
    local projected, changed = Projection.AdvanceMutable(convoy, atWorldHour)
    if not projected then return 0 end

    local count = 0
    for i = 1, #abstractMembers do
        local entry = abstractMembers[i]
        local rec = entry.record
        local journey = rec.travel
        local prevState = journey.state
        local prevX = tonumber(rec.x) or 0
        local prevY = tonumber(rec.y) or 0

        journey.distanceTravelled = convoy.distanceTravelled
        journey.segmentIndex = convoy.segmentIndex
        journey.segmentProgress = convoy.segmentProgress
        journey.lastAdvancedWorldHour = convoy.lastAdvancedWorldHour
        journey.etaWorldHour = convoy.etaWorldHour
        journey.state = convoy.state
        if convoy.state == "arrived" then
            journey.arrivedWorldHour = convoy.arrivedWorldHour or atWorldHour
        end

        local ox, oy = 0, 0
        if convoy.state ~= "arrived" then
            ox, oy = Convoys.FormationOffset(entry.slot)
        end
        rec.x = (convoy.x or rec.x) + ox
        rec.y = (convoy.y or rec.y) + oy
        rec.z = convoy.z or rec.z
        journey.x = rec.x
        journey.y = rec.y
        journey.z = rec.z

        if changed and (
            math.floor(prevX) ~= math.floor(rec.x)
            or math.floor(prevY) ~= math.floor(rec.y)
        ) then
            if PNC.Registry and PNC.Registry.MarkDirty then
                PNC.Registry.MarkDirty(rec, "travel_progress")
            end
        end
        if PNC.SpatialIndex and PNC.SpatialIndex.UpdateNPC then
            PNC.SpatialIndex.UpdateNPC(rec)
        end

        if prevState ~= journey.state then
            journey.revision = (tonumber(journey.revision) or 0) + 1
            journey.lastStateReason = journey.state
            if journey.state == "arrived" then
                service.EnsureArrivalHandled(rec, "route_complete", false)
                Convoys.Detach(rec.id)
            end
            if service.Internal and service.Internal.MarkChanged then
                service.Internal.MarkChanged(rec, "travel", "travel_state", false)
            end
            service.Emit("state_changed", rec, journey,
                prevState .. ":" .. tostring(journey.state))
            if journey.state == "arrived" then
                service.Emit("arrived", rec, journey, "route_complete")
            end
        end
        count = count + 1
    end

    if convoy.state == "arrived" and not anyLive then
        Convoys.Active[convoy.id] = nil
        if Convoys.ByBucket[convoy.bucketKey] == convoy.id then
            Convoys.ByBucket[convoy.bucketKey] = nil
        end
    end
    return count
end

return Convoys
