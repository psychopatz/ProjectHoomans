-- Companion moodle awareness, follow-through acknowledgment, and actor-agnostic
-- follower-to-leader need requests with Yes/No branching (works for both player
-- leaders and NPC group leaders).
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local CHECK_COOLDOWN_MS = 10000
local SUGGEST_COOLDOWN_MS = 180000
local NEED_REQUEST_COOLDOWN_MS = 180000
local NEED_CRITICAL_COOLDOWN_MS = 90000
local SELF_NEED_COOLDOWN_MS = 150000
local SELF_NEED_CRITICAL_COOLDOWN_MS = 75000
local SUGGEST_WATCH_TTL_MS = 90000
local NEED_REQUEST_TTL_MS = 60000
local KNOX_BRANCH_TTL_MS = 75000
local KNOX_FX_COOLDOWN_MS = { light = 30000, medium = 18000, critical = 12000 }
local BREAK_SIT_DURATION_MS = 25000
local MAX_TRACKED_KEYS = 32

local INTENSITY_RANK = {
    light = 1,
    medium = 2,
    critical = 3,
}

local lastCheckAt = 0
local suggestCooldowns, suggestOrder = {}, {}
local requestCooldowns, requestOrder = {}, {}
local selfNeedCooldowns, selfNeedOrder = {}, {}
local pendingSuggestions = {} -- leaderKey -> { advisorId, need, initialSeverity, suggestedAt, expiresAt }
local pendingNeedRequests = {} -- leaderKey -> { requestId, requesterId, leaderKind, leaderKey, leaderId, need, severity, intensity, createdAt, expiresAt }
local pendingKnoxBranches = {} -- listenerKey -> { branchId, infectedId, stage, listenerKind, listenerKey, listenerName, createdAt, expiresAt }
local requestSeq = 0

local NEED_REQUEST_FRONTIER = {
    { id = "need_req_yes", speechAct = "ACCEPT", decision = "yes", stance = "stance_positive", priority = 14 },
    { id = "need_req_no",  speechAct = "REFUSE", decision = "no",  stance = "stance_negative", priority = 10 },
}

local KNOX_BRANCH_FRONTIER = {
    { id = "knox_comfort",  speechAct = "ACCEPT",  decision = "comfort",  stance = "stance_positive", priority = 15 },
    { id = "knox_distance", speechAct = "CLARIFY", decision = "distance", stance = "stance_neutral",  priority = 13 },
    { id = "knox_confront", speechAct = "REFUSE",  decision = "confront", stance = "stance_negative", priority = 11 },
}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and tonumber(PNC.Core.Now()) or 0
end

