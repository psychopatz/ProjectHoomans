-- Read/project bridge for Core-owned directed social state. Hoomans remains
-- an adopter contributing social depth, while Core owns the canonical shared
-- relationship ledger and extension envelope.

PNC = PNC or {}
PNC.Persistence = PNC.Persistence or {}

local Persistence = PNC.Persistence
local Adapter = Persistence.CoreSocial or {}
Persistence.CoreSocial = Adapter

local function service(core)
    return core and core.Actors and core.Actors.Social
end

local function clone(val)
    if type(val) ~= "table" then return val end
    local res = {}
    for k, v in pairs(val) do res[k] = clone(v) end
    return res
end

local function hasEntries(value)
    if type(value) ~= "table" then return false end
    for _ in pairs(value) do return true end
    return false
end

local function isEmptyCoreSocial(coreSocial)
    if type(coreSocial) ~= "table" then return true end
    if (tonumber(coreSocial.revision) or 0) > 0 then return false end
    if hasEntries(coreSocial.relationships) then return false end
    if type(coreSocial.memoryBank) == "table" and #coreSocial.memoryBank > 0 then
        return false
    end
    return true
end

function Adapter.ResolveCoreActorID(record)
    if type(record) ~= "table" then return nil end
    local id = record.coreActorID
        or (type(record.runtime) == "table" and record.runtime.coreActorID)
        or record.id
    if id == nil or tostring(id) == "" then return nil end
    return tostring(id)
end

local function peekCoreActor(record, core)
    core = core or PsychopatzCore
    if type(core) ~= "table" or type(core.Actors) ~= "table"
        or type(core.Actors.DefaultRegistry) ~= "table"
    then
        return nil, "core_registry_unavailable"
    end
    local actorID = Adapter.ResolveCoreActorID(record)
    if not actorID then
        return nil, "actor_id_missing"
    end
    local reg = core.Actors.DefaultRegistry
    if type(reg.Has) ~= "function" or not reg:Has(actorID) then
        return nil, "core_actor_not_found"
    end
    local actor = (type(reg.Peek) == "function" and reg:Peek(actorID))
        or (type(core.Actors.Get) == "function" and core.Actors.Get(actorID))
        or (type(reg.Get) == "function" and reg:Get(actorID))
    if type(actor) ~= "table" then
        return nil, "core_actor_not_found"
    end
    return actor, actorID
end

function Adapter.ResolveCoreActor(record, core)
    core = core or PsychopatzCore
    if type(core) ~= "table" or type(core.Actors) ~= "table"
        or type(core.Actors.DefaultRegistry) ~= "table"
    then
        return nil, "core_registry_unavailable"
    end
    local actorID = Adapter.ResolveCoreActorID(record)
    if not actorID then
        return nil, "actor_id_missing"
    end
    local reg = core.Actors.DefaultRegistry
    if type(reg.Has) ~= "function" or not reg:Has(actorID) then
        return nil, "core_actor_not_found"
    end
    local actor = (type(core.Actors.Get) == "function" and core.Actors.Get(actorID))
        or (type(reg.Get) == "function" and reg:Get(actorID))
    if type(actor) ~= "table" then
        return nil, "core_actor_not_found"
    end
    return actor, actorID
end

function Adapter.IsCoreBacked(record, core)
    core = core or PsychopatzCore
    if type(core) ~= "table" or type(core.Actors) ~= "table"
        or type(core.Actors.DefaultRegistry) ~= "table"
    then
        return false
    end
    local actorID = Adapter.ResolveCoreActorID(record)
    local reg = core.Actors.DefaultRegistry
    return actorID ~= nil
        and type(reg.Has) == "function"
        and reg:Has(actorID) == true
end

