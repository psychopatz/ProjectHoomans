-- Social act profiles, NPC suggestion scoring, and rate-limited relationship deltas.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Social = {}

local MAX_PAIR_BUDGET_KEYS = 64
local MAX_APPROVAL_PER_HOUR = 6
local MAX_RESPECT_PER_HOUR = 4

local ACT_SOCIAL_PROFILE = {
    GREET      = { valence =  1, styleBias = { warm = 14, friendly = 14, protective = 8, guarded = -6, hostile = -12 }, approval =  1, respect =  1, familiarity = 2, socialType = "social.greeting" },
    AGREE      = { valence =  1, styleBias = { warm = 12, friendly = 12, supportive = 14, guarded = -4, hostile = -10 }, approval =  2, respect =  1, familiarity = 1, socialType = "social.gratitude" },
    PRAISE     = { valence =  1, styleBias = { warm = 16, friendly = 14, protective = 10, cold = -10, hostile = -16 }, approval =  3, respect =  2, familiarity = 1, socialType = "social.gratitude" },
    THANK      = { valence =  1, styleBias = { warm = 14, friendly = 12, supportive = 12, hostile = -12 }, approval =  2, respect =  1, familiarity = 1, socialType = "social.gratitude" },
    REASSURE   = { valence =  1, styleBias = { protective = 18, warm = 14, supportive = 16, cold = -10, hostile = -14 }, approval =  2, respect =  2, familiarity = 1, socialType = "social.gratitude" },
    DEFUSE     = { valence =  1, styleBias = { protective = 18, warm = 12, practical = 10, aggressive = -12, hostile = -16 }, approval =  2, respect =  2, familiarity = 1, socialType = "social.apology" },
    PACIFY     = { valence =  1, styleBias = { protective = 16, warm = 14, supportive = 14, aggressive = -12, hostile = -16 }, approval =  2, respect =  1, familiarity = 1, socialType = "social.apology" },
    APOLOGIZE  = { valence =  1, styleBias = { warm = 10, supportive = 12, guarded = -8, hostile = -18, aggressive = -14 }, approval =  3, respect =  1, familiarity = 1, socialType = "social.apology" },
    CLARIFY    = { valence =  0, styleBias = { practical = 14, neutral = 14, tactical = 12, brave = 6, guarded = 4, warm = 0, hostile = -4 }, approval = 0, respect = 1, familiarity = 1, socialType = "social.gossip" },
    CRITICIZE  = { valence = -1, styleBias = { guarded = 10, cold = 12, aggressive = 14, hostile = 16, warm = -14, friendly = -12 }, approval = -2, respect = -1, familiarity = 1, socialType = "social.grievance" },
    DISAGREE   = { valence = -1, styleBias = { guarded = 10, practical = 6, cold = 10, aggressive = 10, warm = -8 }, approval = -1, respect =  0, familiarity = 1, socialType = "social.grievance" },
    ANTAGONIZE = { valence = -1, styleBias = { hostile = 20, aggressive = 16, cold = 12, warm = -20, friendly = -18, protective = -16 }, approval = -3, respect = -2, familiarity = 1, socialType = "social.grievance" },
    INSULT     = { valence = -1, styleBias = { hostile = 22, aggressive = 16, warm = -22, friendly = -20, protective = -18 }, approval = -3, respect = -2, familiarity = 1, socialType = "social.grievance" },
}

local function makeNPCTargetKey(rec)
    if type(rec) ~= "table" or rec.id == nil then return nil end
    local types = PNC and PNC.RelationshipTypes
    if types and type(types.MakeNPCKey) == "function" then
        return types.MakeNPCKey(rec.id)
    end
    return "npc:" .. tostring(rec.id)
end

