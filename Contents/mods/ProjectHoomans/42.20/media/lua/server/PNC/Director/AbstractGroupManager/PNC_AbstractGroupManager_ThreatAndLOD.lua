if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.AbstractGroups = PNC.AbstractGroups or {}
PNC.AbstractGroupManagerInternal =
    PNC.AbstractGroupManagerInternal or {}

local Groups = PNC.AbstractGroups
local H = PNC.AbstractGroupManagerInternal
local Store = PNC.HoomansWorldView
local Types = PNC.AbstractWorldTypes
local Config = PNC.DirectorConfig
local Locations = PNC.AbstractLocations
local Core = PNC.Core
local Const = PNC.Const

function H.RememberExpiry(map, key, expiry, now)
    map[key] = expiry
    local count = 0
    for existing, existingExpiry in pairs(map) do
        if existingExpiry <= now then map[existing] = nil
        else count = count + 1 end
    end
    while count > Config.RECENT_THREAT_HISTORY_LIMIT do
        local oldestKey, oldestExpiry
        for existing, existingExpiry in pairs(map) do
            if not oldestExpiry or existingExpiry < oldestExpiry then
                oldestKey, oldestExpiry = existing, existingExpiry
            end
        end
        if not oldestKey then break end
        map[oldestKey] = nil
        count = count - 1
    end
end

function Groups.RememberThreat(groupOrID, locationID, hostileGroupID, expiry, now)
    local group = type(groupOrID) == "table" and groupOrID or Groups.Get(groupOrID)
    if not group then return false end
    now = tonumber(now) or Store.WorldAgeHours()
    expiry = math.max(now, tonumber(expiry) or now)
    group.recentAvoidedLocations = group.recentAvoidedLocations or {}
    group.recentHostileGroups = group.recentHostileGroups or {}
    if locationID then H.RememberExpiry(group.recentAvoidedLocations,
        tostring(locationID), expiry, now) end
    if hostileGroupID then H.RememberExpiry(group.recentHostileGroups,
        tostring(hostileGroupID), expiry, now) end
    return true
end

function Groups.HasLiveMembers(groupOrID)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    if not group then return false end
    for _, npcID in ipairs(group.memberIds or {}) do
        local record = PNC.Registry and PNC.Registry.Get(npcID) or nil
        local body = record and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(npcID) or nil
        if body or record and record.presenceState == Const.PRESENCE_LIVE then
            return true
        end
    end
    return false
end

local function resolveMemberCentroid(group)
    if type(group) ~= "table" or type(group.memberIds) ~= "table" then
        return nil
    end
    local reg = PNC.Registry
    if not reg or type(reg.Get) ~= "function" then
        return nil
    end
    local followKind = tostring(Const and Const.ORDER_FOLLOW or "follow")
    local sumX, sumY, sumZ, count = 0, 0, 0, 0
    for i = 1, #group.memberIds do
        local npcID = group.memberIds[i]
        local record = reg.Get(npcID)
        if record and record.alive ~= false then
            local orderKind = record.orderSpec and tostring(record.orderSpec.kind or "") or ""
            if orderKind ~= followKind then
                local body = type(reg.GetLiveZombie) == "function"
                    and reg.GetLiveZombie(npcID) or nil
                local mx = body and body.getX and tonumber(body:getX()) or tonumber(record.x)
                local my = body and body.getY and tonumber(body:getY()) or tonumber(record.y)
                local mz = body and body.getZ and tonumber(body:getZ()) or tonumber(record.z) or 0
                if mx and my then
                    sumX = sumX + mx
                    sumY = sumY + my
                    sumZ = sumZ + (mz or 0)
                    count = count + 1
                end
            end
        end
    end
    if count == 0 then
        return nil
    end
    return sumX / count, sumY / count, math.floor((sumZ / count) + 0.5)
end

-- Update a group's location ref to the centroid of its non-follower members
-- without mutating any shared location table from PNC.AbstractLocations.
function Groups.SyncLocationFromMembers(groupOrID)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    if not group or type(group.location) ~= "table" then
        return false
    end
    local cx, cy, cz = resolveMemberCentroid(group)
    if cx == nil or cy == nil then
        return false
    end
    local loc = group.location
    local lx = tonumber(loc.x)
    local ly = tonumber(loc.y)
    local lz = math.floor((tonumber(loc.z) or 0) + 0.5)
    if lx and ly then
        local dx = cx - lx
        local dy = cy - ly
        if (dx * dx + dy * dy) <= 1 and cz == lz then
            return false
        end
    end
    group.location = {
        id = loc.id,
        type = loc.type,
        name = loc.name,
        x = cx,
        y = cy,
        z = cz,
    }
    return true
end

function Groups.RefreshLOD(groupOrID, at)
    local group = type(groupOrID) == "table" and groupOrID
        or Groups.Get(groupOrID)
    if not group then return nil, "group_not_found" end
    local live = Groups.HasLiveMembers(group)
    local lod = group.simulation and group.simulation.lod or "ABSTRACT"
    if live and lod ~= "ACTIVE" then
        Locations.Depart(group, at)
        group.simulation.lod = "ACTIVE"
        group.targetLocation = nil
        if group.action then
            Store.Emit("ABSTRACT_ACTION_INTERRUPTED", { groupId = group.id,
                actionType = group.action.type, reason = "materialized" })
            group.action = nil
        end
        Groups.SetState(group, "ACTIVE", at, at)
        Store.Emit("GROUP_MATERIALIZED", { groupId = group.id })
    elseif live and lod == "ACTIVE" and group.mobileAmbient == true
        and group.state == "TRAVELING"
    then
        -- Ambient groups are moved by their live member behavior. An ambient
        -- objective refresh can encounter an older abstract travel shadow;
        -- clear that shadow instead of leaving the group permanently stuck in
        -- TRAVELING while AbstractTraversal returns active_simulation. Keep
        -- directed live journeys untouched by requiring mobileAmbient above.
        group.targetLocation = nil
        Groups.SetState(group, "ACTIVE", at, at)
        Store.Emit("GROUP_LIVE_TRAVEL_REPAIRED", { groupId = group.id })
    elseif not live and lod == "ACTIVE" then
        local journeyState = type(group.journey) == "table" and group.journey.state or nil
        local pausedForLive = journeyState == "paused"
            and group.journey.pausedForLive == true
        local activeJourney = group.state == "TRAVELING"
            and (journeyState == "en_route"
                or journeyState == "planned"
                or journeyState == "waiting"
                or pausedForLive)
        group.simulation.lod = "ABSTRACT"
        if activeJourney then
            -- Preserve directed travel state and unpause immediately so Core
            -- resumes en_route progression without snapping back to origin.
            if pausedForLive then
                group.journey.state = "en_route"
                group.journey.pausedForLive = nil
                group.journey.lastAdvancedAt = tonumber(at) or Store.WorldAgeHours()
            end
            H.Touch(group, "group_abstracted")
        else
            Groups.SyncLocationFromMembers(group)
            Groups.SetState(group, "ARRIVED", at, at)
            Locations.Arrive(group, at, 0)
        end
        Store.Emit("GROUP_ABSTRACTED", { groupId = group.id })
    end
    return live and "ACTIVE" or "ABSTRACT", "refreshed"
end
