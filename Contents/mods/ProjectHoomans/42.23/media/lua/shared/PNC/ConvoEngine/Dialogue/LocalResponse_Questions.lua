-- Dispatcher for deterministic semantic question responses.
--
-- The public require path remains stable while the domain-specific resolvers
-- are loaded as cohesive spokes.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Response = PNC.ConvoEngine.LocalResponse
local Internal = Response and Response.Internal or {}
Response.Internal = Internal
local Semantic = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
local IR = Semantic and Semantic.IR or nil

local RepeatAsk = require "PNC/ConvoEngine/Dialogue/LocalResponse_RepeatAsk"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Observations"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Facts"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Context"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Conversation"
require "PNC/ConvoEngine/Dialogue/LocalResponse_Questions_Whereabouts"

local function checkAndCommitStaticRepeat(subjectID, topicName, policy, context)
    if type(context) ~= "table" or (not context.npcID and not context.actorID) then
        return nil
    end
    local rh = PsychopatzCore and PsychopatzCore.Conversation
        and PsychopatzCore.Conversation.RepeatHistory or nil
    if not rh or type(rh.Check) ~= "function" or type(rh.Commit) ~= "function" then
        return nil
    end
    local allowed = rh.Check(subjectID, policy, context)
    rh.Commit(subjectID, policy, context, topicName)
    if not allowed and context.enforceRepeatReply == true then
        pcall(require, "PsychopatzCore/Dialogue/Social/repeat_topic")
        local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
        local rel = type(context.relationship) == "table" and context.relationship or {}
        local app = tonumber(rel.approval) or 0
        local ff = (app <= -15 and "aversive") or (app >= 20 and "positive") or "neutral"
        local text = (dlg and type(dlg.Select) == "function" and dlg.HasPool("core.social.repeat_topic"))
            and dlg.Select("core.social.repeat_topic", {
                actorID = tostring(context.npcID or context.actorID or "npc"),
                topic = topicName,
                feelingFamily = ff,
            }) or "Nothing new on that since you asked earlier."
        return {
            templateID = "core.social.repeat_topic." .. tostring(topicName),
            fallback = text,
            sourcePoolID = "core.social.repeat_topic",
            dialogueAct = "FACT_ANSWER",
            topic = topicName,
            isRepeat = true,
            selectionSource = "core_repeat_history",
        }
    end
    return nil
end

