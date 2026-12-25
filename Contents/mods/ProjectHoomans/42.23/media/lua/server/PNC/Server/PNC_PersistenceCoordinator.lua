-- One authority-side commit boundary for identity-dependent and domain state.
-- Separates logical commits (Enqueue/Coalesce) from physical persistence flush
-- (bounded Pump + complete drain on OnSave / shutdown / explicit immediate).

if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.PersistenceCoordinator = PNC.PersistenceCoordinator or {}

local RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"

local Coordinator = PNC.PersistenceCoordinator
local Core = PNC.Core

Coordinator.PendingDomains = Coordinator.PendingDomains or {}
Coordinator.PendingCommits = tonumber(Coordinator.PendingCommits) or 0
Coordinator.LastPumpAt = tonumber(Coordinator.LastPumpAt) or 0
Coordinator.Metrics = Coordinator.Metrics or {
    logicalCommits = 0,
    dirtyDomainMarks = 0,
    pumpRuns = 0,
    immediateFlushes = 0,
    coalescedCommits = 0,
    domainSavesAttempted = 0,
    domainSavesWritten = 0,
    globalSaveCalls = 0,
}

local function copy(value)
    return Core and Core.DeepCopy and Core.DeepCopy(value) or value
end

local function hasEntries(tbl)
    if type(tbl) ~= "table" then return false end
    for _ in pairs(tbl) do
        return true
    end
    return false
end

local function nowMs()
    return Core and Core.Now and Core.Now() or 0
end

local function isSurvivorWorldDirty()
    local extensions = PNC.SurvivorWorldExtensions
    if extensions and extensions.Dirty == true then return true end
    if PNC.Factions and PNC.Factions.Dirty == true then return true end
    if PNC.Communities and PNC.Communities.Dirty == true then return true end
    if PNC.HoomansWorldView and PNC.HoomansWorldView.Dirty == true then return true end
    return Coordinator.PendingDomains.survivorWorld == true
        or Coordinator.PendingDomains.factions == true
        or Coordinator.PendingDomains.communities == true
        or Coordinator.PendingDomains.abstractWorld == true
end

local function getRegistryDirtyFlag()
    local reg = PNC.Registry
    if not reg then return false end
    return hasEntries(reg.DirtyByID)
        or reg.DirectoryDirty == true
        or reg.CoreStoreDirty == true
end

-- Ordered domain descriptors: "work" must precede "colonyStorage" so work
-- construction input checkpoints commit into storage in one coordinated transaction.
local DOMAINS = {
    {
        name = "identity",
        getService = function() return PNC.PlayerCharacters end,
    },
    {
        name = "knowledge",
        getService = function() return PNC.NPCKnowledge end,
    },
    {
        name = "survivorWorld",
        isDirty = isSurvivorWorldDirty,
        snapshotDirty = function()
            return {
                survivorWorld = isSurvivorWorldDirty(),
                factions = PNC.Factions and PNC.Factions.Dirty == true,
                communities = PNC.Communities and PNC.Communities.Dirty == true,
                abstractWorld = PNC.HoomansWorldView and PNC.HoomansWorldView.Dirty == true,
            }
        end,
        restoreDirty = function(snap)
            if type(snap) ~= "table" then return end
            if PNC.SurvivorWorldExtensions and snap.survivorWorld then
                PNC.SurvivorWorldExtensions.Dirty = true
            end
            if PNC.Factions and snap.factions then
                PNC.Factions.Dirty = true
            end
            if PNC.Communities and snap.communities then
                PNC.Communities.Dirty = true
            end
            if PNC.HoomansWorldView and snap.abstractWorld then
                PNC.HoomansWorldView.Dirty = true
            end
        end,
        save = function(results, saveFn, dirty, reason)
            local extensions = PNC.SurvivorWorldExtensions
            if not extensions or type(extensions.Save) ~= "function" then
                if dirty or reason == "world_save" or reason == "server_shutdown" then
                    return false, "survivor_world_cutover_unavailable"
                end
                return true
            end
            if not dirty then return true end
            local ok, why = saveFn("survivorWorld", extensions)
            if not ok then return false, why end
            -- Preserve diagnostic/result keys without re-running retired generic
            -- persistence authorities. These aliases describe the same Core +
            -- Hoomans-extension commit.
            local result = copy(results.survivorWorld)
            results.factions = copy(result)
            results.communities = copy(result)
            results.abstractWorld = copy(result)
            return true
        end,
    },
    {
        name = "projectALifeRelations",
        getService = function()
            return PNC.Compatibility and PNC.Compatibility.ProjectALifePolicy
        end,
    },
    {
        name = "recipeKnowledge",
        getService = function() return PNC.KnowledgeRepository end,
    },
    {
        name = "research",
        getService = function() return PNC.ResearchRepository end,
    },
    {
        name = "needs",
        getService = function() return PNC.NeedsRepository end,
    },
    {
        name = "work",
        getService = function() return PNC.WorkRepository end,
    },
    {
        name = "fishing",
        getService = function() return PNC.FishingService end,
    },
    {
        name = "lumber",
        getService = function() return PNC.LumberService end,
    },
    {
        name = "medicalCare",
        getService = function() return PNC.MedicalCareRepository end,
    },
    {
        name = "colonyStorage",
        getService = function() return PNC.ColonyStorageRepository end,
    },
    {
        name = "settlements",
        getService = function() return PNC.SettlementRepository end,
    },
    {
        name = "worldDiscovery",
        getService = function() return PNC.WorldDiscovery end,
    },
    {
        name = "conversationHistory",
        getService = function()
            return PNC.Conversation and PNC.Conversation.History
        end,
    },
    {
        name = "interactionLifecycle",
        getService = function()
            return PNC.Conversation
                and PNC.Conversation.InteractionLifecyclePersistence
        end,
    },
    {
        name = "scavengePolicy",
        getService = function() return PNC.ScavengePolicy end,
    },
    {
        name = "quests",
        getService = function() return PNC.QuestRepository end,
    },
    {
        name = "huskLedger",
        isDirty = function()
            local ledger = PNC.BodyLifecycle and PNC.BodyLifecycle.HuskLedger
            return (ledger and ledger.dirty == true)
                or Coordinator.PendingDomains.huskLedger == true
        end,
        snapshotDirty = function()
            local ledger = PNC.BodyLifecycle and PNC.BodyLifecycle.HuskLedger
            return ledger and ledger.dirty == true or false
        end,
        restoreDirty = function(wasDirty)
            local ledger = PNC.BodyLifecycle and PNC.BodyLifecycle.HuskLedger
            if ledger and wasDirty then ledger.dirty = true end
        end,
        save = function(results, _saveFn, dirty)
            if not dirty then return true end
            local lc = PNC.BodyLifecycle
            if not lc or type(lc.SaveHuskLedger) ~= "function" then return true end
            Coordinator.Metrics.domainSavesAttempted =
                (tonumber(Coordinator.Metrics.domainSavesAttempted) or 0) + 1
            local ok, saved, why = pcall(lc.SaveHuskLedger, false)
            if not ok then return false, tostring(saved) end
            results.huskLedger = { changed = saved == true, reason = why }
            if saved == true then
                Coordinator.Metrics.domainSavesWritten =
                    (tonumber(Coordinator.Metrics.domainSavesWritten) or 0) + 1
            elseif saved == false and why ~= "not_dirty" then
                return false, why or "husk_ledger_save_failed"
            end
            return true
        end,
    },
}

