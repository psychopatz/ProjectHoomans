if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.CombatTargetCalloutsInternal = PNC.ConvoEngine.CombatTargetCalloutsInternal or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local S = PNC.ConvoEngine.CombatTargetCallouts or {}
local I = PNC.ConvoEngine.CombatTargetCalloutsInternal
PNC.ConvoEngine.CombatTargetCallouts = S

S.VERSION = 2
S.FAMILY = "combat_target_acquired"
S.COOLDOWN_MS = 5000
S.WITNESS_RADIUS = tonumber(PNC.Const and PNC.Const.ZOMBIE_TARGET_RADIUS) or 12

require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Medical"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Stamina"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_Tactics"
require "PNC/ConvoEngine/PNC_SemanticCombatTargetCallouts_TargetHelpers"

local Common, Core = PNC.BehaviorCommon, PNC.Core
local Projection = PNC.TacticalSpatialProjection or require "PNC/Core/Spatial/PNC_TacticalSpatialProjection"
local Language = PNC.ConvoEngine.TacticalSpatialLanguage or require "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"
local Profile = PNC.ConvoEngine.CombatReactionProfile or require "PNC/ConvoEngine/PNC_SemanticCombatReactionProfile"

local VALID_KINDS = { zombie = true, npc = true, player = true, foreign_npc = true }
local BREACH_TEAM_COOLDOWN_MS = 12000
local MAX_BREACH_COOLDOWN_KEYS = 64
local breachTeamAt = {}
local breachTeamOrder = {}

local function finite(v) return S.Finite(v) end

