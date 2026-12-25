if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

require "PNC/Director/SurvivorWorldExtensions/PNC_SurvivorWorldExtensions_Core"
-- [folded: PNC_SurvivorWorldExtensions_Factions.lua]
do
local Extensions = PNC.SurvivorWorldExtensions
local I = Extensions.Internal

local GENERIC_RELATION_FIELDS = {
    standing = true,
    trust = true,
    fear = true,
    grievance = true,
    state = true,
    previousState = true,
    atWar = true,
    allied = true,
    truceUntil = true,
    warStartedAt = true,
    warEndedAt = true,
    revision = true,
    targetFactionID = true,
    schemaVersion = true,
}

local function hasEntries(value)
    if type(value) ~= "table" then return false end
    for _ in pairs(value) do
        return true
    end
    return false
end

local function relationDetails(relation)
    local output = {}
    for key, value in pairs(
        type(relation) == "table" and relation or {}
    ) do
        if not GENERIC_RELATION_FIELDS[key] then
            output[key] = I.Copy(value)
        end
    end
    return output
end

local function factionExtension(faction)
    local details = {}
    for targetID, relation in pairs(
        type(faction.relations) == "table"
            and faction.relations or {}
    ) do
        local extra = relationDetails(relation)
        if hasEntries(extra) then details[targetID] = extra end
    end
    return {
        ownerPlayerKey = faction.ownerPlayerKey,
        playerMemberKeys = I.Copy(faction.playerMemberKeys or {}),
        policy = I.Copy(faction.policy),
        provision = I.Copy(faction.provision),
        banner = I.Copy(faction.banner),
        playerPacifications = I.Copy(
            faction.playerPacifications or {}
        ),
        excursion = I.Copy(faction.excursion),
        mobile = I.Copy(faction.mobile),
        needs = I.Copy(faction.needs),
        relationDetails = details,
    }
end

function Extensions.CaptureFactions()
    local output = {}
    local registry = PNC.Factions and PNC.Factions.Registry
    for factionID, faction in pairs(
        registry and registry.byID or {}
    ) do
        output[factionID] = factionExtension(faction)
    end
    return output
end

local function mergeRelation(coreRelation, detail)
    local output = I.Copy(detail or {})
    for key, value in pairs(coreRelation or {}) do
        if key ~= "targetFactionID" then
            output[key] = I.Copy(value)
        end
    end
    return output
end

local function rawFaction(coreFaction, extension)
    extension = type(extension) == "table" and extension or {}
    local output = I.Copy(extension)
    output.relationDetails = nil
    output.id = coreFaction.id
    output.name = coreFaction.name
    output.archetypeID = coreFaction.archetypeID
    output.status = coreFaction.status
    output.createdAt = coreFaction.createdAt
    output.archivedAt = coreFaction.archivedAt
    output.leaderNPCID = coreFaction.leaderActorID
    output.memberIDs = I.SetFromArray(
        coreFaction.memberActorIDs
    )
    output.tags = I.Copy(coreFaction.tags or {})
    output.revision = coreFaction.revision
    output.relations = {}

    for targetID, relation in pairs(
        coreFaction.relations or {}
    ) do
        output.relations[targetID] = mergeRelation(
            relation,
            extension.relationDetails
                and extension.relationDetails[targetID]
        )
    end
    return output
end

function Extensions.RebuildFactions(coreSnapshot)
    local raw = {
        schemaVersion =
            PNC.FactionConstants.REGISTRY_SCHEMA_VERSION,
        revision = tonumber(coreSnapshot.revision) or 0,
        byID = {},
    }
    local extensions = Extensions.Registry.factions or {}
    for factionID, coreFaction in pairs(
        coreSnapshot.factions or {}
    ) do
        if Extensions.IsCoreFactionProjectable(coreFaction) then
            raw.byID[factionID] = rawFaction(
                coreFaction,
                extensions[factionID]
            )
        end
    end
    return PNC.FactionTypes.NormalizeFactionRegistry(raw)
end
end
-- [folded: PNC_SurvivorWorldExtensions_Communities.lua]
do
local Extensions = PNC.SurvivorWorldExtensions
local I = Extensions.Internal

