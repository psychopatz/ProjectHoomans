-- Optional adapter for Core-owned provider leases. Project Hoomans keeps its
-- existing record, presence, and body lifecycle ownership; this adapter maps
-- the canonical Core projection into that lifecycle and back to a lease.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.Persistence = PNC.Persistence or {}

local Persistence = PNC.Persistence
local Adapter = Persistence.CoreProvider or {}
Persistence.CoreProvider = Adapter
local Types = PNC.Types
local OptionalPolicy = PNC.OptionalProviderPolicy
local ActorInventoryBridge =
    require "PNC/Core/Inventory/PNC_Inventory/Persistence/PNC_Inventory_ActorBridge"
local CoreActorExtension =
    require "PNC/Core/Persistence/PNC_CoreActorExtension"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

local OUTCOME_WRITTEN = Persistence.OUTCOME_WRITTEN or "WRITTEN"
local OUTCOME_TERMINAL =
    Persistence.OUTCOME_TERMINAL or "TERMINAL_OR_NOT_APPLICABLE"
local OUTCOME_RETRYABLE =
    Persistence.OUTCOME_RETRYABLE or "RETRYABLE_FAILURE"

Adapter.Metrics = Adapter.Metrics or {
    promotions = 0,
    demotions = 0,
    syncs = 0,
    startupRestores = 0,
    demotePumps = 0,
}
Adapter.LastDemotePumpAt = tonumber(Adapter.LastDemotePumpAt) or 0

local function actors(core)
    return core and core.Actors
end

local function provider(core)
    local service = actors(core)
    return service and service.Provider
end

local function owner(spec)
    return type(spec) == "table" and spec.owner or "ProjectHoomans"
end

local function providerID(spec)
    local value = type(spec) == "table" and spec.provider or nil
    value = tostring(value or "")
    return value ~= "" and value or "ProjectHoomans"
end

local function survivorWorldPresence()
    local presence = PsychopatzCore
        and PsychopatzCore.SurvivorWorldPresence or nil
    if not presence then
        presence = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
    end
    return presence
end

local function ensureAbstractLease(actor, record)
    local lease = actor and actor.providerLease or {}
    if lease.state ~= "released" then return actor end

    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local requested = tostring(runtime.coreProvider or "")
    if requested ~= "DTAbstract" and requested ~= "ProjectHoomans" then
        requested = "ProjectHoomans"
    end
    local adopted, reason = survivorWorldPresence().EnsureAbstract(
        actor.actorId,
        {
            provider = requested,
            owner = requested .. ":abstract",
            now = PNC.Core.Now(),
        }
    )
    if not adopted then return nil, reason end
    return adopted
end

local function displayName(actor)
    local identity = actor and actor.identity or {}
    local survivor = identity.survivor or {}
    return tostring(identity.displayName or (
        tostring(survivor.forename or "NPC") .. " "
            .. tostring(survivor.surname or "")))
end

local function position(actor)
    local world = actor and actor.world or {}
    local location = world.location or {}
    local point = location.position or {}
    return {
        x = tonumber(point.x) or 0,
        y = tonumber(point.y) or 0,
        z = tonumber(point.z) or 0,
    }
end

local ACTOR_IDENTITY_EXTENSION = "PsychopatzCore.ActorIdentity"
local AFFILIATION_EXTENSION = "PsychopatzCore.SurvivorWorld"

local function cloneTable(value)
    if PNC.Core and type(PNC.Core.DeepCopy) == "function" then
        return PNC.Core.DeepCopy(value)
    end
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do
        out[k] = cloneTable(v)
    end
    return out
end

local function tablesEqual(left, right)
    if left == right then return true end
    if type(left) ~= type(right) then return false end
    if type(left) ~= "table" then return false end
    for k, v in pairs(left) do
        if not tablesEqual(v, right[k]) then return false end
    end
    for k, _ in pairs(right) do
        if left[k] == nil then return false end
    end
    return true
end

local function recordAffiliation(source)
    local affiliation = type(source.affiliation) == "table"
        and cloneTable(source.affiliation) or {}
    -- A normalized Hoomans affiliation can explicitly clear membership.
    -- Older/provider records may only have the denormalized fields.
    if not affiliation.membershipStatus then
        affiliation.factionID = affiliation.factionID or source.factionID
        affiliation.communityID = affiliation.communityID or source.communityID
        affiliation.role = affiliation.role or source.factionRole or source.role
    end
    affiliation.groupID = source.groupID or affiliation.groupID
    if not (affiliation.factionID or affiliation.communityID or affiliation.groupID)
        and affiliation.membershipStatus ~= "unaffiliated"
    then
        return nil
    end
    if affiliation.factionID then
        affiliation.factionName = source.factionName or affiliation.factionName
        affiliation.factionArchetypeID =
            source.factionArchetypeID or affiliation.factionArchetypeID
    end
    return affiliation
