-- Static provider collection and context routing.
local AboutYou = require "PNC/ConvoEngine/Suggestions/AboutYouCatalog"

local ABOUT_YOU_FACET_IDS = {
    ["question.identity_nickname"] = true,
    ["question.identity_surname"] = true,
    ["question.identity_faction"] = true,
    ["question.identity_occupation"] = true,
}

local function latestGossipInvalidateKey()
    local gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if gossip and type(gossip.GetRecent) == "function" then
        local recent = gossip.GetRecent({ limit = 1 })
        if type(recent) == "table" and recent[1] then
            return tostring(recent[1].id or recent[1].createdAt or "")
        end
    end
    return nil
end

local STATIC_BUTTON_REPEAT_POLICIES = {
    ["question.weather"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:weather" },
    ["question.recent_activity"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:recent_activity" },
    ["question.gossip"] = { scope = "pair", oncePerDay = true, subjectID = "ph:static:gossip", invalidateKey = latestGossipInvalidateKey },
}

return function(Provider, Identity, Context, hubCandidate, IdentityAlias)
    local function available(definition, context)
        if definition.id == "question.identity" then
            return not Identity.identityKnown(context)
        end
        if ABOUT_YOU_FACET_IDS[definition.id] then
            return false
        end
        local repPol = STATIC_BUTTON_REPEAT_POLICIES[definition.id]
        if repPol then
            local rh = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.RepeatHistory or nil
            if rh and type(rh.Check) == "function" then
                local ok = rh.Check(repPol.subjectID, repPol, context)
                if not ok then return false end
            end
        end
        return true
    end

    function Provider.collect(context)
        context = type(context) == "table" and context or {}
        if Identity.pendingIdentity(context) then
            return Identity.identityChoiceCandidates(
                context, Provider, IdentityAlias
            )
        end
        if context.activeHubID == AboutYou.HUB_ID then
            return AboutYou.CollectHubCandidates(Provider, context, hubCandidate)
        end
        local definitions = type(Provider.GetDefinitions) == "function"
            and Provider.GetDefinitions(context) or Provider.Definitions
        if context.activeHubID ~= "whats_up" then
            local output = {}
            for _, definition in ipairs(definitions) do
                if available(definition, context) then
                    output[#output + 1] = definition
                end
            end
            if Identity.identityKnown(context)
                and AboutYou.HasRemainingFacets(context)
            then
                output[#output + 1] = AboutYou.ROOT_DEFINITION
            end
            return output
        end

        local actor = type(context.actorConversationContext) == "table"
            and context.actorConversationContext or {}
        local hostile = Context.hostileActor(actor)
        local owned = Context.ownedCompanion(actor)
        local safeGossip = Context.hasSafeGossip(context)
        local sitNpc = type(context.dialogueSituation) == "table"
            and type(context.dialogueSituation.npc) == "table"
            and context.dialogueSituation.npc or nil
        local hs = tostring((sitNpc and sitNpc.healthState) or context.healthState or "")
        local crisisUrgent = context.injured == true
            or hs == "injured" or hs == "wounded" or hs == "critical"
            or tostring(context.mood or context.moodPrimary or "") == "panicked"
        local output = {}
        for _, definition in ipairs(definitions) do
            if definition.hubID == "whats_up"
                and available(definition, context)
            then
                local allowed = not hostile
                    or definition.id == "question.weather"
                if crisisUrgent and not hostile and definition.id == "question.weather" then
                    allowed = false
                end
                local contextReason = hostile
                    and "safe_public_weather_context"
                    or "non_hostile_public_context"
                if definition.hubAudience == "owned_companion" then
                    allowed = allowed and owned
                    contextReason = owned and "owned_companion_context"
                        or "owned_companion_required"
                end
                if definition.hubRequiresSafeGossip then
                    allowed = allowed and safeGossip
                    contextReason = safeGossip and "player_safe_gossip_available"
                        or "safe_gossip_unavailable"
                end
                if allowed then
                    output[#output + 1] = hubCandidate(
                        Provider, definition, contextReason
                    )
                end
            end
        end
        return output
    end
end
