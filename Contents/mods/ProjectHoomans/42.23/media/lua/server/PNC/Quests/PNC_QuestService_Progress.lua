if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Service = PNC.QuestService
local I = Service.Internal
local Repository, Definitions, Status, Core = I.Repository, I.Definitions, I.Status, I.Core
local copy, now, text, isAuthority, identityFor, scopeKey, definitionFor, giverFor, supplyTaskFor =
    I.copy, I.now, I.text, I.isAuthority, I.identityFor, I.scopeKey, I.definitionFor, I.giverFor, I.supplyTaskFor
local eligibility, eventPayload, emit, summary, save, expectedRevision, activeInstance =
    I.eligibility, I.eventPayload, I.emit, I.summary, I.save, I.expectedRevision, I.activeInstance

local function itemTypesMatch(instance, payload)
    local expected = tostring(instance.objective.itemFullType or "")
    local itemTypes = type(payload.itemTypes) == "table"
        and payload.itemTypes or {}
    if #itemTypes ~= 1 then return false end
    return tostring(itemTypes[1] or "") == expected
end

function Service.ApplyObjectiveEvent(event)
    if not isAuthority() then return nil, "not_authority" end
    if type(event) ~= "table" then return nil, "quest_event_invalid" end
    local payload = type(event.payload) == "table" and event.payload or {}
    if payload.committed ~= true
        or tostring(payload.direction or "") ~= "player_to_npc"
        or tostring(event.type or "") ~= Service.INVENTORY_EVENT
    then
        return nil, "quest_objective_evidence_invalid"
    end
    local characterUUID = text(payload.playerCharacterUUID)
    local giverNPCID = text(payload.targetNPCID or payload.npcID)
    local taskID = text(payload.medicalSupplyTaskID)
    if not characterUUID or not giverNPCID or not itemTypesMatch({
        objective = {
            itemFullType = payload.expectedItemFullType
                or payload.itemTypes and payload.itemTypes[1],
        },
    }, payload) then
        return nil, "quest_objective_evidence_invalid"
    end
    for _, definition in ipairs(Definitions.List()) do
        local instance = activeInstance(characterUUID, definition.id, giverNPCID)
        if instance and (instance.status == Status.READY_TO_TURN_IN
                or instance.status == Status.COMPLETED
                or instance.status == Status.REWARDED)
            and (not taskID or tostring(instance.sourceTaskID or "") == taskID)
            and itemTypesMatch(instance, payload)
        then
            return summary(instance), "already_ready"
        end
        if instance and instance.status == Status.ACTIVE
            and (not taskID or tostring(instance.sourceTaskID or "") == taskID)
            and itemTypesMatch(instance, payload)
        then
            local requestID = text(payload.requestID or event.id)
            if not requestID then return nil, "quest_transfer_request_missing" end
            instance.objective.delivered = math.min(
                instance.objective.required,
                instance.objective.delivered + 1)
            instance.objective.lastEventID = requestID
            instance.status = Status.READY_TO_TURN_IN
            instance.revision = instance.revision + 1
            instance.updatedAt = now()
            instance = save(instance)
            if not instance then return nil, "quest_persist_failed" end
            emit("QUEST_OBJECTIVE_PROGRESSED", instance, {
                eventID = requestID,
                responsePoolID = definition.responses
                    and definition.responses.progress,
            })
            emit("QUEST_READY_TO_TURN_IN", instance, {
                responsePoolID = definition.responses and definition.responses.ready,
            })
            return summary(instance), "ready"
        end
    end
    return nil, "quest_instance_not_found"
end

local function commitReward(player, instance, definition)
    local rewards = PNC.QuestRewards
    if rewards and type(rewards.Commit) == "function" then
        local ok, committed, reason = pcall(
            rewards.Commit, player, instance, definition.reward)
        if not ok or committed ~= true then
            return false, ok and (reason or "quest_reward_rejected")
                or "quest_reward_adapter_failed"
        end
    elseif not definition.reward
        or definition.reward.kind ~= "dialogue_acknowledgement"
    then
        return false, "quest_reward_adapter_unavailable"
    end
    return true
end

