-- Authority-side one-time unique NPC reservation and lifecycle state.
-- Provider composition root: helpers, diagnostics, lifecycle, maintenance.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PNC = PNC or {}
PNC.UniqueNPCRegistry = PNC.UniqueNPCRegistry or {}

-- [folded: PNC_UniqueNPCRegistry_Core.lua]
do
PNC = PNC or {}
PNC.UniqueNPCRegistry = PNC.UniqueNPCRegistry or {}

local Registry = PNC.UniqueNPCRegistry
local Catalog = PNC.UniqueNPCs
local Store = PNC.HoomansWorldView
local Identity = PNC.Identity
local Config = PNC.DirectorConfig
local Core = PNC.Core
local LocalCollection = require "PNC/Core/Definitions/PNC_LocalNPCCollection"
local localCollectionLoaded = false

local function copy(value)
    return Core and Core.DeepCopy and Core.DeepCopy(value) or value
end

local function authority()
    return Core and Core.IsAuthority and Core.IsAuthority() == true
end

local function ensure()
    if not authority() then return nil, "not_authority" end
    if not Store or not Store.EnsureLoaded then
        return nil, "abstract_world_store_unavailable"
    end
    Store.EnsureLoaded()
    if not localCollectionLoaded then
        LocalCollection.Load()
        localCollectionLoaded = true
    end
    Store.Registry.uniqueNPCsByID = Store.Registry.uniqueNPCsByID or {}
    return Store.Registry.uniqueNPCsByID
end

local function now(context)
    return tonumber(context and context.worldAgeHours)
        or Store.WorldAgeHours()
end

local function getEntry(states, definitionID)
    return states[definitionID]
end

local function isAvailable(entry)
    return entry == nil or entry.status == "unseen"
end

local function selectionSeed(context)
    context = type(context) == "table" and context or {}
    return Identity.NormalizeSeed(
        context.selectionSeed or context.seed,
        "unique_pool:" .. tostring(context.generationId or "world")
    )
end

