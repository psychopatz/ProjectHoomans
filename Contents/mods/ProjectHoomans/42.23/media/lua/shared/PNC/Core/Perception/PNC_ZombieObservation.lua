-- Canonical runtime zombie-pressure observation.
--
-- Reuses the existing WorldCensus -> SpatialIndex -> Perception frame. This
-- module never enumerates the engine zombie list and persists nothing.
PNC = PNC or {}
PNC.ZombieObservation = PNC.ZombieObservation or {}

local Observation = PNC.ZombieObservation
local Const = PNC.Const
local Core = PNC.Core
local Perception = PNC.Perception

Observation.VERSION = 1

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then return fallback end
    return value
end

function Observation.Classify(count)
    count = math.max(0, math.floor(finite(count, 0)))
    local band
    if count <= 0 then band = "none"
    elseif count <= 2 then band = "few"
    elseif count <= 5 then band = "several"
    elseif count <= 11 then band = "horde"
    else band = "massive_horde" end

    -- Compatibility labels are derived here so older presentation/world-fact
    -- fields no longer own separate threshold tables.
    local socialBand
    if count >= 8 then socialBand = "large"
    elseif count >= 5 then socialBand = "several"
    elseif count >= 3 then socialBand = "few" end

    local knowledgeBand
    if count >= 12 then knowledgeBand = "horde"
    elseif count >= 6 then knowledgeBand = "heavy"
    elseif count >= 3 then knowledgeBand = "moderate"
    else knowledgeBand = "light" end

    return {
        count = count,
        band = band,
        socialBand = socialBand,
        knowledgeBand = knowledgeBand,
    }
end

local function cacheValid(record, cached, now)
    if type(cached) ~= "table" then return false end
    local expiresAt = finite(cached.expiresAt, 0)
    if now >= expiresAt then return false end
    if tonumber(cached.z) ~= tonumber(record.z) then return false end
    local dx = (finite(record.x, 0) - finite(cached.x, 0))
    local dy = (finite(record.y, 0) - finite(cached.y, 0))
    return (dx * dx) + (dy * dy) <= 0.25
end

function Observation.Snapshot(record)
    local runtime = record and record.runtime or nil
    local value = runtime and runtime.zombieObservation or nil
    if type(value) ~= "table" then return nil end
    return {
        schemaVersion = Observation.VERSION,
        observedAt = value.observedAt,
        nearbyCount = value.nearbyCount,
        hordeCount = value.hordeCount,
        band = value.band,
        tacticalHorde = value.tacticalHorde == true,
        source = value.source,
    }
end

