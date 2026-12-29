-- Semantic response branch resolver provider.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
local Response = PNC.ConvoEngine.LocalResponse
local Internal = Response.Internal or {}
Response.Internal = Internal
local copyArgs = Internal.CopyArgs
local catalogResponse = Internal.CatalogResponse
local targetText = Internal.TargetText
local socialCounts = Internal.SocialCounts
local followsRelationshipStatusAnswer =
    Internal.FollowsRelationshipStatusAnswer
local followsQuestionAnswer = Internal.FollowsQuestionAnswer
local resolveQuestion = Internal.ResolveQuestion
local FarewellRole = require "PNC/ConvoEngine/Dialogue/FarewellRole"
require "PNC/Definitions/Social/SocialAffectionInteractions"

local function extractAffectionRelAndCtx(context)
    context = type(context) == "table" and context or {}
    local actorCtx = type(context.actorConversationContext) == "table"
        and context.actorConversationContext or {}
    local rel = type(actorCtx.relationship) == "table" and actorCtx.relationship
        or (type(context.relationship) == "table" and context.relationship or {})
    local bond = (type(actorCtx.bond) == "table" and actorCtx.bond.class and actorCtx.bond)
        or (type(rel.bond) == "table" and rel.bond.class and rel.bond)
        or (type(context.bond) == "table" and context.bond)
        or {}
    local bondClass = bond.class or context.bondClass or rel.bondClass or "none"
    local bondKind = bond.kind or context.bondKind or context.relBond or rel.bondKind
    local isEstranged = (bond.estranged == true) or (context.isEstranged == true) or (rel.isEstranged == true)
    local approval = tonumber(rel.approval) or tonumber(rel.affinity)
        or tonumber(bond.approval) or tonumber(context.approval) or 0
    local relObj = {
        approval = approval,
        state = rel.state or context.relationshipState,
        bond = {
            class = bondClass,
            kind = bondKind,
            estranged = isEstranged,
        },
    }
    local evalCtx = {
        channel = context.channel,
        medium = context.channelMedium or context.medium or context.conversationMode or "in_person",
        bondClass = bondClass,
        bondKind = bondKind,
        isEstranged = isEstranged,
        feeling = context.feeling,
        injured = context.injured == true,
        panicked = context.panicked == true,
        grieving = context.grieving == true,
        raining = context.raining == true,
        snowing = context.snowing == true,
        worldAgeHours = context.worldAgeHours,
        personality = type(context.npcPersonality) == "table" and context.npcPersonality.axes or nil,
    }
    local actorID = tostring(context.npcID or context.actorID or actorCtx.npcID or "npc")
    local defs = PNC and PNC.Definitions and PNC.Definitions.SocialAffection or nil
    local playerKey = (defs and type(defs.ResolveCanonicalPlayerKey) == "function")
        and defs.ResolveCanonicalPlayerKey(context)
        or tostring(context.playerKey or context.characterUUID or "player:local")
    return relObj, evalCtx, actorID, playerKey
end

local function resolveAffectionActionResponse(action, ir, state, context)
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local def = interactions and interactions.GetByAction(action) or nil
    if not def then return nil end

    local relObj, evalCtx, actorID, playerKey = extractAffectionRelAndCtx(context)
    local eval = interactions.Evaluate(def, relObj, evalCtx)
    local dlgCtx = copyArgs(context)
    dlgCtx.bondClass = eval.bondClass
    dlgCtx.bondKind = eval.bondKind
    dlgCtx.isEstranged = eval.isEstranged == true

    if not eval.allowed then
        if eval.reason == "bond_forbidden" and eval.bondClass == "family" and action == "SOCIAL_KISS" then
            dlgCtx.topic = "kiss_boundary"
            dlgCtx.feelingFamily = "baseline"
        elseif eval.reason == "approval_too_low" or eval.reason == "bond_not_allowed" then
            dlgCtx.topic = "approval_too_low"
            dlgCtx.feelingFamily = "baseline"
        elseif eval.reason == "despised" then
            dlgCtx.feelingFamily = "aversive"
        elseif eval.reason == "channel_no_physical_contact" then
            dlgCtx.channel = "radio"
        end
        local refPool = (def.pools and def.pools.refuse) or "social.affection.refuse"
        local resp = catalogResponse(refPool, ir, state, dlgCtx)
        if type(resp) == "table" then
            resp.affectionBlocked = true
            resp.affectionBlockReason = eval.reason
            resp.affectionRedirectTo = eval.redirectTo
            return resp
        end
        return nil
    end

    if cadence and type(cadence.Evaluate) == "function" then
        local cad = cadence.Evaluate(playerKey, actorID, def.category or "affection", evalCtx)
        if cad and cad.stage ~= "genuine" and cad.allowPhysical == false and cad.poolID then
            dlgCtx.cadenceStage = cad.stage
            local resp = catalogResponse(cad.poolID, ir, state, dlgCtx)
            if type(resp) == "table" then
                resp.affectionBlocked = true
                resp.affectionBlockReason = "cadence_" .. tostring(cad.stage)
                resp.cadenceStage = cad.stage
                return resp
            end
        end
    end

    local accPool = (def.pools and def.pools.accept) or "social.affection.hug.accept"
    return catalogResponse(accPool, ir, state, dlgCtx)
