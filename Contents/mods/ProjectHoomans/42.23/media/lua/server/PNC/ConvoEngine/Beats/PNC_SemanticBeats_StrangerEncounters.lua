-- Unified cross-faction stranger encounters atop ConversationDirector + DialogueBeats.
-- Handles:
--   1. Wary firearm standoffs (gun drawn via CombatStance + AimPistol/AimRifle)
--      scored by group-size ratio, personality/traits, armed posture, and Knox paranoia.
--   2. 3-stance autonomous resolution via ConversationDirector.SelectSuggestionForNPC
--      (comply + exchange names, cautious distance, or defiant pushback).
--   3. Re-encounter reunions and grounded WorldKnowledge/BeatContext road warnings
--      between acquainted NPCs from different factions.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local ENCOUNTER_POOL = "semantic.social.stranger.encounter"
local ENCOUNTER_RADIUS_SQ = 10 * 10
local STANDOFF_COOLDOWN_MS = 180000
local REUNION_COOLDOWN_MS = 240000
local PENDING_ENCOUNTER_TTL_MS = 45000
local MAX_TRACKED_PAIRS = 48
local WARINESS_STANDOFF_THRESHOLD = 0.55

local encounterCooldowns, encounterOrder = {}, {}
local pendingEncounters = {} -- listenerKey -> { kind, speaker, listener, frontier, tokens, createdAt, expiresAt }

local Scoring = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters_Scoring"
local STANDOFF_FRONTIER = Scoring.STANDOFF_FRONTIER
local TERRITORY_FRONTIER = Scoring.TERRITORY_FRONTIER
local AID_FRONTIER = Scoring.AID_FRONTIER
local pairKey = Scoring.pairKey
local isHostilePair = Scoring.isHostilePair
local sameFactionOrGroup = Scoring.sameFactionOrGroup
local firstNameOf = Scoring.firstNameOf
local hasTrait = Scoring.hasTrait
local socialStyleOf = Scoring.socialStyleOf
local isGuardedStyle = Scoring.isGuardedStyle
local liveBodyFor = Scoring.liveBodyFor
local findFirearmFor = Scoring.findFirearmFor
local isCampedOrHome = Scoring.isCampedOrHome
local isMourningActor = Scoring.isMourningActor
local detectStrangerNeed = Scoring.detectStrangerNeed
local actorTargetKey = Scoring.actorTargetKey
local isPlayerActor = Scoring.isPlayerActor
local isActorArmed = Scoring.isActorArmed
local buildGroundedRumor = Scoring.buildGroundedRumor
local applyEncounterRelationship = Scoring.applyEncounterRelationship
Beats.ComputeEncounterWariness = Scoring.ComputeEncounterWariness