local function lruPut(map, order, key, val)
    if map[key] == nil then
        while #order >= MAX_TRACKED_KEYS do
            local oldest = table.remove(order, 1)
            map[oldest] = nil
        end
        order[#order + 1] = key
    end
    map[key] = val
end

local Inspect = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds_Inspect"
local isCalmNPC = Inspect.isCalmNPC
local distanceSq = Inspect.distanceSq
local readPlayerMoodleLevel = Inspect.readPlayerMoodleLevel
local readNPCNeed = Inspect.readNPCNeed
local readNPCAilmentSeverity = Inspect.readNPCAilmentSeverity
local readNPCKnoxStage = Inspect.readNPCKnoxStage
local inspectSelfNeed = Inspect.inspectSelfNeed
local findNearbyListener = Inspect.findNearbyListener
local findNearbyReassurancePartners = Inspect.findNearbyReassurancePartners

Beats.ResolveLeaderForCompanion = Inspect.ResolveLeaderForCompanion
Beats.ClassifyNeedIntensity = Inspect.ClassifyNeedIntensity
Beats.InspectLeaderMoodles = Inspect.InspectLeaderMoodles

local function cooldownAllows(map, key, intensity, now)
    local entry = map[key]
    if entry == nil then return true end
    if type(entry) == "number" then
        return now >= entry
    end
    local untilAt = tonumber(entry.untilAt) or 0
    if now >= untilAt then return true end
    local prevRank = INTENSITY_RANK[tostring(entry.intensity or "light")] or 1
    local curRank = INTENSITY_RANK[tostring(intensity or "light")] or 1
    return curRank > prevRank
end

local function setIntensityCooldown(map, order, key, untilAt, intensity)
    lruPut(map, order, key, {
        untilAt = untilAt,
        intensity = tostring(intensity or "light"),
    })
end

local Speech = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds_Speech"
local _speech = Speech.attach(Beats, {
    KNOX_FX_COOLDOWN_MS = KNOX_FX_COOLDOWN_MS,
    lruPut = lruPut,
})
local pumpKnoxSymptomFX = _speech.pumpKnoxSymptomFX
local speakCompanionLine = _speech.speakCompanionLine
local applyPairRelationshipDelta = _speech.applyPairRelationshipDelta

local Choices = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds_Choices"
Choices.attach(Beats, {
    nowMs = nowMs,
    BREAK_SIT_DURATION_MS = BREAK_SIT_DURATION_MS,
    pendingSuggestions = pendingSuggestions,
    pendingNeedRequests = pendingNeedRequests,
    pendingKnoxBranches = pendingKnoxBranches,
    speakCompanionLine = speakCompanionLine,
    applyPairRelationshipDelta = applyPairRelationshipDelta,
})

local MoodleCare = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_CompanionNeeds_MoodleCare"
local _moodleCare = MoodleCare.attach(Beats, {
    nowMs = nowMs,
    CHECK_COOLDOWN_MS = CHECK_COOLDOWN_MS,
    SUGGEST_COOLDOWN_MS = SUGGEST_COOLDOWN_MS,
    NEED_CRITICAL_COOLDOWN_MS = NEED_CRITICAL_COOLDOWN_MS,
    SUGGEST_WATCH_TTL_MS = SUGGEST_WATCH_TTL_MS,
    isCalmNPC = isCalmNPC,
    distanceSq = distanceSq,
    readPlayerMoodleLevel = readPlayerMoodleLevel,
    readNPCKnoxStage = readNPCKnoxStage,
    cooldownAllows = cooldownAllows,
    setIntensityCooldown = setIntensityCooldown,
    pumpKnoxSymptomFX = pumpKnoxSymptomFX,
    speakCompanionLine = speakCompanionLine,
    suggestCooldowns = suggestCooldowns,
    suggestOrder = suggestOrder,
    selfNeedCooldowns = selfNeedCooldowns,
    selfNeedOrder = selfNeedOrder,
    pendingSuggestions = pendingSuggestions,
})
local queryLocalBubbleNPCs = _moodleCare.queryLocalBubbleNPCs
local tryLeaderMoodleCare = _moodleCare.tryLeaderMoodleCare

function Beats.CheckCompanionNeeds(at)
    local now = nowMs(at)
    if now < (lastCheckAt + CHECK_COOLDOWN_MS) then return false end
    lastCheckAt = now

    local localNPCs = queryLocalBubbleNPCs(22, 32)
    if #localNPCs == 0 then return false end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil

    local acted = false
    local function inspectRec(rec)
        if not isCalmNPC(rec, now) then return end
        -- Frequent Knox symptom SFX/animations (sneeze -> heavy sneeze/cough -> zombie growl)
        local knoxTier = readNPCKnoxStage(rec)
        if knoxTier then
            pumpKnoxSymptomFX(rec, knoxTier, now)
        end
        if acted then return end
        local leader = Beats.ResolveLeaderForCompanion(rec)
        if leader and leader.key then
            if math.abs((tonumber(rec.z) or 0) - (tonumber(leader.z) or 0)) < 1
                and distanceSq(rec.x, rec.y, leader.x, leader.y) <= (12 * 12)
            then
                if tryLeaderMoodleCare(rec, leader, now) then
                    acted = true
                    return
                end

                -- 3) Companion has their own need -> requests permission from leader (Yes / No branching)
                if not pendingNeedRequests[leader.key] then
                    local selfNeed = inspectSelfNeed(rec)
                    if selfNeed and selfNeed.need ~= "knox" then
                        local rCdKey = tostring(rec.id) .. ":" .. selfNeed.need
                        if cooldownAllows(requestCooldowns, rCdKey, selfNeed.intensity, now) then
                            local ok = speakCompanionLine(
                                rec,
                                leader.kind == "npc" and leader.actor or nil,
                                "semantic.companion.need_request",
                                "request_" .. selfNeed.need,
                                "REQUEST",
                                "companion_need_request",
                                leader.name,
                                now,
                                {
                                    family = "companion_need_request",
                                    need = selfNeed.need,
                                    needType = selfNeed.needType,
                                    intensity = selfNeed.intensity,
                                    priority = selfNeed.intensity == "critical" and 62 or 55,
                                }
                            )
                            if ok then
                                requestSeq = requestSeq + 1
                                local reqId = "comp_req:" .. tostring(rec.id) .. ":" .. tostring(requestSeq)
                                local cd = selfNeed.intensity == "critical" and NEED_CRITICAL_COOLDOWN_MS or NEED_REQUEST_COOLDOWN_MS
                                setIntensityCooldown(requestCooldowns, requestOrder, rCdKey, now + cd, selfNeed.intensity)
                                pendingNeedRequests[leader.key] = {
                                    requestId = reqId,
                                    requesterId = rec.id,
                                    leaderKind = leader.kind,
                                    leaderKey = leader.key,
                                    leaderId = leader.id,
                                    leaderName = leader.name,
                                    need = selfNeed.need,
                                    severity = selfNeed.severity,
                                    intensity = selfNeed.intensity,
                                    createdAt = now,
                                    expiresAt = now + NEED_REQUEST_TTL_MS,
                                    frontier = NEED_REQUEST_FRONTIER,
                                }
                                if type(Beats.AuditLog) == "function" then
                                    Beats.AuditLog("companion_need_request", {
                                        "speaker=" .. tostring(rec.id),
                                        "leader=" .. tostring(leader.key),
                                        "need=" .. tostring(selfNeed.need),
                                        "intensity=" .. tostring(selfNeed.intensity),
                                    })
                                end
                                -- If leader is an NPC, evaluate the Yes/No frontier autonomously!
                                if leader.kind == "npc" and leader.actor then
                                    local chosen = Dir and type(Dir.SelectSuggestionForNPC) == "function"
                                        and Dir.SelectSuggestionForNPC(leader.actor, rec, NEED_REQUEST_FRONTIER, {
                                            now = now,
                                            sceneTension = 0,
                                        }) or NEED_REQUEST_FRONTIER[1]
                                    local decision = chosen and chosen.decision or "yes"
                                    Beats.ResolveCompanionNeedRequest(leader.key, decision, { now = now + 1200 })
                                end
                                acted = true
                                return
                            end
                        end
                    end
                end
            end
            if not knoxTier then return end
        end

        -- 4) First-person NPC need distress + nearby NPC reassurance (works for colonists,
        -- faction members, group leaders, and any nearby survivor)
        local selfNeed = inspectSelfNeed(rec)
        if not selfNeed then return end
        local listener = findNearbyListener(rec)
        local partner, third = findNearbyReassurancePartners(rec, now)
        if not listener and not partner then return end
        local sCdKey = tostring(rec.id) .. ":" .. selfNeed.need
        if not cooldownAllows(selfNeedCooldowns, sCdKey, selfNeed.intensity, now) then return end
        local ok = false
        local isKnox = selfNeed.need == "knox"
        local openRole = isKnox and ("self_knox_" .. selfNeed.intensity) or ("self_" .. selfNeed.need)
        local replyRole = isKnox and ("react_knox_" .. selfNeed.intensity) or ("reassure_" .. selfNeed.need)
        if type(Beats.Emit) == "function" and type(Beats.BuildWorldThread) == "function" then
            ok = Beats.Emit("npc.self_need_distress", {
                speaker = rec,
                partner = partner,
                third = third,
                need = selfNeed.need,
                needType = selfNeed.needType,
                intensity = selfNeed.intensity,
            }, now) == true
        else
            local addresseeName = (partner and tostring(partner.name or partner.fullName or ""))
                or (listener and listener.name) or "friend"
            ok = speakCompanionLine(
                rec,
                partner,
                "semantic.companion.need_request",
                openRole,
                "INFORM",
                isKnox and "knox_distress" or "companion_need_request",
                addresseeName,
                now,
                {
                    family = isKnox and "npc_knox_distress" or "npc_self_need",
                    need = selfNeed.need,
                    needType = selfNeed.needType,
                    intensity = selfNeed.intensity,
                    priority = selfNeed.intensity == "critical" and 64 or 52,
                }
            )
            if ok and partner then
                speakCompanionLine(
                    partner,
                    rec,
                    "semantic.companion.need_request",
                    replyRole,
                    isKnox and "REACT" or "REASSURE",
                    isKnox and "knox_distress" or "companion_need_request",
                    tostring(rec.name or rec.fullName or "friend"),
                    now + 1350,
                    {
                        family = isKnox and "npc_knox_react" or "npc_self_need_reassure",
                        need = selfNeed.need,
                        needType = selfNeed.needType,
                        intensity = selfNeed.intensity,
                        priority = selfNeed.intensity == "critical" and 62 or 48,
                    }
                )
            end
        end
        if ok then
            local cd = selfNeed.intensity == "critical" and SELF_NEED_CRITICAL_COOLDOWN_MS or SELF_NEED_COOLDOWN_MS
            setIntensityCooldown(selfNeedCooldowns, selfNeedOrder, sCdKey, now + cd, selfNeed.intensity)
            if isKnox then
                requestSeq = requestSeq + 1
                local brId = "knox_br:" .. tostring(rec.id) .. ":" .. tostring(requestSeq)
                if listener and listener.key then
                    pendingKnoxBranches[listener.key] = {
                        branchId = brId,
                        infectedId = rec.id,
                        stage = selfNeed.intensity,
                        listenerKind = "player",
                        listenerKey = listener.key,
                        listenerId = listener.key,
                        listenerName = listener.name,
                        createdAt = now,
                        expiresAt = now + KNOX_BRANCH_TTL_MS,
                        frontier = KNOX_BRANCH_FRONTIER,
                    }
                elseif partner and partner.id ~= nil then
                    local pKey = "npc:" .. tostring(partner.id)
                    pendingKnoxBranches[pKey] = {
                        branchId = brId,
                        infectedId = rec.id,
                        stage = selfNeed.intensity,
                        listenerKind = "npc",
                        listenerKey = pKey,
                        listenerId = tostring(partner.id),
                        listenerActor = partner,
                        listenerName = tostring(partner.name or partner.fullName or "friend"),
                        createdAt = now,
                        expiresAt = now + KNOX_BRANCH_TTL_MS,
                        frontier = KNOX_BRANCH_FRONTIER,
                    }
                    local chosen = Dir and type(Dir.SelectSuggestionForNPC) == "function"
                        and Dir.SelectSuggestionForNPC(partner, rec, KNOX_BRANCH_FRONTIER, {
                            now = now,
                            sceneTension = selfNeed.intensity == "critical" and 0.8 or 0.4,
                        }) or KNOX_BRANCH_FRONTIER[1]
                    Beats.ResolveKnoxBranchChoice(pKey, chosen and chosen.decision or "distance", { now = now + 2600 })
                end
            end
            if partner and partner.id ~= nil then
                setIntensityCooldown(
                    suggestCooldowns, suggestOrder,
                    tostring(partner.id) .. ":npc:" .. tostring(rec.id) .. ":" .. selfNeed.need,
                    now + cd, selfNeed.intensity
                )
            end
            if type(Beats.AuditLog) == "function" then
                Beats.AuditLog("npc_self_need", {
                    "speaker=" .. tostring(rec.id),
                    "partner=" .. tostring(partner and partner.id or "none"),
                    "listener=" .. tostring(listener and listener.key or "none"),
                    "need=" .. tostring(selfNeed.need),
                    "intensity=" .. tostring(selfNeed.intensity),
                })
            end
            acted = true
        end
    end
    for i = 1, #localNPCs do
        inspectRec(localNPCs[i])
    end
    return acted