end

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
        and type(resolveQuestion) == "function"
    then
        local knownResponse = resolveQuestion(
            ir, state, context
        )
        if type(knownResponse) == "table" then
            knownResponse.selectionSource = "flow"
            knownResponse.sourceFlowID = flow.flowId
            knownResponse.flowTransition = flow.transition
            return knownResponse
        end
    end
    local response = catalogResponse(poolID, ir, state, context)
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

local function detectWorldTopicFollowUpKind(ir)
    if type(ir) ~= "table" then return nil end
    local act = ir.slots and tostring(ir.slots.dialogueAct or "") or ""
    local speechAct = string.upper(tostring(ir.speechAct or ir.intent or ""))
    if act == "ASK_WHERE" then return "where" end
    if act == "ASK_WHEN" then return "when" end
    if act == "ASK_WHO" then return "who" end
    if act == "ASK_ELABORATE" then return "more" end
    if act == "STANCE_POSITIVE" or speechAct == "AGREE" or speechAct == "PRAISE" or speechAct == "REASSURE" then
        return "stance_positive"
    end
    if act == "STANCE_NEGATIVE" or speechAct == "DISAGREE" or speechAct == "CRITICIZE" or speechAct == "ANTAGONIZE" then
        return "stance_negative"
    end
    if act == "STANCE_NEUTRAL" or speechAct == "CLARIFY" then
        return "stance_neutral"
    end
    local text = string.lower(tostring(ir.normalizedText or ir.rawText or ""))
    if text == "where" or text == "where was that" or text == "where is that" then
        return "where"
    end
    if text == "when" or text == "when did that happen" or text == "when was that" then
        return "when"
    end
    if text == "who" or text == "who was that" or text == "who told you" then
        return "who"
    end
    if string.find(text, "bullshit", 1, true) or string.find(text, "don't buy", 1, true)
        or string.find(text, "nonsense", 1, true) or string.find(text, "disagree", 1, true)
    then
        return "stance_negative"
    end
    if string.find(text, "i agree", 1, true) or string.find(text, "good point", 1, true)
        or string.find(text, "makes sense", 1, true) or string.find(text, "hope so", 1, true)
    then
        return "stance_positive"
    end
    if string.find(text, "not sure", 1, true) or string.find(text, "hard to say", 1, true) then
        return "stance_neutral"
    end
    if text == "tell me more" or text == "more" or text == "what else"
        or text == "elaborate" or string.find(text, "what should we do", 1, true)
    then
        return "more"
    end
    return nil
end

local function buildWorldTopicTokens(topic)
    local timeLabel = type(topic.timeLabel) == "string" and topic.timeLabel ~= ""
        and topic.timeLabel or "recently"
    local locLabel = type(topic.locationLabel) == "string" and topic.locationLabel ~= ""
        and topic.locationLabel or "nearby"
    local headline = type(topic.headline) == "string" and topic.headline ~= ""
        and topic.headline or ""
    local raidCount = tonumber(topic.raidCount or (topic.meta and topic.meta.count)) or 3
    local meta = type(topic.meta) == "table" and topic.meta or {}
    local channelName = type(meta.channelName) == "string" and meta.channelName ~= ""
        and meta.channelName or "the broadcast"
    local showName = type(meta.showName) == "string" and meta.showName ~= ""
        and meta.showName or (headline ~= "" and headline or channelName)
    local episode = type(meta.episode) == "string" and meta.episode ~= ""
        and meta.episode or showName
    local topicLabel = type(meta.topicLabel) == "string" and meta.topicLabel ~= ""
        and meta.topicLabel or (headline ~= "" and headline or showName)
    return {
        ["slot.gossip_time"] = timeLabel,
        ["scene.location"] = locLabel,
        ["slot.gossip_headline"] = headline,
        ["slot.gossip_raid_count"] = tostring(raidCount),
        ["slot.show.name"] = showName,
        ["slot.broadcast.channel"] = channelName,
        ["slot.broadcast.episode"] = episode,
        ["slot.broadcast.topic"] = topicLabel,
    }
end

