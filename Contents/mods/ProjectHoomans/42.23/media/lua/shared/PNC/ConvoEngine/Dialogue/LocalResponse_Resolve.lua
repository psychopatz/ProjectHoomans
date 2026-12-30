-- Semantic response branch resolver hub.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.LocalResponse = PNC.ConvoEngine.LocalResponse or {}

local Response = PNC.ConvoEngine.LocalResponse
local Internal = Response.Internal or {}
Response.Internal = Internal

require "PNC/ConvoEngine/Dialogue/LocalResponse_Resolve_Social"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Resolve_Intents"

local function wellbeingFactsUnknown(context)
    local situation = type(context) == "table"
        and context.dialogueSituation or nil
    local npc = type(situation) == "table" and situation.npc or nil
    local healthState = type(npc) == "table" and npc.healthState or nil
    local needs = type(npc) == "table" and npc.needs or nil
    local emotion = type(npc) == "table" and npc.emotion or nil
    local healthUnknown = type(healthState) ~= "string"
        or healthState == ""
        or healthState == "unknown"
    return healthUnknown
        and (type(needs) ~= "table" or needs.highest == nil)
        and (type(emotion) ~= "table" or emotion.highest == nil)
end

local function groundedWellbeingEligible(context)
    local situation = type(context) == "table"
        and context.dialogueSituation or nil
    local npc = type(situation) == "table" and situation.npc or nil
    local healthState = type(npc) == "table" and npc.healthState or nil
    local personality = type(context) == "table"
        and context.npcPersonality or nil
    local authoredStyle = type(personality) == "table"
        and personality.socialStyle or nil
    return (healthState == "injured"
            or healthState == "wounded"
            or healthState == "critical")
        and (authoredStyle == "friendly"
            or authoredStyle == "protective"
            or authoredStyle == "withdrawn")
end

function Response.ResolveFlow(ir, state, context, flow)
    if type(flow) ~= "table" or flow.matched ~= true then
        return nil, "flow_response_not_matched"
    end
    local poolID = tostring(flow.responsePool or "")
    if poolID == "" then return nil, "flow_response_pool_unavailable" end
    if poolID == "semantic.question.identity"
        and Internal.IdentityKnown(context)
        and type(Internal.ResolveQuestion) == "function"
    then
        local knownResponse = Internal.ResolveQuestion(ir, state, context)
        if type(knownResponse) == "table" then
            knownResponse.selectionSource = "flow"
            knownResponse.sourceFlowID = flow.flowId
            knownResponse.flowTransition = flow.transition
            return knownResponse
        end
    end
    local response = Internal.CatalogResponse(poolID, ir, state, context)
    if type(response) ~= "table" then
        return nil, "flow_response_variant_unavailable"
    end
    -- The wellbeing flow owns the exchange, but its broad pool is only the
    -- default response source. Let the shared question resolver replace it
    -- with a more specific grounded/personality pool when the same
    -- authoritative situation supports one. This keeps flow ownership and
    -- response planning separate without duplicating a dialogue engine.
    if poolID == "semantic.question.wellbeing"
        and type(Response.Resolve) == "function"
        and (wellbeingFactsUnknown(context)
            or groundedWellbeingEligible(context))
    then
        local contextual = Response.Resolve(
            ir, state, context, "QUESTION_RECEIVED"
        )
        if type(contextual) == "table"
            and contextual.sourcePoolID ~= poolID
        then
            response = contextual
        end
    end
    response.selectionSource = "flow"
    response.sourceFlowID = flow.flowId
    response.flowTransition = flow.transition
    return response
end