local function communityExtension(community)
    local supplies = type(community.supplies) == "table"
        and community.supplies or {}
    return {
        renamePending = community.renamePending == true,
        archiveReason = community.archiveReason,
        destroyReason = community.destroyReason,
        capacity = I.Copy(community.capacity),
        suppliesExtra = {
            tools = tonumber(supplies.tools) or 0,
        },
    }
end

function Extensions.CaptureCommunities()
    local output = {}
    local registry = PNC.Communities
        and PNC.Communities.Registry
    for communityID, community in pairs(
        registry and registry.byID or {}
    ) do
        output[communityID] =
            communityExtension(community)
    end
    return output, I.Copy(
        registry and registry.sitesByID or {}
    )
end

local function rawCommunity(coreCommunity, extension)
    extension = type(extension) == "table"
        and extension or {}
    local resources = type(coreCommunity.resources) == "table"
        and coreCommunity.resources or {}
    local extra = type(extension.suppliesExtra) == "table"
        and extension.suppliesExtra or {}

    return {
        id = coreCommunity.id,
        factionID = coreCommunity.factionID,
        name = coreCommunity.name,
        renamePending = extension.renamePending == true,
        mode = coreCommunity.mode,
        status = coreCommunity.status,
        createdAt = coreCommunity.createdAt,
        archivedAt = coreCommunity.archivedAt,
        destroyedAt = coreCommunity.destroyedAt,
        archiveReason = extension.archiveReason,
        destroyReason = extension.destroyReason,
        home = I.Copy(coreCommunity.home),
        siteID = coreCommunity.siteID,
        leaderNPCID = coreCommunity.leaderActorID,
        memberIDs = I.SetFromArray(
            coreCommunity.memberActorIDs
        ),
        capacity = I.Copy(extension.capacity),
        security = coreCommunity.security,
        morale = coreCommunity.morale,
        supplies = {
            food = tonumber(resources.food) or 0,
            medicine = tonumber(resources.medical) or 0,
            ammunition = tonumber(resources.ammo) or 0,
            tools = tonumber(extra.tools) or 0,
            materials = tonumber(resources.materials) or 0,
        },
        revision = coreCommunity.revision,
    }
end

function Extensions.RebuildCommunities(coreSnapshot)
    local raw = {
        schemaVersion =
            PNC.CommunityConstants.REGISTRY_SCHEMA_VERSION,
        revision = tonumber(coreSnapshot.revision) or 0,
        byID = {},
        sitesByID = I.Copy(
            Extensions.Registry.sitesByID or {}
        ),
    }
    local extensions = Extensions.Registry.communities or {}
    for communityID, coreCommunity in pairs(
        coreSnapshot.communities or {}
    ) do
        if Extensions.IsCoreRecordProjectable(
            coreSnapshot, coreCommunity)
        then
            raw.byID[communityID] = rawCommunity(
                coreCommunity,
                extensions[communityID]
            )
            local sid = tostring(coreCommunity.siteID or ("site:" .. tostring(communityID)))
            raw.byID[communityID].siteID = sid
            local home = type(coreCommunity.home) == "table" and coreCommunity.home or nil
            if home and tonumber(home.x) and tonumber(home.y) and not raw.sitesByID[sid] then
                local hx = tonumber(home.x)
                local hy = tonumber(home.y)
                local hz = tonumber(home.z) or 0
                local hr = math.max(24, tonumber(home.radius) or 36)
                raw.sitesByID[sid] = {
                    id = sid,
                    kind = "building",
                    status = coreCommunity.status == "active" and "occupied" or "vacant",
                    occupantCommunityID = coreCommunity.status == "active" and communityID or nil,
                    home = { x = hx, y = hy, z = hz, radius = hr },
                    bounds = {
                        minX = math.floor(hx - 12),
                        maxX = math.floor(hx + 12),
                        minY = math.floor(hy - 12),
                        maxY = math.floor(hy + 12),
                        minZ = hz,
                        maxZ = hz,
                    },
                    createdAt = tonumber(coreCommunity.createdAt) or 0,
                }
            end
        end
    end
    return PNC.CommunityTypes.NormalizeRegistry(raw)
end
end
require "PNC/Director/SurvivorWorldExtensions/PNC_SurvivorWorldExtensions_Abstract"
return require
    "PNC/Director/SurvivorWorldExtensions/PNC_SurvivorWorldExtensions_Cutover"
