-- Promoted actor sync-back to Core, demotion, and startup active-actor restoration.

local Adapter = PNC.Persistence.CoreProvider
local Internal = Adapter.Internal
local PC_Util = Internal.PC_Util
local ActorInventoryBridge = Internal.ActorInventoryBridge
local CoreActorExtension = Internal.CoreActorExtension
local OUTCOME_WRITTEN = Internal.OUTCOME_WRITTEN
local OUTCOME_TERMINAL = Internal.OUTCOME_TERMINAL
local OUTCOME_RETRYABLE = Internal.OUTCOME_RETRYABLE
local AFFILIATION_EXTENSION = Internal.AFFILIATION_EXTENSION
local cloneTable = Internal.cloneTable
local tablesEqual = Internal.tablesEqual
local recordAffiliation = Internal.recordAffiliation
local coreRegistry = Internal.coreRegistry
local hasInventoryBridgeDeps = Internal.hasInventoryBridgeDeps
local markProjectionDirty = Internal.markProjectionDirty
local buildSyncedAppearancePatch = Internal.buildSyncedAppearancePatch
local buildSyncedIdentityPatch = Internal.buildSyncedIdentityPatch
local buildSyncedWorldPositionPatch = Internal.buildSyncedWorldPositionPatch

function Adapter.SyncPromotedCoreActorToCore(record, core, options)
    core = core or PsychopatzCore
    options = type(options) == "table" and options or {}
    if type(record) ~= "table" or type(core) ~= "table" then
        return false, "record_and_core_required", OUTCOME_TERMINAL
    end
    if record.coreBacked ~= true then
        return false, "not_core_backed", OUTCOME_TERMINAL
    end
    if record.runtime and record.runtime.pendingRecruitmentRollback then
        return false, "recruitment_rollback_pending", OUTCOME_RETRYABLE
    end
    local reg = coreRegistry(core)
    if not reg then
        return false, "core_registry_unavailable", OUTCOME_RETRYABLE
    end
    local actorID = tostring(
        record.coreActorID
            or (type(record.runtime) == "table" and record.runtime.coreActorID)
            or record.id
            or ""
    )
    if actorID == "" then
        return false, "actor_id_required", OUTCOME_TERMINAL
    end
    local actor = (type(reg.Peek) == "function" and reg:Peek(actorID))
        or reg:Get(actorID)
    if not actor then
        return false, "core_actor_not_found", OUTCOME_TERMINAL
    end

    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
    local recordIsLive = record.presenceState == liveState
        or (PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
            and PNC.Registry.GetLiveZombie(record.id) ~= nil)
    local lease = type(actor.providerLease) == "table"
        and actor.providerLease or nil
    local leaseState = lease and lease.state or nil
    if (recordIsLive and leaseState ~= "materialized")
        or (not recordIsLive and leaseState == "materialized"
            and lease.provider == "ProjectHoomans")
    then
        Adapter.SyncPresenceLease(record, nil, core)
        actor = (type(reg.Peek) == "function" and reg:Peek(actorID))
            or reg:Get(actorID)
        if not actor then
            return false, "core_actor_not_found", OUTCOME_TERMINAL
        end
    end

    local coreSocialAdapter = PNC.Persistence and PNC.Persistence.CoreSocial or nil
    if type(record.social) == "table"
        and coreSocialAdapter
        and type(coreSocialAdapter.SyncToCore) == "function"
    then
        local localRev = tonumber(record.social.revision) or 0
        local coreRev = tonumber(actor.social and actor.social.revision) or 0
        local runtime = type(record.runtime) == "table" and record.runtime or nil
        local syncedRev = runtime and tonumber(runtime._coreSyncedSocialRev) or nil
        local dirtyDomains = PNC.Registry and PNC.Registry.DirtyDomains
            and PNC.Registry.DirtyDomains[record.id] or nil
        local socialDomainDirty = type(dirtyDomains) == "table"
            and dirtyDomains.social == true or false
        local needsSocialSync = (
                (coreRev == 0 or syncedRev == nil)
                and record.social.authority ~= "core"
                and type(coreSocialAdapter.HasGenericSocialPayload) == "function"
                and coreSocialAdapter.HasGenericSocialPayload(record.social)
            )
            or localRev > coreRev
            or socialDomainDirty
            or (runtime and runtime.coreSocialDirty == true)
        if needsSocialSync then
            local ok, reason = coreSocialAdapter.SyncToCore(record, core)
            if not ok then
                return false,
                    reason or "core_social_sync_failed",
                    OUTCOME_RETRYABLE
            end
            if type(record.runtime) == "table" then
                record.runtime.coreSocialDirty = nil
            end
            actor = (type(reg.Peek) == "function" and reg:Peek(actorID))
                or reg:Get(actorID)
            if not actor then
                return false, "core_actor_not_found", OUTCOME_TERMINAL
            end
        elseif syncedRev == nil then
            record.runtime = type(record.runtime) == "table" and record.runtime or {}
            record.runtime._coreSyncedSocialRev = coreRev
        end
    end

    local patch = {}
    local hasPatch = false

    local nextWorld = buildSyncedWorldPositionPatch(actor, record)
    if nextWorld then
        patch.world = nextWorld
        hasPatch = true
    end

    local syncedInvRev = nil
    if type(record.inventory) == "table" and hasInventoryBridgeDeps() then
        local invRev = tonumber(record.inventory.revision) or 0
        local lastInvRev = type(record.runtime) == "table"
            and record.runtime._coreSyncedInventoryRev or nil
        if actor.personalInventory == nil
            or lastInvRev ~= invRev
            or options.forceInventory == true
        then
            local captured, _, captureErr = ActorInventoryBridge.CaptureRecord(
                record, actor
            )
            if not captured then
                return false,
                    captureErr or "core_inventory_capture_failed",
                    OUTCOME_RETRYABLE
            end
            if not tablesEqual(captured, actor.personalInventory) then
                patch.personalInventory = captured
                hasPatch = true
            end
            syncedInvRev = invRev
        end
    end

    local extensionActorView = actor
    if patch.world then
        extensionActorView = { world = patch.world }
    end
    local nextExt = CoreActorExtension.Encode(record, extensionActorView)
    local oldExts = type(actor.extensions) == "table" and actor.extensions or {}
    local oldExt = oldExts[CoreActorExtension.EXTENSION_ID]
    local extChanged = not tablesEqual(oldExt, nextExt)

    local syncAffiliation = options.syncAffiliation == true
        or (record.runtime and record.runtime.coreAffiliationDirty == true)
    local affiliation = syncAffiliation and recordAffiliation(record) or nil
    local curAff = type(oldExts[AFFILIATION_EXTENSION]) == "table"
        and oldExts[AFFILIATION_EXTENSION] or {}
    local affChanged = affiliation ~= nil
        and (oldExts[AFFILIATION_EXTENSION] ~= nil or affiliation.factionID ~= nil
            or affiliation.communityID ~= nil or affiliation.groupID ~= nil)
        and not tablesEqual(curAff, affiliation)

    if extChanged or affChanged then
        local nextExts = cloneTable(oldExts)
        nextExts[CoreActorExtension.EXTENSION_ID] = nextExt
        if affChanged then
            nextExts[AFFILIATION_EXTENSION] = affiliation
        end
        patch.extensions = nextExts
        hasPatch = true
    end

    local nextAppearance = buildSyncedAppearancePatch(actor, record)
    if nextAppearance then
        patch.appearance = nextAppearance
        hasPatch = true
    end

    local nextIdentity = buildSyncedIdentityPatch(actor, record)
    if nextIdentity then
        patch.identity = nextIdentity
        hasPatch = true
    end

    if hasPatch then
        local committed, commitErr = reg:Commit(
            actorID, patch, actor.revision, { returnClone = false }
        )
        if not committed then
            return false,
                commitErr or "core_actor_commit_failed",
                OUTCOME_RETRYABLE
        end
        if syncedInvRev ~= nil then
            record.runtime = type(record.runtime) == "table" and record.runtime or {}
            record.runtime._coreSyncedInventoryRev = syncedInvRev
        end
        Adapter.Metrics.syncs = (tonumber(Adapter.Metrics.syncs) or 0) + 1
        record.coreRevision = committed.revision
        if record.runtime then record.runtime.coreAffiliationDirty = nil end
        if PNC.Registry then
            PNC.Registry.CoreStoreDirty = true
        end
        if patch.appearance ~= nil or patch.identity ~= nil
            or patch.personalInventory ~= nil or patch.world ~= nil
        then
            markProjectionDirty(core, "core_actor_presentation_sync")
        end
        return true, {
            committed = true,
            actor = committed,
            extensionPersisted = nextExt ~= nil,
        }, OUTCOME_WRITTEN
    end

    if syncedInvRev ~= nil then
        record.runtime = type(record.runtime) == "table" and record.runtime or {}
        record.runtime._coreSyncedInventoryRev = syncedInvRev
    end
    if record.runtime then record.runtime.coreAffiliationDirty = nil end
    return true, {
        committed = false,
        actor = actor,
        extensionPersisted = nextExt ~= nil,
    }, OUTCOME_WRITTEN
