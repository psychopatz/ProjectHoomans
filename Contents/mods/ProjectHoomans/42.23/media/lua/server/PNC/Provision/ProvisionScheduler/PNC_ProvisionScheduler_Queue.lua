if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Scheduler = PNC.ProvisionScheduler
local H = Scheduler.Internal
local Registry = PNC.ProvisionRuleRegistry
local Evaluator = PNC.ProvisionEvaluator
local Metrics = PNC.SupplyMetrics

function H.Key(npcID, ruleID)
    return tostring(npcID) .. "|" .. tostring(ruleID)
end

function H.WorldHour()
    return PNC.NeedsUtils and PNC.NeedsUtils.WorldAgeHours
        and PNC.NeedsUtils.WorldAgeHours() or 0
end

function H.SyncQueueMetric()
    Metrics.Set("provisionSchedulerQueueSize", #Scheduler.Queue)
    Metrics.Set("provisionDirtyNPCs", Scheduler.DirtyNPCCount())
end

function Scheduler.DirtyNPCCount()
    local seen = {}
    for _, entry in ipairs(Scheduler.Queue) do seen[entry.npcID] = true end
    local count = 0
    for _ in pairs(seen) do count = count + 1 end
    return count
end

function Scheduler.MarkDirty(
    recordOrID,
    ruleID,
    readyAt,
    preserveExistingReadyAt
)
    local npcID = type(recordOrID) == "table" and recordOrID.id or recordOrID
    if not npcID or not Registry.Get(ruleID) then return false end
    local entryKey = H.Key(npcID, ruleID)
    local existing = Scheduler.Queued[entryKey]
    if existing then
        -- Explicit inventory/policy events are allowed to wake a deferred
        -- rule immediately. The periodic audit is only a completeness net;
        -- it must not erase the supply service's no-stock retry deadline.
        if preserveExistingReadyAt ~= true then
            existing.readyAt = math.min(
                existing.readyAt or 0,
                readyAt or 0
            )
            if Scheduler.EarliestReadyAt == nil
                or existing.readyAt < Scheduler.EarliestReadyAt
            then
                Scheduler.EarliestReadyAt = existing.readyAt
            end
        end
        return false
    end
    local entry = { npcID = tostring(npcID), ruleID = tostring(ruleID),
        readyAt = tonumber(readyAt) or 0 }
    Scheduler.Queue[#Scheduler.Queue + 1] = entry
    Scheduler.Queued[entryKey] = entry
    if Scheduler.EarliestReadyAt == nil
        or entry.readyAt < Scheduler.EarliestReadyAt
    then
        Scheduler.EarliestReadyAt = entry.readyAt
    end
    local record = PNC.Registry and PNC.Registry.Get(entry.npcID)
    if record then
        record.runtime = record.runtime or {}
        record.runtime.provision = record.runtime.provision or {
            incoming = {}, incomingProjection = {}, refilling = {},
            evaluations = {}, dirtyRules = {}, quarantined = {},
        }
        record.runtime.provision.dirtyRules[ruleID] = true
    end
    H.SyncQueueMetric()
    return true
end

function Scheduler.MarkAllDirty(
    recordOrID,
    readyAt,
    preserveExistingReadyAt
)
    local changed = false
    for _, definition in ipairs(Registry.List()) do
        changed = Scheduler.MarkDirty(
            recordOrID,
            definition.id,
            readyAt,
            preserveExistingReadyAt
        ) or changed
    end
    return changed
end

function H.HasProvisionSource(record)
    if type(record) ~= "table" or record.alive == false then return false end
    if record.recruited == true
        or record.colonyOwned == true
        or (record.ownerUsername ~= nil and tostring(record.ownerUsername) ~= "")
        or (record.ownerCharacterUUID ~= nil and tostring(record.ownerCharacterUUID) ~= "")
    then
        return true
    end
    local factionID = record.factionID
        or (type(record.affiliation) == "table" and record.affiliation.factionID)
        or nil
    if not factionID then return false end
    local repo = PNC.ColonyStorageRepository
    if repo and type(repo.PrimaryByFaction) == "table"
        and repo.PrimaryByFaction[tostring(factionID)] ~= nil
    then
        return true
    end
    local communityID = record.communityID
        or (type(record.affiliation) == "table" and record.affiliation.communityID)
        or nil
    return communityID ~= nil and tostring(communityID) ~= ""
end

function Scheduler.MarkFactionDirty(factionID)
    local members = PNC.Factions and PNC.Factions.GetMembers
        and PNC.Factions.GetMembers(factionID) or {}
    local queued = 0
    for _, member in ipairs(members) do
        if member.alive ~= false then
            local rec = PNC.Registry and PNC.Registry.Get
                and PNC.Registry.Get(member.npcID) or nil
            if not rec or H.HasProvisionSource(rec) then
                Scheduler.MarkAllDirty(member.npcID)
                queued = queued + 1
            end
        end
    end
    return queued
end

function Scheduler.CancelNPC(recordOrID)
    local npcID = tostring(type(recordOrID) == "table"
        and recordOrID.id or recordOrID or "")
    for index = #Scheduler.Queue, 1, -1 do
        if Scheduler.Queue[index].npcID == npcID then
            Scheduler.Queued[H.Key(npcID, Scheduler.Queue[index].ruleID)] = nil
            table.remove(Scheduler.Queue, index)
        end
    end
    Scheduler.EarliestReadyAt = nil
    H.SyncQueueMetric()
end

function Scheduler.MarkInventoryDirty(record)
    return Scheduler.MarkAllDirty(record)
end
