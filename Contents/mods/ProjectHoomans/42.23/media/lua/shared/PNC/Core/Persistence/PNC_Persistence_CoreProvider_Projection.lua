-- Core actor projection, canonical lookup, and promotion eligibility checks.

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Adapter = PNC.Persistence.CoreProvider
local Internal = Adapter.Internal
local OptionalPolicy = Internal.OptionalPolicy
local CoreActorExtension = Internal.CoreActorExtension
local AFFILIATION_EXTENSION = Internal.AFFILIATION_EXTENSION
local actors = Internal.actors
local displayName = Internal.displayName
local position = Internal.position
local cloneTable = Internal.cloneTable
local tablesEqual = Internal.tablesEqual

local function projectProviderLease(record, leaseID)
    record.runtime.coreProviderLease = leaseID
    -- Provider ownership may outlive several physical MP shells. Only
    -- BodyLifecycle assigns the physical incarnation on an MP server.
    if not PC_RuntimeRole.IsServer() then record.runtime.bodyLease = leaseID end
end

local function buildRecord(actor, baseRecord)
    local record = type(baseRecord) == "table" and baseRecord or nil
    if not record and actor and PNC.Registry
        and type(PNC.Registry.Get) == "function"
    then
        record = PNC.Registry.Get(actor.actorId)
    end
    record = type(record) == "table" and record or {}
    local lease = actor and actor.providerLease or {}
    local point = position(actor)
    record.id = tostring(actor.actorId)
    record.name = displayName(actor)
    record.displayName = record.name
    record.identity = actor.identity
    record.appearance = actor.appearance
    if PNC.Persistence and PNC.Persistence.CoreSocial
        and type(PNC.Persistence.CoreSocial.FromCoreSocial) == "function"
        and type(actor.social) == "table"
    then
        record.social = PNC.Persistence.CoreSocial.FromCoreSocial(
            actor.social,
            record.social
        ) or actor.social
    else
        record.social = actor.social
    end
    record.personalInventory = actor.personalInventory
    record.coreActorID = tostring(actor.actorId)
    record.x = point.x
    record.y = point.y
    record.z = point.z
    record.runtime = record.runtime or {}
    if OptionalPolicy then
        OptionalPolicy.ClearUnavailable(record)
    end
    record.runtime.coreActorID = tostring(actor.actorId)
    projectProviderLease(record, lease.leaseID)
    record.runtime.coreProvider = lease.provider
    if lease.state == "materialized" then
        record.presenceState = PNC.Const.PRESENCE_LIVE
    elseif lease.state == "abstract" then
        record.presenceState = PNC.Const.PRESENCE_ABSTRACT
    end
    return record
end

local function survivorWorldAffiliation(actor)
    local extensions = actor
        and type(actor.extensions) == "table"
        and actor.extensions or {}
    local affiliation = extensions[AFFILIATION_EXTENSION]
    return type(affiliation) == "table" and affiliation or nil
end

local function coreActorDefinition(actor, projected)
    local affiliation = survivorWorldAffiliation(actor) or {}
    local identity = actor and actor.identity or {}
    local world = projected and projected.world or actor and actor.world or {}
    local location = world and world.location or {}
    local point = location and location.position or {}
    local lease = actor and actor.providerLease or {}
    return {
        id = tostring(actor.actorId),
        displayName = projected and projected.displayName
            or identity.displayName,
        identitySeed = identity.identitySeed,
        identity = identity,
        appearance = projected and projected.appearance
            or actor.appearance,
        personalInventory = projected and projected.personalInventory
            or actor.personalInventory,
        archetypeID = actor.archetypeID
            or identity.archetypeID
            or "core.survivor",
        tacticalClass = "neutral",
        x = tonumber(point.x) or 0,
        y = tonumber(point.y) or 0,
        z = tonumber(point.z) or 0,
        coreActorID = tostring(actor.actorId),
        factionID = affiliation.factionID,
        factionName = affiliation.factionName,
        factionArchetypeID = affiliation.factionArchetypeID,
        factionRole = affiliation.role,
        communityID = affiliation.communityID,
        groupID = affiliation.groupID,
        runtime = {
            coreActorID = tostring(actor.actorId),
            coreProviderLease = lease.leaseID,
            coreProvider = lease.provider,
            coreProviderState = lease.state,
            coreProviderBodyID = lease.bodyID,
        },
    }