local function resolveTurnedIdentity(zObj)
    if not zObj then return nil end
    if PNC.BodyLifecycle and type(PNC.BodyLifecycle.ResolveReanimatedIdentity) == "function" then
        return PNC.BodyLifecycle.ResolveReanimatedIdentity(zObj)
    end
    local md = zObj.getModData and zObj:getModData() or nil
    if type(md) == "table" and md.PNC_ReanimatedFrom ~= nil and tostring(md.PNC_ReanimatedFrom) ~= "" then
        return {
            id = tostring(md.PNC_ReanimatedFrom),
            name = tostring(md.PNC_ReanimatedName or "Unknown NPC"),
            displayName = tostring(md.PNC_ReanimatedName or "Unknown NPC"),
            factionID = md.PNC_ReanimatedFactionId,
            ownerOnlineID = md.PNC_ReanimatedOwnerOnlineID,
            ownerUsername = md.PNC_ReanimatedOwnerUsername,
            abstractGroupId = md.PNC_ReanimatedGroupId,
            colonyOwned = md.PNC_ReanimatedColonyOwned == true,
            x = zObj.getX and tonumber(zObj:getX()) or 0,
            y = zObj.getY and tonumber(zObj:getY()) or 0,
            z = zObj.getZ and tonumber(zObj:getZ()) or 0,
        }
    end
    -- Fallback when BodyLifecycle is not loaded in isolated unit tests:
    -- read either getContainer() (IsoDeadBody) or getInventory() (IsoZombie).
    if type(md) == "table" and md.PNC_ReanimatedCardChecked ~= true then
        md.PNC_ReanimatedCardChecked = true
        local inv = (zObj.getContainer and zObj:getContainer())
            or (zObj.getInventory and zObj:getInventory()) or nil
        local items = inv and inv.getItems and inv:getItems() or nil
        if items and items.size and items.get then
            local count = math.min(tonumber(items:size()) or 0, 64)
            for idx = 0, count - 1 do
                local item = items:get(idx)
                local imd = item and item.getModData and item:getModData() or nil
                if type(imd) == "table" and imd.PNC_IDCard == true
                    and imd.PNC_IDCardNPCId ~= nil and tostring(imd.PNC_IDCardNPCId) ~= ""
                then
                    md.PNC_ReanimatedFrom = tostring(imd.PNC_IDCardNPCId)
                    md.PNC_ReanimatedName = tostring(imd.PNC_IDCardNPCName or "Unknown NPC")
                    if imd.PNC_IDCardFactionId then
                        md.PNC_ReanimatedFactionId = tostring(imd.PNC_IDCardFactionId)
                    end
                    if imd.PNC_IDCardOwnerOnlineID ~= nil then
                        md.PNC_ReanimatedOwnerOnlineID = tonumber(imd.PNC_IDCardOwnerOnlineID)
                    end
                    if imd.PNC_IDCardColonyOwned == true then
                        md.PNC_ReanimatedColonyOwned = true
                    end
                    return resolveTurnedIdentity(zObj)
                end
            end
        end
    end
    return nil
end

local function isRecognizedTurnedAlly(observer, victim)
    if type(observer) ~= "table" or type(victim) ~= "table" then return false end
    local obsFid = observer.affiliation and observer.affiliation.factionID or observer.factionID
    if obsFid and victim.factionID and tostring(obsFid) == tostring(victim.factionID) then
        return true
    end
    if observer.ownerOnlineID ~= nil and victim.ownerOnlineID ~= nil
        and tonumber(observer.ownerOnlineID) == tonumber(victim.ownerOnlineID)
    then
        return true
    end
    if observer.ownerUsername and victim.ownerUsername
        and tostring(observer.ownerUsername) ~= ""
        and tostring(observer.ownerUsername) == tostring(victim.ownerUsername)
    then
        return true
    end
    if observer.colonyOwned == true and victim.colonyOwned == true then
        return true
    end
    local rels = PNC.Relationships
    if rels and type(rels.Get) == "function" then
        local row = rels.Get(observer.id, "npc:" .. tostring(victim.id))
            or rels.Get(observer.id, tostring(victim.id))
        if type(row) == "table" and (type(row.bond) == "table" or (tonumber(row.approval) or 0) >= 25) then
            return true
        end
    end
    return false
end

local REENCOUNTER_COOLDOWN_MS = 45000
local MAX_SIGHTING_REPEATS = 3

