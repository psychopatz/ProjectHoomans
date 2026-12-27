-- Bounded contextual social/relationship choice provider.
--
-- This provider contributes an existing WELLBEING semantic frame for an
-- owned companion. It does not expose relationship scores or private facts,
-- and the existing DialogueInput route remains authoritative at click time.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Provider = PNC.ConvoEngine.DialogueSocialChoiceProvider or {}
PNC.ConvoEngine.DialogueSocialChoiceProvider = Provider

Provider.id = "projecthoomans.social_context"
Provider.sourceKind = "social_context"
Provider.order = 55

local function contextAllowsPhysicalContact(context)
    local channelMod = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.Channel or nil
    if channelMod and type(channelMod.Resolve) == "function"
        and type(channelMod.HasCapability) == "function"
    then
        local ch = channelMod.Resolve({
            channel = context.channel,
            medium = context.channelMedium or context.medium or context.conversationMode,
            context = context,
        })
        return channelMod.HasCapability(ch, "physicalContact") == true
    end
    local medium = string.lower(tostring(
        context.channelMedium or context.medium or context.conversationMode or "in_person"
    ))
    return medium ~= "radio" and medium ~= "walkie"
end

local function socialChoreographyCandidates(context, relationship, bond, groupID)
    if not contextAllowsPhysicalContact(context) then return {} end
    local actor = context.actorConversationContext or {}
    local situation = actor.situation or {}
    local healthState = string.lower(tostring(situation.healthState or ""))
    local activeBehavior = string.lower(tostring(situation.activeBehavior or ""))
    if healthState == "critical" or activeBehavior == "fleeing" then
        return {}
    end

    local approval = tonumber(relationship.approval)
        or tonumber(relationship.affinity)
        or tonumber(relationship.familiarity)
        or 0
    local bondClass = string.lower(tostring(bond.class or ""))
    local feeling = string.lower(tostring(
        (actor.feeling and actor.feeling.current)
        or actor.feeling
        or situation.feeling
        or ""
    ))
    local distressed = feeling == "sad" or feeling == "afraid" or feeling == "guilty"
    local isLover = bondClass == "lover" or bondClass == "partner" or bondClass == "spouse"
    local out = {}

    if approval >= 35 or distressed or isLover then
        out[#out + 1] = {
            id = "social.choreography.hug",
            topic = "relationship",
            groupID = groupID or "topic:relationship",
            providerID = Provider.id,
            providerOrder = Provider.order,
            rank = 3,
            semanticOwner = "projecthoomans.choreography.social",
            contextReason = distressed and "comfort_distressed_actor" or "affection_hug_eligible",
            eligibility = { status = "allowed", allowed = true, reason = "physical_contact_eligible" },
            source = { kind = Provider.sourceKind, providerID = Provider.id, reason = "physical_contact_eligible" },
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_HUG",
                subject = "SOCIAL_HUG",
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = { kind = "conversation_actor", ref = "npc" } },
                extensions = {
                    route = "semantic_provider",
                    providerID = Provider.id,
                    actionID = "social_hug",
                    choreographyEvent = "social_hug",
                },
                textKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
                textFallback = "Come here, let me give you a hug.",
                labelKey = "UI_PNC_Conversation_Suggestion_Hug_Label",
            },
            display = {
                labelKey = "UI_PNC_Conversation_Suggestion_Hug_Label",
                labelFallback = distressed and "Comfort with a hug" or "Give a hug",
                utteranceKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
                utteranceFallback = "Come here, let me give you a hug.",
            },
            visibility = "player",
        }
    end

    if approval >= 45 or isLover then
        out[#out + 1] = {
            id = "social.choreography.kiss",
            topic = "relationship",
            groupID = groupID or "topic:relationship",
            providerID = Provider.id,
            providerOrder = Provider.order,
            rank = 4,
            semanticOwner = "projecthoomans.choreography.social",
            contextReason = "affection_kiss_eligible",
            eligibility = { status = "allowed", allowed = true, reason = "physical_contact_eligible" },
            source = { kind = Provider.sourceKind, providerID = Provider.id, reason = "physical_contact_eligible" },
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_KISS",
                subject = "SOCIAL_KISS",
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = { kind = "conversation_actor", ref = "npc" } },
                extensions = {
                    route = "semantic_provider",
                    providerID = Provider.id,
                    actionID = "social_kiss",
                    choreographyEvent = "social_kiss",
                },
                textKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
                textFallback = "Come here...",
                labelKey = "UI_PNC_Conversation_Suggestion_Kiss_Label",
            },
            display = {
                labelKey = "UI_PNC_Conversation_Suggestion_Kiss_Label",
                labelFallback = "Kiss",
                utteranceKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
                utteranceFallback = "Come here...",
            },
            visibility = "player",
        }
    end
    return out