function Adapter.HasGenericSocialPayload(social)
    if type(social) ~= "table" or social.authority == "core" then
        return false
    end
    if hasEntries(social.recentEventIDs)
        or hasEntries(social.personality)
        or (type(social.memoryBank) == "table" and #social.memoryBank > 0)
    then
        return true
    end
    if type(social.relationships) == "table" then
        for _, rel in pairs(social.relationships) do
            if type(rel) == "table" then
                if (tonumber(rel.approval) or 0) ~= 0
                    or (tonumber(rel.respect) or 0) ~= 0
                    or (tonumber(rel.familiarity) or 0) ~= 0
                    or (tonumber(rel.baselineApproval) or 0) ~= 0
                    or (tonumber(rel.baselineRespect) or 0) ~= 0
                    or (type(rel.memories) == "table" and #rel.memories > 0)
                    or hasEntries(rel.cooldowns)
                    or hasEntries(rel.saturation)
                    or (rel.state ~= nil and rel.state ~= "unknown")
                then
                    return true
                end
            end
        end
    end
    return false
end

Adapter.Internal = Adapter.Internal or {}
Adapter.Internal.Service = service
Adapter.Internal.Clone = clone
Adapter.Internal.HasEntries = hasEntries
Adapter.Internal.PeekCoreActor = peekCoreActor

require "PNC/Core/Persistence/PNC_Persistence_CoreSocial_Codec"
require "PNC/Core/Persistence/PNC_Persistence_CoreSocial_Sync"

function Adapter.Project(record, core)
    local Social = service(core)
    if not Social or type(Social.NewState) ~= "function" then
        return nil, "core_social_unavailable"
    end
    if type(record) ~= "table" or type(record.social) ~= "table" then
        return nil, "source_social_missing"
    end
    return Adapter.ToCoreSocial(record.social, core)
end

function Adapter.RecordAuthorizedEvent(state, core, event)
    local Social = service(core)
    if not Social or type(Social.RecordAuthorizedEvent) ~= "function" then
        return nil, "core_social_unavailable"
    end
    return Social.RecordAuthorizedEvent(state, event)
end

function Adapter.SyncFromCore(record, core)
    core = core or PsychopatzCore
    if type(record) ~= "table" then return false, "record_missing" end
    local actor, actorReason = peekCoreActor(record, core)
    if not actor then
        return false, actorReason == "core_registry_unavailable"
            and "core_registry_unavailable" or "core_actor_not_found"
    end
    if type(actor.social) ~= "table" then return false, "core_actor_not_found" end
    local reconstructed = Adapter.FromCoreSocial(actor.social, record.social)
    record.social = reconstructed
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    record.runtime.coreSocialHydrationPending = nil
    record.runtime._coreSyncedSocialRev = tonumber(
        (type(reconstructed) == "table" and reconstructed.revision)
        or actor.social.revision
    ) or 0
    return true
end

function Adapter.EnsureRuntimeView(record, core)
    core = core or PsychopatzCore
    local actor = peekCoreActor(record, core)
    if not actor or type(actor.social) ~= "table" then
        return record and record.social or nil
    end
    local current = type(record.social) == "table" and record.social or nil
    local pending = (type(record.runtime) == "table"
        and record.runtime.coreSocialHydrationPending == true)
        or (current and current.authority == "core")
    local coreRev = tonumber(actor.social.revision) or 0
    local localRev = tonumber(current and current.revision) or -1
    if not current or pending or coreRev > localRev then
        Adapter.SyncFromCore(record, core)
    end
    return record.social
end

function Adapter.SeedEmptyCoreSocial(record, core)
    core = core or PsychopatzCore
    local actor = peekCoreActor(record, core)
    if actor
        and isEmptyCoreSocial(actor.social)
        and type(record) == "table"
        and Adapter.HasGenericSocialPayload(record.social)
    then
        return Adapter.SyncToCore(record, core)
    end
    return Adapter.EnsureRuntimeView(record, core)
end

function Adapter.BuildExtensionEnvelope(record, actorID)
    local Constants = PNC.RelationshipConstants
    local Types = PNC.RelationshipTypes
    local social = type(record) == "table" and type(record.social) == "table"
        and record.social or {}

    local conduct = nil
    if PNC.ConductTypes and type(PNC.ConductTypes.NormalizeConductRecord) == "function" then
        conduct = PNC.ConductTypes.NormalizeConductRecord(social.conduct)
    elseif type(social.conduct) == "table" then
        conduct = clone(social.conduct)
    end
    if type(conduct) == "table" then
        conduct.scores = nil
    end

    local relationshipExtensions = {}
    local function mergeRelExt(targetKey, rel)
        if type(targetKey) ~= "string" or type(rel) ~= "table" then return end
        local bond = Types and type(Types.NormalizeBond) == "function"
            and Types.NormalizeBond(rel.bond) or clone(rel.bond)
        local journal = Types and type(Types.NormalizeInteractionJournal) == "function"
            and Types.NormalizeInteractionJournal(rel.interactionJournal)
            or clone(rel.interactionJournal or {})
        local interactionRev = math.max(0, math.floor(tonumber(rel.interactionRevision) or 0))
        local lastInteractionAt = math.max(0, tonumber(rel.lastInteractionAt) or 0)
        local hasBond = type(bond) == "table" and tostring(bond.class or "none") ~= "none"
        local hasJournal = type(journal) == "table" and #journal > 0
        if hasBond or hasJournal or interactionRev > 0 or lastInteractionAt > 0 then
            relationshipExtensions[targetKey] = {
                bond = hasBond and bond or nil,
                interactionJournal = hasJournal and journal or nil,
                interactionRevision = interactionRev > 0 and interactionRev or nil,
                lastInteractionAt = lastInteractionAt > 0 and lastInteractionAt or nil,
            }
        end
    end

    if type(social.relationshipExtensions) == "table" then
        for targetKey, rel in pairs(social.relationshipExtensions) do
            mergeRelExt(targetKey, rel)
        end
    end
    if type(social.relationships) == "table" then
        for targetKey, rel in pairs(social.relationships) do
            mergeRelExt(targetKey, rel)
        end
    end

    return {
        schemaVersion = Constants and Constants.SOCIAL_SCHEMA_VERSION or 4,
        authority = "core",
        coreActorID = tostring(actorID),
        morale = tonumber(social.morale) or 0,
        moraleBaseline = tonumber(social.moraleBaseline) or 0,
        lastEvaluatedAt = tonumber(social.lastEvaluatedAt) or 0,
        personalityOverrides = hasEntries(social.personalityOverrides)
            and clone(social.personalityOverrides) or nil,
        conduct = conduct,
        relationshipExtensions = relationshipExtensions,
    }
end

function Adapter.SerializeRecord(record, core)
    core = core or PsychopatzCore
    local actor, actorID = peekCoreActor(record, core)
    if not actor then
        return nil, "not_core_backed"
    end
    local localSocial = type(record.social) == "table" and record.social or {}
    local coreSocial = type(actor.social) == "table" and actor.social or {}
    local localRev = tonumber(localSocial.revision) or 0
    local coreRev = tonumber(coreSocial.revision) or 0
    local needsSync = localSocial.authority ~= "core"
        and (Adapter.HasGenericSocialPayload(localSocial)
            or localRev > coreRev
            or (hasEntries(localSocial.relationships)
                and not hasEntries(coreSocial.relationships)))
    if needsSync then
        Adapter.SyncToCore(record, core)
    end
    return Adapter.BuildExtensionEnvelope(record, actorID)
end

function Adapter.RestoreRecord(record, raw, core)
    core = core or PsychopatzCore
    if type(record) ~= "table" then
        return false, "record_missing"
    end
    local rawSocial = type(raw) == "table" and raw.social or nil
    if type(rawSocial) == "table" and rawSocial.authority == "core" then
        if type(rawSocial.coreActorID) == "string" and rawSocial.coreActorID ~= "" then
            record.coreActorID = record.coreActorID or rawSocial.coreActorID
        end
        record.social = type(record.social) == "table" and record.social or {}
        record.social.authority = "core"
        record.social.relationshipExtensions = clone(rawSocial.relationshipExtensions or {})
        record.social.relationships = type(record.social.relationships) == "table"
            and record.social.relationships or {}
        local Types = PNC.RelationshipTypes
        for targetKey, extRel in pairs(record.social.relationshipExtensions) do
            if type(targetKey) == "string" and type(extRel) == "table" then
                if Types and type(Types.NormalizeRelationship) == "function" then
                    record.social.relationships[targetKey] =
                        Types.NormalizeRelationship(extRel, targetKey)
                else
                    record.social.relationships[targetKey] = clone(extRel)
                end
            end
        end
        if Adapter.IsCoreBacked(record, core) then
            Adapter.SyncFromCore(record, core)
            return true, "hydrated_from_core"
        end
        record.runtime = type(record.runtime) == "table" and record.runtime or {}
        record.runtime.coreSocialHydrationPending = true
        return true, "core_hydration_deferred"
    elseif type(rawSocial) == "table" then
        local actor = Adapter.ResolveCoreActor(record, core)
        if actor then
            if isEmptyCoreSocial(actor.social)
                and Adapter.HasGenericSocialPayload(record.social)
            then
                return Adapter.SyncToCore(record, core)
            end
            Adapter.SyncFromCore(record, core)
            return true, "hydrated_from_core"
        end
        return false, "standalone_record"
    end
    return false, "social_missing"
end

return Adapter
