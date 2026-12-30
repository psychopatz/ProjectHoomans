-- Daily What's Up hub row filtering backed by Core RepeatHistory (oncePerDay).
-- Zero split client-only suppression state; shares the single RepeatHistory owner.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Presentation = {}
local HUB_ID = "whats_up"
local HUB_GROUP_ID = "semantic_hub.whats_up"

local DAILY_HUB_POLICIES = {
    ["question.weather"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:weather" },
    ["question.recent_activity"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:recent_activity" },
    ["question.gossip"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:gossip" },
}

local function isHubSurface(context, activeHubID)
    return tostring(activeHubID or "") == HUB_ID
        or type(context) == "table"
        and (tostring(context.activeSuggestionGroupID or "")
                == HUB_GROUP_ID
            or tostring(context.semanticSuggestionGroupID or "")
                == HUB_GROUP_ID)
end

local function repeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local ok, mod = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    return (ok and type(mod) == "table") and mod or nil
end

function Presentation.FilterCandidates(candidates, context, activeHubID)
    if type(candidates) ~= "table"
        or not isHubSurface(context, activeHubID)
    then
        return candidates, 0
    end

    local rh = repeatHistory()
    local output = {}
    local removed = 0
    for index = 1, #candidates do
        local candidate = candidates[index]
        local candidateID = type(candidate) == "table"
            and tostring(candidate.id or candidate.candidateID or "") or ""
        local groupID = type(candidate) == "table"
            and tostring(candidate.groupID or "") or ""
        local policy = (groupID == HUB_GROUP_ID) and DAILY_HUB_POLICIES[candidateID] or nil
        local blocked = false
        if policy and rh and type(rh.Check) == "function" and type(context) == "table" then
            blocked = not rh.Check(policy.subjectID, policy, context)
        end
        if blocked then
            removed = removed + 1
        else
            output[#output + 1] = candidate
        end
    end
    return output, removed
end

Presentation.HUB_ID = HUB_ID
Presentation.HUB_GROUP_ID = HUB_GROUP_ID

return Presentation
