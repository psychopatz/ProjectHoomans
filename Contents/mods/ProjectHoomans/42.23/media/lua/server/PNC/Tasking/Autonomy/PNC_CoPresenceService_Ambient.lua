if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Service = PNC.CoPresenceService
local I = Service.Internal
local nowMs, registry, resolveSubmitter, isParticipantEligible, collectNearbyPeers =
    I.nowMs, I.registry, I.resolveSubmitter, I.isParticipantEligible, I.collectNearbyPeers
local pairKey, setDiagnostic, resolveRecordById, buildParticipantsAndAudience, resolvePairDialogueContext, selectAmbientTopicSeed =
    I.pairKey, I.setDiagnostic, I.resolveRecordById, I.buildParticipantsAndAudience, I.resolvePairDialogueContext, I.selectAmbientTopicSeed
local STORY_ID_BY_MOMENT_TOPIC, markStoryCooldown = I.STORY_ID_BY_MOMENT_TOPIC, I.markStoryCooldown

local function isHostilePair(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local h = PNC.Hostility
    if h and type(h.IsHostile) == "function" then
        local ok, res = pcall(h.IsHostile, a, b)
        if ok and res == true then return true end
    end
    local ma = string.lower(tostring(a.hostility and a.hostility.mode or ""))
    local mb = string.lower(tostring(b.hostility and b.hostility.mode or ""))
    return ma == "hostile" or mb == "hostile"
end

local function auditAmbientProbe(ok, reason, extraFields)
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not beats or type(beats.IsAuditEnabled) ~= "function" or beats.IsAuditEnabled() ~= true
        or type(beats.AuditLog) ~= "function"
    then
        return
    end
    local fields = {
        "ok=" .. tostring(ok == true),
        "reason=" .. tostring(reason or "ok"),
    }
    if type(extraFields) == "table" then
        for i = 1, #extraFields do
            fields[#fields + 1] = extraFields[i]
        end
    end
    beats.AuditLog("social_ambient_probe", fields)
end

-- Unified player-bubble ambient conversation trigger (zero split emitters).
-- Routes calm nearby NPC pairs/groups (roamers, neighbors, same-faction, companions)
-- directly into SceneAdopters.SubmitSocial -> SocialConversation.
function Service.TryTriggerAmbientBubble(at, opts)
    opts = type(opts) == "table" and opts or {}
    local current = nowMs(at)
    local forceProbe = opts.forceProbe == true
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    local tuning = Dir and type(Dir.GetSandboxTuning) == "function" and Dir.GetSandboxTuning() or nil
    if not forceProbe and tuning and tuning.ambientEnabled == false then
        auditAmbientProbe(false, "SANDBOX_DISABLED")
        return false, "SANDBOX_DISABLED"
    end
    local cdScale = (tuning and tonumber(tuning.cooldownScale)) or 1.0
    if not forceProbe and current < (tonumber(Service.AmbientGlobalCooldownUntil) or 0) then
        auditAmbientProbe(false, "GLOBAL_COOLDOWN")
        return false, "GLOBAL_COOLDOWN"
    end

    local submitSocial = resolveSubmitter(opts)
    if not submitSocial then
        auditAmbientProbe(false, "SCENE_ADOPTERS_UNAVAILABLE")
        return false, "SCENE_ADOPTERS_UNAVAILABLE"
    end

    local players = {}
    if opts.player then
        players = { opts.player }
    elseif PsychopatzCore and PsychopatzCore.Players then
        if type(PsychopatzCore.Players.List) == "function" then
            players = PsychopatzCore.Players.List() or {}
        elseif type(PsychopatzCore.Players.ForEachAuthorityPlayer) == "function" then
            PsychopatzCore.Players.ForEachAuthorityPlayer(function(p) players[#players + 1] = p end)
        end
    elseif type(getSpecificPlayer) == "function" then
        local p0 = getSpecificPlayer(0)
        if p0 then players[1] = p0 end
    end
    local anchorPlayer = players[1]
    if not anchorPlayer then
        return false, "NO_ACTIVE_PLAYER"
    end
    local px = anchorPlayer.getX and tonumber(anchorPlayer:getX()) or tonumber(anchorPlayer.x)
    local py = anchorPlayer.getY and tonumber(anchorPlayer:getY()) or tonumber(anchorPlayer.y)
    local pz = anchorPlayer.getZ and tonumber(anchorPlayer:getZ()) or tonumber(anchorPlayer.z) or 0
    if not px or not py then return false, "PLAYER_POS_MISSING" end

    local bubbleRadius = tonumber(opts.radius) or Service.AMBIENT_BUBBLE_RADIUS
    local pairRadius = tonumber(opts.pairRadius) or Service.AMBIENT_PAIR_RADIUS
    local pairRadiusSq = pairRadius * pairRadius
    local nearby = {}
    if type(opts.candidates) == "table" then
        nearby = opts.candidates
    elseif PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats
        and type(PNC.ConvoEngine.DialogueBeats.GetPlayerBubbleWitnesses) == "function"
    then
        nearby = PNC.ConvoEngine.DialogueBeats.GetPlayerBubbleWitnesses(current, bubbleRadius) or {}
    elseif PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        nearby = PNC.SpatialIndex.QueryNPCs(px, py, bubbleRadius) or {}
    end

    local hearRadius = math.min(bubbleRadius, 18)
    local hearRadiusSq = hearRadius * hearRadius
    local calm = {}
    for i = 1, #nearby do
        local rec = nearby[i]
        if isParticipantEligible(rec, current) then
            local rx, ry, rz = tonumber(rec.x), tonumber(rec.y), tonumber(rec.z) or 0
            if rx and ry and math.abs(rz - pz) < 1.0 then
                local pdx, pdy = rx - px, ry - py
                if (pdx * pdx + pdy * pdy) <= hearRadiusSq then
                    calm[#calm + 1] = rec
                end
            end
        end
    end
    if #calm < 1 then
        auditAmbientProbe(false, "INSUFFICIENT_CALM_NPCS", { "queried=" .. tostring(#nearby), "calm=" .. tostring(#calm) })
        return false, "INSUFFICIENT_CALM_NPCS"
    end

    -- Lazily expire any active NPC->Player affection offer if the player walked > 7 tiles away.
    if type(Service.CheckPlayerAffectionOfferProximity) == "function" then
        Service.CheckPlayerAffectionOfferProximity(anchorPlayer, current)
    end

    -- Allow NPC->Player overhead "/" affection initiative both solo (#calm == 1) and in
    -- groups (#calm >= 2) when a bonded spouse/family/friend is within 6 tiles and off cooldown.
    if type(Service.TryTriggerPlayerAffectionOffer) == "function"
        and opts.allowPlayerOffer ~= false
    then
        local offerOpts = opts
        if #calm >= 2 and opts.forcePlayerOffer ~= true then
            offerOpts = {
                worldAgeHours = opts.worldAgeHours,
                playerKey = opts.playerKey,
                transport = opts.transport,
                playerInjured = opts.playerInjured,
                grieving = opts.grieving,
                preferUrgentInGroup = true,
                groupQuietRoll = opts.groupQuietRoll,
            }
        end
        local offerOk, offerReason, offerRes = Service.TryTriggerPlayerAffectionOffer(anchorPlayer, calm, current, offerOpts)
        if offerOk then
            return true, offerReason, offerRes
        end
    end

    if #calm < 2 then
        auditAmbientProbe(false, "INSUFFICIENT_CALM_NPCS", { "queried=" .. tostring(#nearby), "calm=" .. tostring(#calm) })
        return false, "INSUFFICIENT_CALM_NPCS"
    end

    -- Check cross-faction stranger encounters on a shared 90s cooldown so they never starve ambient chat.
    local beats = PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if not forceProbe
        and current >= (tonumber(Service.CrossFactionCooldownUntil) or 0)
        and beats and type(beats.TryCrossFactionEncounter) == "function"
        and type(beats.FindCalmGroupsNearPlayer) == "function"
    then
        local groups = beats.FindCalmGroupsNearPlayer(current, bubbleRadius)
        if type(groups) == "table" and #groups >= 2 then
            local encOk, encRes = beats.TryCrossFactionEncounter(groups, current, tuning, false)
            if encOk == true then
                Service.CrossFactionCooldownUntil = current + math.floor(Service.CROSS_FACTION_COOLDOWN_MS * cdScale)
                Service.AmbientGlobalCooldownUntil = current + math.floor(Service.AMBIENT_GLOBAL_COOLDOWN_MS * cdScale)
                return true, "CROSS_FACTION_SUBMITTED", encRes
            end
        end
    end

    local bestA, bestB, bestExtras, bestDistSq = nil, nil, nil, math.huge
    for i = 1, #calm - 1 do
        local a = calm[i]
        local ax, ay = tonumber(a.x), tonumber(a.y)
        if ax and ay then
            for j = i + 1, #calm do
                local b = calm[j]
                local bx, by = tonumber(b.x), tonumber(b.y)
                if bx and by and not isHostilePair(a, b) then
                    local dx, dy = bx - ax, by - ay
                    local dSq = dx * dx + dy * dy
                    if dSq <= pairRadiusSq then
                        local pKey = pairKey("ambient", { tostring(a.id), tostring(b.id) })
                        local pairWait = tonumber(Service.PairCooldownUntil[pKey]) or 0
                        local midX, midY = (ax + bx) * 0.5, (ay + by) * 0.5
                        local playerDistSq = (midX - px) * (midX - px) + (midY - py) * (midY - py)
                        local scoreSq = playerDistSq + dSq * 0.5
                        if (forceProbe or current >= pairWait) and scoreSq < bestDistSq then
                            bestA, bestB, bestDistSq = a, b, scoreSq
                        end
                    end
                end
            end
        end
    end

    if not bestA or not bestB then
        auditAmbientProbe(false, "NO_ELIGIBLE_PAIR", { "calm=" .. tostring(#calm) })
        return false, "NO_ELIGIBLE_PAIR"
    end

    bestExtras = { bestB }
    local ax, ay = tonumber(bestA.x) or 0, tonumber(bestA.y) or 0
    for i = 1, #calm do
        local c = calm[i]
        if c ~= bestA and c ~= bestB and not isHostilePair(bestA, c) then
            local cx, cy = tonumber(c.x) or 0, tonumber(c.y) or 0
            local dx, dy = cx - ax, cy - ay
            if (dx * dx + dy * dy) <= pairRadiusSq then
                bestExtras[#bestExtras + 1] = c
                if #bestExtras >= 3 then break end
            end
        end
    end

    local participantIds = { tostring(bestA.id) }
    for i = 1, #bestExtras do
        participantIds[#participantIds + 1] = tostring(bestExtras[i].id)
    end
    local pKey = pairKey("ambient", { tostring(bestA.id), tostring(bestB.id) })
    local participants, audience = buildParticipantsAndAudience(bestA, bestExtras, nil, bubbleRadius)
    local locLabel = bestA.roomName or bestA.zoneName or "nearby"
    local pairCtx, pairTokens = resolvePairDialogueContext(bestA, bestB, locLabel)
    local seed = selectAmbientTopicSeed(bestA, "ambient_bubble", current, bestB, pairCtx)

    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    local isGrounded = type(seed.modifiers) == "table"
        and (seed.modifiers.storyMomentKind ~= nil or seed.modifiers.bondDriven == true)
    if not forceProbe and not isGrounded then
        local idleUntil = tonumber(Service.IdleFallbackCooldownUntil) or 0
        if current < idleUntil then
            auditAmbientProbe(false, "IDLE_FALLBACK_COOLDOWN", { "topic=" .. tostring(seed.topic) })
            return false, "IDLE_FALLBACK_COOLDOWN"
        end
    end
    if sessionSvc and type(sessionSvc.StartCircle) == "function" and seed.storyID then
        if not forceProbe and type(sessionSvc.HasRecentlyDiscussed) == "function"
            and sessionSvc.HasRecentlyDiscussed(tostring(bestA.id), seed.topic, 4)
        then
            auditAmbientProbe(false, "RECENTLY_DISCUSSED", { "topic=" .. tostring(seed.topic) })
            return false, "RECENTLY_DISCUSSED"
        end
        local circleRecords = { bestA }
        for i = 1, #bestExtras do circleRecords[#circleRecords + 1] = bestExtras[i] end
        local circleTokens = { ["scene.location"] = locLabel }
        for tk, tv in pairs(type(pairTokens) == "table" and pairTokens or {}) do
            circleTokens[tk] = tv
        end
        for tk, tv in pairs(type(seed.tokens) == "table" and seed.tokens or {}) do
            circleTokens[tk] = tv
        end
        local started, sessionID = sessionSvc.StartCircle({
            id = "ambient:" .. pKey .. ":" .. tostring(math.floor(current / 1000)),
            storyID = seed.storyID,
            topic = seed.topic,
            subject = seed.subject,
            maxTurns = 4,
            participants = circleRecords,
            location = locLabel,
            context = pairCtx,
            tokens = circleTokens,
            now = current,
        })
        if started == true then
            local gScope = seed.gossipGroupKey
                or ((bestA.affiliation and bestA.affiliation.factionID) and ("faction:" .. tostring(bestA.affiliation.factionID)) or "world:nearby")
            markStoryCooldown(gScope, seed.storyID, current)
            if seed.gossipFactID then
                local coreGossip = PsychopatzCore and PsychopatzCore.Gossip or nil
                if coreGossip and type(coreGossip.MarkSpoken) == "function" then
                    local wh = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
                        and tonumber(PNC.Core.NowWorldAgeHours()) or 0
                    coreGossip.MarkSpoken(seed.gossipFactID, gScope, wh)
                end
            end
            Service.AmbientGlobalCooldownUntil = current + math.floor(Service.AMBIENT_GLOBAL_COOLDOWN_MS * cdScale)
            Service.PairCooldownUntil[pKey] = current + math.floor(Service.AMBIENT_PAIR_COOLDOWN_MS * cdScale)
            if not isGrounded then
                Service.IdleFallbackCooldownUntil = current + math.floor((Service.IDLE_FALLBACK_COOLDOWN_MS or 28000) * cdScale)
            end
            setDiagnostic(tostring(bestA.id), {
                at = current,
                situationId = "ambient_bubble",
                triggered = true,
                reason = "CONVO_SESSION_STARTED",
                participants = participantIds,
                topic = seed.topic,
                sessionID = sessionID,
            })
            auditAmbientProbe(true, "CONVO_SESSION_STARTED", {
                "topic=" .. tostring(seed.topic),
                "storyID=" .. tostring(seed.storyID),
                "n=" .. tostring(#circleRecords),
            })
            return true, "CONVO_SESSION_STARTED"
        end
    end

    local ok, submitReason, submitResult = submitSocial({
        id = "ambient:" .. pKey .. ":" .. tostring(math.floor(current / 1000)),
        motive = seed.motive,
        relevance = 0.72,
        priority = 24,
        eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
        intent = seed.intent,
        speechAct = seed.speechAct,
        subject = seed.subject,
        topic = seed.topic,
        storyID = seed.storyID,
        speakerID = tostring(bestA.id),
        recipientID = tostring(bestB.id),
        participants = participants,
        audience = audience,
        modifiers = seed.modifiers,
        perceived = true,
        ttlMs = 18000,
        maxTurns = 4,
        maxSocialSteps = 3,
        cooldownMs = math.floor(Service.AMBIENT_PAIR_COOLDOWN_MS * cdScale),
        areaKey = "ambient:" .. pKey,
        bypassBudget = forceProbe == true,
        immediateDelivery = opts.immediateDelivery == true,
        source = "PNC.CoPresenceService",
        now = current,
        at = current,
    })
    if ok == true then
        local gScope = seed.gossipGroupKey
            or ((bestA.affiliation and bestA.affiliation.factionID) and ("faction:" .. tostring(bestA.affiliation.factionID)) or "world:nearby")
        if seed.storyID and type(markStoryCooldown) == "function" then
            markStoryCooldown(gScope, seed.storyID, current)
        end
        local sessMem = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
        if sessMem and type(sessMem.RecordEpisode) == "function"
            and type(seed.topic) == "string" and seed.topic ~= ""
        then
            local wh = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
                and tonumber(PNC.Core.NowWorldAgeHours()) or 0
            sessMem.RecordEpisode(tostring(bestA.id), {
                storyID = seed.storyID,
                topic = seed.topic,
                outcome = "submitted",
                atHours = wh,
            })
            sessMem.RecordEpisode(tostring(bestB.id), {
                storyID = seed.storyID,
                topic = seed.topic,
                outcome = "submitted",
                atHours = wh,
            })
        end
        Service.AmbientGlobalCooldownUntil = current + math.floor(Service.AMBIENT_GLOBAL_COOLDOWN_MS * cdScale)
        Service.PairCooldownUntil[pKey] = current + math.floor(Service.AMBIENT_PAIR_COOLDOWN_MS * cdScale)
        if not isGrounded then
            Service.IdleFallbackCooldownUntil = current + math.floor((Service.IDLE_FALLBACK_COOLDOWN_MS or 28000) * cdScale)
        end
        setDiagnostic(tostring(bestA.id), {
            at = current,
            situationId = "ambient_bubble",
            triggered = true,
            reason = "SUBMITTED",
            participants = participantIds,
            topic = seed.topic,
        })
        auditAmbientProbe(true, "SUBMITTED", {
            "speaker=" .. tostring(bestA.id),
            "topic=" .. tostring(seed.topic or "social"),
            "calm=" .. tostring(#calm),
        })
        return true, "SUBMITTED", submitResult
    end
    local rejReason = tostring(submitReason or "SUBMIT_REJECTED")
    auditAmbientProbe(false, rejReason, {
        "speaker=" .. tostring(bestA.id),
        "topic=" .. tostring(seed.topic or "social"),
        "calm=" .. tostring(#calm),
    })
    return false, rejReason, submitResult
end

-- Cooldown-gated player-proximity first-sight awareness (zero extra loop).
-- Neutral/friendly calm NPCs react once when spotting a player (armed vs
-- unarmed vs known friend/lover reunion) via the compiled Dialogue beat.
Service.PLAYER_SIGHT_COOLDOWN_MS = 90000
Service.PLAYER_SIGHT_RADIUS = 10.0

function Service.EvaluatePlayerSight(record, player, at, opts)
    if type(record) ~= "table" or not player then return false, "invalid_args" end
    if tostring(record.tacticalClass or "") == "hostile" then
        return false, "hostile_skipped"
    end
    at = nowMs(at)
    if not isParticipantEligible(record, at) then
        return false, "npc_ineligible"
    end
    local nx, ny = tonumber(record.x), tonumber(record.y)
    local px = player.getX and tonumber(player:getX()) or tonumber(player.x)
    local py = player.getY and tonumber(player:getY()) or tonumber(player.y)
    if not nx or not ny or not px or not py then
        return false, "position_missing"
    end
    local radius = tonumber(opts and opts.radius) or Service.PLAYER_SIGHT_RADIUS
    local dx, dy = px - nx, py - ny
    if (dx * dx + dy * dy) > (radius * radius) then
        return false, "out_of_range"
    end
    local playerID = tostring(
        (player.getUsername and player:getUsername())
        or (player.getDisplayName and player:getDisplayName())
        or player.id or "player"
    )
    local pairKey = "player_sight:" .. tostring(record.id or "") .. ":" .. playerID
    if at < (tonumber(Service.PairCooldownUntil[pairKey]) or 0) then
        return false, "cooldown"
    end
    Service.PairCooldownUntil[pairKey] = at + Service.PLAYER_SIGHT_COOLDOWN_MS

    local isAiming = player.isAiming and player:isAiming() == true
    local rels = type(record.social) == "table" and record.social.relationships or nil
    local rel = type(rels) == "table" and (rels[playerID] or rels["player:" .. playerID]) or nil
    local bondClass = type(rel) == "table" and type(rel.bond) == "table" and rel.bond.class or nil
    local familiarity = type(rel) == "table" and (tonumber(rel.familiarity) or 0) or 0
    local topic
    if isAiming and bondClass ~= "lover" and bondClass ~= "friend" and bondClass ~= "family" then
        topic = "armed"
    elseif bondClass == "lover" or bondClass == "friend" or bondClass == "family" or familiarity >= 45 then
        topic = "reunion"
    else
        topic = "unarmed"
    end

    local body = record.zombie
    if body and type(body.faceLocation) == "function" then
        body:faceLocation(px, py)
    end
    local beats = PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
    if beats and type(beats.Emit) == "function" then
        beats.Emit("ambient.player_sight", {
            speaker = record,
            topic = topic,
            playerName = playerID,
        }, at)
    end
    return true, topic
end

-- ============================================================================
-- NPC -> Player Overhead "/" Affection Initiative (RAM-only, 0 bytes saved)
-- ============================================================================
Service.PLAYER_AFFECTION_OFFER_COOLDOWN_MS = 180000
Service.PLAYER_AFFECTION_OFFER_TTL_MS = 14000
Service.PLAYER_AFFECTION_OFFER_RADIUS = 6.0
Service.PLAYER_AFFECTION_WALKAWAY_TILES = 7.0
Service.PLAYER_AFFECTION_REUNION_HOURS = 12.0

Service._lastSeenNearPlayerHour = Service._lastSeenNearPlayerHour or {}
Service._playerAffectionOfferCooldownUntil = Service._playerAffectionOfferCooldownUntil or {}
Service._activePlayerAffectionOffer = Service._activePlayerAffectionOffer or nil

local function resolveOfferPlayerKey(player)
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

local function buildPlayerAffectionOffers(npcID, eventRef, isLover)
    local offers = {
        {
            id = "social.offer.accept_hug",
            label = "Come here, give me a hug.",
            utterance = "Come here, give me a hug.",
            rank = 1,
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_HUG",
                subject = "SOCIAL_HUG",
                eventRef = eventRef,
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = tostring(npcID) },
                extensions = { choreographyEvent = "social_hug", actionID = "social_hug" },
                textFallback = "Come here, give me a hug.",
            },
        },
    }
    if isLover then
        offers[#offers + 1] = {
            id = "social.offer.accept_kiss",
            label = "Come here, give me a kiss.",
            utterance = "Come here, give me a kiss.",
            rank = 2,
            frame = {
                kind = "semantic_click_frame",
                topic = "relationship",
                intent = "REQUEST",
                speechAct = "REQUEST",
                action = "SOCIAL_KISS",
                subject = "SOCIAL_KISS",
                eventRef = eventRef,
                target = { kind = "conversation_actor", ref = "npc" },
                slots = { npcID = tostring(npcID) },
                extensions = { choreographyEvent = "social_kiss", actionID = "social_kiss" },
                textFallback = "Come here, give me a kiss.",
            },
        }
    end
    offers[#offers + 1] = {
        id = "social.offer.say_love_too",
        label = "I love you too.",
        utterance = "I love you too.",
        rank = 3,
        frame = {
            kind = "semantic_click_frame",
            topic = "relationship",
            intent = "EXPRESS_LOVE",
            speechAct = "EXPRESS_LOVE",
            subject = "RECIPIENT",
            eventRef = eventRef,
            socialContext = { directed = true, affiliative = true },
            target = { kind = "conversation_actor", ref = "npc" },
            slots = { npcID = tostring(npcID) },
            textFallback = "I love you too.",
        },
    }
    offers[#offers + 1] = {
        id = "social.offer.rain_check",
        label = "Rain check - not right now.",
        utterance = "Rain check - not right now.",
        rank = 4,
        frame = {
            kind = "semantic_click_frame",
            topic = "relationship",
            intent = "REFUSE",
            speechAct = "REFUSE",
            subject = "AFFECTION",
            eventRef = eventRef,
            extensions = { rainCheck = true },
            textFallback = "Rain check - not right now.",
        },
    }
    return offers
end

function Service.ClearPlayerAffectionOffer(npcID, _reason)
    local active = Service._activePlayerAffectionOffer
    if type(active) ~= "table" then return false end
    if npcID ~= nil and tostring(npcID) ~= "" and tostring(active.npcID) ~= tostring(npcID) then
        return false
    end
    Service._activePlayerAffectionOffer = nil
    return true
end

function Service.CheckPlayerAffectionOfferProximity(player, at, opts)
    local active = Service._activePlayerAffectionOffer
    if type(active) ~= "table" then return false, "no_active_offer" end
    local current = nowMs(at)
    local expired = current >= (tonumber(active.expiresAt) or 0)
    local walkedAway = false
    if not expired and player then
        local px = player.getX and tonumber(player:getX()) or tonumber(player.x)
        local py = player.getY and tonumber(player:getY()) or tonumber(player.y)
        local rec = resolveRecordById(active.npcID) or active.record
        local nx = rec and tonumber(rec.x) or tonumber(active.x)
        local ny = rec and tonumber(rec.y) or tonumber(active.y)
        if px and py and nx and ny then
            local dx, dy = px - nx, py - ny
            local maxD = Service.PLAYER_AFFECTION_WALKAWAY_TILES
            if (dx * dx + dy * dy) > (maxD * maxD) then
                walkedAway = true
            end
        end
    end
    if not expired and not walkedAway then return false, "still_active" end

    Service._activePlayerAffectionOffer = nil
    Service._playerAffectionOfferCooldownUntil[tostring(active.npcID)] = current + Service.PLAYER_AFFECTION_OFFER_COOLDOWN_MS

    local rec = resolveRecordById(active.npcID) or active.record
    local transport = (type(opts) == "table" and opts.transport)
        or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport) or nil
    local softLine = "Alright - later then."
    if rec and transport and type(transport.Deliver) == "function" then
        transport.Deliver(rec, current, {
            eventType = "social_affection_offer_expired",
            eventRef = tostring(active.eventRef) .. ":expired",
            act = "REACT",
            topic = "affection_offer_expired",
            text = softLine,
            poolID = "social.affection.cancelled",
            lane = "beat",
            priority = 32,
            witnessRadius = 16,
            ttlMs = 3500,
        })
    end
    return true, walkedAway and "walked_away" or "ttl_expired", softLine
end

function Service.TryTriggerPlayerAffectionOffer(player, candidates, at, opts)
    opts = type(opts) == "table" and opts or {}
    if not player or type(candidates) ~= "table" or #candidates == 0 then
        return false, "no_candidates"
    end
    local current = nowMs(at)
    if Service._activePlayerAffectionOffer and current < (tonumber(Service._activePlayerAffectionOffer.expiresAt) or 0) then
        return false, "offer_already_active"
    end

    local interactions = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialInteractionRegistry or nil
    local cadence = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialCadence or nil
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.Dialogue or nil
    if not interactions or not Dialogue then return false, "core_unavailable" end

    local wh = tonumber(opts.worldAgeHours)
        or (PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function" and tonumber(PNC.Core.NowWorldAgeHours()))
        or 0
    local playerKey = opts.playerKey or resolveOfferPlayerKey(player)
    local px = player.getX and tonumber(player:getX()) or tonumber(player.x) or 0
    local py = player.getY and tonumber(player:getY()) or tonumber(player.y) or 0
    local maxR = tonumber(opts.radius) or Service.PLAYER_AFFECTION_OFFER_RADIUS
    local maxRSq = maxR * maxR

    local chosen, chosenRel, chosenCtxName, chosenIsLover = nil, nil, nil, false
    for i = 1, #candidates do
        local rec = candidates[i]
        if type(rec) == "table" and rec.alive ~= false and rec.id then
            local id = tostring(rec.id)
            local rx, ry = tonumber(rec.x) or 0, tonumber(rec.y) or 0
            local dx, dy = rx - px, ry - py
            if (dx * dx + dy * dy) <= maxRSq then
                local lastSeen = tonumber(Service._lastSeenNearPlayerHour[id])
                local reunionGap = (lastSeen ~= nil and wh > lastSeen) and (wh - lastSeen) or 0
                Service._lastSeenNearPlayerHour[id] = wh

                local cdUntil = tonumber(Service._playerAffectionOfferCooldownUntil[id]) or 0
                if opts.bypassCooldown == true or current >= cdUntil then
                    local rel = nil
                    if PNC.Relationships and PNC.RelationshipTypes ~= nil and type(PNC.Relationships.Get) == "function" then
                        rel = PNC.Relationships.Get(rec.id, playerKey)
                    end
                    if type(rel) ~= "table" and rec.social and rec.social.relationships then
                        rel = rec.social.relationships[playerKey] or rec.social.relationships.player
                    end
                    local bClass = type(rel) == "table" and type(rel.bond) == "table"
                        and string.lower(tostring(rel.bond.class or "")) or ""
                    if bClass == "lover" or bClass == "family" or bClass == "friend" then
                        local hugEval = interactions.Evaluate("social.hug", rel or {}, { medium = "in_person" })
                        if hugEval.allowed then
                            local cad = cadence and cadence.Evaluate(playerKey, id, "hug", {
                                worldAgeHours = wh,
                                bondClass = bClass,
                                reunionHours = reunionGap,
                            }) or { stage = "genuine", allowPhysical = true }
                            if cad.allowPhysical ~= false then
                                local ctxName = "quiet_camp"
                                if reunionGap >= Service.PLAYER_AFFECTION_REUNION_HOURS then
                                    ctxName = "reunion_12h"
                                elseif rec.runtime and tonumber(rec.runtime.inCombatUntil)
                                    and current >= tonumber(rec.runtime.inCombatUntil)
                                    and (current - tonumber(rec.runtime.inCombatUntil)) <= 30000
                                then
                                    ctxName = "post_combat_relief"
                                elseif opts.playerInjured == true or rec.injured == true then
                                    ctxName = "comfort_injured"
                                elseif opts.grieving == true then
                                    ctxName = "grief_support"
                                end
                                local isUrgent = ctxName ~= "quiet_camp"
                                if not chosen or (isUrgent and chosenCtxName == "quiet_camp") then
                                    chosen = rec
                                    chosenRel = rel
                                    chosenCtxName = ctxName
                                    chosenIsLover = (bClass == "lover")
                                    if isUrgent then break end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not chosen then return false, "no_eligible_bonded_npc" end
    if opts.preferUrgentInGroup == true and chosenCtxName == "quiet_camp" then
        local roll = tonumber(opts.groupQuietRoll)
        if roll == nil then
            roll = (ZombRand and (ZombRand(100) / 100.0)) or math.random()
        end
        if roll > 0.25 then
            return false, "group_quiet_camp_deferred"
        end
    end

    local npcID = tostring(chosen.id)
    local eventRef = "aff_offer:" .. npcID .. ":" .. tostring(current)
    local poolID = (chosenIsLover and chosenCtxName ~= "comfort_injured" and chosenCtxName ~= "grief_support")
        and "social.affection.kiss.offer" or "social.affection.hug.offer"
    local bClass = chosenRel and chosenRel.bond and chosenRel.bond.class or "friend"
    local line = Dialogue.Select(poolID, {
        actorID = npcID,
        bondClass = bClass,
        affectionContext = chosenCtxName,
    }, nil, eventRef)
    if type(line) ~= "string" or line == "" then
        line = "Hey - got a quiet second? Come here."
    end

    local offerIDs = { "social.offer.accept_hug" }
    if chosenIsLover then
        offerIDs[#offerIDs + 1] = "social.offer.accept_kiss"
    end
    offerIDs[#offerIDs + 1] = "social.offer.say_love_too"
    offerIDs[#offerIDs + 1] = "social.offer.rain_check"

    local body = chosen.zombie
    if body and type(body.faceLocation) == "function" then
        body:faceLocation(px, py)
    end

    local ttlMs = Service.PLAYER_AFFECTION_OFFER_TTL_MS
    Service._activePlayerAffectionOffer = {
        npcID = npcID,
        record = chosen,
        eventRef = eventRef,
        contextName = chosenCtxName,
        promptKind = "affection",
        isLover = chosenIsLover,
        offerIDs = offerIDs,
        x = chosen.x,
        y = chosen.y,
        startedAt = current,
        expiresAt = current + ttlMs,
    }
    Service._playerAffectionOfferCooldownUntil[npcID] = current + Service.PLAYER_AFFECTION_OFFER_COOLDOWN_MS

    -- Strictly flat wire payload (assertFlatPayload compliant): client CombatResponseSurface
    -- reconstructs 1st-person semantic_click_frame rows from offerIDs + npcID + eventRef.
    local transport = opts.transport or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport) or nil
    if transport and type(transport.Deliver) == "function" then
        transport.Deliver(chosen, current, {
            eventType = "social_affection_offer",
            eventRef = eventRef,
            speechEventID = eventRef,
            act = "OFFER",
            topic = "relationship",
            text = line,
            poolID = poolID,
            lane = "beat",
            priority = 48,
            witnessRadius = 18,
            ttlMs = ttlMs,
            presentationClass = "SOCIAL_PROMPT",
            promptKind = "affection",
            offerIDs = offerIDs,
            context = {
                npcID = npcID,
                eventRef = eventRef,
                topic = "relationship",
                presentationClass = "SOCIAL_PROMPT",
                promptKind = "affection",
                affectionContext = chosenCtxName,
                isLover = chosenIsLover,
                offerIDs = offerIDs,
            },
        })
    end

    return true, "PLAYER_AFFECTION_OFFER_SENT", Service._activePlayerAffectionOffer
end
