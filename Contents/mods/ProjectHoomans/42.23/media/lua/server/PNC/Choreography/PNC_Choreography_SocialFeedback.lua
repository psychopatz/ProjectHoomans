-- Server-side Puppet Opera social affection feedback & contextual cancel lines.
-- Subscribes once to Authority.CloseListeners["social_interaction_feedback"].
-- Commits real canonical Relationship memories (via ApplyEventMutation),
-- Build 42 CharacterStat survival relief, Feeling stimuli, afterglow lines,
-- 5-bucket cancel reactions, and witness banter via PNC.SocialWitness.
-- Kahlua2-safe Lua 5.1 (<= 320 LOC, zero OnTick loops, RAM-only cooldowns).

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Feeling = require "PsychopatzCore/Actors/PsychopatzFeeling"
local SocialInteractions = require "PsychopatzCore/ConvoEngine/Social/SocialInteractionRegistry"
local SocialCadence = require "PsychopatzCore/ConvoEngine/Social/SocialCadence"
require "PNC/Definitions/Social/SocialAffectionInteractions"
local Witness = require "PNC/Social/PNC_SocialWitnessService"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Opera = PNC.Choreography
local Authority = Opera.Authority or {}
Opera.Authority = Authority

local Feedback = Opera.SocialFeedback or {}
Opera.SocialFeedback = Feedback
Opera.SocialWitness = Witness

Feedback.VERSION = 2
Feedback._playerReliefUntilHours = Feedback._playerReliefUntilHours or {}

local function nowMs(explicit)
    if tonumber(explicit) ~= nil then return tonumber(explicit) end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimeInMillis) == "function" then
        return tonumber(getTimeInMillis()) or 0
    end
    return 0
end