end

local needBandByNPC = {}
local needBandOrder = {}
local MAX_NEED_BAND_CACHE = 64

local function computeNeedBand(rec)
    if type(rec) ~= "table" then return 0 end
    local n = type(rec.needs) == "table" and rec.needs or nil
    local h = tonumber(n and n.hunger) or 0
    local t = tonumber(n and n.thirst) or 0
    local f = tonumber(n and n.fatigue) or 0
    local bleeding = type(rec.health) == "table" and rec.health.bleeding == true
    local knox = readNPCKnoxStage(rec) ~= nil
    if bleeding or knox or h >= 0.85 or t >= 0.85 or f >= 0.85 then
        return 2 -- critical
    end
    if h >= 0.65 or t >= 0.65 or f >= 0.65 then
        return 1 -- distressed
    end
    return 0 -- calm
end

-- Event-driven entry called by PNC_NeedsScheduler when a live NPC's needs update.
-- Triggers CompanionNeeds / GroupItemShare only when crossing upward into a
-- distressed or critical hysteresis band (retiring blind 10s spatial polling).
function Beats.OnCompanionNeedUpdated(record, at)
    if type(record) ~= "table" or record.id == nil or record.alive == false then return false end
    local id = tostring(record.id)
    local curBand = computeNeedBand(record)
    local prevBand = needBandByNPC[id]
    if prevBand == nil then
        while #needBandOrder >= MAX_NEED_BAND_CACHE do
            local oldest = table.remove(needBandOrder, 1)
            needBandByNPC[oldest] = nil
        end
        needBandOrder[#needBandOrder + 1] = id
    end
    needBandByNPC[id] = curBand
    if curBand <= 0 or (prevBand ~= nil and curBand <= prevBand) then
        return false
    end
    local now = nowMs(at)
    local acted = Beats.CheckCompanionNeeds(now) == true
    if type(Beats.CheckGroupItemShare) == "function" then
        if Beats.CheckGroupItemShare(now) == true then acted = true end
    end
    return acted
end

function Beats.ResetCompanionNeedsRuntime()
    needBandByNPC, needBandOrder = {}, {}
    lastCheckAt = 0
    for k in pairs(suggestCooldowns) do suggestCooldowns[k] = nil end
    for i = #suggestOrder, 1, -1 do suggestOrder[i] = nil end
    requestCooldowns, requestOrder = {}, {}
    for k in pairs(selfNeedCooldowns) do selfNeedCooldowns[k] = nil end
    for i = #selfNeedOrder, 1, -1 do selfNeedOrder[i] = nil end
    _speech.reset()
    _moodleCare.reset()
    for k in pairs(pendingSuggestions) do pendingSuggestions[k] = nil end
    for k in pairs(pendingNeedRequests) do pendingNeedRequests[k] = nil end
    for k in pairs(pendingKnoxBranches) do pendingKnoxBranches[k] = nil end
    requestSeq = 0
end

local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
if Dir and type(Dir.RegisterTopicAxis) == "function" then
    Dir.RegisterTopicAxis("companion_moodle_care", "compassion")
    Dir.RegisterTopicAxis("companion_need_request", "compassion")
    Dir.RegisterTopicAxis("knox_distress", "compassion")
end

return Beats