local function pairApproval(responder, recipient)
    local rel = PNC and PNC.Relationships
    if rel and responder and recipient and responder.id ~= nil and recipient.id ~= nil then
        local targetKey = makeNPCTargetKey(recipient)
        if type(rel.Get) == "function" and targetKey then
            local ok, r = pcall(rel.Get, responder.id, targetKey)
            if ok and type(r) == "table" then
                return tonumber(r.approval) or 0, tonumber(r.respect) or 0
            end
        elseif type(rel.GetRelation) == "function" then
            local ok, r = pcall(rel.GetRelation, responder, recipient)
            if ok and type(r) == "table" then
                return tonumber(r.approval) or 0, tonumber(r.respect) or 0
            end
        end
    end
    return 0, 0
end

function Social.attach(Director, deps)
    local nowMs = deps.nowMs
    local nowWorldHours = deps.nowWorldHours
    local clamp = deps.clamp
    local lruPut = deps.lruPut
    local boundedJitter = deps.boundedJitter
    local nextEvalSeq = deps.nextEvalSeq

    local pairDeltaBudgets, pairBudgetOrder = {}, {}
    local relationshipDeltaCount = 0

    function Director.RegisterSocialActProfile(act, profile)
        act = string.upper(tostring(act or ""))
        if act == "" or type(profile) ~= "table" then return false end
        ACT_SOCIAL_PROFILE[act] = profile
        return true
    end

    function Director.BuildStanceFrontier(topic)
        local t = tostring(topic or "gossip")
        return {
            { id = t .. ":stance_positive", stance = "stance_positive", speechAct = "AGREE",    priority = 10 },
            { id = t .. ":stance_neutral",  stance = "stance_neutral",  speechAct = "CLARIFY",  priority = 10 },
            { id = t .. ":stance_negative", stance = "stance_negative", speechAct = "DISAGREE", priority = 10 },
        }
    end

    function Director.SelectSuggestionForNPC(responder, recipient, candidates, opts)
        if type(candidates) ~= "table" or #candidates == 0 then return nil, nil end
        opts = type(opts) == "table" and opts or {}
        local now = nowMs(opts.now)
        local voice = Director.ResolveVoiceProfile(responder, now)
        local approval, respect = pairApproval(responder, recipient)
        local tension = tonumber(opts.sceneTension) or 0
        local best, bestScore = nil, -math.huge

        for i = 1, #candidates do
            local c = candidates[i]
            if type(c) == "table" then
                local act = string.upper(tostring(c.speechAct or c.act or c.intent or "AGREE"))
                local prof = ACT_SOCIAL_PROFILE[act] or { valence = 0, styleBias = {} }
                local styleBonus = tonumber(prof.styleBias and prof.styleBias[voice.socialStyle]) or 0
                local relBonus = prof.valence * clamp((approval + respect * 0.5) * 0.18, -14, 14)
                local moodBonus = 0
                if prof.valence < 0 then
                    moodBonus = (1.0 - voice.composure) * 14 + (tension > 30 and 6 or 0)
                elseif act == "DEFUSE" or act == "PACIFY" or act == "REASSURE" then
                    moodBonus = voice.empathy * 14 + (tension >= 20 and 12 or 0)
                else
                    moodBonus = voice.empathy * 8
                end
                local seq = nextEvalSeq()
                local jitter = opts.deterministic == true and 0
                    or boundedJitter(tostring(responder and responder.id or "") .. ":" .. act, seq, 7)
                local s = (tonumber(c.priority) or 10) + styleBonus + relBonus + moodBonus + jitter
                if s > bestScore then
                    bestScore = s
                    best = c
                end
            end
        end
        if best
            and PNC and PNC.PerformanceScalingDiagnostics
            and PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled == true
            and PNC.PerformanceScalingDiagnostics.LogBeatsAudit
        then
            PNC.PerformanceScalingDiagnostics.LogBeatsAudit("director_suggestion", {
                "responder=" .. tostring(responder and responder.id or "nil"),
                "recipient=" .. tostring(recipient and recipient.id or "nil"),
                "act=" .. tostring(best.speechAct or best.act or best.intent or "AGREE"),
                "score=" .. tostring(math.floor(bestScore * 10) / 10),
                "tension=" .. tostring(tension),
                "style=" .. tostring(voice.socialStyle),
            })
        end
        return best, bestScore
    end

    function Director.ApplyAutonomousRelationshipDelta(responder, recipient, act, at)
        if type(responder) ~= "table" or type(recipient) ~= "table" then return false, "invalid_actors" end
        if responder.id == nil or recipient.id == nil or responder.id == recipient.id then
            return false, "invalid_pair"
        end
        local prof = ACT_SOCIAL_PROFILE[string.upper(tostring(act or ""))]
        if not prof then return false, "act_no_social_delta" end

        local hrs = nowWorldHours()
        local bucket = math.floor(hrs)
        local aId, bId = tostring(responder.id), tostring(recipient.id)
        local pKey = (aId < bId and (aId .. "|" .. bId) or (bId .. "|" .. aId)) .. ":" .. tostring(bucket)
        local used = pairDeltaBudgets[pKey]
        if not used then
            used = { approval = 0, respect = 0 }
            lruPut(pairDeltaBudgets, pairBudgetOrder, pKey, used, MAX_PAIR_BUDGET_KEYS)
        end
        if math.abs(used.approval) >= MAX_APPROVAL_PER_HOUR and math.abs(used.respect) >= MAX_RESPECT_PER_HOUR then
            return false, "pair_hourly_cap_reached"
        end

        local dApp = clamp(prof.approval or 0, -(MAX_APPROVAL_PER_HOUR - math.abs(used.approval)), MAX_APPROVAL_PER_HOUR - math.abs(used.approval))
        local dRep = clamp(prof.respect or 0, -(MAX_RESPECT_PER_HOUR - math.abs(used.respect)), MAX_RESPECT_PER_HOUR - math.abs(used.respect))
        local dFam = tonumber(prof.familiarity) or 0
        used.approval = used.approval + dApp
        used.respect = used.respect + dRep
        relationshipDeltaCount = relationshipDeltaCount + 1

        local applied = false
        local relSvc = PNC and PNC.Relationships
        local targetKey = makeNPCTargetKey(recipient)
        if relSvc and type(relSvc.ApplyConversationEffect) == "function" and targetKey then
            local ok, res = pcall(relSvc.ApplyConversationEffect, responder.id, targetKey, {
                approval = dApp,
                respect = dRep,
                familiarity = dFam,
                memoryType = "npc_banter_" .. string.lower(tostring(act)),
                interactionType = tostring(prof.socialType or "npc_banter"),
                tags = { conversation = true, autonomous_banter = true },
            }, {
                worldAgeHours = hrs,
                sourceSystem = "conversation_director",
                blockID = "director_banter",
                choiceID = tostring(act),
                outcomeID = tostring(prof.socialType or act),
                eventID = "director_banter:" .. aId .. ":" .. bId .. ":" .. tostring(math.floor(nowMs(at))),
            })
            applied = ok == true and res ~= false
        elseif relSvc and type(relSvc.ApplyInteractionDelta) == "function" then
            local ok = pcall(relSvc.ApplyInteractionDelta, responder, recipient, {
                approval = dApp,
                respect = dRep,
                familiarity = dFam,
                socialType = prof.socialType,
                source = "conversation_director",
                at = nowMs(at),
            })
            applied = ok == true
        end
        if PNC and PNC.PerformanceScalingDiagnostics
            and PNC.PerformanceScalingDiagnostics.BeatsAuditEnabled == true
            and PNC.PerformanceScalingDiagnostics.LogBeatsAudit
        then
            PNC.PerformanceScalingDiagnostics.LogBeatsAudit("director_relationship", {
                "responder=" .. aId,
                "recipient=" .. bId,
                "act=" .. tostring(act),
                "dApproval=" .. tostring(dApp),
                "dRespect=" .. tostring(dRep),
                "dFamiliarity=" .. tostring(dFam),
                "applied=" .. tostring(applied),
            })
        end
        return true, { approval = dApp, respect = dRep, familiarity = dFam, applied = applied }
    end

    return {
        reset = function()
            pairDeltaBudgets, pairBudgetOrder = {}, {}
            relationshipDeltaCount = 0
        end,
        counts = function()
            return #pairBudgetOrder, relationshipDeltaCount
        end,
    }
end

return Social
