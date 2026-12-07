if PsychopatzCore and PsychopatzCore.RuntimeRole and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.NeedsScheduler = PNC.NeedsScheduler or {}

local Scheduler = PNC.NeedsScheduler
local Definitions = PNC.NeedsDefinitions
local Utils = PNC.NeedsUtils
local ScalingDiagnostics = PNC.PerformanceScalingDiagnostics

Scheduler.LastPumpAt = Scheduler.LastPumpAt or nil
Scheduler.Profile = Scheduler.Profile or { groupUpdates = 0, individualUpdates = 0, lastDurationMs = 0 }
Scheduler.IndividualIDs = Scheduler.IndividualIDs or {}
Scheduler.IndividualCursor = Scheduler.IndividualCursor or 1
Scheduler.GroupList = Scheduler.GroupList or {}
Scheduler.GroupCursor = Scheduler.GroupCursor or 1
Scheduler.NextCycleAt = Scheduler.NextCycleAt or 0
Scheduler.CycleActive = Scheduler.CycleActive == true

local function clockNow(fallback)
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or fallback
    end
    return fallback
end

local function sliceExhausted(startedAt, processed, maxBatch)
    local limit = tonumber(maxBatch) or tonumber(Definitions.SCHEDULER_BATCH_SIZE) or 1
    if processed >= limit then
        return true
    end
    local budget = math.max(
        1,
        tonumber(Definitions.SCHEDULER_TIME_BUDGET_MS) or 2
    )
    return clockNow(startedAt) - startedAt >= budget
end