function Response.Resolve(ir, state, context, branch)
    if type(ir) ~= "table" then return nil end

    local worldFollowUp = Internal.ResolveWorldTopicFollowUp(ir, state, context)
    if worldFollowUp then return worldFollowUp end

    if branch == "GREET_ACKNOWLEDGED" then
        return Internal.ResolveGreet(ir, state, context)
    end
    if branch == "FAREWELL_ACKNOWLEDGED" then
        return Internal.ResolveFarewell(ir, state, context)
    end
    if branch == "SEMANTIC_NAVIGATION_RECEIVED" then
        return Internal.CatalogResponse(
            "semantic.conversation.acknowledged", ir, state, context
        )
    end
    if branch == "COMPLIMENT_RECEIVED" then
        return Internal.CatalogResponse("semantic.compliment", ir, state, context)
    end
    if branch == "OFFER_RECEIVED" then
        return Internal.CatalogResponse("semantic.offer", ir, state, context, {
            object = ir.object,
            topic = state and state.currentTopic,
        })
    end
    if branch == "GIFT_SELECTION_REQUIRED" then
        return {
            templateID = "gift.selection_required",
            fallback = "Oh? What did you bring me?",
            args = Internal.CopyArgs({ object = ir.object }),
        }
    end
    if branch == "GIFT_OFFER_DISPATCHED" then
        return {
            templateID = "gift.pending",
            fallback = "",
            args = Internal.CopyArgs({ object = ir.object }),
        }
    end
    if branch == "GIFT_CONSENT_DECLINED" then
        return {
            templateID = "semantic.gift.consent.declined",
            fallback = "No problem. I'll leave it with you.",
        }
    end
    if branch == "GIFT_CONSENT_AMBIGUOUS" then
        return {
            templateID = "semantic.gift.consent.ambiguous",
            fallback = "More than one of us wants it. Please offer it to one person directly.",
        }
    end
    if branch == "COMMAND_ACCEPTED" and ir.action then
        local cmdResp = Internal.ResolveCommandAccepted(ir, state, context)
        if cmdResp then return cmdResp end
    end
    if branch == "ACTION_UNAVAILABLE" then
        local auth = type(context) == "table" and context.actorAuthority or nil
        if type(auth) == "table" and auth.eligible == false then
            local resp = Internal.CatalogResponse("semantic.refuse", ir, state, context, {
                action = ir.action,
                topic = "authority",
            })
            if type(resp) == "table" and (resp.text or resp.fallback) then
                return resp
            end
            return {
                templateID = "semantic.action.unavailable",
                fallback = "You're not my boss - I move on my own terms.",
            }
        end
    end
    if branch == "QUESTION_RECEIVED" and type(Internal.ResolveQuestion) == "function" then
        local response = Internal.ResolveQuestion(ir, state, context)
        if response then return response end
    end
    if branch == "IDENTITY_CLAIM_RECEIVED" then
        local claim = ir.slots and ir.slots.identityClaim or {}
        return {
            templateID = "semantic.identity.exchange",
            -- The authoritative identity-claim result decides whether the
            -- NPC may disclose their own name. Do not leak it before the
            -- server validates the player's claim.
            fallback = "Nice to meet you. What's your name?",
            args = Internal.CopyArgs({
                playerName = claim.name,
                npcName = context and (context.npcFullName or context.npcName),
            }),
        }
    end
    if branch == "GOSSIP_RECEIVED" then
        local gossipResp = Internal.ResolveGossip(ir, state, context)
        if gossipResp then return gossipResp end
    end

    local handledPragmatic, pragmaticResp = Internal.ResolveHostileOrPragmatic(ir, state, context, branch)
    if handledPragmatic then return pragmaticResp end

    if branch == "SELF_REFLECTION_RECEIVED" then
        return Internal.CatalogResponse(
            "semantic.self_reflection", ir, state, context, {
                reflectionType = ir.socialContext
                    and ir.socialContext.reflectionType,
                relationshipState = context and context.relationshipState,
                socialStyle = context and context.socialStyle,
            }
        )
    end
    if branch == "SELF_STATE_RECEIVED" then
        return Internal.CatalogResponse(
            "semantic.self_state", ir, state, context, {
                state = ir.slots and ir.slots.state,
            }
        )
    end
    if branch == "IDENTITY_NAME_EVASION" then
        return Internal.CatalogResponse(
            "semantic.identity.evasion", ir, state, context, {
                relationshipState = context and context.relationshipState,
                socialStyle = context and context.socialStyle,
            }
        )
    end
    if branch == "THREAT_RECEIVED" then
        return Internal.CatalogResponse("semantic.threat", ir, state, context, {
            speechAct = ir.speechAct,
        })
    end
    if branch == "CLARIFY_LAST_TURN" then
        return Internal.CatalogResponse("semantic.clarify_last", ir, state, context, {
            topic = state and state.currentTopic,
        })
    end
    if branch == "ASK_CLARIFICATION" or branch == "UNKNOWN" or branch == "CLARIFY_DISAMBIGUATE" or branch == "OOD_DEFLECT" then
        return Internal.ResolveClarificationOrOOD(ir, state, context, branch)
    end
    if branch == "SOCIAL_ACKNOWLEDGED" then
        local handledSocial, socialResp = Internal.ResolveSocialAcknowledged(ir, state, context)
        if handledSocial then return socialResp end
    end

    -- Single Core declarative fallback for everyday/human-lexicon social intents,
    -- clarification disambiguation, and in-character OOD deflection.
    return Internal.ResolveCoreDefaultFallback(ir, context, branch)
end

return Response
