-- Lightweight persisted death locations. Full NPC records are retired at
-- death; these markers exist only while the corresponding engine corpse can
-- still be found at the recorded square.

PNC = PNC or {}
PNC.Registry = PNC.Registry or {}

local Registry = PNC.Registry
local Core = PNC.Core
local Settings = PNC.Sandbox
local NPCShards = PNC.Persistence and PNC.Persistence.NPCShards
    or require "PNC/Core/Persistence/PNC_NPCShardStore"

Registry.DeathMarkers = Registry.DeathMarkers or {}
Registry.DeathMarkerRuntime = Registry.DeathMarkerRuntime or {}

local function normalizeString(value)
    if value == nil or value == "" then return nil end
    return tostring(value)
end

-- Death markers are a player-facing colony record, not a general NPC
-- cemetery. Only faction membership in a player faction is eligible.
function Registry.IsColonyOwnedNPC(record)
    if type(record) ~= "table" then return false end
    if PNC.Identity and PNC.Identity.Verifier
        and PNC.Identity.Verifier.IsColonyOwnedNPC
    then
        return PNC.Identity.Verifier.IsColonyOwnedNPC(record)
    end
    return record.colonyOwned == true
end

local function normalizeMarker(source, fallbackID)
    local marker
    local colonyOwned
    if type(source) ~= "table" then return nil end
    colonyOwned = source.colonyOwned == true
    marker = {
        id = normalizeString(source.id or fallbackID),
        name = normalizeString(source.name or source.displayName) or "Unknown NPC",
        x = tonumber(source.x) or 0,
        y = tonumber(source.y) or 0,
        z = tonumber(source.z) or 0,
        corpseToken = normalizeString(source.corpseToken or source.token),
        createdWorldHour = tonumber(source.createdWorldHour) or 0,
        factionID = source.factionID
            or source.affiliation and source.affiliation.factionID,
        factionName = normalizeString(source.factionName
            or source.corpse and source.corpse.factionName),
        ownerOnlineID = source.ownerOnlineID ~= nil and tonumber(source.ownerOnlineID) or nil,
        ownerUsername = normalizeString(source.ownerUsername),
        abstractGroupId = normalizeString(source.abstractGroupId),
        infected = source.infected == true,
        colonyOwned = colonyOwned,
        colonist = colonyOwned,
        lifecycleOnly = source.lifecycleOnly == true
            or (source.infected == true and colonyOwned ~= true),
        portrait = PNC.Identity
            and PNC.Identity.NormalizePortraitSummary
            and PNC.Identity.NormalizePortraitSummary(source.portrait)
            or nil,
        reanimationDelaySeconds = math.max(
            1,
            tonumber(source.reanimationDelaySeconds) or 3
        ),
    }
    return marker.id and marker or nil
end

local function runtimeFor(marker, fresh)
    local id = marker and tostring(marker.id) or nil
    local runtime
    if not id then return nil end
    runtime = Registry.DeathMarkerRuntime[id]
    if not runtime then
        runtime = {
            createdAt = Core.Now(),
            reanimateAt = marker.infected == true
                and (fresh == true
                    and Core.Now() + marker.reanimationDelaySeconds * 1000
                    or Core.Now())
                or 0,
            missingSinceAt = 0,
            corpseState = "unresolved",
            reanimationSpawned = false,
            reanimationSpawnInProgress = false,
            reanimationSpawnAttempts = 0,
            nextReanimationSpawnAt = 0,
        }
        Registry.DeathMarkerRuntime[id] = runtime
    end
    return runtime
end

function Registry.LoadDeathMarkers(directory)
    local source = type(directory and directory.deathMarkers) == "table"
        and directory.deathMarkers or {}
    local loaded = {}
    local id
    local marker
    local discarded = 0
    Registry.DeathMarkerRuntime = {}
    for id, marker in pairs(source) do
        marker = normalizeMarker(marker, id)
        if marker then
            if marker.colonyOwned == true
                or (marker.lifecycleOnly == true and marker.infected == true)
            then
                loaded[marker.id] = marker
                runtimeFor(marker, false)
            else
                discarded = discarded + 1
            end
        end
    end
    local _, pruned = NPCShards.PruneDeathMarkers(loaded)
    directory.deathMarkers = loaded
    Registry.DeathMarkers = loaded
    if discarded > 0 or pruned > 0 then
        -- Persist the compacted directory on the next normal save.  Do not
        -- broadcast startup cleanup: no client should retain a stale marker
        -- after a fresh roster sync.
        Registry.DirectoryDirty = true
    end
    return loaded
