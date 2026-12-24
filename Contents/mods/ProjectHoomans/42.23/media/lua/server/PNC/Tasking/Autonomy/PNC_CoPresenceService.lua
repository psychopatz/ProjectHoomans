-- Lightweight Co-Presence Situations submitting bounded social opportunities into SceneAdopters.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.CoPresenceService = PNC.CoPresenceService or {}

local Service = PNC.CoPresenceService
local AutonomyAdRegistry = PNC.AutonomyAd and PNC.AutonomyAd.Registry
if not AutonomyAdRegistry and type(require) == "function" then
    local okReg, loadedReg = pcall(require, "PNC/AutonomyAd/Registry")
    AutonomyAdRegistry = okReg and loadedReg or nil
end
local ActorProfile = PNC.ConvoEngine and PNC.ConvoEngine.ActorDialogueProfile
if not ActorProfile and type(require) == "function" then
    local okAP, loadedAP = pcall(require, "PNC/ConvoEngine/ActorDialogueProfile")
    ActorProfile = okAP and loadedAP or nil
end

Service.MAX_NEIGHBORS = 16
Service.DEFAULT_COOLDOWN_MS = 35000
Service.AMBIENT_GLOBAL_COOLDOWN_MS = 14000
Service.AMBIENT_PAIR_COOLDOWN_MS = 28000
Service.AMBIENT_BUBBLE_RADIUS = 16
Service.AMBIENT_PAIR_RADIUS = 10
Service.CROSS_FACTION_COOLDOWN_MS = 90000
Service.IDLE_FALLBACK_COOLDOWN_MS = 28000
Service.STORY_COOLDOWN_MS = 300000
Service.CooldownUntil = Service.CooldownUntil or {}
Service.PairCooldownUntil = Service.PairCooldownUntil or {}
Service.StoryCooldownUntil = Service.StoryCooldownUntil or {}
Service.AmbientGlobalCooldownUntil = tonumber(Service.AmbientGlobalCooldownUntil) or 0
Service.CrossFactionCooldownUntil = tonumber(Service.CrossFactionCooldownUntil) or 0
Service.LastDiagnostics = Service.LastDiagnostics or {}

