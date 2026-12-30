-- Social, affection, world-topic gossip, pragmatic hostility, and
-- social-acknowledgement branch resolvers for LocalResponse.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.LocalResponse = PNC.ConvoEngine.LocalResponse or {}

local Response = PNC.ConvoEngine.LocalResponse
Response.Internal = Response.Internal or {}
local Internal = Response.Internal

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
Internal.ExtractAffectionRelAndCtx = extractAffectionRelAndCtx

function Internal.ResolveAffectionActionResponse(action, ir, state, context)
    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local def = interactions and interactions.GetByAction(action) or nil
    if not def then return nil end

    local relObj, evalCtx, actorID, playerKey = extractAffectionRelAndCtx(context)
    local eval = interactions.Evaluate(def, relObj, evalCtx)
    local dlgCtx = Internal.CopyArgs(context)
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
        local resp = Internal.CatalogResponse(refPool, ir, state, dlgCtx)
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
            local resp = Internal.CatalogResponse(cad.poolID, ir, state, dlgCtx)
            if type(resp) == "table" then
                resp.affectionBlocked = true
                resp.affectionBlockReason = "cadence_" .. tostring(cad.stage)
                resp.cadenceStage = cad.stage
                return resp
            end
        end
    end

    local accPool = (def.pools and def.pools.accept) or "social.affection.hug.accept"
    return Internal.CatalogResponse(accPool, ir, state, dlgCtx)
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

function Internal.ResolveWorldTopicFollowUp(ir, state, context)
    local activeWorldTopic = type(state) == "table" and state.activeWorldTopic or nil
    if type(activeWorldTopic) ~= "table"
        or activeWorldTopic.exhausted == true
        or type(activeWorldTopic.topic) ~= "table"
    then
        return nil
    end
    local followKind = detectWorldTopicFollowUpKind(ir)
    local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if not followKind or not WKG or type(WKG.AdvanceTopicFollowUp) ~= "function" then
        return nil
    end
    local resolved = WKG.AdvanceTopicFollowUp(
        activeWorldTopic.topic,
        followKind,
        activeWorldTopic.depth
    )
    if type(resolved) ~= "table" then return nil end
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
    local followCtx = Internal.CopyArgs(context)
    followCtx.currentTopic = topic.topic
    followCtx.action = (followKind == "more" and activeWorldTopic.depth >= 2)
        and "plan" or followKind
    local slotTokens = buildWorldTopicTokens(topic)
    local resp = Internal.CatalogResponse(poolID, ir, state, followCtx, slotTokens)
    if type(resp) ~= "table" then return nil end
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