end

function Registry.AddDeathMarker(record)
    local directory
    local infection = record and record.health and record.health.body
        and record.health.body.infection or nil
    local corpse = record and record.corpse or nil
    local marker
    local colonyOwned
    local infected
    if Core.IsAuthority and not Core.IsAuthority() then return nil end
    if not record or not record.id or not Registry.GetStorageDirectory then
        return nil
    end
    colonyOwned = Registry.IsColonyOwnedNPC(record) == true
    infected = infection and infection.fatal == true or false
    -- Death markers have two consumers: player-visible colony death records
    -- and the short-lived corpse lifecycle needed for Knox reanimation.
    -- Unowned NPCs only receive the latter when infected.
    if not colonyOwned and not infected then return nil end
    directory = Registry.GetStorageDirectory()
    marker = normalizeMarker({
        id = record.id,
        name = record.name or record.displayName,
        x = corpse and corpse.x or record.x,
        y = corpse and corpse.y or record.y,
        z = corpse and corpse.z or record.z,
        corpseToken = corpse and corpse.token,
        createdWorldHour = corpse and corpse.createdWorldHour,
        infected = infected,
        colonyOwned = colonyOwned,
        colonist = colonyOwned,
        lifecycleOnly = not colonyOwned and infected or false,
        factionID = PNC.Identity and PNC.Identity.Verifier
            and PNC.Identity.Verifier.GetFactionID(record)
            or record.affiliation and record.affiliation.factionID,
        factionName = record.corpse and record.corpse.factionName,
        ownerOnlineID = record.ownerOnlineID,
        ownerUsername = record.ownerUsername,
        abstractGroupId = record.abstractGroupId,
        portrait = PNC.Identity
            and PNC.Identity.BuildPortraitSummary
            and PNC.Identity.BuildPortraitSummary(record)
            or nil,
        reanimationDelaySeconds = Settings and Settings.NPCReanimationSeconds
            and Settings.NPCReanimationSeconds() or 3,
    })
    if not marker then return nil end
    directory.deathMarkers[marker.id] = marker
    NPCShards.PruneDeathMarkers(directory.deathMarkers)
    Registry.DeathMarkers = directory.deathMarkers
    Registry.DeathMarkerRuntime[marker.id] = nil
    for id, _ in pairs(Registry.DeathMarkerRuntime) do
        if not directory.deathMarkers[id] then
            Registry.DeathMarkerRuntime[id] = nil
        end
    end
    if directory.deathMarkers[marker.id] then
        runtimeFor(marker, true)
    end
    Registry.DirectoryDirty = true
    return marker
end

function Registry.GetDeathMarker(id)
    return id ~= nil and Registry.DeathMarkers[tostring(id)] or nil
end

function Registry.GetDeathMarkerRuntime(id)
    local marker = Registry.GetDeathMarker(id)
    return marker and runtimeFor(marker, false) or nil
end

function Registry.ForEachDeathMarker(callback)
    local id
    local marker
    if type(callback) ~= "function" then return end
    for id, marker in pairs(Registry.DeathMarkers) do
        callback(marker, id)
    end
end

function Registry.RemoveDeathMarker(id, reason)
    local directory
    local marker
    if Core.IsAuthority and not Core.IsAuthority() then return false end
    if id == nil or not Registry.GetStorageDirectory then return false end
    id = tostring(id)
    directory = Registry.GetStorageDirectory()
    marker = Registry.DeathMarkers[id]
    Registry.DeathMarkers[id] = nil
    Registry.DeathMarkerRuntime[id] = nil
    directory.deathMarkers[id] = nil
    Registry.DirectoryDirty = true
    if not (marker and marker.lifecycleOnly == true) then
        if PNC.Network and PNC.Network.BroadcastDeathMarkerRemoval then
            PNC.Network.BroadcastDeathMarkerRemoval(
                id,
                reason or "corpse_removed"
            )
        elseif PNC.Network and PNC.Network.BroadcastRemoval then
            PNC.Network.BroadcastRemoval(id, reason or "corpse_removed")
        end
    end
    return true
end

return Registry
