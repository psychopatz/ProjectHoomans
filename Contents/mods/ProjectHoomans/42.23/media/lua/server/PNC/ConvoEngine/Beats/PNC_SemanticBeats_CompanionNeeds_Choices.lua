-- Leader action observation, pending need/Knox choices, and branching resolution.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Inspect = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds_Inspect"

local Choices = {}

function Choices.attach(Beats, deps)
    local nowMs = deps.nowMs
    local BREAK_SIT_DURATION_MS = deps.BREAK_SIT_DURATION_MS
    local pendingSuggestions = deps.pendingSuggestions
    local pendingNeedRequests = deps.pendingNeedRequests
    local pendingKnoxBranches = deps.pendingKnoxBranches
    local speakCompanionLine = deps.speakCompanionLine
    local applyPairRelationshipDelta = deps.applyPairRelationshipDelta
    local playerEntityKey = Inspect.playerEntityKey
    local playerDisplayName = Inspect.playerDisplayName
    local isCalmNPC = Inspect.isCalmNPC

    function Beats.OnLeaderActionObserved(leaderOrActor, actionType, at)
        local now = nowMs(at)
        local leaderKey = nil
        local leaderName = "boss"
        local leaderKind = "player"
        local leaderId = nil
        if type(leaderOrActor) == "string" then
            leaderKey = leaderOrActor
        elseif type(leaderOrActor) == "table" and leaderOrActor.id ~= nil and leaderOrActor.alive ~= nil then
            leaderKey = "npc:" .. tostring(leaderOrActor.id)
            leaderKind = "npc"
            leaderId = tostring(leaderOrActor.id)
            leaderName = tostring(leaderOrActor.name or leaderOrActor.fullName or "boss")
        elseif leaderOrActor ~= nil then
            leaderKey = playerEntityKey(leaderOrActor)
            leaderName = playerDisplayName(leaderOrActor)
        end
        if not leaderKey then return false end
        local watch = pendingSuggestions[leaderKey]
        if not watch or now > (tonumber(watch.expiresAt) or 0) then
            pendingSuggestions[leaderKey] = nil
            return false
        end
        local matches = (watch.need == actionType)
            or (actionType == "sit" and (watch.need == "sit" or watch.need == "rest"))
        if not matches then return false end
        pendingSuggestions[leaderKey] = nil
        local reg = PNC and PNC.Registry
        local advisor = reg and type(reg.Get) == "function" and reg.Get(watch.advisorId) or nil
        if not isCalmNPC(advisor, now) then return false end
        local ackRole = "ack_" .. tostring(watch.need)
        local ok, text = speakCompanionLine(
            advisor,
            leaderKind == "npc" and leaderOrActor or nil,
            "semantic.companion.moodle_suggest",
            ackRole,
            "ACK",
            "companion_moodle_care",
            watch.leaderName or leaderName,
            now,
            { family = "companion_moodle_ack", need = watch.need, priority = 54 }
        )
        if ok then
            applyPairRelationshipDelta(advisor, {
                kind = leaderKind,
                key = leaderKey,
                id = leaderId or leaderKey,
            }, 1, 1, "companion_advice_followed", now)
        end
        return ok, text
    end

    function Beats.GetPendingCompanionNeedRequest(leaderKey, at)
        if not leaderKey then return nil end
        local now = nowMs(at)
        local req = pendingNeedRequests[tostring(leaderKey)]
        if not req then return nil end
        if now > (tonumber(req.expiresAt) or 0) then
            pendingNeedRequests[tostring(leaderKey)] = nil
            return nil
        end
        return req
    end

    function Beats.GetPendingKnoxBranch(listenerKey, at)
        if not listenerKey then return nil end
        local now = nowMs(at)
        local br = pendingKnoxBranches[tostring(listenerKey)]
        if not br then return nil end
        if now > (tonumber(br.expiresAt) or 0) then
            pendingKnoxBranches[tostring(listenerKey)] = nil
            return nil
        end
        return br
    end

    function Beats.BuildPlayerKnoxBranchChoices(listenerKeyOrActor, npcId, at)
        local key = type(listenerKeyOrActor) == "string" and listenerKeyOrActor or playerEntityKey(listenerKeyOrActor)
        if not key then return nil end
        local br = Beats.GetPendingKnoxBranch(key, at)
        if not br then return nil end
        if npcId ~= nil and tostring(br.infectedId) ~= tostring(npcId) then
            return nil
        end
        local comfortLabel = (type(getTextOrNull) == "function" and getTextOrNull("IGUI_PNC_Knox_Comfort")) or "Hang in there, I'm staying with you"
        local distanceLabel = (type(getTextOrNull) == "function" and getTextOrNull("IGUI_PNC_Knox_Distance")) or "Keep your distance, stay back"
        local confrontLabel = (type(getTextOrNull) == "function" and getTextOrNull("IGUI_PNC_Knox_Confront")) or "You're turning - get away from us!"
        return {
            {
                id = "knox_comfort:" .. tostring(br.branchId),
                label = comfortLabel,
                text = "comfort",
                utterance = "comfort",
                intent = "ACCEPT",
                speechAct = "ACCEPT",
                stance = "stance_positive",
                topic = "knox_distress",
                priority = 99,
                source = "knox_distress_branch",
            },
            {
                id = "knox_distance:" .. tostring(br.branchId),
                label = distanceLabel,
                text = "distance",
                utterance = "distance",
                intent = "CLARIFY",
                speechAct = "CLARIFY",
                stance = "stance_neutral",
                topic = "knox_distress",
                priority = 97,
                source = "knox_distress_branch",
            },
            {
                id = "knox_confront:" .. tostring(br.branchId),
                label = confrontLabel,
                text = "confront",
                utterance = "confront",
                intent = "REFUSE",
                speechAct = "REFUSE",
                stance = "stance_negative",
                topic = "knox_distress",
                priority = 95,
                source = "knox_distress_branch",
            },
        }
    end

    function Beats.ResolveKnoxBranchChoice(listenerKey, decision, opts)
        opts = type(opts) == "table" and opts or {}
        local now = nowMs(opts.now)
        local br = Beats.GetPendingKnoxBranch(listenerKey, now)
        if not br then return false, "no_pending_knox_branch" end
        pendingKnoxBranches[tostring(listenerKey)] = nil

        local norm = string.lower(tostring(decision or ""))
        local stance = "distance"
        if norm == "comfort" or norm == "yes" or norm == "accept" or norm == "stance_positive" or norm == "reassure" then
            stance = "comfort"
        elseif norm == "confront" or norm == "no" or norm == "refuse" or norm == "stance_negative" or norm == "back_off" then
            stance = "confront"
        end

        local reg = PNC and PNC.Registry
        local infected = reg and type(reg.Get) == "function" and reg.Get(br.infectedId) or nil
        if not infected or infected.alive == false then
            return false, "infected_unavailable"
        end

        local _, replyText = speakCompanionLine(
            infected,
            br.listenerKind == "npc" and br.listenerActor or nil,
            "semantic.companion.need_request",
            "knox_reply_" .. stance,
            stance == "comfort" and "THANK" or "REACT",
            "knox_distress",
            br.listenerName or "friend",
            now,
            {
                family = "knox_branch_outcome",
                need = "knox",
                needType = "knox",
                intensity = br.stage or "medium",
                priority = 62,
            }
        )

        local dApp = stance == "comfort" and 2 or (stance == "confront" and -2 or 0)
        local dRep = stance == "comfort" and 1 or (stance == "confront" and -1 or 0)
        if dApp ~= 0 or dRep ~= 0 then
            applyPairRelationshipDelta(
                infected,
                { kind = br.listenerKind, key = br.listenerKey, id = br.listenerId or br.listenerKey },
                dApp,
                dRep,
                "knox_distress_" .. stance,
                now
            )
        end
        return true, {
            stance = stance,
            stage = br.stage,
            infectedId = br.infectedId,
            replyText = replyText,
            role = "knox_reply_" .. stance,
            topic = "knox_distress",
        }
    end

    function Beats.TryResolvePlayerNeedReply(leaderKeyOrActor, npcId, decision, at)
        local key = type(leaderKeyOrActor) == "string" and leaderKeyOrActor or playerEntityKey(leaderKeyOrActor)
        if not key then return false, nil end
        local knoxBr = Beats.GetPendingKnoxBranch(key, at)
        if knoxBr and (npcId == nil or tostring(knoxBr.infectedId) == tostring(npcId)) then
            return Beats.ResolveKnoxBranchChoice(key, decision, { now = at })
        end
        local req = Beats.GetPendingCompanionNeedRequest(key, at)
        if not req then return false, nil end
        if npcId ~= nil and tostring(req.requesterId) ~= tostring(npcId) then
            return false, nil
        end
        return Beats.ResolveCompanionNeedRequest(key, decision, { now = at })
    end

    function Beats.BuildPlayerNeedRequestChoices(leaderKeyOrActor, npcId, at)
        local knoxChoices = Beats.BuildPlayerKnoxBranchChoices(leaderKeyOrActor, npcId, at)
        if knoxChoices then return knoxChoices end
        local key = type(leaderKeyOrActor) == "string" and leaderKeyOrActor or playerEntityKey(leaderKeyOrActor)
        if not key then return nil end
        local req = Beats.GetPendingCompanionNeedRequest(key, at)
        if not req then return nil end
        if npcId ~= nil and tostring(req.requesterId) ~= tostring(npcId) then
            return nil
        end
        local yesLabel = (type(getTextOrNull) == "function" and getTextOrNull("IGUI_PNC_NeedReq_Yes")) or "Yes, take a break"
        local noLabel = (type(getTextOrNull) == "function" and getTextOrNull("IGUI_PNC_NeedReq_No")) or "Not now, keep moving"
        return {
            {
                id = "companion_need_yes:" .. tostring(req.requestId),
                label = yesLabel,
                text = "yes",
                utterance = "yes",
                intent = "ACCEPT",
                speechAct = "ACCEPT",
                topic = "companion_need_request",
                priority = 98,
                source = "companion_need_request",
            },
            {
                id = "companion_need_no:" .. tostring(req.requestId),
                label = noLabel,
                text = "no",
                utterance = "no",
                intent = "REFUSE",
                speechAct = "REFUSE",
                topic = "companion_need_request",
                priority = 96,
                source = "companion_need_request",
            },
        }
    end

    function Beats.ResolveCompanionNeedRequest(leaderKey, decision, opts)
        opts = type(opts) == "table" and opts or {}
        local now = nowMs(opts.now)
        local req = Beats.GetPendingCompanionNeedRequest(leaderKey, now)
        if not req then return false, "no_pending_request" end
        pendingNeedRequests[tostring(leaderKey)] = nil

        local norm = string.lower(tostring(decision or ""))
        local approved = (norm == "yes" or norm == "accept" or norm == "agree" or norm == "approve" or decision == true)
        local reg = PNC and PNC.Registry
        local requester = reg and type(reg.Get) == "function" and reg.Get(req.requesterId) or nil
        if not requester or requester.alive == false then
            return false, "requester_unavailable"
        end
        local leaderRec = req.leaderKind == "npc"
            and reg and type(reg.Get) == "function" and reg.Get(req.leaderId) or nil

        local leaderText = nil
        if req.leaderKind == "npc" and leaderRec and isCalmNPC(leaderRec, now) then
            local lRole = approved and "leader_approve" or "leader_deny"
            local lAct = approved and "ACCEPT" or "REFUSE"
            local _, txt = speakCompanionLine(
                leaderRec,
                requester,
                "semantic.companion.need_request",
                lRole,
                lAct,
                "companion_need_request",
                tostring(requester.name or requester.fullName or "friend"),
                now,
                { family = "companion_need_decision", need = req.need, priority = 56 }
            )
            leaderText = txt
        end

        if approved then
            requester.runtime = requester.runtime or {}
            if req.need == "sit" or req.need == "sleep" or req.need == "rest" then
                requester.runtime.companionBreakSitUntil = now + BREAK_SIT_DURATION_MS
                local body = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(requester.id) or nil
                local mirrorSit = PNC.BehaviorCompanion and PNC.BehaviorCompanion.Internal
                    and PNC.BehaviorCompanion.Internal.MirrorSit or nil
                if body and mirrorSit and type(mirrorSit.TryStart) == "function" then
                    mirrorSit.TryStart(requester, body, nil, 0, nil, nil, false, nil, now)
                end
            end
        end

        local replyRole = approved and "requester_approved" or "requester_denied"
        local replyAct = approved and "THANK" or "REACT"
        local _, replyText = speakCompanionLine(
            requester,
            leaderRec,
            "semantic.companion.need_request",
            replyRole,
            replyAct,
            "companion_need_request",
            req.leaderName or "boss",
            now + (leaderText and 1300 or 0),
            { family = "companion_need_outcome", need = req.need, priority = 55 }
        )

        local Dir = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if req.leaderKind == "npc" and leaderRec and Dir and type(Dir.EvaluateStanceImpact) == "function" then
            Dir.EvaluateStanceImpact(
                leaderRec,
                requester,
                {},
                "companion_need_request",
                approved and "ACCEPT" or "REFUSE",
                { now = now, topicInstanceKey = req.requestId }
            )
        else
            local dApp = approved and 2 or ((tonumber(req.severity) or 0) >= 2.5 and -2 or -1)
            local dRep = approved and 1 or ((tonumber(req.severity) or 0) >= 2.5 and -1 or 0)
            applyPairRelationshipDelta(
                requester,
                { kind = req.leaderKind, key = req.leaderKey, id = req.leaderId },
                dApp,
                dRep,
                approved and "companion_need_approved" or "companion_need_denied",
                now
            )
        end

        return true, {
            approved = approved,
            need = req.need,
            requesterId = req.requesterId,
            leaderText = leaderText,
            replyText = replyText,
        }
    end
end

return Choices