local function rememberBreachTeam(key, untilAt)
    if breachTeamAt[key] == nil then
        while #breachTeamOrder >= MAX_BREACH_COOLDOWN_KEYS do
            local old = table.remove(breachTeamOrder, 1)
            if old ~= nil then breachTeamAt[old] = nil end
        end
        breachTeamOrder[#breachTeamOrder + 1] = key
    end
    breachTeamAt[key] = untilAt
end

local function turnSpeakerToward(record, tx, ty, now)
    if type(record) ~= "table" or tx == nil or ty == nil then return end
    local ax, ay = tonumber(record.x) or tx, tonumber(record.y) or ty
    local dx, dy = tx - ax, ty - ay
    local len = math.sqrt((dx * dx) + (dy * dy))
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    if len > 0.05 then
        record.runtime.facingDirX, record.runtime.facingDirY = dx / len, dy / len
    end
    local sec = PNC and PNC.SecondaryChannel or nil
    if not sec then return end
    if type(sec.SetAlertLevel) == "function" then sec.SetAlertLevel(record, "tense") end
    if type(sec.RequestGaze) == "function" then sec.RequestGaze(record, tx, ty, 3200, now) end
    if record.runtime.target == nil and PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function"
        and type(sec.ApplyGazeToBody) == "function"
    then
        local body = PNC.Registry.GetLiveZombie(record.id)
        if body and (not body.isDead or not body:isDead()) then
            sec.ApplyGazeToBody(body, tx, ty)
        end
    end
end

local function resolveSpatialCalloutRole(desc, hasLocation)
    if type(desc) ~= "table" then return nil, false end
    local portal = tostring(desc.roomPortal or "")
    if desc.isBarricaded == true or portal == "barricade" then
        return "barricade_breach", true
    end
    if portal == "door" then return "door_breach", true end
    if portal == "window" then return "window_breach", true end
    if desc.enemyPosture == "crawler" then return "crawler", false end
    local count = tonumber(desc.enemyCount) or 1
    local confinedOrPoi = desc.isIndoors == true or desc.isRoomPOI == true
        or (type(desc.buildingName) == "string" and desc.buildingName ~= "")
        or (type(desc.roomName) == "string" and desc.roomName ~= "")
    if count >= 12 or (count >= 8 and confinedOrPoi) then
        return "horde_spotted", false
    end
    if hasLocation then return "spatial_contact", false end
    return nil, false
end

local HORDE_TACTICAL_OFFERS = {
    "semantic.combat.horde.choice.avoid",
    "semantic.combat.horde.choice.hold",
    "semantic.combat.horde.choice.engage",
}
local BREACH_TACTICAL_OFFERS = {
    "semantic.combat.breach.choice.hold",
    "semantic.combat.breach.choice.fallback",
}

local function isCompanionForPrompt(record)
    if type(record) ~= "table" then return false end
    if record.recruited == true or tostring(record.role or "") == "companion" then
        return true
    end
    if record.ownerOnlineID ~= nil or (type(record.ownerUsername) == "string" and record.ownerUsername ~= "") then
        return true
    end
    local ord = type(record.orderSpec) == "table" and record.orderSpec or nil
    if ord and (ord.ownerOnlineID ~= nil or (type(ord.ownerUsername) == "string" and ord.ownerUsername ~= "")) then
        return true
    end
    return false
end

local function publishHordeIntelToWorldKnowledge(locMemo, desc)
    if type(locMemo) ~= "string" or locMemo == "" or type(desc) ~= "table" then return end
    local count = tonumber(desc.enemyCount) or 1
    if count < 12 then return end
    if not (desc.isRoomPOI == true or (type(desc.buildingName) == "string" and desc.buildingName ~= "")
        or (type(desc.roomName) == "string" and desc.roomName ~= ""))
    then
        return
    end
    local wk = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if wk and type(wk.RecordSpatialHordeIntel) == "function" then
        wk.RecordSpatialHordeIntel({
            locationLabel = locMemo,
            count = count,
            producer = "pnc_spatial_callout",
            provenance = "witnessed",
        })
    end
end

local function rememberSpatialThreat(record, loc, desc, role, now)
    if type(record) ~= "table" or type(loc) ~= "string" or loc == "" then return end
    record.runtime = type(record.runtime) == "table" and record.runtime or {}
    local isBreach = role == "door_breach" or role == "window_breach" or role == "barricade_breach"
    local count = math.max(1, math.floor(tonumber(desc and desc.enemyCount) or 1))
    record.runtime.lastSpatialThreat = {
        location = loc,
        count = count,
        kind = tostring((desc and (desc.semanticClass or desc.enemyType)) or "zombie"),
        portal = desc and desc.roomPortal or nil,
        isBreach = isBreach,
        isHorde = role == "horde_spotted" or count >= 12,
        at = tonumber(now) or 0,
    }
end

function S.OnTargetChanged(event, record)
    if type(event) ~= "table" or type(record) ~= "table" then return false, "target_event_invalid" end
    if (type(record.fleeState) == "table" and record.fleeState.active == true)
        or (record.health and record.health.state == "incapacitated")
    then
        return false, "speaker_fleeing_or_downed"
    end
    local target = event.target
    local kind = tostring(type(target) == "table" and target.kind or "")
    if type(target) ~= "table" or not VALID_KINDS[kind] then return false, "target_kind_unsupported" end

    local core = (PNC and PNC.Core) or Core
    local now = finite(event.at) or (core and type(core.Now) == "function" and finite(core.Now())) or 0
    local perc = PNC and PNC.Perception or nil
    local wr = nil
    if target.viaAllyWarning ~= true and tostring(event.source or "") ~= "ally_threat_warning"
        and perc and type(perc.PublishAllyThreatWarning) == "function"
    then
        wr = perc.PublishAllyThreatWarning(record, target, {
            at = now, hopDepth = 0, ignoreCooldown = event.ignoreWarningCooldown == true,
        })
    end
    local ref = I.TargetEventID(event, record, target)
    if I.CountThreatsOnActor and S.TryEmitSwarmHelpCall
        and I.CountThreatsOnActor(record, false, now) >= 3
    then
        if S.TryEmitSwarmHelpCall(record, wr and wr.descriptor or nil, now, ref) then
            return true, { eventRef = ref, swarmHelp = true, warning = wr }
        end
        return false, "speaker_swarmed_cooldown"
    end
    if wr and wr.emitted == false and wr.reason == "skirmish_active" and S.HandleSkirmishActive then
        return S.HandleSkirmishActive(record, wr, now, ref)
    end

    local x, y, z, source = I.TargetPoint(target, wr)
    if not x and not (wr and wr.emitted) then return false, "target_position_unavailable" end
    local tCls = (kind == "zombie" or tostring(target.threatClass or "") == "zombie") and "zombie" or "human_hostile"
    local tid = target.id or target.zombieId or target.actorId or target.onlineID
    local spatial, spatialReason, pres, textReason, mode, modeReason, text
    if x then
        spatial, spatialReason = Projection.Project(record, {
            kind = tCls, id = tid, x = x, y = y, z = z, observedAt = now, positionSource = source,
        }, { now = now, sameAreaThreshold = 0.5, maxThreatAgeMs = 2000 })
    end

    local evType = (tCls == "zombie") and "combat_zombie_acquired" or "combat_hostile_acquired"
    local spID = "semantic.combat." .. ((tCls == "zombie") and "zombie_acquired" or "hostile_acquired")
    local pCls, ctx = "TACTICAL_BARK", nil
    local desc = wr and wr.descriptor or nil
    if not desc and perc and type(perc.NormalizeThreatDescriptor) == "function" then
        desc = perc.NormalizeThreatDescriptor(target, now)
    end
    local canRichCallout = desc ~= nil
        and ((wr and wr.emitted == true) or (not wr or wr.reason == "no_eligible_allies"))
    local spatialRole, spatialToks, promptOfferIDs = nil, nil, nil
    if canRichCallout then
        local tone = S.ResolveAllyWarnTone(record, nil)
        local listeners = {}
        local notified = type(wr and wr.notified) == "table" and wr.notified or {}
        for i = 1, #notified do
            local ally = type(notified[i]) == "table" and notified[i].record or nil
            if type(ally) == "table" and ally.alive ~= false then
                listeners[#listeners + 1] = ally
            end
        end
        local audSvc = PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
        local aud = audSvc and type(audSvc.Resolve) == "function"
            and audSvc.Resolve(record, listeners, {
                includeNearbyPlayer = true,
                requireAlly = true,
                playerRadius = math.max(18, S.WITNESS_RADIUS or 12),
                targetCount = desc and desc.enemyCount or 1,
            }) or nil
        if (wr and wr.emitted == true) or (aud and aud.includesPlayer == true) or #listeners > 0 then
            local livePlayer = (aud and aud.player)
                or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                or (aud and aud.includesPlayer and { id = "player", name = aud.playerName, isPlayer = true })
                or nil
            local firstAlly = listeners[1] or livePlayer
            local prelimRole, isBreachRole = resolveSpatialCalloutRole(desc, false)
            local prevThreat = type(record.runtime) == "table" and record.runtime.lastSpatialThreat or nil
            local isBreachBroken = false
            if not isBreachRole and tCls == "zombie" and type(prevThreat) == "table"
                and prevThreat.isBreach == true and (now - (tonumber(prevThreat.at) or 0)) <= 18000
            then
                local dxB = (tonumber(x) or tonumber(record.x) or 0) - (tonumber(record.x) or 0)
                local dyB = (tonumber(y) or tonumber(record.y) or 0) - (tonumber(record.y) or 0)
                if (dxB * dxB + dyB * dyB) <= 49 then
                    isBreachBroken = true
                    prevThreat.isBreach = false
                end
            end
            local toks = S.BuildRichSpeechTokens and S.BuildRichSpeechTokens(record, firstAlly, desc, now, tone, {
                spatial = spatial,
                audience = aud,
                forBreach = isBreachRole,
            }) or nil
            if isBreachBroken and toks and (not toks["scene.location"] or toks["scene.location"] == "" or toks["scene.location"] == "nearby")
                and type(prevThreat.location) == "string" and prevThreat.location ~= ""
            then
                toks["scene.location"] = prevThreat.location
            end
            local locText = toks and type(toks["scene.location"]) == "string" and toks["scene.location"] or ""
            spatialRole = isBreachBroken and "breach_broken"
                or prelimRole
                or resolveSpatialCalloutRole(desc, locText ~= "" and locText ~= "nearby")
            spatialToks = toks
            local extra = {}
            if spatialRole then extra.replyRole = spatialRole end
            if aud and type(aud.context) == "table" then
                extra.context = aud.context
            end
            local rich, rRes = S.ResolveSemanticLine(record, "combat_ally_warn_callout", "WARN", tCls, ref, nil, toks, extra)
            if rich then
                text, evType = rich, "combat_ally_warn_callout"
                spID = rRes and rRes.realizationID or "semantic.combat.ally_warn.callout"
                pCls = rRes and rRes.presentationClass or "BARK"
                if spatialRole == "horde_spotted" and tCls == "zombie" and isCompanionForPrompt(record) then
                    promptOfferIDs = HORDE_TACTICAL_OFFERS
                    pCls = "TACTICAL_PROMPT"
                end
            end
        end
    end
    if not text and spatial then
        local prof = Profile.Build(record, "", { role = "witness", actorKind = "npc", inCombat = true })
        mode, modeReason = Language.SelectMode(record, prof, spatial)
        spatial.presentationMode, spatial.presentationReason = mode, modeReason
        text, textReason, pres = Language.Decorate("", tCls, spatial, mode)
    end

    local tauntEmitted = I.TryEmitHostilePlayerTaunt(record, target, kind, core, now)
    if pres or (canRichCallout and text) then
        ctx = {
            eventType = evType, eventRef = ref, threadID = ref, targetKind = tCls, targetRef = tostring(tid or ""),
            tacticalSpatial = spatial, tacticalPresentationMode = mode, tacticalPresentationReason = modeReason,
            tacticalSpatialPresentation = pres, presentationClass = pCls, transient = true,
        }
    elseif tauntEmitted then
        if wr and wr.emitted == true then S.EnqueueAllyReplies(record, wr, now, ref) end
        return true, { eventRef = ref, tauntEmitted = true, sent = 1, warning = wr }
    else
        return false, textReason or spatialReason
    end

    local net = PNC and PNC.Network or nil
    local hasNet = core and type(core.ForEachPlayer) == "function" and net and type(net.SendConversationRelationshipForNPC) == "function"
    if not hasNet and not (wr and wr.emitted == true) then return false, "presentation_transport_unavailable" end

    local underDirectAttack = I.CountThreatsOnActor and (I.CountThreatsOnActor(record, false, now) or 0) > 0
    local stealthHordeWhisper = (spatialRole == "horde_spotted" and not underDirectAttack)
    local sent = (not tauntEmitted and hasNet and text) and S.DeliverBark(record, now, {
        eventType = evType, speechEventID = spID, act = "WARN", family = S.FAMILY, threadID = ref,
        eventRef = ref, text = text, priority = 62, priorityHoldMs = 700, ttlMs = 9000,
        acousticClass = stealthHordeWhisper and "whisper" or nil,
        witnessRadius = stealthHordeWhisper and 10 or nil,
        offerIDs = promptOfferIDs,
        responsePlanID = promptOfferIDs and "semantic.combat.horde.prompt" or nil,
        factRefs = promptOfferIDs and { ref } or nil,
        observerOnly = promptOfferIDs and false or nil,
        recipientKind = promptOfferIDs and "player" or nil,
        presentationClass = pCls, context = ctx, tacticalSpatial = spatial, tacticalPresentation = pres,
    }) or (tauntEmitted and 1 or 0)
    if sent > 0 and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats
        and type(PNC.ConvoEngine.DialogueBeats.NotifyExternalSpeech) == "function"
    then
        PNC.ConvoEngine.DialogueBeats.NotifyExternalSpeech(now, 1500, record.x, record.y)
    end

    if sent > 0 or (wr and wr.emitted == true) then
        if x and y then turnSpeakerToward(record, x, y, now) end
        local locMemo = spatialToks and spatialToks["scene.location"] or nil
        if locMemo and locMemo ~= "" and locMemo ~= "nearby" then
            rememberSpatialThreat(record, locMemo, desc, spatialRole, now)
            if spatialRole == "horde_spotted" then
                publishHordeIntelToWorldKnowledge(locMemo, desc)
            end
        end
    end
    local sec = PNC and PNC.SecondaryChannel or nil
    if sec and type(sec.RequestBark) == "function" and (sent > 0 or (wr and wr.emitted == true)) then
        sec.RequestBark(record, stealthHordeWhisper and "bark.whisper_check" or "bark.alert_hey", now)
    end
    if wr and wr.emitted == true then
        if spatialRole == "horde_spotted" and wr.notified and wr.notified[1] and wr.notified[1].record and S.EnqueueCustomReply then
            S.EnqueueCustomReply({
                speaker = wr.notified[1].record, addressee = record, desc = desc,
                role = "horde_reply", eventType = "combat_ally_warn_reply_defensive",
                now = now, delayMs = 600, eventRef = ref .. ":h_reply", threadID = ref,
            })
        else
            S.EnqueueAllyReplies(record, wr, now, ref)
        end
    end
    local injTriggered = false
    if not tauntEmitted and sent == 0 and (not wr or wr.emitted ~= true)
        and type(S.OnFightingWhileInjured) == "function"
    then
        local okInj = S.OnFightingWhileInjured(record, target, now, { threadID = ref })
        if okInj then injTriggered = true end
    end
    local emitted = sent > 0 or injTriggered or (wr and wr.emitted == true)
    return emitted, emitted and { eventRef = ref, spatial = spatial, presentation = pres, sent = sent, warning = wr } or "no_audience"
end

-- Event-driven door/window/barricade pounding callout (agnostic across ALL live NPCs:
-- companions, settlers, guards, strangers, bandits; works even out of combat & through closed doors).
function S.OnBarrierThump(listeners, thumpInfo, now)
    if type(listeners) ~= "table" or #listeners == 0 or type(thumpInfo) ~= "table" then
        return false, "invalid_barrier_thump"
    end
    local core = (PNC and PNC.Core) or Core
    now = finite(now) or (core and type(core.Now) == "function" and finite(core.Now())) or 0
    local tx, ty, tz = tonumber(thumpInfo.x), tonumber(thumpInfo.y), tonumber(thumpInfo.z) or 0
    if not tx or not ty then return false, "thump_position_unavailable" end

    local speaker, bestDistSq = nil, nil
    for i = 1, #listeners do
        local rec = listeners[i]
        if type(rec) == "table" and rec.alive ~= false and rec.id ~= nil
            and not (type(rec.fleeState) == "table" and rec.fleeState.active == true)
            and not (type(rec.health) == "table" and rec.health.state == "incapacitated")
            and rec.x ~= nil and rec.y ~= nil
        then
            local dx, dy = (tonumber(rec.x) or 0) - tx, (tonumber(rec.y) or 0) - ty
            local dSq = dx * dx + dy * dy
            if bestDistSq == nil or dSq < bestDistSq then
                speaker, bestDistSq = rec, dSq
            end
        end
    end
    if not speaker then return false, "no_eligible_speaker" end

    local perc = PNC and PNC.Perception or nil
    local teamKey = perc and type(perc.GetTeamKey) == "function"
        and perc.GetTeamKey(speaker) or ("actor:" .. tostring(speaker.id))
    local nextTeamAt = tonumber(breachTeamAt[teamKey]) or 0
    if now < nextTeamAt then return false, "breach_team_cooldown" end

    local desc = {
        kind = "zombie",
        semanticClass = "zombie",
        enemyType = "zombie",
        enemyCount = math.max(1, math.floor(tonumber(thumpInfo.enemyCount) or 1)),
        x = tx, y = ty, z = tz,
        roomName = thumpInfo.roomName,
        buildingName = thumpInfo.buildingName,
        building = thumpInfo.building,
        roomPortal = tostring(thumpInfo.portal or "door"),
        isBarricaded = thumpInfo.isBarricaded == true,
        isIndoors = thumpInfo.isIndoors,
    }
    local role = resolveSpatialCalloutRole(desc, true) or "door_breach"
    local ref = "barrier-thump:" .. tostring(speaker.id) .. ":"
        .. tostring(math.floor(tx)) .. ":" .. tostring(math.floor(ty)) .. ":" .. tostring(math.floor(now))
    local tone = S.ResolveAllyWarnTone(speaker, nil)

    local peers = {}
    for i = 1, #listeners do
        local other = listeners[i]
        if other ~= speaker and type(other) == "table" and other.alive ~= false then
            peers[#peers + 1] = other
            if #peers >= 3 then break end
        end
    end
    local audSvc = PNC.ConvoEngine and PNC.ConvoEngine.AudienceContext or nil
    local aud = audSvc and type(audSvc.Resolve) == "function"
        and audSvc.Resolve(speaker, peers, {
            includeNearbyPlayer = true,
            requireAlly = false,
            playerRadius = math.max(18, S.WITNESS_RADIUS or 12),
            targetCount = desc.enemyCount,
        }) or nil
    local livePlayer = (aud and aud.player)
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (aud and aud.includesPlayer and { id = "player", name = aud.playerName, isPlayer = true })
        or nil
    local firstAddr = peers[1] or livePlayer
    local toks = S.BuildRichSpeechTokens and S.BuildRichSpeechTokens(speaker, firstAddr, desc, now, tone, {
        audience = aud,
        forBreach = true,
    }) or nil
    local extra = { replyRole = role, inCombat = false }
    if aud and type(aud.context) == "table" then extra.context = aud.context end
    local text, rRes = S.ResolveSemanticLine(speaker, "combat_ally_warn_callout", "WARN", "zombie", ref, nil, toks, extra)
    if not text then return false, "breach_realization_unavailable" end

    turnSpeakerToward(speaker, tx, ty, now)
    local locMemo = toks and toks["scene.location"] or nil
    if locMemo and locMemo ~= "" then
        rememberSpatialThreat(speaker, locMemo, desc, role, now)
    end
    for i = 1, #peers do
        turnSpeakerToward(peers[i], tx, ty, now)
        if locMemo and locMemo ~= "" then
            rememberSpatialThreat(peers[i], locMemo, desc, role, now)
        end
    end

    local breachOfferIDs = isCompanionForPrompt(speaker) and BREACH_TACTICAL_OFFERS or nil
    local breachPres = breachOfferIDs and "TACTICAL_PROMPT" or (rRes and rRes.presentationClass or "BARK")
    local sent = S.DeliverBark(speaker, now, {
        eventType = "combat_ally_warn_callout",
        speechEventID = rRes and rRes.realizationID or ("semantic.combat." .. role),
        act = "WARN",
        family = "combat_barrier_thump",
        cooldownMs = 8000,
        familyCooldownMs = 8000,
        threadID = ref,
        eventRef = ref,
        text = text,
        priority = 66,
        priorityHoldMs = 700,
        ttlMs = 9000,
        offerIDs = breachOfferIDs,
        responsePlanID = breachOfferIDs and "semantic.combat.breach.prompt" or nil,
        factRefs = breachOfferIDs and { ref } or nil,
        observerOnly = breachOfferIDs and false or nil,
        recipientKind = breachOfferIDs and "player" or nil,
        presentationClass = breachPres,
        context = {
            eventType = "combat_ally_warn_callout",
            eventRef = ref,
            threadID = ref,
            targetKind = "zombie",
            portal = desc.roomPortal,
            locationLabel = locMemo,
            offerIDs = breachOfferIDs,
            presentationClass = breachPres,
            transient = true,
        },
    })
    rememberBreachTeam(teamKey, now + BREACH_TEAM_COOLDOWN_MS)
    local sec = PNC and PNC.SecondaryChannel or nil
    if sec and type(sec.RequestBark) == "function" then
        sec.RequestBark(speaker, "bark.alert_hey", now)
    end
    if peers[1] and S.EnqueueCustomReply then
        S.EnqueueCustomReply({
            speaker = peers[1], addressee = speaker, desc = desc,
            role = "breach_reply", eventType = "combat_ally_warn_reply_defensive",
            now = now, delayMs = 650, eventRef = ref .. ":br_reply", threadID = ref,
        })
    end
    return (tonumber(sent) or 0) > 0, {
        eventRef = ref,
        role = role,
        text = text,
        location = locMemo,
        speakerId = speaker.id,
        sent = sent,
    }
end

function S.ResetBarrierThumpCooldowns()
    breachTeamAt = {}
    breachTeamOrder = {}
end

if Common and type(Common.RegisterCombatTargetListener) == "function" then
    Common.RegisterCombatTargetListener("semantic.combat_target_callouts", S.OnTargetChanged)
end

return S