local function worldAgeHours(explicit)
    if tonumber(explicit) ~= nil then return tonumber(explicit) end
    if PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" then
        return tonumber(PNC.Core.NowWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

-- Classifies raw Puppet Opera abort reasons into 5 canonical dialogue buckets.
function Feedback.ClassifyAbortReason(rawReason)
    local r = string.lower(tostring(rawReason or ""))
    if r == "" then return "voluntary_cancel" end
    if r == "player_voluntary_cancel" or r == "user_stop"
        or string.find(r, "voluntary", 1, true) ~= nil
    then
        return "voluntary_cancel"
    end
    if r == "player_attacking" or r == "player_aiming"
        or string.find(r, "aim", 1, true) ~= nil
        or string.find(r, "attack", 1, true) ~= nil
        or string.find(r, "weapon", 1, true) ~= nil
    then
        return "weapon_drawn"
    end
    if string.find(r, "combat", 1, true) ~= nil
        or string.find(r, "danger", 1, true) ~= nil
        or string.find(r, "threat", 1, true) ~= nil
        or string.find(r, "hit_reaction", 1, true) ~= nil
        or string.find(r, "damage", 1, true) ~= nil
        or string.find(r, "bite", 1, true) ~= nil
    then
        return "danger_combat"
    end
    if string.find(r, "blocked", 1, true) ~= nil
        or string.find(r, "anchor", 1, true) ~= nil
        or string.find(r, "out_of_range", 1, true) ~= nil
        or string.find(r, "timeout", 1, true) ~= nil
        or string.find(r, "movement_failed", 1, true) ~= nil
        or string.find(r, "space", 1, true) ~= nil
    then
        return "cramped_blocked"
    end
    return "distracted_busy"
end

local function resolveInteractionForBlueprint(bpID)
    local id = string.lower(tostring(bpID or ""))
    if id == "" then return nil end
    if string.find(id, "kiss_forehead", 1, true) ~= nil then
        return SocialInteractions.Get("social.kiss_forehead")
    end
    if string.find(id, "social.kiss", 1, true) ~= nil then
        return SocialInteractions.Get("social.kiss")
    end
    if string.find(id, "social.hug", 1, true) ~= nil then
        return SocialInteractions.Get("social.hug")
    end
    return nil
end

local function extractSessionParticipants(session)
    local npcs = {}
    local seen = {}
    local player = session and session.ownerPlayer or nil
    local reg = PNC.Registry
    for _, actor in pairs(type(session) == "table" and session.actors or {}) do
        if type(actor) == "table" and actor.kind == "nearby_live_npc" then
            local lookupId = actor.npcID or actor.bindingID
            local rec = actor.record
                or (lookupId and reg and type(reg.Get) == "function" and reg.Get(lookupId))
                or nil
            if rec and rec.id and not seen[tostring(rec.id)] then
                seen[tostring(rec.id)] = true
                npcs[#npcs + 1] = rec
            end
        end
    end
    return npcs, player
end

local function resolvePlayerKey(player)
    if player and PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" then
        local key = PNC.PlayerCharacters.GetEntityKey(player)
        if type(key) == "string" and key ~= "" then return key end
    end
    if player and PNC.EntityRef and type(PNC.EntityRef.ForPlayerIdentity) == "function" then
        local acc = (player.getUsername and player:getUsername()) or "local"
        local uid = (player.getOnlineID and tostring(player:getOnlineID())) or "0"
        local key = PNC.EntityRef.ForPlayerIdentity(acc, uid)
        if type(key) == "string" and key ~= "" then return key end
    end
    return "player:local"
end

-- Build 42 CharacterStat.STRESS / CharacterStat.PANIC player relief with safe fallback.
local function applyPlayerRelief(player, playerKey, reliefSpec, nowHours)
    if not player or type(reliefSpec) ~= "table" then return false end
    local untilH = tonumber(Feedback._playerReliefUntilHours[playerKey]) or 0
    if nowHours < untilH then return false end
    local applied = false
    local stats = player.getStats and player:getStats() or nil
    if stats then
        if tonumber(reliefSpec.stress) then
            local delta = tonumber(reliefSpec.stress)
            if stats.get and stats.set and CharacterStat and CharacterStat.STRESS then
                local cur = tonumber(stats:get(CharacterStat.STRESS)) or 0
                stats:set(CharacterStat.STRESS, math.max(0, cur + delta))
                applied = true
            elseif stats.getStress and stats.setStress then
                local cur = tonumber(stats:getStress()) or 0
                stats:setStress(math.max(0, cur + delta))
                applied = true
            end
        end
        if tonumber(reliefSpec.panic) then
            local delta = tonumber(reliefSpec.panic)
            if stats.get and stats.set and CharacterStat and CharacterStat.PANIC then
                local cur = tonumber(stats:get(CharacterStat.PANIC)) or 0
                stats:set(CharacterStat.PANIC, math.max(0, cur + delta))
                applied = true
            elseif stats.getPanic and stats.setPanic then
                local cur = tonumber(stats:getPanic()) or 0
                stats:setPanic(math.max(0, cur + delta))
                applied = true
            end
        end
    end
    local bd = player.getBodyDamage and player:getBodyDamage() or nil
    if bd and tonumber(reliefSpec.unhappiness) and bd.getUnhappynessLevel and bd.setUnhappynessLevel then
        local cur = tonumber(bd:getUnhappynessLevel()) or 0
        bd:setUnhappynessLevel(math.max(0, cur + tonumber(reliefSpec.unhappiness)))
        applied = true
    end
    if applied then
        if player.getMoodles then
            local moodles = player:getMoodles()
            if moodles and moodles.Update then moodles:Update() end
        end
        local cd = tonumber(reliefSpec.cooldownHours) or 3.0
        Feedback._playerReliefUntilHours[playerKey] = nowHours + cd
    end
    return applied
end

-- Builds a complete canonical mutation matching PNC_RelationshipService_EventMutation_Apply.
function Feedback.BuildAffectionMutation(eventID, targetKey, def, wh, overrides)
    overrides = type(overrides) == "table" and overrides or {}
    local memDef = type(def) == "table" and type(def.memory) == "table" and def.memory or {}
    local memType = tostring(overrides.memoryType or memDef.type or "affection_hug")
    local appDelta = tonumber(overrides.approvalDelta ~= nil and overrides.approvalDelta or memDef.approval) or 3
    local respDelta = tonumber(overrides.respectDelta ~= nil and overrides.respectDelta or memDef.respect) or 1
    local famDelta = tonumber(overrides.familiarityDelta ~= nil and overrides.familiarityDelta or memDef.familiarity) or 2
    local moraleDelta = tonumber(overrides.moraleDelta ~= nil and overrides.moraleDelta or memDef.morale) or 3
    local satMax = tonumber(overrides.saturationMax or memDef.saturationMax) or 25
    local decay = tonumber(overrides.decayPerDay or memDef.decayPerDay) or 0.12
    local curSatApp = tonumber(overrides.currentSaturationApproval) or 0
    local nextSatApp = math.min(satMax, curSatApp + math.max(0, appDelta))
    if appDelta > 0 and curSatApp >= satMax then
        appDelta = 0
    end
    return {
        eventID = tostring(eventID),
        interactionType = memType,
        worldAgeHours = wh,
        familiarityDelta = famDelta,
        moraleDelta = moraleDelta,
        saturationType = memType,
        saturation = {
            approval = nextSatApp,
            respect = tonumber(overrides.currentSaturationRespect) or 0,
        },
        memory = {
            id = "mem:" .. tostring(eventID),
            type = memType,
            aboutKey = tostring(targetKey),
            createdAt = wh,
            lastEvaluatedAt = wh,
            approvalEffect = appDelta,
            respectEffect = respDelta,
            strength = 1.0,
            decayPerDay = decay,
            permanent = false,
            retentionClass = tostring(memDef.retentionClass or "MEDIUM"),
            shareable = memDef.shareable == true,
            knowledgeSource = "experienced",
            tags = {
                social_affection = true,
                interaction = tostring(type(def) == "table" and def.id or memType),
            },
        },
    }
end

local function speakLine(speakerRec, poolID, ctx, opts)
    if type(speakerRec) ~= "table" or speakerRec.alive == false then return nil end
    local line = Dialogue.Select(poolID, ctx, nil, tostring(poolID) .. ":" .. tostring(speakerRec.id) .. ":" .. tostring(opts.now or 0))
    if type(line) ~= "string" or line == "" then return nil end
    local transport = opts.transport or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport) or nil
    if transport and type(transport.Deliver) == "function" then
        transport.Deliver(speakerRec, opts.now or nowMs(), {
            eventType = opts.eventType or "social_affection_feedback",
            eventRef = tostring(opts.eventRef or ("aff_fb:" .. tostring(speakerRec.id))),
            act = "REACT",
            topic = tostring(opts.topic or "affection"),
            text = line,
            poolID = poolID,
            lane = "beat",
            priority = 38,
            witnessRadius = 18,
            ttlMs = 4500,
        })
    end
    return line
end

function Feedback.HandleSessionClosed(session, finalPhase, reason, _errorText, opts)
    opts = type(opts) == "table" and opts or {}
    if type(session) ~= "table" then return false, "invalid_session" end
    local def = resolveInteractionForBlueprint(session.blueprintId)
    if not def then return false, "not_social_affection" end

    local npcs, player = extractSessionParticipants(session)
    local primaryNPC = npcs[1]
    if not primaryNPC then return false, "no_npc_participant" end
    local partnerNPC = npcs[2]
    local targetKey = player and resolvePlayerKey(player)
        or (partnerNPC and ("npc:" .. tostring(partnerNPC.id)) or "player:local")

    local now = nowMs(opts.now)
    local wh = worldAgeHours(opts.worldAgeHours)
    local phaseLower = string.lower(tostring(finalPhase or ""))

    local bond = nil
    local rels = PNC.Relationships
    if rels and PNC.RelationshipTypes ~= nil and type(rels.GetDurableBond) == "function" then
        bond = rels.GetDurableBond(primaryNPC.id, targetKey)
    end
    if type(bond) ~= "table" and primaryNPC.social and primaryNPC.social.relationships then
        local st = primaryNPC.social.relationships[targetKey]
        bond = type(st) == "table" and st.bond or nil
    end
    local bondClass = (type(bond) == "table" and bond.class) or "none"
    local bondKind = (type(bond) == "table" and bond.kind) or nil

    if phaseLower == "completed" then
        local cad = SocialCadence.Evaluate(targetKey, tostring(primaryNPC.id), def.category or "affection", {
            worldAgeHours = wh,
            bondClass = bondClass,
            bondKind = bondKind,
        })
        local memoryCommitted = false
        if cad.stage == "genuine" then
            if type(def.memory) == "table" and rels and type(rels.ApplyEventMutation) == "function" then
                local existingRel = PNC.RelationshipTypes ~= nil and type(rels.Get) == "function"
                    and rels.Get(primaryNPC.id, targetKey) or nil
                local memType = def.memory.type or "affection_hug"
                local curSat = existingRel and existingRel.saturation and existingRel.saturation[memType] or nil
                local mut = Feedback.BuildAffectionMutation("aff:" .. tostring(session.sessionId or now), targetKey, def, wh, {
                    currentSaturationApproval = curSat and curSat.approval or 0,
                    currentSaturationRespect = curSat and curSat.respect or 0,
                })
                local okMut = rels.ApplyEventMutation(primaryNPC.id, targetKey, mut)
                memoryCommitted = okMut == true
                if partnerNPC then
                    local recMut = Feedback.BuildAffectionMutation("aff_rec:" .. tostring(session.sessionId or now), "npc:" .. tostring(primaryNPC.id), def, wh)
                    rels.ApplyEventMutation(partnerNPC.id, "npc:" .. tostring(primaryNPC.id), recMut)
                end
            end
            if player and type(def.playerRelief) == "table" then
                applyPlayerRelief(player, targetKey, def.playerRelief, wh)
            end
        end
        SocialCadence.Record(targetKey, tostring(primaryNPC.id), def.category or "affection", wh, 2.0)

        local isKiss = def.id == "social.kiss"
        Feeling.RecordStimulus(primaryNPC, targetKey, {
            feeling = isKiss and "flirty" or "happy",
            intensity = "moderate",
            secondaryFeeling = isKiss and "happy" or "grateful",
            reason = "choreography_completed:" .. tostring(def.id),
            worldAgeHours = wh,
        })

        local afterLine = speakLine(primaryNPC, (def.pools and def.pools.afterglow) or "social.affection.afterglow", {
            actorID = tostring(primaryNPC.id),
            bondClass = bondClass,
            bondKind = bondKind,
            feeling = isKiss and "flirty" or "happy",
        }, {
            now = now,
            transport = opts.transport,
            eventType = "social_affection_afterglow",
            eventRef = "aff_after:" .. tostring(session.sessionId or now),
            topic = def.id,
        })

        local witOk, witId, witLine = Witness.NotifyAffectionCompleted(
            tostring(primaryNPC.id),
            partnerNPC and tostring(partnerNPC.id) or targetKey,
            def.id,
            {
                now = now,
                candidates = opts.witnessCandidates,
                force = opts.forceWitness == true,
                roll = opts.witnessRoll,
                transport = opts.transport,
                x = primaryNPC.x,
                y = primaryNPC.y,
            }
        )
        return true, "completed", {
            afterglowLine = afterLine,
            cadenceStage = cad.stage,
            memoryCommitted = memoryCommitted,
            witnessTriggered = witOk == true,
            witnessId = witId,
            witnessLine = witLine,
        }
    end

    if phaseLower == "aborted" then
        local bucket = Feedback.ClassifyAbortReason(reason)
        local cancelLine = speakLine(primaryNPC, (def.pools and def.pools.cancelled) or "social.affection.cancelled", {
            actorID = tostring(primaryNPC.id),
            bondClass = bondClass,
            bondKind = bondKind,
            cancelReason = bucket,
        }, {
            now = now,
            transport = opts.transport,
            eventType = "social_affection_cancelled",
            eventRef = "aff_cancel:" .. tostring(session.sessionId or now),
            topic = bucket,
        })
        return true, "aborted", {
            cancelBucket = bucket,
            cancelLine = cancelLine,
        }
    end

    return false, "ignored_phase"
end

function Feedback.Reset()
    Feedback._playerReliefUntilHours = {}
    if Opera.SocialAutonomous and type(Opera.SocialAutonomous.Reset) == "function" then
        Opera.SocialAutonomous.Reset()
    end
    Witness.ResetAffectionWitness()
end

if type(Authority.RegisterCloseListener) == "function" then
    Authority.RegisterCloseListener("social_interaction_feedback", Feedback.HandleSessionClosed)
else
    Authority.CloseListeners = Authority.CloseListeners or {}
    Authority.CloseListeners["social_interaction_feedback"] = Feedback.HandleSessionClosed
end

return Feedback
