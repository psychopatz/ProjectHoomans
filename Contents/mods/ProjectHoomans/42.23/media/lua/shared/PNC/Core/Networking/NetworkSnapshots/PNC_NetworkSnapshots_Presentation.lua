--[[
    PNC Network Snapshots - Presentation
    Serializes travel, map, identity, and faction presentation state.
]]

local Network = PNC.Network
local Parts = Network.Internal.SnapshotParts
local Core = PNC.Core
local IdentityVerifier = PNC.Identity and PNC.Identity.Verifier

local HOSTILITY_SUMMARY_CACHE_MS = 1000

local function markHostileKey(map, key)
    if key == nil then return map end
    local s = tostring(key)
    if s == "" then return map end
    map = map or {}
    map[s] = true
    return map
end

local function markHostilePlayer(map, player)
    if not player then return map end
    if PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
        map = markHostileKey(map, PNC.PlayerCharacters.GetEntityKey(player))
    end
    if type(player.getUsername) == "function" then
        local ok, u = pcall(player.getUsername, player)
        if ok and u ~= nil and tostring(u) ~= "" then
            map = markHostileKey(map, "user:" .. tostring(u))
            map = markHostileKey(map, tostring(u))
        end
    end
    if type(player.getOnlineID) == "function" then
        local ok, oid = pcall(player.getOnlineID, player)
        if ok and oid ~= nil then
            map = markHostileKey(map, "oid:" .. tostring(oid))
        end
    end
    return map
end

-- Unified authority-side hostility projection (SP + MP). Captures static
-- hostility flags, per-player faction war/aggression/toll intent, personal
-- enemy relationships (including DynamicTrading betrayal), and active combat
-- targeting of a player or their colonists.
function Parts.BuildHostilitySummary(record)
    if type(record) ~= "table" then return nil end
    local rt = type(record.runtime) == "table" and record.runtime or nil
    local now = Core and type(Core.Now) == "function" and tonumber(Core.Now()) or 0
    local target = rt and (rt.target or rt.combatTarget) or nil
    local cacheKey = tostring(record.tacticalClass or "")
        .. "|" .. tostring(record.recordRevision or 0)
        .. "|" .. tostring(rt and rt.factionBehaviorAt or 0)
        .. "|" .. tostring(target and target.kind or "")
        .. ":" .. tostring(target and (target.id or target.username or target.onlineID) or "")
    local cached = rt and rt._hostilitySummaryCache or nil
    if cached and cached.key == cacheKey and now >= cached.at
        and (now - cached.at) < HOSTILITY_SUMMARY_CACHE_MS
    then
        return cached.summary
    end

    local raw = type(record.hostility) == "table" and record.hostility or {}
    local hostilePlayerKeys = nil
    local isOwned = record.recruited == true or record.colonyOwned == true

    if not isOwned then
        local rels = record.social and record.social.relationships or nil
        if type(rels) == "table" then
            for targetKey, rel in pairs(rels) do
                if type(rel) == "table" then
                    local st = string.lower(tostring(rel.state or rel.category or ""))
                    if st == "enemy" or st == "hostile" then
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, targetKey)
                    end
                end
            end
        end

        if type(target) == "table" then
            local tKind = string.lower(tostring(target.kind or ""))
            if tKind == "player" then
                if target.player then
                    hostilePlayerKeys = markHostilePlayer(hostilePlayerKeys, target.player)
                end
                if target.username and tostring(target.username) ~= "" then
                    hostilePlayerKeys = markHostileKey(hostilePlayerKeys, "user:" .. tostring(target.username))
                    hostilePlayerKeys = markHostileKey(hostilePlayerKeys, tostring(target.username))
                end
                if target.onlineID ~= nil then
                    hostilePlayerKeys = markHostileKey(hostilePlayerKeys, "oid:" .. tostring(target.onlineID))
                end
            elseif tKind == "npc" then
                local tRec = target.record
                    or (target.id and PNC.Registry and PNC.Registry.Get
                        and PNC.Registry.Get(target.id)) or nil
                if type(tRec) == "table" and (tRec.recruited == true or tRec.colonyOwned == true) then
                    if tRec.ownerUsername and tostring(tRec.ownerUsername) ~= "" then
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, "user:" .. tostring(tRec.ownerUsername))
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, tostring(tRec.ownerUsername))
                    end
                    if tRec.ownerOnlineID ~= nil then
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, "oid:" .. tostring(tRec.ownerOnlineID))
                    end
                    if tRec.ownerCharacterUUID and tostring(tRec.ownerCharacterUUID) ~= "" then
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, tostring(tRec.ownerCharacterUUID))
                    end
                    local tFid = tRec.affiliation and tRec.affiliation.factionID or nil
                    local tFac = tFid and PNC.Factions and PNC.Factions.Registry
                        and PNC.Factions.Registry.byID and PNC.Factions.Registry.byID[tFid] or nil
                    if tFac and tFac.ownerPlayerKey then
                        hostilePlayerKeys = markHostileKey(hostilePlayerKeys, tFac.ownerPlayerKey)
                    end
                end
            end
        end

        local fb = PNC.FactionBehavior
        local factions = PNC.Factions
        if Core and type(Core.ForEachPlayer) == "function"
            and ((fb and type(fb.ResolveIntent) == "function")
                or (factions and type(factions.CanNPCTargetPlayer) == "function"))
        then
            Core.ForEachPlayer(function(player)
                if not player then return end
                local isHostile = false
                if fb and type(fb.ResolveIntent) == "function" then
                    local okI, res = pcall(fb.ResolveIntent, record, player, { suppressTelemetry = true })
                    isHostile = okI and type(res) == "table" and res.attackAllowed == true
                elseif factions and type(factions.CanNPCTargetPlayer) == "function" then
                    local okT, canTarget = pcall(factions.CanNPCTargetPlayer, record, player)
                    isHostile = okT and canTarget == true
                end
                if isHostile then
                    hostilePlayerKeys = markHostilePlayer(hostilePlayerKeys, player)
                end
            end)
        end
    end

    local summary = {
        mode = raw.mode,
        attackPlayers = raw.attackPlayers == true,
        attackNPCs = raw.attackNPCs == true,
        attackZombies = raw.attackZombies == true,
        hostilePlayerKeys = hostilePlayerKeys,
    }
    if rt then
        rt._hostilitySummaryCache = { key = cacheKey, at = now, summary = summary }
    end
    return summary
