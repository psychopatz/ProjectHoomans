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

require "PNC/Definitions/Social/SocialAffectionInteractions"

local function socialChoreographyCandidates(context, relationship, bond, groupID)
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    if not interactions or type(interactions.Evaluate) ~= "function" then return {} end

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
    local relObj = {
        approval = approval,
        state = relationship.state,
        bond = bond,
    }
    local evalCtx = {
        channel = context.channel,
        medium = context.channelMedium or context.medium or context.conversationMode or "in_person",
        bondClass = bondClass,
        bondKind = bond.kind,
        isEstranged = bond.estranged == true,
        distressed = distressed,
        feeling = feeling,
        worldAgeHours = context.worldAgeHours,
    }

    local out = {}
    local canPhysical = contextAllowsPhysicalContact(context)
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local npcID = tostring(context.npcID or actor.npcID or actor.id or "npc")
    local defs = PNC and PNC.Definitions and PNC.Definitions.SocialAffection or nil
    local playerKey = (defs and type(defs.ResolveCanonicalPlayerKey) == "function")
        and defs.ResolveCanonicalPlayerKey(context)
        or tostring(context.playerKey or context.characterUUID or "player:local")
    local hugCad = cadence and cadence.Evaluate(playerKey, npcID, "hug", evalCtx) or nil
    local kissCad = cadence and cadence.Evaluate(playerKey, npcID, "kiss", evalCtx) or nil
    local canPhysicalHug = canPhysical and (not hugCad or hugCad.allowPhysical ~= false)
    local canPhysicalKiss = canPhysical and (not kissCad or kissCad.allowPhysical ~= false)

    -- 1. Hug (spouse, family, friend, or high-approval / distressed survivor)
    local hugDef = canPhysicalHug and interactions.Get("social.hug") or nil
    if hugDef then
        local hugEval = interactions.Evaluate(hugDef, relObj, evalCtx)
        if hugEval.allowed then
            local utterance = distressed
                and "Come here, let me hold you a second."
                or ((hugDef.pill and hugDef.pill.utteranceFallback) or "Come here, give me a hug.")
            out[#out + 1] = {
                id = "social.choreography.hug",
                topic = "relationship",
                groupID = groupID or "topic:relationship",
                providerID = Provider.id,
                providerOrder = Provider.order,
                rank = 1,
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
                    textFallback = utterance,
                    labelKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
                },
                display = {
                    labelKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
                    labelFallback = utterance,
                    utteranceKey = "UI_PNC_Conversation_Suggestion_Hug_Utterance",
                    utteranceFallback = utterance,
                },
                visibility = "player",
            }
        end
    end

    -- 2. Romantic Kiss (strictly lover/spouse only; never family or platonic friends)
    local kissDef = canPhysicalKiss and interactions.Get("social.kiss") or nil
    if kissDef then
        local kissEval = interactions.Evaluate(kissDef, relObj, evalCtx)
        if kissEval.allowed then
            local utterance = (kissDef.pill and kissDef.pill.utteranceFallback) or "Come here, give me a kiss."
            out[#out + 1] = {
                id = "social.choreography.kiss",
                topic = "relationship",
                groupID = groupID or "topic:relationship",
                providerID = Provider.id,
                providerOrder = Provider.order,
                rank = 2,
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
                    textFallback = utterance,
                    labelKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
                },
                display = {
                    labelKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
                    labelFallback = utterance,
                    utteranceKey = "UI_PNC_Conversation_Suggestion_Kiss_Utterance",
                    utteranceFallback = utterance,
                },
                visibility = "player",
            }
        end
    end

    -- 3. Forehead Kiss (family or distressed lover)
    local fkDef = canPhysicalKiss and interactions.Get("social.kiss_forehead") or nil
    if fkDef and (bondClass == "family" or distressed) then
        local fkEval = interactions.Evaluate(fkDef, relObj, evalCtx)
        if fkEval.allowed then
            local utterance = (fkDef.pill and fkDef.pill.utteranceFallback) or "Come here - let me kiss your forehead."
            out[#out + 1] = {
                id = "social.choreography.kiss_forehead",
                topic = "relationship",
                groupID = groupID or "topic:relationship",
                providerID = Provider.id,
                providerOrder = Provider.order,
                rank = 4,
                semanticOwner = "projecthoomans.choreography.social",
                contextReason = "affection_forehead_kiss_eligible",
                eligibility = { status = "allowed", allowed = true, reason = "physical_contact_eligible" },
                source = { kind = Provider.sourceKind, providerID = Provider.id, reason = "physical_contact_eligible" },
                frame = {
                    kind = "semantic_click_frame",
                    topic = "relationship",
                    intent = "REQUEST",
                    speechAct = "REQUEST",
                    action = "SOCIAL_KISS_FOREHEAD",
                    subject = "SOCIAL_KISS_FOREHEAD",
                    target = { kind = "conversation_actor", ref = "npc" },
                    slots = { npcID = { kind = "conversation_actor", ref = "npc" } },
                    extensions = {
                        route = "semantic_provider",
                        providerID = Provider.id,
                        actionID = "social_kiss_forehead",
                        choreographyEvent = "social_kiss_forehead",
                    },
                    textKey = "UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance",
                    textFallback = utterance,
                    labelKey = "UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance",
                },
                display = {
                    labelKey = "UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance",
                    labelFallback = utterance,
                    utteranceKey = "UI_PNC_Conversation_Suggestion_ForeheadKiss_Utterance",
                    utteranceFallback = utterance,
                },
                visibility = "player",
            }
        end
    end

    -- 4. Spoken "I love you." (in-person or radio for non-despised lover/family)
    if (bondClass == "lover" or bondClass == "family") and not interactions.IsDespised(relObj, nil, evalCtx) then
        local loveDef = interactions.Get("social.express_love")
        local utterance = (loveDef and loveDef.pill and loveDef.pill.utteranceFallback) or "I love you."
        out[#out + 1] = {
            id = "social.affection.express_love",
            topic = "relationship",
            groupID = groupID or "topic:relationship",
            providerID = Provider.id,
            providerOrder = Provider.order,
            rank = 5,
            semanticOwner = "projecthoomans.social.affection",
            contextReason = "affection_express_love_eligible",
            eligibility = { status = "allowed", allowed = true, reason = "bond_eligible" },
            source = { kind = Provider.sourceKind, providerID = Provider.id, reason = "bond_eligible" },
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "EXPRESS_LOVE",
                speechAct = "EXPRESS_LOVE",
                subject = "RECIPIENT",
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = { kind = "conversation_actor", ref = "npc" } },
                socialContext = { directed = true, affiliative = true },
                extensions = {
                    route = "semantic_provider",
                    providerID = Provider.id,
                    actionID = "express_love",
                },
                textKey = "UI_PNC_Conversation_Suggestion_ExpressLove_Utterance",
                textFallback = utterance,
                labelKey = "UI_PNC_Conversation_Suggestion_ExpressLove_Utterance",
            },
            display = {
                labelKey = "UI_PNC_Conversation_Suggestion_ExpressLove_Utterance",
                labelFallback = utterance,
                utteranceKey = "UI_PNC_Conversation_Suggestion_ExpressLove_Utterance",
                utteranceFallback = utterance,
            },
            visibility = "player",
        }
    end

    -- Reserve 1 contextual affection pill directly on the TALK TO (/) landing
    -- surface for in-person non-despised spouse/family/friends without crowding
    -- core rows; remaining affection pills stay in topic:relationship.
    if not groupID and canPhysical and #out > 0
        and (bondClass == "lover" or bondClass == "family" or bondClass == "friend")
    then
        local preferredID = nil
        if distressed then
            preferredID = "social.choreography.hug"
        elseif bondClass == "lover" then
            preferredID = "social.choreography.kiss"
        else
            preferredID = "social.choreography.hug"
        end
        local promoted = false
        for i = 1, #out do
            if out[i].id == preferredID then
                out[i].groupID = "conversation_landing"
                promoted = true
                break
            end
        end
        if not promoted then
            out[1].groupID = "conversation_landing"
        end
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