end

local function relationshipProposalCandidate(context, relationship, bond, groupID)
    -- The provider only advertises a proposal when the production service is
    -- present and says the current actor is eligible.  The click path still
    -- calls the same authority again, so this is never a policy duplicate.
    local service = PNC.Relationships
    if not service or type(service.EvaluateProposal) ~= "function"
        or type(service.Propose) ~= "function"
    then
        return nil
    end
    local actor = context.actorConversationContext or {}
    local situation = actor.situation or {}
    local healthState = string.lower(tostring(situation.healthState or ""))
    local activeBehavior = string.lower(
        tostring(situation.activeBehavior or "")
    )
    if healthState == "critical" or activeBehavior == "fleeing" then
        return nil
    end
    local npcID = context.npcID or actor.npcID or actor.id
    if not npcID then return nil end
    local ok, evaluation = pcall(service.EvaluateProposal, npcID)
    if not ok or type(evaluation) ~= "table"
        or evaluation.eligible ~= true
    then
        return nil
    end
    return {
        id = "social.relationship_proposal",
        topic = "relationship",
        groupID = groupID or "topic:relationship",
        providerID = Provider.id,
        providerOrder = Provider.order,
        rank = 2,
        semanticOwner = "projecthoomans.relationship.service",
        contextReason = "production_relationship_proposal_eligible",
        eligibility = {
            status = "allowed",
            allowed = true,
            reason = "production_relationship_proposal_eligible",
        },
        source = {
            kind = Provider.sourceKind,
            providerID = Provider.id,
            reason = "production_relationship_proposal_eligible",
        },
        frame = {
            kind = "semantic_click_frame",
            topic = "relationship",
            intent = "REQUEST",
            speechAct = "REQUEST",
            action = "RELATIONSHIP_PROPOSAL",
            subject = "RELATIONSHIP_PROPOSAL",
            target = { kind = "conversation_actor", ref = "npc" },
            slots = {
                npcID = { kind = "conversation_actor", ref = "npc" },
            },
            extensions = {
                route = "semantic_provider",
                providerID = Provider.id,
                actionID = "relationship_proposal",
                relationshipState = relationship.state,
                bond = bond.class,
                hubID = groupID == "semantic_hub.whats_up"
                    and "whats_up" or nil,
                hubAvenue = groupID == "semantic_hub.whats_up"
                    or nil,
            },
            textKey =
                "UI_PNC_Conversation_Suggestion_RelationshipProposal_Utterance",
            textFallback = "Would you like to be together?",
            labelKey =
                "UI_PNC_Conversation_Suggestion_RelationshipProposal_Label",
        },
        display = {
            labelKey =
                "UI_PNC_Conversation_Suggestion_RelationshipProposal_Label",
            labelFallback = "Propose a relationship",
            utteranceKey =
                "UI_PNC_Conversation_Suggestion_RelationshipProposal_Utterance",
            utteranceFallback = "Would you like to be together?",
        },
        visibility = "player",
    }
end