return function(ir, state, context)
    if type(ir) ~= "table" then return nil end
    local world = type(context) == "table" and context.worldContext or nil
    if ir.extensions
        and ir.extensions.dialogueFollowUp == "CONVERSATION_CONTINUATION"
    then
        return Internal.ResolveConversationContinuation(ir, state, context)
    end
    if ir.subject == "CONVO_HOOK_FOLLOWUP"
        or (type(context) == "table" and type(context.activeConvoHook) == "table")
    then
        local hooksMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.ConvoHooks or nil
        if hooksMod and type(hooksMod.TryDispatch) == "function" then
            local hookHit = hooksMod.TryDispatch(context, ir)
            if type(hookHit) == "table" and type(hookHit.text) == "string" and hookHit.text ~= "" then
                return {
                    text = hookHit.text,
                    fallback = hookHit.text,
                    branch = hookHit.branch or "CONVO_HOOK_ELABORATED",
                    topic = "whats_up",
                    dialogueAct = "CONVO_HOOK",
                    selectionSource = "PsychopatzConvoHooks",
                }
            end
        end
    end
    local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    if coreInq then
        if (ir.topic == "group_checkin" or (type(ir.extensions) == "table" and ir.extensions.topic == "group_checkin"))
            and type(coreInq.HandleGroupCheckIn) == "function"
        then
            local r = coreInq.HandleGroupCheckIn(context, ir)
            if type(r) == "table" and type(r.text) == "string" and r.text ~= "" then
                return {
                    text = r.text,
                    fallback = r.text,
                    branch = r.branch or "SOCIAL_INQUIRY_GROUP_CHECKIN",
                    topic = "group_checkin",
                    selectionSource = "CoreSocialInquiry",
                }
            end
        elseif (ir.topic == "companion" or (type(ir.extensions) == "table" and ir.extensions.topic == "companion"))
            and type(coreInq.HandleRoster) == "function"
        then
            local r = coreInq.HandleRoster(context, ir)
            if type(r) == "table" and type(r.text) == "string" and r.text ~= "" then
                return {
                    text = r.text,
                    fallback = r.text,
                    branch = r.branch or "SOCIAL_INQUIRY_ROSTER",
                    topic = "companion",
                    selectionSource = "CoreSocialInquiry",
                }
            end
        elseif type(coreInq.TryDispatch) == "function" then
            local r = coreInq.TryDispatch(context, ir)
            if type(r) == "table" and type(r.text) == "string" and r.text ~= "" then
                return {
                    text = r.text,
                    fallback = r.text,
                    branch = r.branch or "SOCIAL_INQUIRY_PEER",
                    topic = "social_inquiry",
                    selectionSource = "CoreSocialInquiry",
                }
            end
        end
    end
    if ir.subject == "TIME" then return Internal.ResolveTime(world, context) end
    if ir.subject == "DATE" then return Internal.ResolveDate(world) end
    if ir.subject == "WEATHER" then
        local rep = checkAndCommitStaticRepeat("ph:static:weather", "weather",
            { scope = "pair", oncePerDay = true }, context)
        if rep then return rep end
        return Internal.ResolveWeather(world)
    end
    if ir.subject == "IDENTITY" then
        return Internal.ResolveIdentityQuestion(ir, state, context)
    end
    if ir.subject == "IDENTITY_NICKNAME" then
        return Internal.ResolveIdentityFacetQuestion(
            "nickname", ir, state, context
        )
    end
    if ir.subject == "IDENTITY_SURNAME" then
        return Internal.ResolveIdentityFacetQuestion(
            "surname", ir, state, context
        )
    end
    if ir.subject == "IDENTITY_FACTION" then
        return Internal.ResolveIdentityFacetQuestion(
            "faction", ir, state, context
        )
    end
    if ir.subject == "RELATIONSHIP_STATUS" then
        return Internal.ResolveRelationshipStatus(ir, state, context)
    end
    if ir.subject == "ACTIVITY" then
        local rep = checkAndCommitStaticRepeat("ph:static:recent_activity", "recent_activity",
            { scope = "pair", oncePerDay = true }, context)
        if rep then return rep end
        return Internal.ResolveActivity(ir, state, context)
    end
    if ir.subject == "CONVERSATION_TOPIC"
        and ir.extensions
        and ir.extensions.topic == "whats_up"
    then
        return Internal.ResolveWhatsUp(ir, state, context)
    end
    if (ir.subject == "CONVERSATION_TOPIC" or ir.subject == "ABOUT_YOU")
        and (ir.topic == "about_you" or (ir.extensions and ir.extensions.topic == "about_you"))
    then
        return RepeatAsk.ResolveAboutYou(ir, state, context)
    end
    if ir.subject == "WELLBEING" then
        return Internal.ResolveWellbeing(ir, state, context)
    end
    if ir.subject == "WELLBEING_RECIPROCAL" then
        local wellbeing = IR and type(IR.Clone) == "function"
            and IR.Clone(ir) or nil
        if wellbeing then
            wellbeing.subject = "WELLBEING"
            return Internal.ResolveWellbeing(wellbeing, state, context)
        end
        return Internal.ResolveWellbeing(ir, state, context)
    end
    if ir.subject == "NPC_BITE_STATUS" then
        return Internal.ResolveMedicalBiteStatus(ir, state, context)
    end
    if ir.subject == "NPC_RESIDENCE" then
        return Internal.ResolveResidenceQuestion(ir, state, context)
    end
    if ir.subject == "NPC_HEALTH_STATE" then
        return Internal.ResolveHealthStateQuestion(ir, state, context)
    end
    if ir.subject == "NPC_KNOWLEDGE" then
        return Internal.ResolveKnowledgeQuestion(ir, state, context)
    end
    if ir.subject == "NPC_BACKSTORY" then
        return Internal.ResolveBackstoryQuestion(ir, state, context)
    end
    if ir.subject == "CONTEXT_REFERENCE" then
        return Internal.ResolveContextReferenceQuestion(ir, state, context)
    end
    if ir.subject == "COMMUNITY_ROLE_WHEREABOUTS" then
        return Internal.ResolveCommunityRoleWhereabouts(ir, state, context)
    end
    if ir.subject == "CURRENT_LOCATION" then
        return Internal.ResolveCurrentLocation(ir, state, context)
    end
    if ir.subject == "AREA_SAFETY" then
        pcall(require, "PsychopatzCore/Dialogue/Social/social_beats")
        local zp = type(context) == "table" and string.lower(tostring(context.zombiePressure or "")) or ""
        local obs = type(context) == "table" and type(context.zombieObservation) == "table" and context.zombieObservation or nil
        local obsCount = obs and (tonumber(obs.count) or tonumber(obs.nearbyCount) or 0) or 0
        local band = "clear"
        if zp == "high" or zp == "heavy" or zp == "critical" or zp == "horde" or obsCount >= 6 then
            band = "heavy"
        elseif zp == "medium" or zp == "moderate" or zp == "low" or zp == "present" or obsCount >= 1 then
            band = "present"
        end
        return Internal.CatalogResponse("social.area.safety", ir, state, context, {
            areaThreatBand = band,
        })
    end
    if ir.subject == "NEEDS" or ir.subject == "QUANTITY" then
        return Internal.ResolveNeeds(ir, state, context)
    end
    if ir.subject == "LOCATION" or ir.subject == "SEEN" then
        return Internal.ResolveLocationOrSeen(ir)
    end
    if ir.action == "EXPLAIN"
        or ir.action == "ELABORATE"
        or ir.action == "LOCATE"
        or ir.action == "IDENTIFY"
    then
        if type(Internal.ResolveFollowUpQuestion) == "function" then
            return Internal.ResolveFollowUpQuestion(ir, state, context)
        end
        return Internal.ResolveConversationContinuation(ir, state, context)
    end
    local coreRouter = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialDefaultRouter or nil
    if not coreRouter then
        local okR, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        if okR and type(loaded) == "table" then coreRouter = loaded end
    end
    if coreRouter and type(coreRouter.Resolve) == "function" then
        local coreHit = coreRouter.Resolve(ir, context)
        if type(coreHit) == "table" and coreHit.text then
            return {
                text = coreHit.text,
                fallback = coreHit.text,
                poolID = coreHit.poolID,
                sourcePoolID = coreHit.poolID,
                variantID = coreHit.variantID,
                branch = coreHit.branch,
                selectionSource = coreHit.source,
            }
        end
    end
    return nil
end