local function markCooldown(key, untilAt)
    if encounterCooldowns[key] == nil then
        while #encounterOrder >= MAX_TRACKED_PAIRS do
            local oldest = table.remove(encounterOrder, 1)
            encounterCooldowns[oldest] = nil
        end
        encounterOrder[#encounterOrder + 1] = key
    end
    encounterCooldowns[key] = untilAt
end

local Hooks = require "PNC/ConvoEngine/Beats/PNC_SemanticBeats_StrangerEncounters_Hooks"
local _hooks = Hooks.attach(Beats, {
    ENCOUNTER_POOL = ENCOUNTER_POOL,
    pendingEncounters = pendingEncounters,
})
local trySubmitSocialEncounter = _hooks.trySubmitSocialEncounter

function Beats.TryCrossFactionEncounter(groups, now, density, audit)
    local ref = PNC.ActorReference or (PNC.ConvoEngine and PNC.ConvoEngine.ActorReference)
    if not ref or type(ref.KnowsName) ~= "function" then return false end
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil

    -- Index group sizes and flatten calm NPCs from already-gathered groups
    local actors = {}
    local groupSizeByActor = {}
    local seen = {}
    for gi = 1, #groups do
        local members = groups[gi] and groups[gi].members or nil
        if type(members) == "table" then
            local gSize = #members
            for mi = 1, gSize do
                local m = members[mi]
                if type(m) == "table" and m.id ~= nil and not seen[tostring(m.id)] then
                    seen[tostring(m.id)] = true
                    actors[#actors + 1] = m
                    groupSizeByActor[tostring(m.id)] = gSize
                end
            end
        end
    end
    if #actors < 2 then return false end

    for i = 1, #actors - 1 do
        local a = actors[i]
        for j = i + 1, #actors do
            local b = actors[j]
            if not sameFactionOrGroup(a, b) and not isHostilePair(a, b) then
                local az, bz = tonumber(a.z) or 0, tonumber(b.z) or 0
                local dx = (tonumber(a.x) or 0) - (tonumber(b.x) or 0)
                local dy = (tonumber(a.y) or 0) - (tonumber(b.y) or 0)
                local pKey = pairKey(a.id, b.id)
                if math.abs(az - bz) < 1 and (dx * dx + dy * dy) <= ENCOUNTER_RADIUS_SQ
                    and now >= (tonumber(encounterCooldowns[pKey]) or 0)
                then
                    local knows = ref.KnowsName(a, b)
                    local cdScale = tonumber(density and density.cooldownScale) or 1.0

                    if knows then
                        -- Re-encounter reunion or grounded road warning
                        local admitted = true
                        if Dir and type(Dir.EvaluateCandidate) == "function" then
                            admitted = Dir.EvaluateCandidate({
                                speaker = a,
                                scopeKey = "reunion:" .. pKey,
                                groupKey = "reunion:" .. pKey,
                                topic = "stranger_reunion",
                                tier = 1,
                                urgency = 28,
                                salience = 55,
                                saturationWindowMs = 60000,
                                silenceThreshold = 40,
                                markOnAdmit = false,
                                now = now,
                            })
                        end
                        if admitted then
                            local rumor = buildGroundedRumor(now)
                            local openRole = rumor and "rumor_warn_open" or "reunion_open"
                            local replyRole = rumor and "rumor_warn_reply" or "reunion_reply"
                            local ok, res = trySubmitSocialEncounter(a, b, {
                                id = "reunion:" .. pKey .. ":" .. tostring(math.floor(now / 1000)),
                                motive = rumor and "INFORM" or "SOCIALIZE",
                                priority = 54,
                                intent = rumor and "SHARE_GROUNDED_NEWS" or "SOCIAL_REUNION",
                                speechAct = rumor and "INFORM" or "GREET",
                                subject = "STRANGER_REUNION",
                                topic = "stranger_reunion",
                                cooldownMs = REUNION_COOLDOWN_MS,
                                modifiers = { rumor = rumor, encounterKind = "reunion" },
                            }, now)
                            if not ok and not (PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService) then
                                ok, res = Beats.Emit("ambient.stranger_reunion", {
                                    anchor = a,
                                    partner = b,
                                    openRole = openRole,
                                    replyRole = replyRole,
                                    tokens = {
                                        ["slot.rumor"] = rumor or "",
                                    },
                                }, now)
                            end
                            if ok then
                                markCooldown(pKey, now + math.floor(REUNION_COOLDOWN_MS * cdScale))
                                applyEncounterRelationship(a, b, 2, 1, 1, "reunion", now)
                                if Dir and type(Dir.MarkSpoken) == "function" then
                                    Dir.MarkSpoken("reunion:" .. pKey, "stranger_reunion", 1, now, a.id)
                                end
                                if audit then
                                    Beats.AuditLog("stranger_reunion", {
                                        "speaker=" .. tostring(a.id),
                                        "partner=" .. tostring(b.id),
                                        "rumor=" .. tostring(rumor ~= nil),
                                    })
                                end
                                return true, res
                            end
                        end
                    else
                        -- First contact (actor-agnostic: NPC <-> NPC or Stranger NPC <-> Player)
                        if isMourningActor(b) then
                            local ok, res = Beats.Emit("ambient.mourning_witness", {
                                anchor = a,
                                partner = b,
                                tokens = {
                                    ["listener.name"] = ref.NameFor(a, b, { role = "vocative", unknownAddress = "stranger" }),
                                },
                            }, now)
                            if ok then
                                markCooldown(pKey, now + math.floor(STANDOFF_COOLDOWN_MS * cdScale))
                                return true, res
                            end
                        end

                        local firearmA = findFirearmFor(a)
                        local wariness = Beats.ComputeEncounterWariness(a, b, {
                            groupSizeA = groupSizeByActor[tostring(a.id)] or 1,
                            groupSizeB = groupSizeByActor[tostring(b.id)] or 1,
                            hasFirearmA = firearmA ~= nil,
                        })
                        if firearmA and wariness >= WARINESS_STANDOFF_THRESHOLD then
                            local admitted = true
                            if Dir and type(Dir.EvaluateCandidate) == "function" then
                                admitted = Dir.EvaluateCandidate({
                                    speaker = a,
                                    scopeKey = "standoff:" .. pKey,
                                    groupKey = "standoff:" .. pKey,
                                    topic = "stranger_standoff",
                                    tier = 2,
                                    urgency = 55,
                                    salience = 72,
                                    saturationWindowMs = 45000,
                                    silenceThreshold = 34,
                                    markOnAdmit = false,
                                    now = now,
                                })
                            end
                            if admitted then
                                local bodyA = liveBodyFor(a)
                                if PNC.CombatStance and type(PNC.CombatStance.Maintain) == "function" then
                                    pcall(PNC.CombatStance.Maintain, a, now)
                                end
                                if bodyA and PNC.Equipment and type(PNC.Equipment.Apply) == "function" then
                                    pcall(PNC.Equipment.Apply, bodyA, a)
                                end
                                local Perf = PNC.ConvoEngine and PNC.ConvoEngine.SpeechPerformance or nil
                                if Perf and type(Perf.Perform) == "function" then
                                    Perf.Perform(a, {
                                        anim = firearmA.kind == "handgun" and "PNC_Anim_AimPistol" or "PNC_Anim_AimRifle",
                                        animDurationMs = 3200,
                                        voice = "shout",
                                        reason = "stranger_standoff_aim",
                                    }, now)
                                end

                                local bIsPlayer = isPlayerActor(b)
                                local act = "ACCEPT"
                                local replyRole, resolveRole = "standoff_reply_comply", "standoff_resolve_peaceful"
                                if not bIsPlayer then
                                    local chosen = Dir and type(Dir.SelectSuggestionForNPC) == "function"
                                        and Dir.SelectSuggestionForNPC(b, a, STANDOFF_FRONTIER, {
                                            now = now,
                                            sceneTension = 65,
                                        }) or STANDOFF_FRONTIER[1]
                                    act = tostring(chosen and chosen.speechAct or "ACCEPT")
                                    replyRole = act == "REFUSE" and "standoff_reply_defiant"
                                        or (act == "CLARIFY" and "standoff_reply_cautious" or "standoff_reply_comply")
                                    resolveRole = act == "REFUSE" and "standoff_resolve_cold"
                                        or (act == "CLARIFY" and "standoff_resolve_tense" or "standoff_resolve_peaceful")
                                    if act == "REFUSE" and findFirearmFor(b) then
                                        local bodyB = liveBodyFor(b)
                                        if PNC.CombatStance and type(PNC.CombatStance.Maintain) == "function" then
                                            pcall(PNC.CombatStance.Maintain, b, now)
                                        end
                                        if bodyB and PNC.Equipment and type(PNC.Equipment.Apply) == "function" then
                                            pcall(PNC.Equipment.Apply, bodyB, b)
                                        end
                                    end
                                end

                                local standoffTokens = {
                                    ["listener.name"] = "stranger",
                                    ["speaker.name"] = firstNameOf(a),
                                    ["claimed.name"] = firstNameOf(b),
                                    ["slot.weapon"] = firearmA.weaponLabel or "gun",
                                }
                                local ok, res
                                if not bIsPlayer and (PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService) then
                                    ok, res = trySubmitSocialEncounter(a, b, {
                                        id = "standoff:" .. pKey .. ":" .. tostring(math.floor(now / 1000)),
                                        motive = "DISPUTE",
                                        priority = 62,
                                        intent = "STRANGER_STANDOFF",
                                        speechAct = "STOP",
                                        subject = "STRANGER_STANDOFF",
                                        topic = "stranger_standoff",
                                        cooldownMs = STANDOFF_COOLDOWN_MS,
                                        modifiers = {
                                            encounterKind = "standoff",
                                            weapon = firearmA.weaponLabel or "gun",
                                            wariness = wariness,
                                        },
                                    }, now)
                                else
                                    ok, res = Beats.Emit("ambient.stranger_standoff", {
                                        anchor = a,
                                        partner = b,
                                        replyAct = act,
                                        replyRole = replyRole,
                                        resolveAct = act == "ACCEPT" and "ACCEPT" or "STOP",
                                        resolveRole = resolveRole,
                                        tokens = standoffTokens,
                                    }, now)
                                end
                                if ok then
                                    markCooldown(pKey, now + math.floor(STANDOFF_COOLDOWN_MS * cdScale))
                                    if bIsPlayer then
                                        pendingEncounters[actorTargetKey(b)] = {
                                            kind = "standoff",
                                            speaker = a,
                                            listener = b,
                                            frontier = STANDOFF_FRONTIER,
                                            tokens = standoffTokens,
                                            createdAt = now,
                                            expiresAt = now + PENDING_ENCOUNTER_TTL_MS,
                                        }
                                    elseif act == "ACCEPT" then
                                        applyEncounterRelationship(a, b, 5, 2, 1, "standoff_deescalated", now)
                                    elseif act == "CLARIFY" then
                                        applyEncounterRelationship(a, b, 2, 0, 0, "standoff_cautious", now)
                                    else
                                        applyEncounterRelationship(a, b, 1, -3, 0, "standoff_friction", now)
                                    end
                                    if Dir and type(Dir.MarkSpoken) == "function" then
                                        Dir.MarkSpoken("standoff:" .. pKey, "stranger_standoff", 2, now, a.id)
                                    end
                                    if audit then
                                        Beats.AuditLog("stranger_standoff", {
                                            "speaker=" .. tostring(a.id),
                                            "partner=" .. tostring(b.id),
                                            string.format("wariness=%.2f", wariness),
                                            "weapon=" .. tostring(firearmA.fullType),
                                            "replyAct=" .. (bIsPlayer and "pending_player" or act),
                                        })
                                    end
                                    return true, res
                                end
                            end
                        elseif isCampedOrHome(a) then
                            -- Territory / camp boundary challenge (actor-agnostic)
                            local bIsPlayer = isPlayerActor(b)
                            local act = "ACCEPT"
                            local replyRole, resolveRole = "territory_reply_peaceful", "territory_resolve_welcome"
                            if not bIsPlayer then
                                local chosen = Dir and type(Dir.SelectSuggestionForNPC) == "function"
                                    and Dir.SelectSuggestionForNPC(b, a, TERRITORY_FRONTIER, { now = now, sceneTension = 35 })
                                    or TERRITORY_FRONTIER[1]
                                act = tostring(chosen and chosen.speechAct or "ACCEPT")
                                replyRole = act == "REFUSE" and "territory_reply_defiant"
                                    or (act == "CLARIFY" and "territory_reply_passing" or "territory_reply_peaceful")
                                resolveRole = act == "REFUSE" and "territory_resolve_cold"
                                    or (act == "CLARIFY" and "territory_resolve_cautious" or "territory_resolve_welcome")
                            end
                            local tTokens = {
                                ["listener.name"] = "stranger",
                                ["speaker.name"] = firstNameOf(a),
                                ["claimed.name"] = firstNameOf(b),
                            }
                            local ok, res = Beats.Emit("ambient.stranger_territory", {
                                anchor = a,
                                partner = b,
                                replyAct = act,
                                replyRole = replyRole,
                                resolveAct = act == "ACCEPT" and "ACCEPT" or "STOP",
                                resolveRole = resolveRole,
                                tokens = tTokens,
                            }, now)
                            if ok then
                                markCooldown(pKey, now + math.floor(STANDOFF_COOLDOWN_MS * cdScale))
                                if bIsPlayer then
                                    pendingEncounters[actorTargetKey(b)] = {
                                        kind = "territory",
                                        speaker = a,
                                        listener = b,
                                        frontier = TERRITORY_FRONTIER,
                                        tokens = tTokens,
                                        createdAt = now,
                                        expiresAt = now + PENDING_ENCOUNTER_TTL_MS,
                                    }
                                elseif act == "ACCEPT" then
                                    applyEncounterRelationship(a, b, 5, 2, 1, "territory_welcomed", now)
                                elseif act == "CLARIFY" then
                                    applyEncounterRelationship(a, b, 2, 0, 0, "territory_passed", now)
                                else
                                    applyEncounterRelationship(a, b, 1, -3, 0, "territory_friction", now)
                                end
                                return true, res
                            end
                        else
                            -- Mercy / micro-aid request when stranger A is visibly hurt/hungry/thirsty
                            local needLabel, needKind = detectStrangerNeed(a)
                            if needLabel then
                                local bIsPlayer = isPlayerActor(b)
                                local act = "ACCEPT"
                                local replyRole, resolveRole = "aid_reply_help", "aid_resolve_grateful"
                                if not bIsPlayer then
                                    local chosen = Dir and type(Dir.SelectSuggestionForNPC) == "function"
                                        and Dir.SelectSuggestionForNPC(b, a, AID_FRONTIER, { now = now, sceneTension = 20 })
                                        or AID_FRONTIER[1]
                                    act = tostring(chosen and chosen.speechAct or "ACCEPT")
                                    replyRole = act == "REFUSE" and "aid_reply_refuse"
                                        or (act == "CLARIFY" and "aid_reply_none" or "aid_reply_help")
                                    resolveRole = act == "REFUSE" and "aid_resolve_bitter"
                                        or (act == "CLARIFY" and "aid_resolve_understand" or "aid_resolve_grateful")
                                end
                                local aidTokens = {
                                    ["listener.name"] = "friend",
                                    ["speaker.name"] = firstNameOf(a),
                                    ["claimed.name"] = firstNameOf(b),
                                    ["slot.need"] = needLabel,
                                }
                                local ok, res
                                if not bIsPlayer and (PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService) then
                                    ok, res = trySubmitSocialEncounter(a, b, {
                                        id = "aid:" .. pKey .. ":" .. tostring(math.floor(now / 1000)),
                                        motive = "REQUEST",
                                        priority = 58,
                                        intent = "REQUEST_AID",
                                        speechAct = "REQUEST",
                                        subject = "STRANGER_AID",
                                        topic = "stranger_aid",
                                        cooldownMs = STANDOFF_COOLDOWN_MS,
                                        modifiers = {
                                            encounterKind = "aid",
                                            need = needLabel,
                                            needKind = needKind,
                                        },
                                    }, now)
                                else
                                    ok, res = Beats.Emit("ambient.stranger_aid", {
                                        anchor = a,
                                        partner = b,
                                        replyAct = act,
                                        replyRole = replyRole,
                                        resolveAct = act == "ACCEPT" and "THANK" or "INFORM",
                                        resolveRole = resolveRole,
                                        tokens = aidTokens,
                                    }, now)
                                end
                                if ok then
                                    markCooldown(pKey, now + math.floor(STANDOFF_COOLDOWN_MS * cdScale))
                                    if bIsPlayer then
                                        pendingEncounters[actorTargetKey(b)] = {
                                            kind = "aid",
                                            speaker = a,
                                            listener = b,
                                            frontier = AID_FRONTIER,
                                            tokens = aidTokens,
                                            createdAt = now,
                                            expiresAt = now + PENDING_ENCOUNTER_TTL_MS,
                                        }
                                    elseif act == "ACCEPT" then
                                        applyEncounterRelationship(a, b, 8, 6, 3, "aid_granted", now)
                                        if (needKind == "hunger" or needKind == "thirst")
                                            and PNC.WorldHourNeeds and type(PNC.WorldHourNeeds.SatisfyPseudoNeed) == "function"
                                        then
                                            PNC.WorldHourNeeds.SatisfyPseudoNeed(a, needKind, 0.55)
                                        end
                                    elseif act == "CLARIFY" then
                                        applyEncounterRelationship(a, b, 2, 1, 0, "aid_unavailable", now)
                                    else
                                        applyEncounterRelationship(a, b, 0, -4, -1, "aid_refused", now)
                                    end
                                    return true, res
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

function Beats.ResetStrangerEncountersRuntime()
    encounterCooldowns, encounterOrder = {}, {}
    for k in pairs(pendingEncounters) do pendingEncounters[k] = nil end
end

local EncDir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
if EncDir and type(EncDir.RegisterTopicAxis) == "function" then
    EncDir.RegisterTopicAxis("stranger_standoff", "caution")
    EncDir.RegisterTopicAxis("stranger_territory", "caution")
    EncDir.RegisterTopicAxis("stranger_aid", "compassion")
    EncDir.RegisterTopicAxis("stranger_reunion", "social")
    EncDir.RegisterTopicAxis("mourning_witness", "compassion")
end

return Beats