function Response.Resolve(ir, state, context, branch)
    if type(ir) ~= "table" then return nil end
    local activeWorldTopic = type(state) == "table" and state.activeWorldTopic or nil
    if type(activeWorldTopic) == "table"
        and activeWorldTopic.exhausted ~= true
        and type(activeWorldTopic.topic) == "table"
    then
        local followKind = detectWorldTopicFollowUpKind(ir)
        local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
        if followKind and WKG and type(WKG.AdvanceTopicFollowUp) == "function" then
            local resolved = WKG.AdvanceTopicFollowUp(
                activeWorldTopic.topic,
                followKind,
                activeWorldTopic.depth
            )
            if type(resolved) == "table" then
                activeWorldTopic.depth = resolved.nextDepth
                activeWorldTopic.exhausted = resolved.exhausted == true
                local topic = activeWorldTopic.topic
                local poolID
                if topic.source == "banter" then
                    poolID = "semantic.banter.mundane.followup"
                elseif activeWorldTopic.exhausted then
                    poolID = "semantic.gossip.world.closure"
                else
                    poolID = "semantic.gossip.world.followup"
                end
                local followCtx = copyArgs(context)
                followCtx.currentTopic = topic.topic
                followCtx.action = (followKind == "more" and activeWorldTopic.depth >= 2)
                    and "plan" or followKind
                local slotTokens = buildWorldTopicTokens(topic)
                local resp = catalogResponse(poolID, ir, state, followCtx, slotTokens)
                if type(resp) == "table" then
                    resp.dialogueAct = "FACT_ANSWER"
                    resp.topic = topic.topic
                    resp.referenceTopic = topic.subjectLabel or topic.topic
                    resp.worldTopicExhausted = activeWorldTopic.exhausted
                    if (followKind == "stance_positive" or followKind == "stance_neutral" or followKind == "stance_negative")
                        and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector
                        and type(PNC.ConvoEngine.ConversationDirector.EvaluateStanceImpact) == "function"
                    then
                        local addrRec = (type(context) == "table" and (context.npcRecord or context.record))
                            or (type(context) == "table" and context.npcID and PNC.Registry and PNC.Registry.Get and PNC.Registry.Get(context.npcID))
                            or nil
                        local playerSpeaker = (type(context) == "table" and (context.player or context.playerKey))
                            or { isPlayer = true, username = type(context) == "table" and context.playerUsername or "0" }
                        local bystanders = nil
                        if addrRec and addrRec.x and addrRec.y and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
                            bystanders = PNC.SpatialIndex.QueryNPCs(addrRec.x, addrRec.y, 12)
                        end
                        local impacts = PNC.ConvoEngine.ConversationDirector.EvaluateStanceImpact(
                            playerSpeaker, addrRec, bystanders, topic.topic, followKind,
                            { topicInstanceKey = tostring(topic.id or topic.topic) }
                        )
                        resp.stanceImpact = impacts
                    end
                    return resp
                end
            end
        end
    end
    if branch == "GREET_ACKNOWLEDGED" then
        local situation = type(context) == "table" and context.dialogueSituation or nil
        local actorCtx = type(context) == "table" and context.actorConversationContext or nil
        local actorRoles = type(actorCtx) == "table" and actorCtx.roles or nil
        local npc = type(situation) == "table" and situation.npc or nil
        local hostility = type(npc) == "table" and npc.hostility
            or (type(context) == "table" and context.hostility or nil)
        local roles = type(situation) == "table" and situation.roles or nil
        local ctxRoles = type(context) == "table" and context.roles or nil
        local style = type(context) == "table" and context.speechStyle or nil
        local activeBehavior = type(situation) == "table" and tostring(situation.activeBehavior or "") or ""
        local social = type(context) == "table" and context.socialContext or nil
        local tactical = type(social) == "table" and social.tacticalHostility or nil
        local audience = type(social) == "table" and social.conversationAudience or nil
        local isHostile = (type(actorRoles) == "table" and actorRoles.hostile == true)
            or (type(ctxRoles) == "table" and ctxRoles.hostile == true)
            or (type(roles) == "table" and roles.hostile == true)
            or (type(hostility) == "table" and (tostring(hostility.mode or "") == "hostile" or hostility.attackPlayers == true))
            or (type(style) == "table" and tostring(style.variant or "") == "guarded")
            or activeBehavior == "hostile"
            or activeBehavior == "combat"
            or (type(tactical) == "table" and tostring(tactical.mode or "") == "hostile")
            or (type(audience) == "table" and tostring(audience.audience or "") == "hostile")
        if isHostile then
            return {
                dialogueAct = "GREET_ACKNOWLEDGED",
                selectionSource = "flow_pool",
                responsePool = "actor.opening.lead",
                templateID = "flow.greeting.opening.default",
                fallback = "State your business. Keep your distance.",
                args = {},
            }
        end
        return catalogResponse("actor.opening.lead", ir, state, context, {
            topic = state and state.currentTopic,
        })
    end
    if branch == "FAREWELL_ACKNOWLEDGED" then
        local role = FarewellRole.ResolveFromContext(context)
        local farewellCtx = copyArgs(context)
        farewellCtx.socialRole = role
        farewellCtx.farewellSpeaker = "npc"
        if role == "hostile" then
            farewellCtx.socialStyle = "withdrawn"
        elseif role == "lover" or role == "family" or role == "friend" or role == "colonist" then
            farewellCtx.socialStyle = "friendly"
        end
        return catalogResponse("semantic.social.farewell.depart", ir, state, farewellCtx, {
            topic = "farewell",
        })
    end
    if branch == "SEMANTIC_NAVIGATION_RECEIVED" then
        return catalogResponse(
            "semantic.conversation.acknowledged", ir, state, context
        )
    end
    if branch == "COMPLIMENT_RECEIVED" then
        return catalogResponse("semantic.compliment", ir, state, context)
    end
    if branch == "OFFER_RECEIVED" then
        return catalogResponse("semantic.offer", ir, state, context, {
            object = ir.object,
            topic = state and state.currentTopic,
        })
    end
    if branch == "GIFT_SELECTION_REQUIRED" then
        return {
            templateID = "gift.selection_required",
            fallback = "Oh? What did you bring me?",
            args = copyArgs({ object = ir.object }),
        }
    end
    if branch == "GIFT_OFFER_DISPATCHED" then
        return {
            templateID = "gift.pending",
            fallback = "",
            args = copyArgs({ object = ir.object }),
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
        if ir.action == "SOCIAL_HUG" or ir.action == "SOCIAL_KISS" or ir.action == "SOCIAL_KISS_FOREHEAD" then
            local affResp = resolveAffectionActionResponse(ir.action, ir, state, context)
            if type(affResp) == "table" then
                return affResp
            end
        end
        local ACK_ROLE = {
            FOLLOW = "ack_follow",
            STAY = "ack_stay",
            STOP = "ack_stay",
            WAIT_AT = "ack_wait_at",
            GUARD = "ack_guard",
            SIT = "ack_sit",
            STAND = "ack_stand",
            HOLD_FIRE = "ack_hold_fire",
            ATTACK = "ack_attack",
            HEAL = "ack_heal",
            SCAVENGE = "ack_scavenge",
            HAUL_CORPSES = "ack_corpse_haul",
            OPEN_INVENTORY = "ack_inventory",
            DEPOSIT_STORAGE = "ack_deposit_storage",
            DEPOSIT_STORAGE_RETURN = "ack_deposit_storage",
            BOARD_VEHICLE = "ack_board_vehicle",
            EXIT_VEHICLE = "ack_exit_vehicle",
            RETREAT = "ack_retreat",
            FLANK = "ack_retreat",
            STEALTH = "ack_guard",
            CARRY_ALLY = "ack_heal",
            OFFER_MEDICAL_AID = "ack_medical_aid",
            HAGGLE = "ack_haggle",
            CANCEL_RENDEZVOUS = "ack_cancel_rendezvous",
            DELAY_RENDEZVOUS = "ack_delay_rendezvous",
            CAMP = "ack_camp",
            EAT = "ack_eat",
            DRINK = "ack_drink",
            SLEEP = "ack_sleep",
        }
        local ackRole = ACK_ROLE[tostring(ir.action)]
        if ackRole then
            local ackCtx = copyArgs(context)
            ackCtx.combatReactionRole = ackRole
            local resp = catalogResponse("semantic.command.ack", ir, state, ackCtx, {
                action = ir.action,
                topic = "orders",
            })
            if type(resp) == "table" and (resp.text or resp.fallback) then
                local mp = PsychopatzCore and PsychopatzCore.ConvoEngine
                    and PsychopatzCore.ConvoEngine.MicroPlanner or nil
                if not mp then
                    local okM, loadedM = pcall(require, "PsychopatzCore/ConvoEngine/MicroPlanner")
                    if okM and type(loadedM) == "table" then mp = loadedM end
                end
                if mp and type(mp.Compose) == "function" then
                    local baseText = resp.text or resp.fallback
                    local composed = mp.Compose(baseText, {
                        socialLead = ir.socialLead,
                        feelingFamily = type(context) == "table" and context.feelingFamily or nil,
                    })
                    if type(mp.GuardConsistency) == "function" then
                        composed = mp.GuardConsistency(composed, context, { outcome = "accepted" })
                    end
                    if type(composed) == "string" and composed ~= "" then
                        resp.text = composed
                        resp.fallback = composed
                    end
                end
                return resp
            end
        end
    end
    if branch == "ACTION_UNAVAILABLE" then
        local auth = type(context) == "table" and context.actorAuthority or nil
        if type(auth) == "table" and auth.eligible == false then
            local resp = catalogResponse("semantic.refuse", ir, state, context, {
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
    if branch == "QUESTION_RECEIVED" and type(resolveQuestion) == "function" then
        local response = resolveQuestion(ir, state, context)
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
            args = copyArgs({
                playerName = claim.name,
                npcName = context and (context.npcFullName or context.npcName),
            }),
        }
    end
    if branch == "GOSSIP_RECEIVED" then
        local response = catalogResponse(
            "semantic.gossip", ir, state, context, {
                target = targetText(ir.target),
                event = ir.slots and ir.slots.information
                    and ir.slots.information.event,
            }
        )
        if response then
            local information = ir.slots and ir.slots.information or nil
            local gossip = context and context.npcGossip or nil
            local statements = type(gossip) == "table"
                and gossip.statements or nil
            local gossipLines = {}
            local index
            local line
            if type(statements) == "table" then
                for index = 1, math.min(#statements, 4) do
                    line = statements[index]
                    if type(line) == "string" and line ~= "" then
                        gossipLines[#gossipLines + 1] = line
                    end
                end
            end
            if #gossipLines > 0 then
                response.templateID = "semantic.gossip.memory"
                response.fallback = table.concat(gossipLines, " ")
                response.args = nil
                return response
            end
            if type(information) == "table"
                and information.event == "NEWS"
            then
                local target = type(ir.target) == "table"
                    and ir.target.unresolved ~= true
                    and ir.target or nil
                local name = target and targetText(target) or ""
                if name ~= "" and name ~= "them" then
                    response.fallback = "I haven't heard anything new about "
                        .. name .. " lately."
                else
                    local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
                    if WKG and type(WKG.QueryConversationTopics) == "function" then
                        local worldHour = context and tonumber(context.worldAgeHours)
                            or (getGameTime and getGameTime() and getGameTime().getWorldAgeHours
                                and tonumber(getGameTime():getWorldAgeHours()))
                            or nil
                        local topics = WKG.QueryConversationTopics(
                            context and (context.actorID or context.npcID) or nil,
                            {
                                npcID = context and context.npcID,
                                identitySeed = context and context.identitySeed,
                                x = context and context.npcX,
                                y = context and context.npcY,
                                worldHour = worldHour,
                                worldDay = worldHour and math.floor(worldHour / 24) or 0,
                            },
                            { limit = 1 }
                        )
                        local top = type(topics) == "table" and topics[1] or nil
                        if top and type(top.topic) == "string" and top.topic ~= "" then
                            if type(state) == "table" then
                                state.activeWorldTopic = {
                                    topic = top,
                                    depth = 0,
                                    exhausted = false,
                                }
                            end
                            local poolID = top.source == "banter"
                                and "semantic.banter.mundane"
                                or "semantic.gossip.world.opening"
                            local topicCtx = copyArgs(context)
                            topicCtx.currentTopic = top.topic
                            topicCtx.worldRaiderSurge = (top.meta and top.meta.chopperLinked == true)
                                or (top.chopperLinked == true)
                            local slotTokens = buildWorldTopicTokens(top)
                            local compiled = catalogResponse(poolID, ir, state, topicCtx, slotTokens)
                            if type(compiled) == "table" then
                                compiled.topic = top.topic
                                compiled.referenceTopic = top.subjectLabel or top.topic
                                return compiled
                            end
                        end
                    end
                    response.fallback = "I haven't heard any news lately."
                end
            else
                local name = targetText(ir.target)
                response.fallback = "I haven't heard anything about "
                    .. name .. " yet."
            end
            return response
        end
    end
    if branch == "HOSTILE_REMARK_RECEIVED" then
        local hostilityCount = socialCounts(state)
        local slots = ir and ir.slots or {}
        local function slotVal(s)
            if type(s) == "table" then return s.value end
            return s
        end
        local Coherency = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.PragmaticCoherency or nil
        if Coherency and type(Coherency.GroundContext) == "function" then
            Coherency.GroundContext(ir, context)
        end
        local insultKind = slotVal(slots.insultKind)
        local insultForm = slotVal(slots.insultForm)
        local insultSeverity = slotVal(slots.insultSeverity)
        local insultMirrorable = (slotVal(slots.insultMirrorable) == true) and (insultKind ~= "hate_speech")
        local insultTerm = slotVal(slots.insultTerm)
        local prevMirrored = (state and state.lastMirroredTurn == true) or false
        local isHate = (ir.speechAct == "HATE_SPEECH" or insultKind == "hate_speech")
        local realityMismatch = ir and ir.socialContext and ir.socialContext.realityMismatch or nil
        local allowMirror = (not isHate) and (realityMismatch == nil) and insultMirrorable
            and (hostilityCount < 1) and (not prevMirrored)
            and type(insultTerm) == "string" and insultTerm ~= ""
        local poolID = isHate and "social.act.hate_speech"
            or (ir.speechAct == "INSULT" and "social.act.insult" or "semantic.hostile_remark")
        local extraArgs = {
            speechAct = ir.speechAct,
            intensity = ir.emotionalState and ir.emotionalState.intensity,
            hostilityCount = hostilityCount,
            insultForm = insultForm,
            insultKind = insultKind,
            insultSeverity = insultSeverity,
            insultMirrorable = allowMirror,
            realityMismatch = realityMismatch,
            ["slot.insult_term"] = allowMirror and insultTerm or nil,
        }
        local resp = catalogResponse(poolID, ir, state, context, extraArgs)
        if state then
            local replyText = type(resp) == "table" and (resp.text or resp.fallback) or nil
            local echoed = allowMirror and type(replyText) == "string"
                and string.find(string.lower(replyText), string.lower(insultTerm), 1, true) ~= nil
            state.lastMirroredTurn = echoed == true
        end
        if isHate and type(resp) == "table" then
            resp.fedUp = true
            resp.hostileCutoff = true
            resp.closeConversation = true
        end
        return resp
    end
    if ir and (ir.speechAct == "SWEAR_VENT" or ir.intent == "SWEAR_VENT") then
        if state then state.lastMirroredTurn = false end
        return catalogResponse("social.act.swear_vent", ir, state, context, {
            speechAct = "SWEAR_VENT",
        })
    end
    if ir and (ir.speechAct == "COMPLAIN" or ir.intent == "COMPLAIN") then
        if state then state.lastMirroredTurn = false end
        local Coherency = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.PragmaticCoherency or nil
        if Coherency and type(Coherency.GroundContext) == "function" then
            Coherency.GroundContext(ir, context)
        end
        local slots = ir.slots or {}
        local rawTarget = slots.complaintTarget
        local cTarget = type(rawTarget) == "table" and rawTarget.value or rawTarget
        local sc = ir.socialContext or {}
        return catalogResponse("social.act.complain", ir, state, context, {
            speechAct = "COMPLAIN",
            realityMismatch = sc.realityMismatch,
            factuality = sc.factuality,
            ["slot.complaint_target"] = (type(cTarget) == "string" and cTarget ~= "") and cTarget or nil,
        })
    end
    if ir and (ir.speechAct == "INFORM" or ir.intent == "INFORM") then
        local sc = type(ir.socialContext) == "table" and ir.socialContext or {}
        if ir.subject == "THIRD_PARTY" or sc.reportedSpeech == true or sc.hypothetical == true then
            if state then state.lastMirroredTurn = false end
            return catalogResponse("social.act.third_party_remark", ir, state, context, {
                speechAct = "INFORM",
                factuality = sc.factuality,
            })
        end
    end
    if ir and (ir.speechAct == "APOLOGIZE" or ir.intent == "APOLOGIZE") then
        if state then state.lastMirroredTurn = false end
        local Coherency = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.PragmaticCoherency or nil
        local guarded = false
        if Coherency and type(Coherency.EvaluateRepairMomentum) == "function" then
            guarded = Coherency.EvaluateRepairMomentum(ir, state) == true
        end
        if guarded then
            return catalogResponse("social.act.apologize", ir, state, context, {
                speechAct = "APOLOGIZE",
                repairGuarded = true,
            })
        end
    end
    if branch == "SELF_REFLECTION_RECEIVED" then
        return catalogResponse(
            "semantic.self_reflection", ir, state, context, {
                reflectionType = ir.socialContext
                    and ir.socialContext.reflectionType,
                relationshipState = context and context.relationshipState,
                socialStyle = context and context.socialStyle,
            }
        )
    end
    if branch == "SELF_STATE_RECEIVED" then
        return catalogResponse(
            "semantic.self_state", ir, state, context, {
                state = ir.slots and ir.slots.state,
            }
        )
    end
    if branch == "IDENTITY_NAME_EVASION" then
        return catalogResponse(
            "semantic.identity.evasion", ir, state, context, {
                relationshipState = context and context.relationshipState,
                socialStyle = context and context.socialStyle,
            }
        )
    end
    if branch == "THREAT_RECEIVED" then
        return catalogResponse("semantic.threat", ir, state, context, {
            speechAct = ir.speechAct,
        })
    end
    if branch == "CLARIFY_LAST_TURN" then
        return catalogResponse("semantic.clarify_last", ir, state, context, {
            topic = state and state.currentTopic,
        })
    end
    if branch == "ASK_CLARIFICATION" or branch == "UNKNOWN" or branch == "CLARIFY_DISAMBIGUATE" or branch == "OOD_DEFLECT" then
        local wmMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.WorkingMemory or nil
        local coreRouter = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.SocialDefaultRouter or nil
        if not coreRouter then
            local okR, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SocialDefaultRouter")
            if okR and type(loaded) == "table" then coreRouter = loaded end
        end
        local rec = nil
        if branch ~= "OOD_DEFLECT" and wmMod and type(wmMod.RecoverPartial) == "function" and type(ir) == "table" and ir.rawText then
            rec = wmMod.RecoverPartial(type(context) == "table" and context.workingMemory or nil, ir.rawText, context)
        end
        if type(rec) == "table" and rec.branch == "CLARIFY_DISAMBIGUATE" and coreRouter and type(coreRouter.ResolveClarify) == "function" then
            local dCtx = copyArgs(context)
            dCtx.tokens = copyArgs(type(context) == "table" and context.tokens or nil)
            if rec.entityName then
                dCtx.tokens["slot.entity_name"] = tostring(rec.entityName)
                if type(rec.peer) == "table" then
                    dCtx.tokens["target.he_she"] = (rec.peer.isFemale == true or rec.peer.gender == "female") and "she" or "he"
                    dCtx.tokens["target.him_her"] = (rec.peer.isFemale == true or rec.peer.gender == "female") and "her" or "him"
                end
            end
            local hit = coreRouter.ResolveClarify("disambiguate", dCtx, { tokens = dCtx.tokens })
            if type(hit) == "table" and hit.text then
                return {
                    templateID = "semantic.ask_clarification",
                    text = hit.text,
                    fallback = hit.text,
                    poolID = hit.poolID,
                    sourcePoolID = hit.poolID,
                    variantID = hit.variantID,
                    branch = hit.branch,
                    selectionSource = hit.source,
                }
            end
        end
        if type(rec) == "table" and rec.text and rec.branch == "CLARIFY_DISAMBIGUATE" then
            return {
                templateID = "semantic.ask_clarification",
                text = rec.text,
                fallback = rec.text,
                poolID = "social.clarify.disambiguate",
                sourcePoolID = "social.clarify.disambiguate",
                branch = "CLARIFY_DISAMBIGUATE",
                selectionSource = "WorkingMemory.RecoverPartial",
            }
        end
        if coreRouter and type(coreRouter.ResolveClarify) == "function" then
            local oodHit = coreRouter.ResolveClarify("ood", context)
            if type(oodHit) == "table" and oodHit.text then
                return {
                    templateID = "semantic.ask_clarification",
                    text = oodHit.text,
                    fallback = oodHit.text,
                    poolID = oodHit.poolID,
                    sourcePoolID = oodHit.poolID,
                    variantID = oodHit.variantID,
                    branch = oodHit.branch,
                    selectionSource = oodHit.source,
                }
            end
        end
        return catalogResponse("semantic.ask_clarification", ir, state, context, {
            topic = state and state.currentTopic,
        })
    end
    if branch == "SOCIAL_ACKNOWLEDGED" then
        local emoAct = ir.speechAct or ir.intent
        if emoAct == "FLIRT" then
            return catalogResponse("social.act.flirt", ir, state, context)
        elseif emoAct == "COMFORT" then
            return catalogResponse("social.act.comfort", ir, state, context)
        elseif emoAct == "JOKE" then
            return catalogResponse("social.act.joke", ir, state, context)
        elseif emoAct == "BRAG" then
            return catalogResponse("social.act.brag", ir, state, context)
        elseif emoAct == "MOCK" then
            return catalogResponse("social.act.mock", ir, state, context)
        elseif emoAct == "CONFESS" then
            return catalogResponse("social.act.confess", ir, state, context)
        elseif emoAct == "EXPRESS_LOVE" or emoAct == "MISS_YOU" then
            local relObj, evalCtx, actorID, playerKey = extractAffectionRelAndCtx(context)
            local dlgCtx = copyArgs(context)
            local bond = type(relObj.bond) == "table" and relObj.bond or {}
            dlgCtx.bondClass = bond.class or dlgCtx.bondClass or "none"
            dlgCtx.bondKind = bond.kind or dlgCtx.bondKind
            dlgCtx.isEstranged = (bond.estranged == true) or (dlgCtx.isEstranged == true)
            if (tonumber(relObj.approval) or 0) <= -20 or tostring(relObj.state or "") == "enemy" then
                dlgCtx.feelingFamily = "aversive"
            elseif dlgCtx.bondClass == "lover" then
                dlgCtx.feeling = dlgCtx.feeling or "flirty"
            elseif dlgCtx.bondClass == "family" then
                dlgCtx.feeling = dlgCtx.feeling or "happy"
            elseif dlgCtx.bondClass == "friend" then
                dlgCtx.feeling = dlgCtx.feeling or "grateful"
            elseif dlgCtx.bondClass == "none" and (tonumber(relObj.approval) or 0) < 30 then
                dlgCtx.feeling = dlgCtx.feeling or "suspicious"
            end
            local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.SocialCadence or nil
            local category = emoAct == "EXPRESS_LOVE" and "love" or "reunion"
            if cadence and type(cadence.Evaluate) == "function" then
                -- Strictly read-only here (LocalResponse_Resolve runs on Preview + ProcessIR).
                -- Cadence is recorded once per committed turn on server authority (or remote MP client).
                local cad = cadence.Evaluate(playerKey, actorID, category, evalCtx)
                if cad and cad.stage ~= "genuine" and cad.poolID then
                    dlgCtx.cadenceStage = cad.stage
                    local spamResp = catalogResponse(cad.poolID, ir, state, dlgCtx)
                    if type(spamResp) == "table" then
                        spamResp.cadenceStage = cad.stage
                        spamResp.allowStatGain = false
                        return spamResp
                    end
                end
            end
            local poolID = emoAct == "EXPRESS_LOVE" and "social.act.express_love" or "social.act.miss_you"
            return catalogResponse(poolID, ir, state, dlgCtx)
        end
        if ir.intent == "APOLOGIZE" then
            return catalogResponse("semantic.apology", ir, state, context)
        end
        if (ir.intent == "ACKNOWLEDGE"
                or ir.intent == "ACCEPT"
                or ir.intent == "AGREE"
                or ir.intent == "THANK")
            and followsRelationshipStatusAnswer(context)
        then
            return catalogResponse(
                "semantic.question.relationship_status.acknowledged",
                ir,
                state,
                context
            )
        end
        if (ir.intent == "ACKNOWLEDGE"
                or ir.intent == "ACCEPT"
                or ir.intent == "AGREE")
            and type(followsQuestionAnswer) == "function"
            and followsQuestionAnswer(context)
        then
            return catalogResponse(
                "semantic.conversation.acknowledged",
                ir,
                state,
                context
            )
        end
        if ir.intent == "THANK" then
            return catalogResponse("semantic.thanks", ir, state, context, {
                topic = state and state.currentTopic,
            })
        end
        if ir.intent == "ACCEPT" or ir.intent == "AGREE" then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            local pKey = context and (context.playerKey or context.speakerKey or context.player) or nil
            local npcId = context and (context.npcID or context.npcId or (context.npc and context.npc.id)) or nil
            if beats and type(beats.TryResolvePlayerNeedReply) == "function" and pKey then
                local resolved, res = beats.TryResolvePlayerNeedReply(pKey, npcId, "yes")
                if resolved then
                    return {
                        text = res and res.replyText or nil,
                        poolID = "semantic.companion.need_request",
                        role = res and res.role or "requester_approved",
                        topic = res and res.topic or "companion_need_request",
                        resolvedNeedRequest = true,
                    }
                end
            end
            return catalogResponse("semantic.accept", ir, state, context, {
                action = state and state.pendingRequest
                    and state.pendingRequest.action,
                topic = state and state.currentTopic,
            })
        end
        if ir.intent == "CLARIFY" then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            local pKey = context and (context.playerKey or context.speakerKey or context.player) or nil
            local npcId = context and (context.npcID or context.npcId or (context.npc and context.npc.id)) or nil
            if beats and type(beats.TryResolvePlayerNeedReply) == "function" and pKey then
                local resolved, res = beats.TryResolvePlayerNeedReply(pKey, npcId, "distance")
                if resolved then
                    return {
                        text = res and res.replyText or nil,
                        poolID = "semantic.companion.need_request",
                        role = res and res.role or "knox_reply_distance",
                        topic = res and res.topic or "knox_distress",
                        resolvedNeedRequest = true,
                    }
                end
            end
        end
        if ir.intent == "REFUSE" or ir.intent == "DISAGREE" then
            local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
            local pKey = context and (context.playerKey or context.speakerKey or context.player) or nil
            local npcId = context and (context.npcID or context.npcId or (context.npc and context.npc.id)) or nil
            if beats and type(beats.TryResolvePlayerNeedReply) == "function" and pKey then
                local resolved, res = beats.TryResolvePlayerNeedReply(pKey, npcId, "no")
                if resolved then
                    return {
                        text = res and res.replyText or nil,
                        poolID = "semantic.companion.need_request",
                        role = res and res.role or "requester_denied",
                        topic = res and res.topic or "companion_need_request",
                        resolvedNeedRequest = true,
                    }
                end
            end
            return catalogResponse("semantic.refuse", ir, state, context, {
                action = state and state.pendingRequest
                    and state.pendingRequest.action,
                topic = state and state.currentTopic,
            })
        end
    end
    -- Single Core declarative fallback for everyday/human-lexicon social intents,
    -- clarification disambiguation, and in-character OOD deflection.
    local coreRouter = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialDefaultRouter or nil
    if not coreRouter then
        local okR, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        if okR and type(loaded) == "table" then coreRouter = loaded end
    end
    if coreRouter and type(coreRouter.Resolve) == "function" then
        local hit = coreRouter.Resolve(ir, context)
        if not hit and (branch == "CLARIFY_DISAMBIGUATE" or branch == "OOD_DEFLECT")
            and type(coreRouter.ResolveClarify) == "function"
        then
            hit = coreRouter.ResolveClarify(branch == "CLARIFY_DISAMBIGUATE" and "disambiguate" or "ood", context)
        end
        if type(hit) == "table" and hit.text then
            return {
                text = hit.text,
                fallback = hit.text,
                poolID = hit.poolID,
                sourcePoolID = hit.poolID,
                variantID = hit.variantID,
                branch = hit.branch,
                selectionSource = hit.source,
            }
        end
    end
    return nil
end


return Response