local function validate(forceRevalidate)
    local characters = PNC.PlayerCharacters
    if not characters or not characters.Registry then
        return false, "identity_registry_unavailable"
    end
    local reg = characters.Registry
    local regRev = tonumber(reg.revision)
    if forceRevalidate ~= true
        and regRev ~= nil
        and Coordinator._validatedIdentityRef == reg
        and Coordinator._validatedIdentityRev == regRev
        and type(reg.byUUID) == "table"
    then
        return true
    end
    local normalized = PNC.PlayerCharacterTypes.NormalizeRegistry(reg)
    if not normalized or type(normalized.byUUID) ~= "table" then
        return false, "identity_registry_invalid"
    end
    for oldUUID, canonicalUUID in pairs(normalized.uuidAliases or {}) do
        if not normalized.byUUID[oldUUID]
            or not normalized.byUUID[canonicalUUID]
        then
            return false, "identity_alias_invalid"
        end
    end
    Coordinator._validatedIdentityRef = reg
    Coordinator._validatedIdentityRev = regRev
    return true
end

local function isDomainDirty(spec)
    if spec.isDirty then
        return spec.isDirty() == true
    end
    local service = spec.getService and spec.getService() or nil
    if service and service.Dirty == true then
        return true
    end
    return Coordinator.PendingDomains[spec.name] == true
end