end

function Parts.BuildIdentityOwnershipSummary(record)
    local affiliation = type(record) == "table"
        and type(record.affiliation) == "table"
        and record.affiliation or {}
    local factionID = affiliation.factionID
    local recruited = record and record.recruited == true or false
    local ownerUsername = record and record.ownerUsername or nil
    local ownerOnlineID = record and record.ownerOnlineID or nil
    if IdentityVerifier and IdentityVerifier.BuildOwnershipSummary then
        local ownership = IdentityVerifier.BuildOwnershipSummary(record)
        factionID = ownership.factionID
        recruited = ownership.recruited
        ownerUsername = ownership.ownerUsername
        ownerOnlineID = ownership.ownerOnlineID
        return {
            factionID = factionID,
            recruited = recruited,
            colonyOwned = ownership.colonyOwned,
            ownerUsername = ownerUsername,
            ownerOnlineID = ownerOnlineID,
        }
    end
    return {
        factionID = factionID,
        recruited = recruited,
        colonyOwned = IdentityVerifier
            and IdentityVerifier.IsColonyOwnedNPC(record)
            or recruited,
        ownerUsername = ownerUsername,
        ownerOnlineID = ownerOnlineID,
    }
end

function Parts.BuildTravelSummary(record, includeRoute)
    if PNC.Travel and PNC.Travel.Service
        and PNC.Travel.Service.IsFollowOwned
        and PNC.Travel.Service.IsFollowOwned(record)
    then
        return nil
    end
    return PNC.Travel
        and PNC.Travel.Model
        and PNC.Travel.Model.BuildSummary
        and PNC.Travel.Model.BuildSummary(record and record.travel, includeRoute)
        or nil
end

function Parts.BuildMapPresentationSummary(record)
    return PNC.MapPresentation
        and PNC.MapPresentation.BuildSummary
        and PNC.MapPresentation.BuildSummary(
            record and record.mapPresentation
        )
        or nil
end

function Parts.BuildIdentitySummary(record)
    local summary = PNC.Identity and PNC.Identity.GetCharacterSummary and PNC.Identity.GetCharacterSummary(record) or {}
    return {
        displayName = summary.displayName,
        archetypeID = summary.archetypeID or record.archetypeID,
        archetypeLabel = summary.archetypeLabel or record.archetypeLabel,
        identitySeed = summary.identitySeed or record.identitySeed,
        isFemale = summary.isFemale == true or record.isFemale == true,
        survivor = Core.DeepCopy(summary.survivor or {}),
    }
end

function Parts.BuildOrganizationalFactionSummary(record)
    local affiliation = type(record) == "table"
        and record.affiliation or nil
    local factionID = IdentityVerifier
        and IdentityVerifier.GetFactionID(record)
        or type(affiliation) == "table"
            and affiliation.factionID or nil
    if not factionID then return nil end
    local faction
    if PNC.Factions and PNC.Factions.GetPresentation then
        faction = PNC.Factions.GetPresentation(factionID)
    elseif PNC.Factions and PNC.Factions.Get then
        faction = PNC.Factions.Get(factionID)
    end
    return {
        id = tostring(factionID),
        factionID = tostring(factionID),
        name = faction and tostring(faction.name)
            or tostring(factionID),
        archetypeID = faction
            and faction.archetypeID or nil,
        emblem = faction
            and Core.DeepCopy(faction.emblem) or nil,
        membershipStatus =
            affiliation.membershipStatus,
        role = affiliation.role,
        rank = affiliation.rank,
    }
end

function Parts.BuildWorldDiscoverySummary(record)
    local affiliation = type(record) == "table"
        and type(record.affiliation) == "table"
        and record.affiliation or {}
    local generation = type(record) == "table"
        and type(record.generation) == "table"
        and record.generation or {}
    local source = tostring(generation.source or "")
    local populationGenerated = string.find(
        source, "WORLD_POPULATION_", 1, true
    ) == 1
    if not populationGenerated and affiliation.factionID
        and PNC.Factions and PNC.Factions.Get
    then
        local faction = PNC.Factions.Get(affiliation.factionID)
        populationGenerated = faction and faction.tags
            and faction.tags.populationGenerated == true or false
    end
    if not populationGenerated then return nil end
    return {
        populationGenerated = true,
        communityID = affiliation.communityID,
        factionID = affiliation.factionID,
    }
end

return Parts