local STORY_GOSSIP_ROTATION = {
    { storyID = "core.social.bond_checkin", topic = "bond_checkin", motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING" },
    { storyID = "core.social.road_news_exchange", topic = "road_news", motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP" },
    { storyID = "convo.camp_rest_break", topic = "camp_rest", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "CAMP_REST" },
    { storyID = "wellbeing.needs.checkin", topic = "wellbeing_checkin", motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING" },
    { storyID = "convo.weather_context", topic = "weather", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "WEATHER" },
    { storyID = "convo.gossip.world", topic = "world_gossip", motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP" },
    { storyID = "convo.gossip.radio", topic = "radio_gossip", motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "RADIO_GOSSIP" },
    { storyID = "convo.gossip.media", topic = "media_gossip", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "MEDIA_GOSSIP" },
    { storyID = "knowledge.gossip.exchange", topic = "thematic_social", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "SOCIAL" },
}
local STORY_ID_BY_MOMENT_TOPIC = {
    post_fight = "combat.aftermath.debrief_exchange",
    post_tragedy = "combat.aftermath.debrief_exchange",
    ally_death = "combat.aftermath.debrief_exchange",
    combat_cleared = "combat.aftermath.debrief_exchange",
    horde_cleared = "combat.aftermath.debrief_exchange",
    post_combat_relief = "combat.aftermath.debrief_exchange",
    combat_aftermath = "combat.aftermath.debrief_exchange",
    helicopter = "convo.event.helicopter_start",
    helicopter_start = "convo.event.helicopter_start",
    helicopter_ended = "convo.event.helicopter_ended",
    house_alarm = "convo.event.house_alarm",
    post_house_alarm = "convo.event.house_alarm",
    world_discovery = "convo.event.world_discovery",
    world_gossip = "convo.gossip.world",
    radio_gossip = "convo.gossip.radio",
    media_gossip = "convo.gossip.media",
    camp_rest = "convo.camp_rest_break",
    weather = "convo.weather_context",
    travel = "convo.travel_excursion",
}
local storyRotationSeq = 0

local NON_GOSSIP_FALLBACK_ROTATION = {
    { storyID = "core.social.bond_checkin", topic = "bond_checkin", motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING" },
    { storyID = "convo.camp_rest_break", topic = "camp_rest", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "CAMP_REST" },
    { storyID = "wellbeing.needs.checkin", topic = "wellbeing_checkin", motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING" },
    { storyID = "convo.weather_context", topic = "weather", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "WEATHER" },
    { storyID = "convo.quiet_moment.downtime", topic = "quiet_moment", motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "WELLBEING" },
}

local function isStoryOnCooldown(groupKey, storyID, now)
    local key = tostring(groupKey or "world") .. "|" .. tostring(storyID or "")
    local untilAt = tonumber(Service.StoryCooldownUntil[key]) or 0
    return now < untilAt
end

local function markStoryCooldown(groupKey, storyID, now)
    local key = tostring(groupKey or "world") .. "|" .. tostring(storyID or "")
    Service.StoryCooldownUntil[key] = (tonumber(now) or 0) + (tonumber(Service.STORY_COOLDOWN_MS) or 300000)
end

local function pickFreshCoreGossip(groupKey)
    local coreGossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if not coreGossip then
        local okG, modG = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzGossip")
        if okG and type(modG) == "table" then coreGossip = modG end
    end
    if not coreGossip or type(coreGossip.PickFreshRumor) ~= "function" then
        return nil
    end
    local worldHours = PNC.Core and type(PNC.Core.NowWorldAgeHours) == "function"
        and tonumber(PNC.Core.NowWorldAgeHours()) or nil
    return coreGossip.PickFreshRumor({
        groupKey = groupKey,
        nowHours = worldHours,
        markSpoken = false,
    })
end

local function pickNonGossipStory(groupKey, now, sitId)
    local stories = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories or nil
    local count = #NON_GOSSIP_FALLBACK_ROTATION
    for offset = 1, count do
        storyRotationSeq = (storyRotationSeq % count) + 1
        local pick = NON_GOSSIP_FALLBACK_ROTATION[storyRotationSeq]
        local exists = not (stories and type(stories.Get) == "function") or stories.Get(pick.storyID) ~= nil
        if exists and not isStoryOnCooldown(groupKey, pick.storyID, now) then
            return {
                motive = pick.motive,
                intent = pick.intent,
                speechAct = pick.speechAct,
                subject = pick.subject,
                topic = pick.topic,
                storyID = pick.storyID,
                modifiers = { storyID = pick.storyID, situationId = sitId },
            }
        end
    end
    local fallback = NON_GOSSIP_FALLBACK_ROTATION[1]
    return {
        motive = fallback.motive,
        intent = fallback.intent,
        speechAct = fallback.speechAct,
        subject = fallback.subject,
        topic = fallback.topic,
        storyID = fallback.storyID,
        modifiers = { storyID = fallback.storyID, situationId = sitId },
    }
end

local function resolveRecordById(npcId)
    local reg = PNC.Registry
    if reg and type(reg.Get) == "function" then
        return reg.Get(npcId)
    end
    return nil
end

local function buildParticipantsAndAudience(record, peerRecords, roleMap, radius)
    local participants = {}
    local function makeRow(rec, role)
        if type(rec) ~= "table" or not rec.id or rec.alive == false then return nil end
        return {
            id = tostring(rec.id),
            actor = rec,
            kind = "npc",
            adapterContext = {},
            role = role or "participant",
        }
    end

    local p1 = makeRow(record, roleMap and roleMap[tostring(record.id)] or "initiator")
    if p1 then participants[#participants + 1] = p1 end
    for i = 1, #(peerRecords or {}) do
        local peer = peerRecords[i]
        local row = makeRow(peer, roleMap and roleMap[tostring(peer.id)] or "responder")
        if row then
            participants[#participants + 1] = row
            if #participants >= 4 then break end
        end
    end

    local audience = {}
    local players = {}
    if PsychopatzCore and PsychopatzCore.Players then
        if type(PsychopatzCore.Players.List) == "function" then
            players = PsychopatzCore.Players.List() or {}
        elseif type(PsychopatzCore.Players.ForEachAuthorityPlayer) == "function" then
            PsychopatzCore.Players.ForEachAuthorityPlayer(function(p) players[#players + 1] = p end)
        end
    elseif type(getSpecificPlayer) == "function" then
        local p0 = getSpecificPlayer(0)
        if p0 then players[1] = p0 end
    end
    local ax, ay, az = tonumber(record.x) or 0, tonumber(record.y) or 0, tonumber(record.z) or 0
    if okCtx and type(ctxMod) == "table" and type(ctxMod.AudienceFromPlayers) == "function" then
        audience = ctxMod.AudienceFromPlayers(players, ax, ay, az, tonumber(radius) or Service.AMBIENT_BUBBLE_RADIUS)
    end
    return participants, audience
end

local function resolvePairDialogueContext(speaker, partner, locLabel)
    local SocialBonds = PsychopatzCore
        and (PsychopatzCore.SocialBonds
            or (PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds))
        or nil
    if not SocialBonds or type(SocialBonds.BuildDialogueContext) ~= "function" then
        return nil, nil, nil
    end
    local rel = nil
    if type(speaker) == "table" and type(partner) == "table" and speaker.id and partner.id then
        local partnerKey = "npc:" .. tostring(partner.id)
        if PNC.Relationships and type(PNC.Relationships.Get) == "function" then
            rel = PNC.Relationships.Get(speaker.id, partnerKey)
        end
        if type(rel) ~= "table" and type(speaker.social) == "table"
            and type(speaker.social.relationships) == "table"
        then
            rel = speaker.social.relationships[partnerKey] or speaker.social.relationships[tostring(partner.id)]
        end
    end
    local ctx, tokens = SocialBonds.BuildDialogueContext({
        actorID = speaker and speaker.id,
        actor = speaker,
        listener = partner,
        relationship = type(rel) == "table" and rel or nil,
        bond = type(rel) == "table" and rel.bond or nil,
        channel = "in_person",
        sceneLocation = locLabel,
    })
    return ctx, tokens, rel
end

-- Topic priority (locked):
-- 1. World-grounded (recent StoryMoments / WorldKnowledge)
-- 2. Bond-driven stories (estranged/rival conflict, family/lover check-in/downtime)
-- 3. Compiled Dialogue story gossip (story_gossip_world/radio/media/thematic_social)
-- 4. General social check-in via GeneratedAffordanceProvider
local function selectAmbientTopicSeed(record, sitId, now, partner, pairCtx)
    local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
    if Dir and type(Dir.GetRecentStoryMoment) == "function" then
        local factionID = record.affiliation and record.affiliation.factionID or nil
        local scopeKey = factionID and ("faction:" .. tostring(factionID)) or "world:nearby"
        local moment = Dir.GetRecentStoryMoment(scopeKey, now)
        if not moment and scopeKey ~= "world:nearby" then
            moment = Dir.GetRecentStoryMoment("world:nearby", now)
        end
        if type(moment) == "table" and tostring(moment.topic or "") ~= "" then
            local mTopic = tostring(moment.topic)
            local mappedStoryID = STORY_ID_BY_MOMENT_TOPIC[mTopic] or "convo.gossip.world"
            return {
                motive = "INFORM",
                intent = "SHARE_GROUNDED_NEWS",
                speechAct = "INFORM",
                subject = tostring(moment.kind or "WORLD_EVENT"),
                topic = mTopic,
                storyID = mappedStoryID,
                modifiers = {
                    storyID = mappedStoryID,
                    storyMomentKind = moment.kind,
                    storyTopic = mTopic,
                    storyLabel = moment.label or (type(moment.meta) == "table" and moment.meta.label or nil),
                    situationId = sitId,
                },
            }
        end
    end

    local stories = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueStories or nil
    -- Recent post-combat debrief (within 25s after combat ends) takes priority over idle fallback.
    local rtA = type(record) == "table" and type(record.runtime) == "table" and record.runtime or nil
    local inCombatUntil = rtA and tonumber(rtA.inCombatUntil) or 0
    if inCombatUntil > 0 and now >= inCombatUntil and (now - inCombatUntil) <= 25000
        and stories and type(stories.Get) == "function" and stories.Get("combat.aftermath.debrief_exchange")
    then
        return {
            motive = "DEBRIEF",
            intent = "INFORM",
            speechAct = "INFORM",
            subject = "COMBAT",
            topic = "combat_aftermath",
            storyID = "combat.aftermath.debrief_exchange",
            modifiers = { storyID = "combat.aftermath.debrief_exchange", situationId = sitId, bondDriven = true },
        }
    end
    if type(pairCtx) == "table" and stories and type(stories.Get) == "function" then
        local bClass = tostring(pairCtx.bondClass or "none")
        local bKind = tostring(pairCtx.bondKind or "")
        local isTense = pairCtx.isEstranged == true or bClass == "enmity" or bKind == "ex_lover"
        if isTense and stories.Get("core.social.conflict_argument") then
            return {
                motive = "DISPUTE",
                intent = "INSULT",
                speechAct = "HOSTILE_REMARK",
                subject = "CONFLICT",
                topic = "pair_conflict",
                storyID = "core.social.conflict_argument",
                modifiers = { storyID = "core.social.conflict_argument", situationId = sitId, bondDriven = true },
            }
        elseif (bClass == "family" or bClass == "lover") and not isTense then
            storyRotationSeq = (storyRotationSeq % 2) + 1
            local pickID = (storyRotationSeq == 1 and stories.Get("core.social.bond_checkin"))
                and "core.social.bond_checkin" or "convo.quiet_moment.downtime"
            if stories.Get(pickID) then
                return {
                    motive = "CHECK",
                    intent = "SOCIAL_CHECKIN",
                    speechAct = "ASK",
                    subject = "WELLBEING",
                    topic = pickID == "core.social.bond_checkin" and "bond_checkin" or "quiet_moment",
                    storyID = pickID,
                    modifiers = { storyID = pickID, situationId = sitId, bondDriven = true },
                }
            end
        end
    end

    local factionID = record.affiliation and record.affiliation.factionID or nil
    local scopeKey = factionID and ("faction:" .. tostring(factionID)) or "world:nearby"

    -- 1b. Grounded self-registering Core Gossip rumor (Hoomans alarms/skirmishes,
    --     DynamicTrading market crashes/shortages, or any future mod's rumors).
    --     Never falls back to vague "Word's going around..." when no rumor exists!
    local freshRumor = pickFreshCoreGossip(scopeKey)
    if freshRumor and type(freshRumor.text) == "string" and freshRumor.text ~= ""
        and not isStoryOnCooldown(scopeKey, "convo.gossip.world", now)
    then
        return {
            motive = "INFORM",
            intent = "SHARE_GROUNDED_NEWS",
            speechAct = "INFORM",
            subject = "WORLD_GOSSIP",
            topic = tostring(freshRumor.topic or "world_gossip"),
            storyID = "convo.gossip.world",
            tokens = {
                ["slot.gossip_line"] = freshRumor.text,
                ["slot.gossip_domain"] = tostring(freshRumor.domain or "world"),
            },
            gossipFactID = freshRumor.factID,
            gossipGroupKey = scopeKey,
            modifiers = {
                storyID = "convo.gossip.world",
                storyMomentKind = "core_gossip",
                situationId = sitId,
            },
        }
    end

    local ap = ActorProfile or (PNC.ConvoEngine and PNC.ConvoEngine.ActorDialogueProfile)
    local vpr = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil
    if type(ap) == "table" and vpr and type(vpr.GetTopicSeeds) == "function" then
        local role = ap.ResolveRole(record)
        local roleSeeds = vpr.GetTopicSeeds(role)
        if type(roleSeeds) == "table" and #roleSeeds > 0 then
            for _ = 1, #roleSeeds do
                storyRotationSeq = (storyRotationSeq % #roleSeeds) + 1
                local pick = roleSeeds[storyRotationSeq]
                if pick and pick.storyID ~= "convo.gossip.world"
                    and not isStoryOnCooldown(scopeKey, pick.storyID, now)
                then
                    return {
                        motive = pick.motive or "SOCIALIZE",
                        intent = pick.intent or "SOCIAL_BANTER",
                        speechAct = pick.speechAct or "CHAT",
                        subject = pick.subject or "SOCIAL",
                        topic = pick.topic or "social_checkin",
                        storyID = pick.storyID,
                        modifiers = { storyID = pick.storyID, situationId = sitId, actorRole = role },
                    }
                end
            end
        end
    end

    return pickNonGossipStory(scopeKey, now, sitId)
end

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    return PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
end

local function registry()
    if PNC.AutonomyAd and PNC.AutonomyAd.Registry then
        return PNC.AutonomyAd.Registry
    end
    return AutonomyAdRegistry
end

local function resolveSubmitter(opts)
    if type(opts) == "table" and type(opts.submitSocial) == "function" then
        return opts.submitSocial
    end
    local sessionSvc = PNC.ConvoEngine and PNC.ConvoEngine.ConvoSessionService or nil
    if sessionSvc and type(sessionSvc.StartCircle) == "function" then
        return function(payload)
            if type(payload) ~= "table" then return false, "invalid_payload" end
            local records = {}
            for _, p in ipairs(payload.participants or {}) do
                records[#records + 1] = (type(p) == "table" and p.actor) or p
            end
            local storyID = payload.storyID or STORY_ID_BY_MOMENT_TOPIC[tostring(payload.topic or "")] or "convo.camp_rest_break"
            local ok, res = sessionSvc.StartCircle({
                id = payload.id,
                storyID = storyID,
                topic = payload.topic or "small_talk",
                subject = payload.subject,
                maxTurns = tonumber(payload.maxTurns) or 4,
                participants = records,
                now = tonumber(payload.now or payload.at) or 0,
            })
            if ok == true then
                return true, "CONVO_SESSION_STARTED", res
            end
            return false, tostring(res or "session_start_failed")
        end
    end
    return nil
end

local function isParticipantEligible(candidate, at)
    if type(candidate) ~= "table" or candidate.alive == false then
        return false
    end
    local runtime = type(candidate.runtime) == "table" and candidate.runtime or nil
    if runtime then
        if runtime.combatTarget ~= nil
            or runtime.target ~= nil
            or runtime.attackAction ~= nil
            or runtime.medicalCare ~= nil
            or runtime.treatment ~= nil
            or at < (tonumber(runtime.inCombatUntil) or 0)
        then
            return false
        end
    end
    local actorControl = PNC.ActorControl
    if actorControl and type(actorControl.IsPuppetOwned) == "function"
        and actorControl.IsPuppetOwned(candidate) == true
    then
        return false
    end
    return true
end

local function collectNearbyPeers(record, maxRadius, at, opts)
    local npcId = tostring(record.id or "")
    local originX = tonumber(record.x)
    local originY = tonumber(record.y)
    if not originX or not originY then return {} end

    local radius = tonumber(maxRadius) or 5.0
    local radiusSq = radius * radius
    local originZ = tonumber(record.z) or 0
    local sourceList = type(opts) == "table" and opts.candidates or nil

    local matches = {}
    local function considerPeer(peer)
        if type(peer) ~= "table" then return end
        local peerId = tostring(peer.id or "")
        if peerId == "" or peerId == npcId or not isParticipantEligible(peer, at) then
            return
        end
        local px = tonumber(peer.x)
        local py = tonumber(peer.y)
        local pz = tonumber(peer.z) or 0
        if px and py and math.abs(pz - originZ) < 1.0 then
            local dx = px - originX
            local dy = py - originY
            local distSq = dx * dx + dy * dy
            if distSq <= radiusSq then
                matches[#matches + 1] = {
                    record = peer,
                    id = peerId,
                    distSq = distSq,
                }
            end
        end
    end

    if type(sourceList) == "table" then
        for i = 1, #sourceList do
            considerPeer(sourceList[i])
        end
    elseif PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        local nearby = PNC.SpatialIndex.QueryNPCs(originX, originY, radius)
        if type(nearby) == "table" then
            for i = 1, #nearby do
                considerPeer(nearby[i])
            end
        end
    elseif PNC.Registry and type(PNC.Registry.Data) == "table" then
        for _, peer in pairs(PNC.Registry.Data) do
            considerPeer(peer)
        end
    end

    table.sort(matches, function(a, b)
        if math.abs(a.distSq - b.distSq) > 1e-6 then
            return a.distSq < b.distSq
        end
        return a.id < b.id
    end)

    if #matches > Service.MAX_NEIGHBORS then
        local trimmed = {}
        for i = 1, Service.MAX_NEIGHBORS do
            trimmed[i] = matches[i]
        end
        return trimmed
    end
    return matches
end

local function matchesSituationContext(record, sitId, opts)
    local explicitSit = type(opts) == "table" and opts.situationId or nil
    if explicitSit ~= nil then
        return tostring(explicitSit) == sitId
    end
    local adId = tostring(type(opts) == "table" and opts.adId or "")
    if sitId == "situation.lounge_hangout" then
        if adId == "ad.social_lounge" or adId == "ad.rest_seat" then
            return true
        end
        local activity = record.runtime and record.runtime.facilityActivity or nil
        if type(activity) == "table" and activity.seating == true then
            return true
        end
        return false
    end
    if sitId == "situation.camp_chat" then
        if adId == "ad.roam_patrol" or adId == "ad.rest_seat" or adId == "" then
            return true
        end
        local kind = tostring(record.orderSpec and record.orderSpec.kind or "")
        return kind == "camp" or kind == "colony_home" or kind == "roam"
    end
    return true
end

local okUtil, PCUtil = pcall(require, "PsychopatzCore/Collections/PC_Util")
PCUtil = okUtil and PCUtil or nil

local function compareStringAsc(a, b)
    return tostring(a or "") < tostring(b or "")
end

local function sortStrings(list)
    if PCUtil and type(PCUtil.sort) == "function" then
        PCUtil.sort(list, compareStringAsc)
    else
        table.sort(list, compareStringAsc)
    end
end

local function pairKey(sitId, participantIds)
    local sorted = {}
    for i = 1, #participantIds do
        sorted[i] = participantIds[i]
    end
    sortStrings(sorted)
    return sitId .. ":" .. table.concat(sorted, ",")
end

local function setDiagnostic(npcId, entry)
    if npcId == "" then return end
    Service.LastDiagnostics[npcId] = entry
end

---Attempts to trigger a compiled Co-Presence Situation around `record`.
function Service.TryTriggerForNPC(record, at, opts)
    if type(record) ~= "table" or not record.id then
        return false, "INVALID_RECORD"
    end
    local npcId = tostring(record.id)
    local current = nowMs(at)
    if not isParticipantEligible(record, current) then
        setDiagnostic(npcId, {
            at = current,
            triggered = false,
            reason = "INITIATOR_INELIGIBLE",
        })
        return false, "INITIATOR_INELIGIBLE"
    end

    local reg = registry()
    local situations = reg and reg.situations or nil
    if type(situations) ~= "table" then
        setDiagnostic(npcId, {
            at = current,
            triggered = false,
            reason = "SITUATIONS_REGISTRY_UNAVAILABLE",
        })
        return false, "SITUATIONS_REGISTRY_UNAVAILABLE"
    end

    local sitIds = {}
    for sitId in pairs(situations) do
        sitIds[#sitIds + 1] = sitId
    end
    sortStrings(sitIds)

    local lastReason = "NO_MATCHING_SITUATION"
    for i = 1, #sitIds do
        local sitId = sitIds[i]
        local sitSpec = situations[sitId]
        if type(sitSpec) == "table" and matchesSituationContext(record, sitId, opts) then
            local cooldownUntil = tonumber(Service.CooldownUntil[sitId]) or 0
            if current < cooldownUntil then
                lastReason = "SITUATION_COOLDOWN"
            else
                local minParticipants = math.max(2, tonumber(sitSpec.minParticipants) or 2)
                local maxParticipants = math.max(minParticipants, tonumber(sitSpec.maxParticipants) or minParticipants)
                local peers = collectNearbyPeers(record, sitSpec.maxRadius, current, opts)
                if 1 + #peers < minParticipants then
                    lastReason = "INSUFFICIENT_PEERS"
                else
                    local participantIds = { npcId }
                    for j = 1, #peers do
                        if #participantIds >= maxParticipants then break end
                        participantIds[#participantIds + 1] = peers[j].id
                    end
                    local pKey = pairKey(sitId, participantIds)
                    local pairWait = tonumber(Service.PairCooldownUntil[pKey]) or 0
                    if current < pairWait then
                        lastReason = "PAIR_COOLDOWN"
                    else
                        local submitSocial = resolveSubmitter(opts)
                        if not submitSocial then
                            setDiagnostic(npcId, {
                                at = current,
                                situationId = sitId,
                                triggered = false,
                                reason = "SCENE_ADOPTERS_UNAVAILABLE",
                                participants = participantIds,
                            })
                            return false, "SCENE_ADOPTERS_UNAVAILABLE"
                        end
                        local roleMap = {}
                        local roles = type(sitSpec.roles) == "table" and sitSpec.roles or {}
                        local peerRecords = {}
                        for pIdx = 1, #participantIds do
                            local roleName = roles[pIdx] or roles[#roles] or "participant"
                            roleMap[participantIds[pIdx]] = roleName
                            if pIdx >= 2 then
                                local peerObj = peers[pIdx - 1] and peers[pIdx - 1].record
                                    or resolveRecordById(participantIds[pIdx])
                                if peerObj then
                                    peerRecords[#peerRecords + 1] = peerObj
                                end
                            end
                        end
                        local participants, audience = buildParticipantsAndAudience(
                            record, peerRecords, roleMap, sitSpec.maxRadius or Service.AMBIENT_BUBBLE_RADIUS
                        )
                        local seed = selectAmbientTopicSeed(record, sitId, current)
                        local recipientID = participantIds[2]
                        local ok, submitReason, submitResult = submitSocial({
                            id = "copresence:" .. pKey .. ":" .. tostring(math.floor(current / 1000)),
                            motive = seed.motive,
                            relevance = 0.72,
                            priority = 24,
                            eventType = "AMBIENT_SOCIAL_OPPORTUNITY",
                            intent = seed.intent,
                            speechAct = seed.speechAct,
                            subject = seed.subject,
                            topic = seed.topic,
                            storyID = seed.storyID,
                            opportunityId = sitSpec.socialOpportunityId,
                            situationId = sitId,
                            convoFamilyId = sitSpec.convoFamilyId,
                            speakerID = npcId,
                            recipientID = recipientID,
                            participants = participants,
                            audience = audience,
                            roles = roleMap,
                            modifiers = seed.modifiers,
                            perceived = true,
                            ttlMs = 18000,
                            maxTurns = 4,
                            maxSocialSteps = 3,
                            cooldownMs = tonumber(sitSpec.cooldownMs) or Service.DEFAULT_COOLDOWN_MS,
                            areaKey = "copresence:" .. pKey,
                            source = "PNC.CoPresenceService",
                            now = current,
                            at = current,
                        })
                        if ok == true then
                            local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
                            local tuning = Dir and type(Dir.GetSandboxTuning) == "function" and Dir.GetSandboxTuning() or nil
                            local cdScale = (tuning and tonumber(tuning.cooldownScale)) or 1.0
                            local cooldownMs = math.floor((tonumber(sitSpec.cooldownMs) or Service.DEFAULT_COOLDOWN_MS) * cdScale)
                            Service.CooldownUntil[sitId] = current + cooldownMs
                            Service.PairCooldownUntil[pKey] = current + cooldownMs
                            setDiagnostic(npcId, {
                                at = current,
                                situationId = sitId,
                                opportunityId = sitSpec.socialOpportunityId,
                                convoFamilyId = sitSpec.convoFamilyId,
                                triggered = true,
                                reason = "SUBMITTED",
                                participants = participantIds,
                                roles = roleMap,
                            })
                            return true, "SUBMITTED", submitResult
                        else
                            lastReason = tostring(submitReason or "SUBMIT_REJECTED")
                            setDiagnostic(npcId, {
                                at = current,
                                situationId = sitId,
                                triggered = false,
                                reason = lastReason,
                                participants = participantIds,
                            })
                        end
                    end
                end
            end
        end
    end

    setDiagnostic(npcId, {
        at = current,
        triggered = false,
        reason = lastReason,
    })
    return false, lastReason
end

function Service.GetDiagnostics(npcId)
    local key = tostring(npcId or "")
    local entry = Service.LastDiagnostics[key]
    if not entry then return nil end
    if PNC.Core and type(PNC.Core.DeepCopy) == "function" then
        return PNC.Core.DeepCopy(entry)
    end
    return entry
end

function Service.Reset()
    Service.CooldownUntil = {}
    Service.PairCooldownUntil = {}
    Service.AmbientGlobalCooldownUntil = 0
    Service.CrossFactionCooldownUntil = 0
    Service.LastDiagnostics = {}
end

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
        Service.AmbientGlobalCooldownUntil = current + math.floor(Service.AMBIENT_GLOBAL_COOLDOWN_MS * cdScale)
        Service.PairCooldownUntil[pKey] = current + math.floor(Service.AMBIENT_PAIR_COOLDOWN_MS * cdScale)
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

return Service
