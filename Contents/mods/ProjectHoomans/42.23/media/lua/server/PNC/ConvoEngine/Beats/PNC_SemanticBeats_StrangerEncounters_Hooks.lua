-- Encounter hook registrations, pending choice resolution, and social session submission.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Scoring = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters_Scoring"

local Hooks = {}

function Hooks.attach(Beats, deps)
    local ENCOUNTER_POOL = deps.ENCOUNTER_POOL
    local pendingEncounters = deps.pendingEncounters
    local pairKey = Scoring.pairKey
    local isPlayerActor = Scoring.isPlayerActor
    local applyEncounterRelationship = Scoring.applyEncounterRelationship

    if type(Beats.RegisterHook) == "function" then
        Beats.RegisterHook("ambient.stranger_standoff", {
            eventTypes = { "ambient.stranger_standoff" },
            priority = 62,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a, b = payload and payload.anchor, payload and payload.partner
                if type(a) ~= "table" or type(b) ~= "table" then return nil end
                return Beats.BuildWorldThread(a, b, {
                    refPrefix = "standoff:" .. pairKey(a.id, b.id),
                    family = "npc_stranger_standoff",
                    poolID = ENCOUNTER_POOL,
                    eventType = "ambient_stranger_standoff",
                    domain = "social",
                    channel = "social",
                    topic = "stranger_standoff",
                    openAct = "STOP",
                    openRole = "standoff_challenge_armed",
                    replyAct = tostring(payload.replyAct or "ACCEPT"),
                    replyRole = tostring(payload.replyRole or "standoff_reply_comply"),
                    chimeAct = tostring(payload.resolveAct or "CHAT"),
                    chimeRole = tostring(payload.resolveRole or "standoff_resolve_peaceful"),
                    third = a,
                    delayMs = 1900,
                    priority = 62,
                    tokens = payload.tokens,
                    context = { topic = "stranger_standoff" },
                })
            end,
        })

        Beats.RegisterHook("ambient.stranger_reunion", {
            eventTypes = { "ambient.stranger_reunion" },
            priority = 54,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a, b = payload and payload.anchor, payload and payload.partner
                if type(a) ~= "table" then return nil end
                return Beats.BuildWorldThread(a, not isPlayerActor(b) and b or nil, {
                    refPrefix = "reunion:" .. pairKey(a.id, b and b.id or "player"),
                    family = "npc_stranger_reunion",
                    poolID = ENCOUNTER_POOL,
                    eventType = "ambient_stranger_reunion",
                    domain = "social",
                    channel = "social",
                    topic = "stranger_reunion",
                    openAct = "GREET",
                    openRole = tostring(payload.openRole or "reunion_open"),
                    replyAct = "GREET",
                    replyRole = tostring(payload.replyRole or "reunion_reply"),
                    delayMs = 1750,
                    priority = 54,
                    tokens = payload.tokens,
                    context = { topic = "stranger_reunion" },
                })
            end,
        })

        Beats.RegisterHook("ambient.stranger_territory", {
            eventTypes = { "ambient.stranger_territory" },
            priority = 60,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a, b = payload and payload.anchor, payload and payload.partner
                if type(a) ~= "table" then return nil end
                local npcB = not isPlayerActor(b) and b or nil
                return Beats.BuildWorldThread(a, npcB, {
                    refPrefix = "territory:" .. pairKey(a.id, b and b.id or "player"),
                    family = "npc_stranger_territory",
                    poolID = ENCOUNTER_POOL,
                    eventType = "ambient_stranger_territory",
                    domain = "social",
                    channel = "social",
                    topic = "stranger_territory",
                    openAct = "STOP",
                    openRole = "territory_challenge_open",
                    replyAct = npcB and tostring(payload.replyAct or "ACCEPT") or nil,
                    replyRole = npcB and tostring(payload.replyRole or "territory_reply_peaceful") or nil,
                    chimeAct = npcB and tostring(payload.resolveAct or "CHAT") or nil,
                    chimeRole = npcB and tostring(payload.resolveRole or "territory_resolve_welcome") or nil,
                    third = npcB and a or nil,
                    delayMs = 1850,
                    priority = 60,
                    tokens = payload.tokens,
                    context = { topic = "stranger_territory" },
                })
            end,
        })

        Beats.RegisterHook("ambient.stranger_aid", {
            eventTypes = { "ambient.stranger_aid" },
            priority = 58,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a, b = payload and payload.anchor, payload and payload.partner
                if type(a) ~= "table" then return nil end
                local npcB = not isPlayerActor(b) and b or nil
                return Beats.BuildWorldThread(a, npcB, {
                    refPrefix = "aid:" .. pairKey(a.id, b and b.id or "player"),
                    family = "npc_stranger_aid",
                    poolID = ENCOUNTER_POOL,
                    eventType = "ambient_stranger_aid",
                    domain = "social",
                    channel = "social",
                    topic = "stranger_aid",
                    openAct = "REQUEST",
                    openRole = "aid_request_open",
                    replyAct = npcB and tostring(payload.replyAct or "ACCEPT") or nil,
                    replyRole = npcB and tostring(payload.replyRole or "aid_reply_help") or nil,
                    chimeAct = npcB and tostring(payload.resolveAct or "THANK") or nil,
                    chimeRole = npcB and tostring(payload.resolveRole or "aid_resolve_grateful") or nil,
                    third = npcB and a or nil,
                    delayMs = 1850,
                    priority = 58,
                    tokens = payload.tokens,
                    context = { topic = "stranger_aid" },
                })
            end,
        })

        Beats.RegisterHook("ambient.mourning_witness", {
            eventTypes = { "ambient.mourning_witness" },
            priority = 56,
            cooldownMs = 0,
            evaluate = function(_, payload)
                if type(Beats.BuildWorldThread) ~= "function" then return nil end
                local a = payload and payload.anchor
                if type(a) ~= "table" then return nil end
                return Beats.BuildWorldThread(a, nil, {
                    refPrefix = "mourn_witness:" .. tostring(a.id),
                    family = "npc_mourning_witness",
                    poolID = ENCOUNTER_POOL,
                    eventType = "ambient_mourning_witness",
                    domain = "social",
                    channel = "social",
                    topic = "mourning_witness",
                    openAct = "INFORM",
                    openRole = "mourning_witness",
                    priority = 56,
                    tokens = payload.tokens,
                    context = { topic = "mourning_witness" },
                })
            end,
        })
    end

    function Beats.GetPendingStrangerEncounter(listenerKey, at)
        local key = tostring(listenerKey or "")
        local entry = pendingEncounters[key]
        if not entry then return nil end
        if at ~= nil and tonumber(at) > (tonumber(entry.expiresAt) or 0) then
            pendingEncounters[key] = nil
            return nil
        end
        return entry
    end

    function Beats.ResolveStrangerEncounterChoice(listenerKey, decision, opts)
        opts = type(opts) == "table" and opts or {}
        local key = tostring(listenerKey or "")
        local entry = pendingEncounters[key]
        if not entry then return false, "no_pending_encounter" end
        pendingEncounters[key] = nil

        local dec = string.lower(tostring(decision or "clarify"))
        local act = (dec == "accept" or dec == "comply" or dec == "help" or dec == "peaceful") and "ACCEPT"
            or ((dec == "refuse" or dec == "defiant") and "REFUSE" or "CLARIFY")
        local now = tonumber(opts.now) or (PNC and PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0)
        local a, b = entry.speaker, entry.listener

        if entry.kind == "standoff" then
            if act == "ACCEPT" then
                if PNC and PNC.CombatStance and type(PNC.CombatStance.Clear) == "function" then
                    pcall(PNC.CombatStance.Clear, a)
                end
                applyEncounterRelationship(a, b, 5, 2, 1, "standoff_deescalated", now)
            elseif act == "CLARIFY" then
                applyEncounterRelationship(a, b, 2, 0, 0, "standoff_cautious", now)
            else
                applyEncounterRelationship(a, b, 1, -3, 0, "standoff_friction", now)
            end
        elseif entry.kind == "territory" then
            if act == "ACCEPT" then
                applyEncounterRelationship(a, b, 5, 2, 1, "territory_welcomed", now)
            elseif act == "CLARIFY" then
                applyEncounterRelationship(a, b, 2, 0, 0, "territory_passed", now)
            else
                applyEncounterRelationship(a, b, 1, -3, 0, "territory_friction", now)
            end
        elseif entry.kind == "aid" then
            if act == "ACCEPT" then
                applyEncounterRelationship(a, b, 8, 6, 3, "aid_granted", now)
            elseif act == "CLARIFY" then
                applyEncounterRelationship(a, b, 2, 1, 0, "aid_unavailable", now)
            else
                applyEncounterRelationship(a, b, 0, -4, -1, "aid_refused", now)
            end
        end

        return true, act
    end

    local function trySubmitSocialEncounter(a, b, encSpec, now)
        local sessionSvc = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
        if not sessionSvc or type(sessionSvc.StartCircle) ~= "function" then
            return false, nil
        end
        if isPlayerActor(a) or isPlayerActor(b) then
            return false, nil
        end
        local loc = a.roomName or a.zoneName or "nearby"
        local started, sid = sessionSvc.StartCircle({
            id = tostring(encSpec.id or ("encounter:" .. pairKey(a.id, b.id) .. ":" .. tostring(math.floor(now / 1000)))),
            storyID = tostring(encSpec.storyID or "convo.gossip.world"),
            topic = tostring(encSpec.topic or "world_gossip"),
            subject = tostring(encSpec.subject or "STRANGER"),
            maxTurns = 4,
            participants = { a, b },
            location = loc,
            tokens = { ["scene.location"] = loc },
            now = now,
        })
        return started == true, sid
    end

    return {
        trySubmitSocialEncounter = trySubmitSocialEncounter,
    }
end

return Hooks
