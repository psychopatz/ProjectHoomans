-- Pure intent-to-branch routing. Policy injects its classifiers so this
-- module stays independent of parsing, response composition, and gameplay.
return function(dependencies)
    dependencies = type(dependencies) == "table" and dependencies or {}
    local commandActions = dependencies.commandActions or {}
    local isInventoryQuery = dependencies.isInventoryQuery
    local isIdentityClaim = dependencies.isIdentityClaim
    local isIdentityEvasion = dependencies.isIdentityEvasion
    local SELF_STATE_SUBJECTS = {
        HUNGER = true,
        THIRST = true,
        FATIGUE = true,
        WELLBEING = true,
    }

    local function isSelfStateReport(ir)
        local socialContext = ir and ir.socialContext
        local state = ir and ir.slots and ir.slots.state
        local subject = ir and ir.subject
        return ir and ir.intent == "INFORM"
            and type(socialContext) == "table"
            and socialContext.selfDirected == true
            and socialContext.target == "SELF"
            and SELF_STATE_SUBJECTS[subject] == true
            and type(state) == "table"
            and state.type == subject
            and type(state.value) == "string"
            and state.value ~= ""
    end

    local NON_COMPANION_ALLOWED_ACTIONS = {
        RECRUIT = true,
        RELATIONSHIP_PROPOSAL = true,
        SOCIAL_HUG = true,
        SOCIAL_KISS = true,
        SOCIAL_KISS_FOREHEAD = true,
        QUEST_ACCEPT = true,
        QUEST_STATUS = true,
        QUEST_TURN_IN = true,
        HOLD_FIRE = true,
    }

    local AFFECTION_PHYSICAL_ACTIONS = {
        SOCIAL_HUG = true,
        SOCIAL_KISS = true,
        SOCIAL_KISS_FOREHEAD = true,
    }

    local function isNegatedAffection(ir)
        if type(ir) ~= "table" or AFFECTION_PHYSICAL_ACTIONS[ir.action] ~= true then
            return false
        end
        if ir.polarity == "negative" then return true end
        if type(ir.extensions) == "table" and ir.extensions.negated == true then return true end
        local raw = string.lower(tostring(ir.rawText or ""))
        if raw:match("^%s*don'?t%s+") or raw:match("^%s*do%s+not%s+")
            or raw:match("^%s*never%s+") or raw:match("^%s*stop%s+")
            or raw:match("^%s*no%s+") or raw:match("^%s*i%s+don'?t%s+want%s+")
            or raw:match("^%s*i%s+do%s+not%s+want%s+")
        then
            return true
        end
        return false
    end

    local function isActorAuthorityBlocked(action, context)
        if not action or NON_COMPANION_ALLOWED_ACTIONS[action] == true then
            return false
        end
        if type(context) ~= "table" then return false end
        local auth = context.actorAuthority
        if type(auth) == "table" and auth.eligible == false then
            return true
        end
        return false
    end

    return function(ir, state, context, giftOffer)
        local branch = "SOCIAL_ACKNOWLEDGED"
        local reason = "semantic_acknowledgement"
        if ir.intent == "NAVIGATE"
            and type(ir.provenance) == "table"
            and ir.provenance.parser == "semantic_navigation_frame"
        then
            return "SEMANTIC_NAVIGATION_RECEIVED",
                "recognized_semantic_navigation"
        end
        -- A pending identity answer is a conversational obligation. Resolve
        -- a name claim or explicit refusal before generic intent routes can
        -- consume self-state reports, questions, or other social turns.
        if isIdentityClaim(ir) then
            branch = "IDENTITY_CLAIM_RECEIVED"
            reason = "recognized_self_name_claim"
        elseif isIdentityEvasion(ir, state, context) then
            branch = "IDENTITY_NAME_EVASION"
            reason = "identity_question_evaded"
        elseif ir.intent == "GREET"
            or ir.intent == "GREETING"
            or ir.speechAct == "GREET"
            or ir.speechAct == "GREETING"
        then
            branch = "GREET_ACKNOWLEDGED"
            reason = "recognized_greeting"
        elseif ir.intent == "FAREWELL"
            or ir.speechAct == "FAREWELL"
        then
            branch = "FAREWELL_ACKNOWLEDGED"
            reason = "recognized_farewell"
        elseif ir.intent == "COMPLIMENT"
            or ir.speechAct == "COMPLIMENT"
        then
            branch = "COMPLIMENT_RECEIVED"
            reason = "recognized_compliment"
        elseif ir.intent == "DEESCALATE" or ir.speechAct == "DEESCALATE" then
            branch = "DEESCALATE_REQUESTED"
            reason = "recognized_deescalate"
        elseif ir.intent == "WHY_MAD"
            or (ir.intent == "QUESTION" and (ir.topic == "why_mad" or ir.subject == "WHY_MAD" or ir.subject == "GRIEVANCE_REASON"))
        then
            branch = "GRIEVANCE_WHY_MAD"
            reason = "recognized_why_mad"
        elseif ir.intent == "HOW_TO_FIX"
            or (ir.intent == "QUESTION" and (ir.topic == "how_to_fix" or ir.subject == "HOW_TO_FIX" or ir.subject == "GRIEVANCE_REMEDY"))
        then
            branch = "GRIEVANCE_HOW_TO_FIX"
            reason = "recognized_how_to_fix"
        elseif ir.intent == "PEACE_OFFERING" or ir.topic == "peace_offering" or ir.subject == "PEACE_OFFERING" then
            local ch = type(context) == "table" and string.lower(tostring(context.channel or context.channelMedium or "in_person")) or "in_person"
            if ch == "radio" then
                branch = "PEACE_OFFERING_RADIO"
                reason = "peace_offering_on_radio"
            else
                branch = "GIFT_SELECTION_REQUIRED"
                reason = "recognized_peace_offering"
            end
        elseif giftOffer then
            if giftOffer.mode == "selection" then
                branch = "GIFT_SELECTION_REQUIRED"
                reason = "gift_item_selection_required"
            else
                branch = "GIFT_OFFER_DISPATCHED"
                reason = "gift_item_query_ready"
            end
        elseif ir.intent == "OFFER" or ir.speechAct == "OFFER" then
            branch = "OFFER_RECEIVED"
            reason = "recognized_offer"
        elseif ir.action == "RECRUIT" then
            branch = "CONVERSATION_RECRUITMENT_REQUESTED"
            reason = "recognized_conversation_recruitment"
        elseif ir.action == "TRADE_OPEN" then
            branch = "TRADE_REQUESTED"
            reason = "recognized_trade_request"
        elseif isNegatedAffection(ir) then
            branch = "SOCIAL_ACKNOWLEDGED"
            reason = "negated_affection_request"
        elseif ir.action and commandActions[ir.action] then
            if isActorAuthorityBlocked(ir.action, context) then
                branch = "ACTION_UNAVAILABLE"
                reason = "actor_not_commandable"
            else
                branch = ir.action == "FETCH"
                    and "REQUEST_ACKNOWLEDGED" or "COMMAND_ACCEPTED"
                reason = "recognized_registered_action"
            end
        elseif ir.intent == "REQUEST" then
            if commandActions[ir.action] then
                if isActorAuthorityBlocked(ir.action, context) then
                    branch = "ACTION_UNAVAILABLE"
                    reason = "actor_not_commandable"
                else
                    branch = ir.action == "FETCH"
                        and "REQUEST_ACKNOWLEDGED" or "COMMAND_ACCEPTED"
                    if ir.action == "CAMP" then branch = "CAMP_REQUESTED" end
                    reason = "recognized_request"
                end
            else
                branch = "ASK_CLARIFICATION"
                reason = "request_without_action"
            end
        elseif ir.intent == "QUESTION" then
            if isInventoryQuery(ir) then
                branch = "INVENTORY_QUERY_RECEIVED"
                reason = "recognized_inventory_query"
            else
                branch = "QUESTION_RECEIVED"
                reason = "recognized_question"
            end
        elseif isSelfStateReport(ir) then
            branch = "SELF_STATE_RECEIVED"
            reason = "recognized_player_self_state"
        elseif ir.intent == "GOSSIP" then
            branch = "GOSSIP_RECEIVED"
            reason = "recognized_gossip"
        elseif ir.intent == "SELF_REFLECTION"
            or ir.speechAct == "SELF_REFLECTION"
        then
            branch = "SELF_REFLECTION_RECEIVED"
            reason = "recognized_self_reflection"
        elseif ir.intent == "INSULT"
            or ir.intent == "HOSTILE_REMARK"
            or ir.intent == "HATE_SPEECH"
            or ir.speechAct == "INSULT"
            or ir.speechAct == "HOSTILE_REMARK"
            or ir.speechAct == "HATE_SPEECH"
        then
            branch = "HOSTILE_REMARK_RECEIVED"
            reason = (ir.speechAct == "HATE_SPEECH" or ir.intent == "HATE_SPEECH")
                and "recognized_hate_speech" or "recognized_hostile_social_act"
        elseif ir.intent == "SWEAR_VENT"
            or ir.speechAct == "SWEAR_VENT"
        then
            branch = "SOCIAL_ACKNOWLEDGED"
            reason = "recognized_swear_vent"
        elseif ir.intent == "THREATEN" or ir.speechAct == "THREATEN" then
            branch = "THREAT_RECEIVED"
            reason = "recognized_threat"
        elseif ir.intent == "ASK_FOR_CLARIFICATION"
            or ir.speechAct == "ASK_FOR_CLARIFICATION"
        then
            branch = "CLARIFY_LAST_TURN"
            reason = "recognized_clarification_request"
        elseif ir.intent == "FLIRT"
            or ir.intent == "COMFORT"
            or ir.intent == "JOKE"
            or ir.intent == "BRAG"
            or ir.intent == "MOCK"
            or ir.intent == "CONFESS"
            or ir.intent == "EXPRESS_LOVE"
            or ir.intent == "MISS_YOU"
            or ir.speechAct == "FLIRT"
            or ir.speechAct == "COMFORT"
            or ir.speechAct == "JOKE"
            or ir.speechAct == "BRAG"
            or ir.speechAct == "MOCK"
            or ir.speechAct == "CONFESS"
            or ir.speechAct == "EXPRESS_LOVE"
            or ir.speechAct == "MISS_YOU"
        then
            branch = "SOCIAL_ACKNOWLEDGED"
            reason = "recognized_emotional_social_act"
        elseif ir.intent == "DISCOURSE_BACKCHANNEL"
            or ir.speechAct == "DISCOURSE_BACKCHANNEL"
        then
            branch = "SOCIAL_BACKCHANNEL"
            reason = "recognized_discourse_backchannel"
        elseif ir.intent == "THANK"
            or ir.intent == "ACCEPT"
            or ir.intent == "REFUSE"
            or ir.intent == "AGREE"
            or ir.intent == "DISAGREE"
            or ir.intent == "ACKNOWLEDGE"
            or ir.intent == "APOLOGIZE"
        then
            branch = "SOCIAL_ACKNOWLEDGED"
            reason = "recognized_social_act"
        end

        if branch == "ASK_CLARIFICATION" then
            local coreRouter = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.SocialDefaultRouter or nil
            if not coreRouter then
                local okR, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SocialDefaultRouter")
                if okR and type(loaded) == "table" then coreRouter = loaded end
            end
            if coreRouter and type(coreRouter.Lookup) == "function" then
                local route = coreRouter.Lookup(ir)
                if type(route) == "table" and route.branch then
                    branch = route.branch
                    reason = "core_social_default_router"
                end
            end
        end

        return branch, reason
    end
end