local function chooseWeighted(definitions, seed)
    local total = 0
    local roll
    local index
    local definition
    local weight
    for index = 1, #definitions do
        definition = definitions[index]
        weight = math.max(0, tonumber(definition.chanceWeight) or 1)
        total = total + weight
    end
    if total <= 0 then return nil end
    roll = Identity.Float(seed, "unique_pool:candidate") * total
    total = 0
    for index = 1, #definitions do
        definition = definitions[index]
        total = total + math.max(0, tonumber(definition.chanceWeight) or 1)
        if roll < total then return definition end
    end
    return definitions[#definitions]
end


Registry.Internal = Registry.Internal or {}
local Internal = Registry.Internal
Internal.Copy = copy
Internal.Authority = authority
Internal.Ensure = ensure
Internal.Now = now
Internal.GetEntry = getEntry
Internal.IsAvailable = isAvailable
Internal.SelectionSeed = selectionSeed
Internal.ChooseWeighted = chooseWeighted
end
require "PNC/Director/PNC_UniqueNPCRegistry_Diagnostics"
require "PNC/Director/PNC_UniqueNPCRegistry_Lifecycle"
-- [folded: PNC_UniqueNPCRegistry_Maintenance.lua]
do
PNC = PNC or {}
PNC.UniqueNPCRegistry = PNC.UniqueNPCRegistry or {}

local Registry = PNC.UniqueNPCRegistry
local Internal = Registry.Internal or {}
Registry.Internal = Internal
local Catalog = PNC.UniqueNPCs
local Store = PNC.HoomansWorldView
local Identity = PNC.Identity
local Config = PNC.DirectorConfig
local copy = Internal.Copy
local authority = Internal.Authority
local ensure = Internal.Ensure
local now = Internal.Now
local getEntry = Internal.GetEntry
local isAvailable = Internal.IsAvailable
local selectionSeed = Internal.SelectionSeed
local chooseWeighted = Internal.ChooseWeighted

local buildDefinitionDiagnostic = Internal.BuildDefinitionDiagnostic

local function compareSortEntry1(left, right)
    local leftName = tostring(left.displayName or left.definitionId)
    local rightName = tostring(right.displayName or right.definitionId)
    if leftName ~= rightName then return leftName < rightName end
    return tostring(left.definitionId) < tostring(right.definitionId)
end

function Registry.BuildDebugSnapshot()
    local states
    local definitions
    local rows = {}
    local errors = {}
    local errorCount = 0
    local seen = {}
    local counts = {
        total = 0,
        registered = 0,
        unspawned = 0,
        reserved = 0,
        alive = 0,
        dead = 0,
        disabled = 0,
        problems = 0,
        registrationErrors = 0,
    }
    local index
    local definition
    local entry
    local row
    local definitionID
    states = ensure()
    if not states then return nil, "not_authority" end
    definitions = Catalog and Catalog.List and Catalog.List() or {}
    if Catalog and Catalog.ListRegistrationErrors then
        for _, errorEntry in ipairs(Catalog.ListRegistrationErrors()) do
            if errorEntry.id then
                errors[tostring(errorEntry.id)] = errorEntry
            end
            errorCount = errorCount + 1
        end
    end
    for index = 1, #definitions do
        definition = definitions[index]
        definitionID = tostring(definition.id)
        seen[definitionID] = true
        entry = states[definitionID]
        row = buildDefinitionDiagnostic(definition, entry, errors)
        rows[#rows + 1] = row
    end
    for definitionID, entry in pairs(states) do
        if not seen[tostring(definitionID)] then
            rows[#rows + 1] = buildDefinitionDiagnostic(
                nil, entry, errors)
        end
    end
    PC_Util.sort(rows, compareSortEntry1)
    for _, row in ipairs(rows) do
        counts.total = counts.total + 1
        if row.registered then counts.registered = counts.registered + 1 end
        if row.status == "unseen" then counts.unspawned = counts.unspawned + 1 end
        if row.status == "reserved" then counts.reserved = counts.reserved + 1 end
        if row.status == "alive" then counts.alive = counts.alive + 1 end
        if row.status == "dead" then counts.dead = counts.dead + 1 end
        if row.status == "disabled" then counts.disabled = counts.disabled + 1 end
        if row.integrity or row.registrationError then
            counts.problems = counts.problems + 1
        end
    end
    counts.registrationErrors = errorCount
    return {
        schemaVersion = 1,
        revision = Store.Registry.revision or 0,
        poolChance = tonumber(Config and Config.UNIQUE_NPC_POOL_CHANCE) or 0,
        generatedAt = Store.WorldAgeHours(),
        counts = counts,
        registrationErrors = Catalog and Catalog.ListRegistrationErrors
            and Catalog.ListRegistrationErrors() or {},
        entries = rows,
    }, "ok"
end

function Registry.Reconcile()
    local states
    local definitionID
    local entry
    local record
    local changed = false
    states = ensure()
    if not states then return false, "not_authority" end
    for definitionID, entry in pairs(states) do
        if entry.status == "reserved" or entry.status == "alive" then
            record = nil
            local aliveCore = false
            if tostring(entry.runtimeNpcId or "") ~= "" then
                if PNC.Registry and PNC.Registry.Get then
                    record = PNC.Registry.Get(entry.runtimeNpcId)
                end
                if not record
                    and PNC.Persistence
                    and PNC.Persistence.CoreProvider
                    and type(PNC.Persistence.CoreProvider.IsAliveCoreActor) == "function"
                    and PNC.Persistence.CoreProvider.IsAliveCoreActor(
                        entry.runtimeNpcId,
                        PsychopatzCore
                    )
                then
                    local coreExt = type(PNC.Persistence.CoreProvider.GetCoreActorExtension) == "function"
                        and PNC.Persistence.CoreProvider.GetCoreActorExtension(
                            entry.runtimeNpcId,
                            PsychopatzCore
                        )
                        or nil
                    if type(coreExt) == "table"
                        and tostring(coreExt.uniqueDefinitionId or "")
                            == tostring(definitionID)
                    then
                        aliveCore = true
                    end
                end
            end
            if (record
                and tostring(record.uniqueDefinitionId or "")
                    == tostring(definitionID))
                or aliveCore
            then
                if entry.status == "reserved" then
                    entry.status = "alive"
                    entry.spawnedAt = tonumber(entry.spawnedAt)
                        or Store.WorldAgeHours()
                    changed = true
                end
            else
                states[definitionID] = nil
                changed = true
            end
        end
    end
    if changed and Store.Touch then
        Store.Touch("unique_npc_reconciled")
    end
    return true, changed
end

function Registry.IsUniqueRecord(record)
    return type(record) == "table"
        and tostring(record.uniqueDefinitionId or "") ~= ""
end
end

return PNC.UniqueNPCRegistry
