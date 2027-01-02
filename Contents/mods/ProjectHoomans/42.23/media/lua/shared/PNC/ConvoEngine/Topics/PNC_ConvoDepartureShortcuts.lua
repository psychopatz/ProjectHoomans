-- ProjectHoomans shared conversation shortcut & urgent packing_up opening
-- helper backed by PsychopatzCore.ActorDeparture and CoreDepartureTopics.
-- Keeps landing clean (routes non-urgent departure questions into
-- semantic_hub.whats_up; promotes to ROOT_GROUP_ID only on packing_up or
-- hostile player_turf eviction). Kahlua2-safe Lua 5.1 (<= 160 LOC).

local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local Format = require "PsychopatzCore/Actors/PsychopatzActorDeparture_Format"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
pcall(require, "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics")

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.DepartureShortcuts = PNC.ConvoEngine.DepartureShortcuts or {}

local M = PNC.ConvoEngine.DepartureShortcuts

local function resolveNPCID(context, explicitID)
    local id = explicitID
        or (type(context) == "table" and (context.npcID or context.npcId or context.actorID
            or (type(context.npc) == "table" and context.npc.id)
            or (type(context.actorConversationContext) == "table" and context.actorConversationContext.npcID)))
    return (id ~= nil and tostring(id) ~= "") and tostring(id) or nil
end

local function resolveSchedule(npcID, context)
    local id = resolveNPCID(context, npcID)
    if not id then return nil end
    local client = PsychopatzCore and rawget(PsychopatzCore, "ActorDepartureClient") or nil
    if type(client) == "table" and type(client.GetSchedule) == "function" then
        local snap = client.GetSchedule(id, context, type(context) == "table" and context.worldAgeHours or nil)
        if snap then return snap end
    end
    return Departure.ResolveSchedule(id, context, type(context) == "table" and context.worldAgeHours or nil)
end

function M.ResolvePackingOpening(npcID, context)
    local snap = resolveSchedule(npcID, context)
    if not snap or snap.stage ~= "packing_up" then return nil end
    return Format.SelectLine("opening_urgent", snap, context,
        type(context) == "table" and context.worldAgeHours or nil,
        nil, tostring(npcID or snap.actorID) .. ":ph_open_pack")
end

function M.AppendCandidates(candidates, seen, context, activeHubID, revision, suggestions)
    if type(candidates) ~= "table" or type(seen) ~= "table" or type(context) ~= "table" then
        return 0
    end
    local npcID = resolveNPCID(context, nil)
    if not npcID then return 0 end
    local snap = resolveSchedule(npcID, context)
    if not snap or snap.status == "resident" then return 0 end

    local spReg = TopicRegistry and TopicRegistry.ShortcutProviders or nil
    local prov = (type(spReg) == "table" and type(spReg.Get) == "function")
        and spReg:Get("core.departure_shortcuts") or nil
    local qCtx = {}
    for k, v in pairs(context) do qCtx[k] = v end
    qCtx.actorID = qCtx.actorID or npcID
    qCtx.npcID = qCtx.npcID or npcID
    qCtx.isTrader = false

    local rawChips = (prov and type(prov.collect) == "function") and prov.collect(qCtx) or nil
    if type(rawChips) ~= "table" or #rawChips == 0 then return 0 end

    local rootGroup = (suggestions and suggestions.ROOT_GROUP_ID) or "root"
    local buildFrame = suggestions and type(suggestions.BuildShortcutFrame) == "function"
        and suggestions.BuildShortcutFrame or nil
    local added = 0

    for i = 1, #rawChips do
        local chip = rawChips[i]
        local cid = type(chip) == "table" and tostring(chip.id or "") or ""
        if cid ~= "" and not seen[cid] then
            local targetGroup = chip.parentHub or rootGroup
            if activeHubID == "whats_up" and targetGroup == "semantic_hub.whats_up" then
                targetGroup = "semantic_hub.whats_up"
            end
            local label = tostring(chip.label or chip.text or "")
            local utt = tostring(chip.utterance or label)
            local frame = buildFrame and buildFrame({
                candidateID = cid,
                topic = chip.topic or "departure_schedule",
                intent = chip.intent or "QUESTION",
                speechAct = chip.speechAct or chip.intent or "QUESTION",
                action = chip.action,
                subject = chip.semanticKey or "DEPARTURE_SCHEDULE",
                labelFallback = label,
                utterance = utt,
                extensions = {
                    route = "core_departure",
                    action = chip.action,
                    scheduleID = snap.scheduleID,
                },
            }, revision) or {
                kind = "semantic_click_frame",
                topic = chip.topic or "departure_schedule",
                intent = chip.intent or "QUESTION",
                speechAct = chip.speechAct or chip.intent or "QUESTION",
                action = chip.action,
                utterance = utt,
            }
            local cand = {
                id = cid,
                topic = chip.topic or "departure_schedule",
                groupID = targetGroup,
                rank = (chip.band == "urgent") and 6 or 42,
                frame = frame,
                enabled = true,
                variant = chip.variant,
                display = {
                    label = label,
                    labelFallback = label,
                    utterance = utt,
                    utteranceFallback = utt,
                },
                visibility = "player",
                eligibility = {
                    status = "allowed",
                    allowed = true,
                    reason = "actor_departure_schedule",
                },
            }
            candidates[#candidates + 1] = cand
            seen[cid] = cand
            added = added + 1
        end
    end
    return added
end

return M