function Internal.ResolveGossip(ir, state, context)
    local response = Internal.CatalogResponse(
        "semantic.gossip", ir, state, context, {
            target = Internal.TargetText(ir.target),
            event = ir.slots and ir.slots.information
                and ir.slots.information.event,
        }
    )
    if not response then return nil end
    local information = ir.slots and ir.slots.information or nil
    local gossip = context and context.npcGossip or nil
    local statements = type(gossip) == "table" and gossip.statements or nil
    local gossipLines = {}
    if type(statements) == "table" then
        for index = 1, math.min(#statements, 4) do
            local line = statements[index]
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
    if type(information) == "table" and information.event == "NEWS" then
        local target = type(ir.target) == "table"
            and ir.target.unresolved ~= true
            and ir.target or nil
        local name = target and Internal.TargetText(target) or ""
        if name ~= "" and name ~= "them" then
            response.fallback = "I haven't heard anything new about " .. name .. " lately."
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
                    local topicCtx = Internal.CopyArgs(context)
                    topicCtx.currentTopic = top.topic
                    topicCtx.worldRaiderSurge = (top.meta and top.meta.chopperLinked == true)
                        or (top.chopperLinked == true)
                    local slotTokens = buildWorldTopicTokens(top)
                    local compiled = Internal.CatalogResponse(poolID, ir, state, topicCtx, slotTokens)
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
        local name = Internal.TargetText(ir.target)
        response.fallback = "I haven't heard anything about " .. name .. " yet."
    end
    return response
end

local function slotVal(s)
    if type(s) == "table" then return s.value end
    return s
end

function Internal.ResolveHostileOrPragmatic(ir, state, context, branch)
    if branch == "HOSTILE_REMARK_RECEIVED" then
        local hostilityCount = Internal.SocialCounts(state)
        local slots = ir and ir.slots or {}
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
        local resp = Internal.CatalogResponse(poolID, ir, state, context, extraArgs)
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
        return true, resp
    end
    if ir and (ir.speechAct == "SWEAR_VENT" or ir.intent == "SWEAR_VENT") then
        if state then state.lastMirroredTurn = false end
        return true, Internal.CatalogResponse("social.act.swear_vent", ir, state, context, {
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
        local cTarget = slotVal(slots.complaintTarget)
        local sc = ir.socialContext or {}
        return true, Internal.CatalogResponse("social.act.complain", ir, state, context, {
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
            return true, Internal.CatalogResponse("social.act.third_party_remark", ir, state, context, {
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
            return true, Internal.CatalogResponse("social.act.apologize", ir, state, context, {
                speechAct = "APOLOGIZE",
                repairGuarded = true,
            })
        end
    end
    return false, nil
end

function Internal.ResolveSocialAcknowledged(ir, state, context)
    local emoAct = ir.speechAct or ir.intent
    if emoAct == "FLIRT" then
        return true, Internal.CatalogResponse("social.act.flirt", ir, state, context)
    elseif emoAct == "COMFORT" then
        return true, Internal.CatalogResponse("social.act.comfort", ir, state, context)
    elseif emoAct == "JOKE" then
        return true, Internal.CatalogResponse("social.act.joke", ir, state, context)
    elseif emoAct == "BRAG" then
        return true, Internal.CatalogResponse("social.act.brag", ir, state, context)
    elseif emoAct == "MOCK" then
        return true, Internal.CatalogResponse("social.act.mock", ir, state, context)
    elseif emoAct == "CONFESS" then
        return true, Internal.CatalogResponse("social.act.confess", ir, state, context)
    elseif emoAct == "EXPRESS_LOVE" or emoAct == "MISS_YOU" then
        local relObj, evalCtx, actorID, playerKey = extractAffectionRelAndCtx(context)
        local dlgCtx = Internal.CopyArgs(context)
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
                local spamResp = Internal.CatalogResponse(cad.poolID, ir, state, dlgCtx)
                if type(spamResp) == "table" then
                    spamResp.cadenceStage = cad.stage
                    spamResp.allowStatGain = false
                    return true, spamResp
                end
            end
        end
        local poolID = emoAct == "EXPRESS_LOVE" and "social.act.express_love" or "social.act.miss_you"
        return true, Internal.CatalogResponse(poolID, ir, state, dlgCtx)
    end
    if ir.intent == "APOLOGIZE" then
        return true, Internal.CatalogResponse("semantic.apology", ir, state, context)
    end
    if (ir.intent == "ACKNOWLEDGE"
            or ir.intent == "ACCEPT"
            or ir.intent == "AGREE"
            or ir.intent == "THANK")
        and Internal.FollowsRelationshipStatusAnswer(context)
    then
        return true, Internal.CatalogResponse(
            "semantic.question.relationship_status.acknowledged",
            ir,
            state,
            context
        )
    end
    if (ir.intent == "ACKNOWLEDGE"
            or ir.intent == "ACCEPT"
            or ir.intent == "AGREE")
        and type(Internal.FollowsQuestionAnswer) == "function"
        and Internal.FollowsQuestionAnswer(context)
    then
        return true, Internal.CatalogResponse(
            "semantic.conversation.acknowledged",
            ir,
            state,
            context
        )
    end
    if ir.intent == "THANK" then
        return true, Internal.CatalogResponse("semantic.thanks", ir, state, context, {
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
                return true, {
                    text = res and res.replyText or nil,
                    poolID = "semantic.companion.need_request",
                    role = res and res.role or "requester_approved",
                    topic = res and res.topic or "companion_need_request",
                    resolvedNeedRequest = true,
                }
            end
        end
        return true, Internal.CatalogResponse("semantic.accept", ir, state, context, {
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
                return true, {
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
                return true, {
                    text = res and res.replyText or nil,
                    poolID = "semantic.companion.need_request",
                    role = res and res.role or "requester_denied",
                    topic = res and res.topic or "companion_need_request",
                    resolvedNeedRequest = true,
                }
            end
        end
        return true, Internal.CatalogResponse("semantic.refuse", ir, state, context, {
            action = state and state.pendingRequest
                and state.pendingRequest.action,
            topic = state and state.currentTopic,
        })
    end
    return false, nil
end

return Response