end

function Adapter.SyncAllPromotedCoreActors(core)
    core = core or PsychopatzCore
    if not PNC.Registry or type(PNC.Registry.Data) ~= "table" then
        return 0
    end
    local synced = 0
    for _, record in pairs(PNC.Registry.Data) do
        if type(record) == "table" and record.coreBacked == true then
            local ok, res = Adapter.SyncPromotedCoreActorToCore(record, core)
            if ok and type(res) == "table" and res.committed == true then
                synced = synced + 1
            end
        end
    end
    return synced
end

function Adapter.DemoteCoreActor(recordOrID, core, options)
    core = core or PsychopatzCore
    options = type(options) == "table" and options or {}
    if not PNC.Registry then
        return false, "pnc_registry_unavailable"
    end
    local id = type(recordOrID) == "table" and tostring(recordOrID.id or "")
        or tostring(recordOrID or "")
    local record = PNC.Registry.Data and PNC.Registry.Data[id] or nil
    if not record then
        return false, "promoted_record_not_found"
    end
    if record.coreBacked ~= true then
        return false, "not_core_backed"
    end
    local liveState = PNC.Const and PNC.Const.PRESENCE_LIVE or "live"
    if record.presenceState == liveState
        or (PNC.Registry.GetLiveZombie and PNC.Registry.GetLiveZombie(id) ~= nil)
    then
        return false, "live_body_active"
    end
    if options.force ~= true then
        local active, reason = Adapter.HasActiveHoomansResponsibility(
            record,
            options.now,
            options
        )
        if active then
            return false, reason
        end
    end

    local synced, syncResult = Adapter.SyncPromotedCoreActorToCore(
        record, core, options
    )
    if not synced then
        return false, syncResult
    end

    PNC.Registry.ReleasePromotedRecord(id)
    Adapter.Metrics.demotions = (tonumber(Adapter.Metrics.demotions) or 0) + 1
    return true, {
        actorId = id,
        committed = type(syncResult) == "table" and syncResult.committed == true,
        extensionPersisted = type(syncResult) == "table"
            and syncResult.extensionPersisted == true,
    }