-- Ongoing visual sighting detection for turned former allies/squadmates.
-- Reuses the already-cached Perception frame (zero extra spatial queries) so
-- NPCs recognize turned friends even if they died off-screen or behind a wall,
-- and can react again on later re-encounters (45s cooldown, up to 3 times).
local function observeTurnedAlliesInFrame(record, nearbyRadius, now)
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not beats or type(beats.OnNPCReanimated) ~= "function" then return end
    if record.health and record.health.state == "incapacitated" then return end
    local entries = nil
    if Perception and type(Perception.GetVisibleZombieEntries) == "function" then
        entries = Perception.GetVisibleZombieEntries(record, nearbyRadius)
    elseif Perception and type(Perception.GetZombieFrame) == "function" then
        local frame = Perception.GetZombieFrame(record, nearbyRadius)
        entries = type(frame) == "table" and frame.entries or nil
    end
    if type(entries) ~= "table" or #entries == 0 then return end
    local rt = record.runtime
    local seen = rt.seenReanimatedIds
    local limit = math.min(#entries, 12)
    for i = 1, limit do
        local e = entries[i]
        local zObj = e and (e.zombie or e.worldObject) or nil
        if zObj and (e.visible ~= false) then
            local victim = resolveTurnedIdentity(zObj)
            if victim and victim.id ~= tostring(record.id or "") then
                local prev = seen and seen[victim.id] or nil
                local prevAt = type(prev) == "table" and (tonumber(prev.at) or 0) or (tonumber(prev) or 0)
                local prevCount = type(prev) == "table" and (tonumber(prev.count) or 1) or (prev ~= nil and 1 or 0)
                local canEmit = prev == nil
                    or (prevCount < MAX_SIGHTING_REPEATS and now >= prevAt and (now - prevAt) >= REENCOUNTER_COOLDOWN_MS)
                if canEmit then
                    if isRecognizedTurnedAlly(record, victim) then
                        if not seen then
                            seen = {}
                            rt.seenReanimatedIds = seen
                            rt.seenReanimatedOrder = {}
                        end
                        if seen[victim.id] == nil then
                            local order = rt.seenReanimatedOrder
                            while #order >= 24 do
                                local oldest = table.remove(order, 1)
                                seen[oldest] = nil
                            end
                            order[#order + 1] = victim.id
                        end
                        seen[victim.id] = { at = now, count = prevCount + 1 }
                        pcall(beats.OnNPCReanimated, victim, zObj, now, {
                            forcedSpeaker = record,
                            reencounter = prevCount >= 1,
                        })
                        return
                    end
                end
            end
        end
    end
end

function Observation.ObserveRecord(record, now)
    if not record or record.alive == false then return nil end
    if record.presenceState ~= nil
        and tostring(record.presenceState) ~= "live"
        and tostring(record.presenceState) ~= tostring(
            Const and Const.PRESENCE_LIVE or "live"
        )
    then return nil end
    if not Perception or type(Perception.CountZombiesInFrame) ~= "function" then
        return nil
    end

    record.runtime = record.runtime or {}
    now = finite(now, Core and Core.Now and Core.Now() or 0)
    local cached = record.runtime.zombieObservation
    if cacheValid(record, cached, now) then return cached end

    local nearbyRadius = finite(Const and Const.ZOMBIE_TARGET_RADIUS, 12)
    local hordeRadius = finite(Const and Const.COMBAT_HORDE_RADIUS, 5.5)
    local threshold = math.max(1,
        math.floor(finite(Const and Const.COMBAT_HORDE_COUNT, 4)))
    local nearby = math.max(0,
        math.floor(finite(Perception.CountZombiesInFrame(
            record, nearbyRadius), 0)))
    local horde = math.max(0,
        math.floor(finite(Perception.CountZombiesInFrame(
            record, hordeRadius), 0)))
    local classified = Observation.Classify(horde)
    local cacheMs = math.max(100,
        math.floor(finite(Const and Const.ZOMBIE_OBSERVATION_CACHE_MS, 750)))

    cached = {
        schemaVersion = Observation.VERSION,
        x = finite(record.x, 0),
        y = finite(record.y, 0),
        z = finite(record.z, 0),
        observedAt = now,
        expiresAt = now + cacheMs,
        nearbyCount = nearby,
        hordeCount = horde,
        band = classified.band,
        socialBand = classified.socialBand,
        knowledgeBand = classified.knowledgeBand,
        tacticalHorde = horde >= threshold,
        source = "perception_frame",
    }
    record.runtime.zombieObservation = cached

    -- This canonical observation sees both sides of the threshold, so it
    -- owns semantic horde episode transitions. Gameplay combat/follow systems
    -- may consume the same cached facts but must not independently emit horde
    -- semantic events.
    local hooks = PNC and PNC.SocialEventHooks
    if hooks and type(hooks.ObserveZombieHorde) == "function" then
        hooks.ObserveZombieHorde(
            record, horde, threshold, now, "zombie_observation"
        )
    end
    if nearby > 0 then
        observeTurnedAlliesInFrame(record, nearbyRadius, now)
    end
    return cached
end

return Observation