end

-- Reconcile Hoomans records against the canonical Core actor registry. The
-- stable Hoomans record ID is the adoption key; Core's idempotent Ensure seam
-- prevents a reload or provider hot-plug from replacing an enriched actor.
function Adapter.AnnotateExistingCoreRecord(record, core)
    if type(record) ~= "table" or type(core) ~= "table" then
        return nil, "record_and_core_required"
    end
    local api = actors(core)
    if not api or type(api.Resolve) ~= "function"
        or type(api.AttachIdentity) ~= "function"
    then
        return nil, "core_actor_identity_api_unavailable"
    end

    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local reference = record.coreActorID or runtime.coreActorID or record.id
    local actor = api.Resolve(reference)
    if not actor then return nil, "core_actor_not_found" end
    local canonicalID = tostring(actor.actorId or actor.actorID or "")
    if canonicalID == "" then return nil, "core_actor_id_missing" end

    local currentIdentity = type(actor.extensions) == "table"
        and actor.extensions[ACTOR_IDENTITY_EXTENSION] or nil
    local hasRecordAlias = false
    local identityChanged = false
    local recordChanged = false
    for _, alias in ipairs(currentIdentity and currentIdentity.aliases or {}) do
        if tostring(alias) == tostring(record.id) then
            hasRecordAlias = true
            break
        end
    end
    local lease = actor.providerLease or {}
    local identityPatch = {}
    if record.id and tostring(record.id) ~= canonicalID
        and not hasRecordAlias
    then
        identityPatch.aliases = { tostring(record.id) }
        identityChanged = true
    end
    if type(currentIdentity) ~= "table"
        or currentIdentity.project ~= true
        or (not currentIdentity.providerID and lease.provider)
    then
        identityPatch.project = true
        if lease.provider then identityPatch.providerID = lease.provider end
        identityChanged = true
    end
    if identityChanged then
        local updated, reason = api.AttachIdentity(canonicalID, identityPatch)
        if not updated then return nil, reason end
        recordChanged = true
    end

    local affiliation = recordAffiliation(record)
    local currentAffiliation = type(actor.extensions) == "table"
        and actor.extensions[AFFILIATION_EXTENSION] or {}
    if record.coreBacked ~= true and affiliation
        and (affiliation.factionID or affiliation.communityID or affiliation.groupID)
        and currentAffiliation.factionID == nil
        and currentAffiliation.communityID == nil
        and currentAffiliation.groupID == nil
        and type(api.AttachExtension) == "function"
    then
        local updated, reason = api.AttachExtension(
            canonicalID,
            AFFILIATION_EXTENSION,
            affiliation
        )
        if not updated then return nil, reason end
        recordChanged = true
    end

    if tostring(record.coreActorID or "") ~= canonicalID
        or tostring(runtime.coreActorID or "") ~= canonicalID
    then
        recordChanged = true
    end
    if record.coreBacked ~= true or record.persistenceAuthority ~= "core_extension" then
        recordChanged = true
    end
    record.coreBacked = true
    record.persistenceAuthority = "core_extension"
    record.coreActorID = canonicalID
    record.coreRevision = tonumber(actor.revision) or record.coreRevision
    record.runtime = runtime
    record.runtime.coreActorID = canonicalID
    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
    local hasLiveBody = record.presenceState == liveState
        or (PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
            and PNC.Registry.GetLiveZombie(record.id) ~= nil)
    local expectedPresence
    if lease.state == "materialized" then
        expectedPresence = liveState
    elseif lease.state == "abstract" and not hasLiveBody then
        expectedPresence = PNC.Const.PRESENCE_ABSTRACT
    end
    if expectedPresence ~= nil
        and record.presenceState ~= expectedPresence
    then
        record.presenceState = expectedPresence
        recordChanged = true
    end
    if recordChanged and PNC.Registry
        and type(PNC.Registry.MarkDirty) == "function"
    then
        PNC.Registry.MarkDirty(record, "core_actor_identity")
    end
    return true, recordChanged and canonicalID or "unchanged"
end