function Service.SubmitTurnIn(player, questID, giverNPCID, options)
    if not isAuthority() then return nil, "not_authority" end
    options = type(options) == "table" and options or {}
    local characterUUID = identityFor(player)
    local instance = characterUUID
        and activeInstance(characterUUID, questID, giverNPCID) or nil
    local definition = definitionFor(questID)
    local rewarded
    local reason
    if not instance then return nil, "quest_instance_not_found" end
    if not definition then return nil, "quest_definition_unavailable" end
    if not expectedRevision(instance, options) then
        return nil, "quest_revision_stale"
    end
    if instance.status == Status.REWARDED or instance.rewardClaimed then
        return summary(instance), "already_rewarded"
    end
    if instance.status == Status.READY_TO_TURN_IN then
        instance.status = Status.COMPLETED
        instance.completedAt = now()
        instance.updatedAt = instance.completedAt
        instance.revision = instance.revision + 1
        instance = save(instance)
        if not instance then return nil, "quest_persist_failed" end
        emit("QUEST_COMPLETED", instance, {
            responsePoolID = definition.responses and definition.responses.rewarded,
        })
    elseif instance.status ~= Status.COMPLETED then
        return nil, "quest_not_ready"
    end
    rewarded, reason = commitReward(player, instance, definition)
    if not rewarded then return nil, reason end
    instance.rewardClaimed = true
    instance.rewardClaimedAt = now()
    instance.status = Status.REWARDED
    instance.updatedAt = instance.rewardClaimedAt
    instance.revision = instance.revision + 1
    instance = save(instance)
    if not instance then return nil, "quest_persist_failed" end
    emit("QUEST_REWARDED", instance, {
        rewardID = instance.rewardID,
        responsePoolID = definition.responses and definition.responses.rewarded,
    })
    return summary(instance), "rewarded"
end

function Service.AbandonQuest(player, questID, giverNPCID, reason)
    if not isAuthority() then return nil, "not_authority" end
    local characterUUID = identityFor(player)
    local instance = characterUUID
        and activeInstance(characterUUID, questID, giverNPCID) or nil
    if not instance then return nil, "quest_instance_not_found" end
    if Repository.TERMINAL[instance.status] then
        return nil, "quest_instance_terminal"
    end
    instance.status = Status.ABANDONED
    instance.failureReason = text(reason) or "abandoned"
    instance.updatedAt = now()
    instance.revision = instance.revision + 1
    instance = save(instance)
    if not instance then return nil, "quest_persist_failed" end
    emit("QUEST_ABANDONED", instance)
    return summary(instance), "abandoned"
end