end

local function _sortCmp1(a, b) return tostring(a) < tostring(b) end

function Adapter.RestoreActiveCoreActors(core)
    core = core or PsychopatzCore
    if type(core) ~= "table" then return 0, "core_required" end
    local reg = coreRegistry(core)
    if not reg then return 0, "core_actor_registry_unavailable" end

    local candidatesByID = {}
    local orderedIDs = {}
    local function addCandidate(actor)
        if type(actor) ~= "table" or not actor.actorId then return end
        local id = tostring(actor.actorId)
        if not candidatesByID[id] then
            candidatesByID[id] = actor
            orderedIDs[#orderedIDs + 1] = id
        end
    end

    if type(reg.ListWithExtension) == "function" then
        for _, actor in ipairs(reg:ListWithExtension(CoreActorExtension.EXTENSION_ID)) do
            addCandidate(actor)
        end
    end
    if type(reg.ListMaterialized) == "function" then
        for _, actor in ipairs(reg:ListMaterialized()) do
            addCandidate(actor)
        end
    end

    PC_Util.sort(orderedIDs, _sortCmp1)
    local restored = 0
    for _, id in ipairs(orderedIDs) do
        local actor = candidatesByID[id]
        local exts = type(actor.extensions) == "table" and actor.extensions or {}
        local ext = exts[CoreActorExtension.EXTENSION_ID]
        if CoreActorExtension.RequiresStartupPromotion(ext, actor) then
            local rec = Adapter.PromoteCoreActor(actor, core, {
                reason = "startup_restore",
            })
            if rec then
                restored = restored + 1
            end
        end
    end
    Adapter.Metrics.startupRestores =
        (tonumber(Adapter.Metrics.startupRestores) or 0) + restored
    return restored, "restored"
end