function Provider.collect(context)
    context = type(context) == "table" and context or {}
    local actor = context.actorConversationContext or {}
    local roles = actor.roles or {}
    local relationship = actor.relationship or {}
    local bond = actor.bond or {}
    local authority = context.actorAuthority or {}
    local topic = tostring(context.currentTopic or "")
    local relationshipState = string.lower(tostring(relationship.state or ""))
    local role = string.lower(tostring(roles.role or ""))
    local hostile = roles.hostile == true or role == "enemy"
        or relationshipState == "enemy" or relationshipState == "rival"
    if hostile then return {} end

    local ownedCompanion = roles.companion == true
        and roles.owned == true
        and roles.authorityEligible == true
    local bondClass = string.lower(tostring(bond.class or ""))
    local closeRelationship = relationshipState == "friend"
        and (tonumber(relationship.familiarity) or 0) >= 20
        and (bondClass == "" or bondClass == "friend"
            or bondClass == "family" or bondClass == "lover")

    local proposal = relationshipProposalCandidate(
        context, relationship, bond,
        context.activeHubID == "whats_up"
            and "semantic_hub.whats_up" or "topic:relationship"
    )
    local socialActs = socialChoreographyCandidates(
        context, relationship, bond,
        context.activeHubID == "whats_up"
            and "semantic_hub.whats_up" or "topic:relationship"
    )

    if context.activeHubID == "whats_up" then
        if not ownedCompanion and not closeRelationship and not proposal and #socialActs == 0 then
            return {}
        end
        local output = {
            {
                id = "social.personal_check_in",
                topic = "wellbeing",
                groupID = "semantic_hub.whats_up",
                providerID = Provider.id,
                providerOrder = Provider.order,
                rank = 1,
                semanticOwner = "projecthoomans.semantic.wellbeing",
                contextReason = ownedCompanion
                    and "owned_companion_context"
                    or "trusted_close_relationship",
                eligibility = {
                    status = "allowed",
                    allowed = true,
                    reason = ownedCompanion
                        and "owned_companion_context"
                        or "trusted_close_relationship",
                },
                source = {
                    kind = Provider.sourceKind,
                    providerID = Provider.id,
                    reason = "close_relationship_disclosure",
                },
                frame = {
                    kind = "semantic_click_frame",
                    topic = "wellbeing",
                    intent = "QUESTION",
                    speechAct = "QUESTION",
                    subject = "WELLBEING",
                    target = { kind = "conversation_actor", ref = "npc" },
                    slots = {
                        npcID = { kind = "conversation_actor", ref = "npc" },
                    },
                    socialContext = {
                        directed = true,
                        personalQuestion = true,
                        target = "SELF",
                    },
                    extensions = {
                        route = "semantic_provider",
                        providerID = Provider.id,
                        topic = "wellbeing",
                        hubID = "whats_up",
                        hubAvenue = true,
                    },
                    textKey =
                        "UI_PNC_Conversation_Suggestion_PersonalCheckIn_Utterance",
                    textFallback = "Anything bothering you?",
                    labelKey =
                        "UI_PNC_Conversation_Suggestion_PersonalCheckIn_Label",
                },
                display = {
                    labelKey =
                        "UI_PNC_Conversation_Suggestion_PersonalCheckIn_Label",
                    labelFallback = "Anything bothering you?",
                    utteranceKey =
                        "UI_PNC_Conversation_Suggestion_PersonalCheckIn_Utterance",
                    utteranceFallback = "Anything bothering you?",
                },
                visibility = "player",
            },
        }
        if proposal then output[#output + 1] = proposal end
        for i = 1, #socialActs do output[#output + 1] = socialActs[i] end
        return output
    end

    if topic ~= ""
        and topic ~= "greeting"
        and topic ~= "wellbeing"
        and topic ~= "whats_up"
    then
        return {}
    end
    if roles.companion ~= true and not proposal and #socialActs == 0 then return {} end
    if roles.companion ~= true or authority.owned ~= true then
        local out = {}
        if proposal then out[#out + 1] = proposal end
        for i = 1, #socialActs do out[#out + 1] = socialActs[i] end
        return out
    end
    local output = {
        {
            id = "social.check_in",
            topic = "wellbeing",
            providerID = Provider.id,
            providerOrder = Provider.order,
            source = { kind = Provider.sourceKind, providerID = Provider.id },
            frame = {
                kind = "semantic_click_frame",
                textKey = "UI_PNC_Conversation_Suggestion_CheckIn_Utterance",
                textFallback = "How are we doing?",
                labelKey = "UI_PNC_Conversation_Suggestion_CheckIn_Label",
                topic = "wellbeing",
                intent = "QUESTION",
                speechAct = "QUESTION",
                subject = "WELLBEING",
                extensions = {
                    route = "semantic_provider",
                    providerID = Provider.id,
                },
                target = { kind = "conversation_actor", ref = "npc" },
                slots = {
                    npcID = { kind = "conversation_actor", ref = "npc" },
                },
            },
            display = {
                labelKey = "UI_PNC_Conversation_Suggestion_CheckIn_Label",
                labelFallback = "How are we doing?",
                utteranceKey = "UI_PNC_Conversation_Suggestion_CheckIn_Utterance",
                utteranceFallback = "How are we doing?",
            },
            visibility = "player",
        },
    }
    if proposal then output[#output + 1] = proposal end
    for i = 1, #socialActs do output[#output + 1] = socialActs[i] end
    return output
end

return Provider