local function collectDirtyDomainList()
    local dirtyList = {}
    for i = 1, #DOMAINS do
        local spec = DOMAINS[i]
        if isDomainDirty(spec) then
            dirtyList[#dirtyList + 1] = spec.name
        end
    end
    if getRegistryDirtyFlag() or Coordinator.PendingDomains.npcs == true then
        dirtyList[#dirtyList + 1] = "npcs"
    end
    return dirtyList
end

local function snapshotInitialDirty()
    local snap = {
        domains = {},
        pendingDomains = copy(Coordinator.PendingDomains),
        pendingCommits = Coordinator.PendingCommits,
        npcByID = copy(PNC.Registry and PNC.Registry.DirtyByID or {}),
        npcDomains = copy(PNC.Registry and PNC.Registry.DirtyDomains or {}),
        npcDirectory = PNC.Registry and PNC.Registry.DirectoryDirty == true,
        npcCoreStoreDirty = PNC.Registry and PNC.Registry.CoreStoreDirty == true,
    }
    for i = 1, #DOMAINS do
        local spec = DOMAINS[i]
        if spec.snapshotDirty then
            snap.domains[spec.name] = spec.snapshotDirty()
        elseif spec.getService then
            local service = spec.getService()
            snap.domains[spec.name] = service and service.Dirty == true or false
        end
    end
    return snap
end

local function restoreInitialDirty(snap)
    for i = 1, #DOMAINS do
        local spec = DOMAINS[i]
        if spec.restoreDirty then
            spec.restoreDirty(snap.domains[spec.name])
        elseif spec.getService then
            local service = spec.getService()
            if service and snap.domains[spec.name] then
                service.Dirty = true
            end
        end
    end
    Coordinator.PendingDomains = type(snap.pendingDomains) == "table"
        and snap.pendingDomains or {}
    Coordinator.PendingCommits = tonumber(snap.pendingCommits) or 0
    if PNC.Registry then
        PNC.Registry.DirtyByID = snap.npcByID
        PNC.Registry.DirtyDomains = snap.npcDomains
        PNC.Registry.DirectoryDirty = snap.npcDirectory
        PNC.Registry.CoreStoreDirty = snap.npcCoreStoreDirty == true
    end
end

local function saveOneService(results, name, service)
    if not service or not service.Save then return true end
    Coordinator.Metrics.domainSavesAttempted =
        (tonumber(Coordinator.Metrics.domainSavesAttempted) or 0) + 1
    -- Fault-containment boundary around external/ModData domain writers.
    local ok, result, why = pcall(service.Save, false)
    if not ok then return false, tostring(result) end
    results[name] = { changed = result == true, reason = why }
    if result == true then
        Coordinator.Metrics.domainSavesWritten =
            (tonumber(Coordinator.Metrics.domainSavesWritten) or 0) + 1
    elseif result == false and why ~= "not_dirty" then
        return false, why or (name .. "_save_failed")
    end
    return true
end

local function runDirtyDomainSaves(results, reason, onlyDirty, maxDomains)
    local savedCount = 0
    local function saveFn(name, service)
        savedCount = savedCount + 1
        return saveOneService(results, name, service)
    end
    for i = 1, #DOMAINS do
        if maxDomains and savedCount >= maxDomains then
            break
        end
        local spec = DOMAINS[i]
        local dirty = isDomainDirty(spec)
        if spec.save then
            if not onlyDirty or dirty then
                local ok, why = spec.save(results, saveFn, dirty, reason)
                if not ok then return false, why end
            end
        elseif not onlyDirty or dirty then
            local service = spec.getService and spec.getService() or nil
            if service and service.Dirty == true then
                local ok, why = saveFn(spec.name, service)
                if not ok then return false, why end
            elseif service and Coordinator.PendingDomains[spec.name] == true then
                local ok, why = saveFn(spec.name, service)
                if not ok then return false, why end
            end
        end
    end
    return true
end


local I = Coordinator.Internal or {}
Coordinator.Internal = I
I.RuntimeRole = RuntimeRole
I.StoreManager = StoreManager
I.Core = Core
I.DOMAINS = DOMAINS
I.copy = copy
I.hasEntries = hasEntries
I.nowMs = nowMs
I.isSurvivorWorldDirty = isSurvivorWorldDirty
I.getRegistryDirtyFlag = getRegistryDirtyFlag
I.validate = validate
I.isDomainDirty = isDomainDirty
I.collectDirtyDomainList = collectDirtyDomainList
I.snapshotInitialDirty = snapshotInitialDirty
I.restoreInitialDirty = restoreInitialDirty
I.saveOneService = saveOneService
I.runDirtyDomainSaves = runDirtyDomainSaves

require "PNC/Server/PNC_PersistenceCoordinator_Pump"

local function resetDomainsOnUnmount()
    Coordinator.PendingDomains = {}
    Coordinator.PendingCommits = 0
    Coordinator._validatedIdentityRef = nil
    Coordinator._validatedIdentityRev = nil
    for i = 1, #DOMAINS do
        local spec = DOMAINS[i]
        local service = spec.getService and spec.getService() or nil
        if type(service) == "table" then
            if service.Loaded ~= nil then service.Loaded = false end
            if service.Dirty ~= nil then service.Dirty = false end
        end
    end
    if PNC.SurvivorWorldExtensions then
        PNC.SurvivorWorldExtensions.Loaded = false
        PNC.SurvivorWorldExtensions.Dirty = false
    end
    if PNC.BodyLifecycle and PNC.BodyLifecycle.HuskLedger then
        PNC.BodyLifecycle.HuskLedger.loaded = false
        PNC.BodyLifecycle.HuskLedger.dirty = false
        PNC.BodyLifecycle.HuskLedger.entries = {}
    end
end

if not Coordinator.ServerCheckpointRegistered then
    StoreManager.registerSaveCallback("hoomans.persistence", I.onUnifiedSave, 10)
    StoreManager.registerUnmountCallback("hoomans.persistence", resetDomainsOnUnmount)
    Coordinator.SaveHookRegistered = true
    Coordinator.ServerCheckpointRegistered = true
end

return Coordinator