function Adapter.EnsureActor(record, core)
    if type(record) ~= "table" or type(core) ~= "table" then
        return nil, "record_and_core_required"
    end
    if not record.id or tostring(record.id) == "" then
        return nil, "record_id_required"
    end
    if record.coreBacked ~= true and record.persistenceSourceVersion ~= nil then
        return nil, "local_record_already_persisted"
    end

    local api = actors(core)
    if not api then return nil, "core_actor_api_unavailable" end

    local runtime = type(record.runtime) == "table" and record.runtime or {}
    local reference = record.coreActorID
        or runtime.coreActorID
        or record.id
    local actor = type(api.Resolve) == "function"
        and api.Resolve(reference) or nil
    if not actor and type(api.Get) == "function" then
        actor = api.Get(reference)
    end

    if not actor then
        local ensure = api.Ensure
        if type(ensure) ~= "function"
            and api.DefaultRegistry
            and type(api.DefaultRegistry.Ensure) == "function"
        then
            ensure = function(spec)
                return api.DefaultRegistry:Ensure(spec)
            end
        end
        if type(ensure) ~= "function" then
            return nil, "core_actor_ensure_unavailable"
        end

        local resolvedFemale = record.isFemale == true
            or (type(record.identity) == "table"
                and record.identity.isFemale == true)
        local rawAppearance
        if record.appearanceAuthored and type(record.appearance) == "table" then
            rawAppearance = record.appearance
        elseif type(record.runtime) == "table"
            and type(record.runtime.appearanceCache) == "table"
        then
            rawAppearance = record.runtime.appearanceCache
        elseif PNC.Identity and type(PNC.Identity.RollAppearance) == "function" then
            rawAppearance = PNC.Identity.RollAppearance(record)
        end
        local ensureAppearance
        if type(rawAppearance) == "table" then
            if type(rawAppearance.policy) == "table"
                or rawAppearance.schemaVersion ~= nil
            then
                ensureAppearance = rawAppearance
            else
                local resolvedCopy = cloneTable(rawAppearance)
                resolvedCopy.gender = resolvedCopy.gender
                    or (resolvedFemale and "female" or "male")
                local policySchema = (api.Factory
                    and tonumber(api.Factory.APPEARANCE_POLICY_SCHEMA)) or 2
                ensureAppearance = {
                    policy = {
                        schemaVersion = policySchema,
                        mode = "authored",
                        skinTexture = resolvedCopy.skinTexture,
                        skinColor = cloneTable(resolvedCopy.skinColor),
                        hairModel = resolvedCopy.hairModel,
                        hairColor = cloneTable(resolvedCopy.hairColor),
                        beardModel = resolvedCopy.beardModel,
                        hairStubble = resolvedCopy.hairStubble,
                        beardStubble = resolvedCopy.beardStubble,
                        chestHair = resolvedCopy.chestHair,
                        outfit = resolvedCopy.outfit,
                    },
                    resolved = resolvedCopy,
                }
            end
        end

        actor = ensure({
            actorId = tostring(record.id),
            ownerMod = "ProjectHoomans",
            identitySeed = record.identitySeed,
            identity = record.identity,
            isFemale = resolvedFemale,
            displayName = record.displayName or record.name,
            appearance = ensureAppearance,
            archetypeID = record.archetypeID or "core.survivor",
            world = {
                location = {
                    position = {
                        x = tonumber(record.x) or 0,
                        y = tonumber(record.y) or 0,
                        z = tonumber(record.z) or 0,
                    },
                },
            },
            source = {
                provider = "ProjectHoomans",
                recordID = tostring(record.id),
            },
        })
        if not actor then
            return nil, "core_actor_ensure_failed"
        end
    end

    local reason
    actor, reason = ensureAbstractLease(actor, record)
    if not actor then return nil, reason end

    local ok, result = Adapter.AnnotateExistingCoreRecord(record, core)
    if ok and PNC.Persistence and PNC.Persistence.CoreSocial then
        local coreSocial = PNC.Persistence.CoreSocial
        if type(coreSocial.SeedEmptyCoreSocial) == "function" then
            coreSocial.SeedEmptyCoreSocial(record, core)
        elseif type(coreSocial.EnsureRuntimeView) == "function" then
            coreSocial.EnsureRuntimeView(record, core)
        end
    end
    return ok, result
end


Adapter.Internal = Adapter.Internal or {}
local Internal = Adapter.Internal
Internal.PC_Util = PC_Util
Internal.Types = Types
Internal.OptionalPolicy = OptionalPolicy
Internal.ActorInventoryBridge = ActorInventoryBridge
Internal.CoreActorExtension = CoreActorExtension
Internal.OUTCOME_WRITTEN = OUTCOME_WRITTEN
Internal.OUTCOME_TERMINAL = OUTCOME_TERMINAL
Internal.OUTCOME_RETRYABLE = OUTCOME_RETRYABLE
Internal.AFFILIATION_EXTENSION = AFFILIATION_EXTENSION
Internal.actors = actors
Internal.provider = provider
Internal.owner = owner
Internal.providerID = providerID
Internal.displayName = displayName
Internal.position = position
Internal.cloneTable = cloneTable
Internal.tablesEqual = tablesEqual
Internal.recordAffiliation = recordAffiliation

require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_Projection"
require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_Promotion"
require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_LeaseSync"
require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_SyncDemotion"
require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_Scheduler"
require "PNC/Core/Persistence/PNC_Persistence_CoreProvider_Materialize"

return Adapter