local function compareID(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

local function safeSortIDs(list)
    if PNC.Core and type(PNC.Core.Sort) == "function" then
        return PNC.Core.Sort(list, compareID)
    end
    local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
    if pcUtil and type(pcUtil.sort) == "function" then
        return pcUtil.sort(list, compareID)
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and compareID(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function refreshIndividuals()
    local ids = Scheduler.IndividualIDs
    if type(ids) ~= "table" then
        ids = {}
        Scheduler.IndividualIDs = ids
    end
    local count = 0
    for id, record in pairs(PNC.Registry and PNC.Registry.Data or {}) do
        if record.alive ~= false and PNC.IndividualNeeds.IsEligible(record) then
            count = count + 1
            ids[count] = tostring(id)
        end
    end
    for index = #ids, count + 1, -1 do
        ids[index] = nil
    end
    safeSortIDs(ids)
    Scheduler.IndividualCursor = 1
end

local function refreshGroups()
    local list = Scheduler.GroupList
    if type(list) ~= "table" then
        list = {}
        Scheduler.GroupList = list
    end
    local count = 0
    if PNC.Factions and PNC.GroupNeeds then
        local function collect(faction)
            if PNC.GroupNeeds.IsGroup(faction) then
                count = count + 1
                list[count] = faction
            end
        end
        if type(PNC.Factions.ForEachActiveMobileGroup) == "function" then
            PNC.Factions.ForEachActiveMobileGroup(collect)
        elseif PNC.Factions.List then
            for _, faction in ipairs(PNC.Factions.List()) do
                collect(faction)
            end
        end
    end
    for index = #list, count + 1, -1 do
        list[index] = nil
    end
    Scheduler.GroupCursor = 1
end

function Scheduler.Pump(now)
    now = tonumber(now) or (PNC.Core and PNC.Core.Now and PNC.Core.Now()) or 0
    local cycleStarted = false
    if Scheduler.CycleActive ~= true then
        if now < (tonumber(Scheduler.NextCycleAt) or 0) then return 0 end
        Scheduler.CycleActive = true
        Scheduler.LastPumpAt = now
        Scheduler.NextCycleAt = now + Definitions.SCHEDULER_INTERVAL_MS
        refreshGroups()
        refreshIndividuals()
        cycleStarted = true
    end
    local timerName
    local timerStart
    if ScalingDiagnostics then
        timerName, timerStart = ScalingDiagnostics.BeginTiming(
            "Needs.Pump", now)
        ScalingDiagnostics.Increment("Needs.PumpCalls")
    end
    local profiling = PNC.NeedsDebug and PNC.NeedsDebug.ProfilingEnabled == true
    local started = profiling and PNC.Core and PNC.Core.Now and PNC.Core.Now() or now
    local count = 0
    local individualUpdated = 0
    local groupTimerName
    local groupTimerStart
    local hasPendingGroups = Scheduler.GroupCursor <= #Scheduler.GroupList
    if hasPendingGroups and ScalingDiagnostics then
        groupTimerName, groupTimerStart = ScalingDiagnostics.BeginTiming(
            "Needs.Groups", now)
    end
    if hasPendingGroups and PNC.Factions and PNC.GroupNeeds then
        local groupProcessed = 0
        local groupSliceStartedAt = clockNow(now)
        while Scheduler.GroupCursor <= #Scheduler.GroupList do
            local faction = Scheduler.GroupList[Scheduler.GroupCursor]
            Scheduler.GroupCursor = Scheduler.GroupCursor + 1
            groupProcessed = groupProcessed + 1
            if faction and PNC.GroupNeeds.IsGroup(faction) then
                PNC.GroupNeeds.UpdateToNow(faction, "passive_decay")
                if profiling then Scheduler.Profile.groupUpdates = Scheduler.Profile.groupUpdates + 1 end
                count = count + 1
            end
            if sliceExhausted(groupSliceStartedAt, groupProcessed, tonumber(Definitions.SCHEDULER_GROUP_BATCH_SIZE) or 1) then break end
        end
    end
    if groupTimerName then
        ScalingDiagnostics.EndTiming(groupTimerName, groupTimerStart)
    end

    local individualTimerName
    local individualTimerStart
    if ScalingDiagnostics then
        individualTimerName, individualTimerStart =
            ScalingDiagnostics.BeginTiming("Needs.Individuals", now)
    end
    if PNC.Registry and PNC.Registry.Data and PNC.IndividualNeeds then
        local processed = 0
        local sliceStartedAt = clockNow(now)
        local at = Utils.WorldAgeHours()
        while Scheduler.IndividualCursor <= #Scheduler.IndividualIDs do
            local id = Scheduler.IndividualIDs[Scheduler.IndividualCursor]
            Scheduler.IndividualCursor = Scheduler.IndividualCursor + 1
            processed = processed + 1
            local record = PNC.Registry.Data[id]
            if record and record.alive ~= false
                and PNC.IndividualNeeds.IsEligible(record) then
                PNC.IndividualNeeds.UpdateToNow(record, "passive_decay", at)
                if PNC.ConditionStats then
                    local condition = PNC.ConditionStats.Ensure(record, at)
                    local elapsed = math.max(0, at
                        - (tonumber(condition.lastUpdateWorldAge) or at))
                    local _, condChanged = PNC.ConditionStats.Update(
                        record,
                        elapsed,
                        PNC.IndividualNeeds.GetActivity(record),
                        at,
                        condition
                    )
                    if condChanged and PNC.Registry.MarkDirty then
                        PNC.Registry.MarkDirty(record,
                            "condition_stats_update")
                    end
                end
                if PNC.NeedSupplyBridge and PNC.NeedSupplyBridge.Evaluate then
                    PNC.NeedSupplyBridge.Evaluate(record)
                end
                if PNC.NeedFacilityTriggers then
                    if PNC.NeedFacilityTriggers.WakeActionable then
                        PNC.NeedFacilityTriggers.WakeActionable(record)
                    else
                        PNC.NeedFacilityTriggers.PreferFacility(
                            record, "health")
                        PNC.NeedFacilityTriggers.PreferFacility(
                            record, "recreation")
                    end
                end
                local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                if beats and type(beats.OnCompanionNeedUpdated) == "function"
                    and (record.presenceState == nil
                        or tostring(record.presenceState) == tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live"))
                then
                    beats.OnCompanionNeedUpdated(record, now)
                end
                if profiling then Scheduler.Profile.individualUpdates = Scheduler.Profile.individualUpdates + 1 end
                count = count + 1
                individualUpdated = individualUpdated + 1
            end
            if sliceExhausted(sliceStartedAt, processed) then break end
        end
        if ScalingDiagnostics then
            ScalingDiagnostics.Increment(
                "Needs.IndividualsInspected", processed)
        end
    end
    if individualTimerName then
        ScalingDiagnostics.EndTiming(individualTimerName, individualTimerStart)
    end
    if profiling then
        Scheduler.Profile.lastDurationMs = ((PNC.Core and PNC.Core.Now and PNC.Core.Now()) or now) - started
    end
    if ScalingDiagnostics then
        ScalingDiagnostics.Increment(
            "Needs.IndividualsUpdated", individualUpdated)
    end
    if Scheduler.CycleActive == true
        and Scheduler.GroupCursor > #Scheduler.GroupList
        and Scheduler.IndividualCursor > #Scheduler.IndividualIDs
    then
        Scheduler.CycleActive = false
        if Scheduler.NextCycleAt <= now then
            Scheduler.NextCycleAt = now + Definitions.SCHEDULER_INTERVAL_MS
        end
    end
    if timerName then ScalingDiagnostics.EndTiming(timerName, timerStart) end
    return count
end

function Scheduler.SimulateGroup(faction, elapsedHours)
    return PNC.GroupNeeds and PNC.GroupNeeds.Update(faction, elapsedHours, "debug_simulate_time")
end

function Scheduler.SimulateIndividual(record, elapsedHours)
    local updated = PNC.IndividualNeeds and PNC.IndividualNeeds.Update(
        record, elapsedHours, "debug_simulate_time")
    if updated and PNC.ConditionStats then
        PNC.ConditionStats.Update(record, elapsedHours,
            PNC.IndividualNeeds.GetActivity(record), Utils.WorldAgeHours())
    end
    return updated
end

return Scheduler