-- Network/dialogue ingress for the fixed Clinic Supplies contract. The
-- operation table is deliberately closed: semantic input can request only
-- these authored lifecycle operations and never an arbitrary Lua callback.
function Service.HandleRequest(player, request, options)
    request = type(request) == "table" and request or {}
    options = type(options) == "table" and options or {}
    local operation = string.lower(tostring(request.operation or ""))
    local questID = text(request.questID) or "pnc.quest.clinic_supplies"
    local giverNPCID = text(request.giverNPCID or request.npcID)
    local requestID = text(request.requestID)
    local result
    local reason
    local instance
    local definition = definitionFor(questID)
    local output = {
        accepted = false,
        status = "failed",
        reason = "quest_operation_invalid",
        requestID = requestID,
        questID = questID,
        giverNPCID = giverNPCID,
        operation = operation,
    }
    if not definition then
        output.reason = "quest_definition_unavailable"
        return output
    end
    if not giverNPCID then
        output.reason = "giver_identity_missing"
        return output
    end

    if operation == "offer" then
        result, reason = Service.OfferQuest(player, questID, giverNPCID)
        if result then
            local rawStatus = string.upper(tostring(result.status or ""))
            local available = rawStatus == "AVAILABLE"
            local existing = type(result.instance) == "table"
                and result.instance or nil
            local existingStatus = existing and string.upper(
                tostring(existing.status or "")) or ""
            output.accepted = available or existing ~= nil
            output.status = available and "available"
                or existingStatus == Status.ACTIVE and "active"
                or existingStatus == Status.READY_TO_TURN_IN and "ready"
                or existingStatus == Status.REWARDED and "rewarded"
                or "locked"
            output.responsePoolID = result.responsePoolID
                or definition.responses and definition.responses.offer
            output.sourceTaskID = result.sourceTaskID
            output.instance = copy(existing)
            output.objective = existing and copy(existing.objective) or nil
            output.revision = result.revision
            output.reason = reason
        else
            output.reason = reason or output.reason
            output.status = "locked"
        end
    elseif operation == "accept" then
        result, reason = Service.AcceptQuest(player, questID, giverNPCID, {
            expectedRevision = request.expectedRevision,
        })
        if result then
            output.accepted = reason == "accepted" or reason == "already_active"
            output.status = reason == "accepted" and "accepted"
                or string.upper(tostring(result.status or ""))
                    == Status.READY_TO_TURN_IN and "ready"
                or "active"
            output.responsePoolID = definition.responses
                and definition.responses.accepted
            output.instance = copy(result)
            output.objective = copy(result.objective)
            output.revision = result.revision
            output.reason = reason
        else
            output.reason = reason or output.reason
            output.status = "rejected"
        end
    elseif operation == "status" then
        result, reason = Service.GetInstance(player, questID, giverNPCID)
        if result then
            local rawStatus = string.upper(tostring(result.status or ""))
            output.accepted = true
            output.status = rawStatus == Status.ACTIVE and "active"
                or rawStatus == Status.READY_TO_TURN_IN and "ready"
                or rawStatus == Status.COMPLETED and "completed"
                or rawStatus == Status.REWARDED and "rewarded"
                or "unknown"
            output.responsePoolID = definition.responses
                and (output.status == "ready" and definition.responses.ready
                    or output.status == "rewarded"
                        and definition.responses.rewarded
                    or definition.responses.progress)
            output.instance = copy(result)
            output.objective = copy(result.objective)
            output.revision = result.revision
            output.reason = "status_returned"
        else
            output.status = "unknown"
            output.reason = reason or "quest_instance_not_found"
        end
    elseif operation == "turn_in" then
        result, reason = Service.SubmitTurnIn(player, questID, giverNPCID, {
            expectedRevision = request.expectedRevision,
        })
        if result then
            output.accepted = reason == "rewarded" or reason == "already_rewarded"
            output.status = output.accepted and "rewarded" or "rejected"
            output.responsePoolID = definition.responses
                and definition.responses.rewarded
            output.instance = copy(result)
            output.objective = copy(result.objective)
            output.revision = result.revision
            output.reason = reason
        else
            output.status = "rejected"
            output.reason = reason or output.reason
        end
    end
    output.network = options.network == true
    return output
end

function Service.ObserveInventoryTransfer(_, event)
    return Service.ApplyObjectiveEvent(event)
end

local function compareStringAsc(a, b) if type(a) == "number" and type(b) == "number" then return a < b end return tostring(a) < tostring(b) end

function Service.OnNPCDeath(npcID, worldAgeHours)
    local key = text(npcID)
    if not key or type(Repository.State) ~= "table"
        or type(Repository.State.byKey) ~= "table"
    then
        return 0
    end
    local at = tonumber(worldAgeHours) or now()
    local scopeKeys = {}
    for sKey in pairs(Repository.State.byKey) do
        scopeKeys[#scopeKeys + 1] = sKey
    end
    PC_Util.sort(scopeKeys, compareStringAsc)
    local failedCount = 0
    for _, sKey in ipairs(scopeKeys) do
        local instance = Repository.State.byKey[sKey]
        if type(instance) == "table"
            and not Repository.TERMINAL[instance.status]
            and tostring(instance.giverNPCID or "") == key
        then
            local def = definitionFor(instance.questID)
            if not (def and def.keepAliveOnGiverDeath == true) then
                instance.status = Status.FAILED
                instance.failureReason = "giver_died"
                instance.updatedAt = at
                instance.revision = (tonumber(instance.revision) or 0) + 1
                local stored = save(instance)
                if stored then
                    emit("QUEST_FAILED", stored, { reason = "giver_died" })
                    failedCount = failedCount + 1
                end
            end
        end
    end
    return failedCount
end