end

local function applyCoreActorProjection(record, actor, projected, options)
    options = type(options) == "table" and options or {}
    local definition = coreActorDefinition(actor, projected)
    local changed = false
    local isLive = record.presenceState == (PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
        or (PNC.Registry and PNC.Registry.GetLiveZombie
            and PNC.Registry.GetLiveZombie(definition.id) ~= nil)
    local function assign(key, value)
        if value ~= nil and record[key] ~= value then
            record[key] = value
            changed = true
        end
    end

    assign("name", definition.displayName)
    assign("displayName", definition.displayName)
    assign("identitySeed", definition.identitySeed)
    assign("identity", definition.identity)
    assign("appearance", definition.appearance)
    assign("personalInventory", definition.personalInventory)
    assign("archetypeID", definition.archetypeID)
    if not isLive then
        assign("x", definition.x)
        assign("y", definition.y)
        assign("z", definition.z)
    end
    assign("coreActorID", definition.coreActorID)
    assign("factionID", definition.factionID)
    assign("factionName", definition.factionName)
    assign("factionArchetypeID", definition.factionArchetypeID)
    assign("factionRole", definition.factionRole)
    assign("communityID", definition.communityID)
    assign("groupID", definition.groupID)
    if (not record.runtime or not record.runtime.coreAffiliationDirty)
        and PNC.FactionTypes and PNC.FactionTypes.NormalizeAffiliation
    then
        local affiliation = PNC.FactionTypes.NormalizeAffiliation(
            survivorWorldAffiliation(actor)
        )
        if not tablesEqual(record.affiliation, affiliation) then
            record.affiliation = affiliation
            changed = true
        end
    end
    if record.coreBacked ~= true then
        record.coreBacked = true
        changed = true
    end
    if record.persistenceAuthority ~= "core_extension" then
        record.persistenceAuthority = "core_extension"
        changed = true
    end

    record.runtime = record.runtime or {}
    for key, value in pairs(definition.runtime) do
        if value ~= nil and record.runtime[key] ~= value then
            record.runtime[key] = value
            changed = true
        end
    end
    record.coreRevision = tonumber(actor.revision) or tonumber(record.coreRevision) or 1
    local expectedPresence = definition.runtime.coreProviderState
        == "materialized"
        and PNC.Const.PRESENCE_LIVE
        or PNC.Const.PRESENCE_ABSTRACT
    if (not isLive or expectedPresence == PNC.Const.PRESENCE_LIVE)
        and record.presenceState ~= expectedPresence
    then
        record.presenceState = expectedPresence
        changed = true
    end
    if record.runtime.lifecycle == nil then
        record.runtime.lifecycle = {
            phase = expectedPresence == PNC.Const.PRESENCE_LIVE
                and "live" or "abstract",
            bodyState = expectedPresence == PNC.Const.PRESENCE_LIVE
                and "bound" or "missing",
            lastReason = "core_actor_promoted",
            lastTransitionAt = PNC.Core.Now(),
            lastAuditAt = 0,
            lastError = nil,
            corpseState = "none",
        }
        changed = true
    end
    if options.markDirty == true
        and changed
        and PNC.Registry
        and type(PNC.Registry.MarkDirty) == "function"
    then
        PNC.Registry.MarkDirty(record, "core_actor_hydration")
    end
    return record, changed
end

local function coreRegistry(core)
    local service = actors(core or PsychopatzCore)
    return service and service.DefaultRegistry or nil
end

local function resolveCanonicalActor(actorOrID, core)
    local reg = coreRegistry(core)
    local api = actors(core or PsychopatzCore)
    if type(actorOrID) == "table" then
        local id = tostring(actorOrID.actorId or actorOrID.actorID or "")
        if id == "" then return nil, "core_actor_id_missing" end
        if reg and type(reg.Get) == "function" then
            local live = reg:Get(id)
            if live then return live, id end
        end
        return actorOrID, id
    end
    local id = actorOrID ~= nil and tostring(actorOrID) or ""
    if id == "" then return nil, "actor_id_required" end
    local actor = reg and type(reg.Get) == "function" and reg:Get(id) or nil
    if not actor and api and type(api.Resolve) == "function" then
        actor = api.Resolve(id)
        if actor then
            id = tostring(actor.actorId or actor.actorID or id)
        end
    end
    if not actor then return nil, "core_actor_not_found" end
    return actor, id
end

local function hasInventoryBridgeDeps()
    return PNC.Inventory
        and PNC.Inventory.Internal
        and type(PNC.Inventory.Internal.createBaseInventory) == "function"
end

function Adapter.IsAliveCoreActor(actorID, core)
    if actorID == nil or tostring(actorID) == "" then return false end
    local reg = coreRegistry(core)
    if not reg then return false end
    local id = tostring(actorID)
    if type(reg.HasActiveActor) == "function" then
        return reg:HasActiveActor(id) == true
    end
    if type(reg.Has) == "function" then
        return reg:Has(id) == true
    end
    return type(reg.Get) == "function" and reg:Get(id) ~= nil
end

function Adapter.IsRetiredCoreActor(actorID, core)
    if actorID == nil or tostring(actorID) == "" then return false end
    local reg = coreRegistry(core)
    if not reg then return false end
    local id = tostring(actorID)
    if type(reg.GetTombstone) == "function" then
        return reg:GetTombstone(id) ~= nil
    end
    return (type(reg.tombstones) == "table" and reg.tombstones[id] ~= nil)
        or (type(reg.tombstoneAliases) == "table" and reg.tombstoneAliases[id] ~= nil)
end

function Adapter.GetCoreActorExtension(actorID, core)
    if actorID == nil or tostring(actorID) == "" then return nil end
    local reg = coreRegistry(core)
    if not reg then return nil end
    local id = tostring(actorID)
    if type(reg.GetExtension) == "function" then
        return reg:GetExtension(id, CoreActorExtension.EXTENSION_ID)
    end
    local actor = type(reg.Get) == "function" and reg:Get(id) or nil
    local exts = actor and type(actor.extensions) == "table"
        and actor.extensions or nil
    return exts and cloneTable(exts[CoreActorExtension.EXTENSION_ID]) or nil
end

function Adapter.CanPromoteCoreActor(actorOrID, core)
    core = core or PsychopatzCore
    local actor = resolveCanonicalActor(actorOrID, core)
    if type(actor) ~= "table" then
        return false, "core_actor_not_found"
    end
    if OptionalPolicy and not OptionalPolicy.ShouldProject(actor) then
        return false, "optional_provider_unavailable"
    end
    local exts = type(actor.extensions) == "table" and actor.extensions or {}
    local lease = type(actor.providerLease) == "table" and actor.providerLease or {}
    if survivorWorldAffiliation(actor)
        or exts[CoreActorExtension.EXTENSION_ID] ~= nil
        or lease.state == "abstract"
        or lease.state == "materialized"
    then
        return true
    end
    return false, "not_survivor_world_actor"
end


Internal.projectProviderLease = projectProviderLease
Internal.buildRecord = buildRecord
Internal.survivorWorldAffiliation = survivorWorldAffiliation
Internal.coreActorDefinition = coreActorDefinition
Internal.applyCoreActorProjection = applyCoreActorProjection
Internal.coreRegistry = coreRegistry
Internal.resolveCanonicalActor = resolveCanonicalActor
Internal.hasInventoryBridgeDeps = hasInventoryBridgeDeps
