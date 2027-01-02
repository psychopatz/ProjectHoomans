if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Service = PNC.CoPresenceService
local I = Service.Internal
local ActorProfile = I.ActorProfile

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
    local maxDist = tonumber(radius) or tonumber(Service.AMBIENT_BUBBLE_RADIUS) or 18
    local maxDistSq = maxDist * maxDist
    for i = 1, #players do
        local pl = players[i]
        if pl and type(pl.getX) == "function" and type(pl.getY) == "function" then
            local px, py = tonumber(pl:getX()) or 0, tonumber(pl:getY()) or 0
            local pz = type(pl.getZ) == "function" and (tonumber(pl:getZ()) or 0) or az
            local dx, dy = px - ax, py - ay
            if math.abs(pz - az) <= 1 and (dx * dx + dy * dy) <= maxDistSq then
                audience[#audience + 1] = pl
            end
        end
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
        elseif (bClass == "family" or bClass == "lover" or bClass == "friend") and not isTense then
            local factionID = record.affiliation and record.affiliation.factionID or nil
            local scopeKey = factionID and ("faction:" .. tostring(factionID)) or "world:nearby"
            local pool = {}
            if stories.Get("core.social.affection_moment")
                and not isStoryOnCooldown(scopeKey, "core.social.affection_moment", now)
            then
                pool[#pool + 1] = {
                    storyID = "core.social.affection_moment",
                    topic = "social_affection",
                    motive = "AFFECTION",
                    intent = "SOCIAL_AFFECTION",
                    speechAct = "CHAT",
                    subject = "AFFECTION",
                }
            end
            if stories.Get("core.social.bond_checkin") then
                pool[#pool + 1] = {
                    storyID = "core.social.bond_checkin",
                    topic = "bond_checkin",
                    motive = "CHECK",
                    intent = "SOCIAL_CHECKIN",
                    speechAct = "ASK",
                    subject = "WELLBEING",
                }
            end
            if stories.Get("convo.quiet_moment.downtime") then
                pool[#pool + 1] = {
                    storyID = "convo.quiet_moment.downtime",
                    topic = "quiet_moment",
                    motive = "CHECK",
                    intent = "SOCIAL_CHECKIN",
                    speechAct = "ASK",
                    subject = "WELLBEING",
                }
            end
            if #pool > 0 then
                storyRotationSeq = (storyRotationSeq % #pool) + 1
                local chosen = pool[storyRotationSeq]
                return {
                    motive = chosen.motive,
                    intent = chosen.intent,
                    speechAct = chosen.speechAct,
                    subject = chosen.subject,
                    topic = chosen.topic,
                    storyID = chosen.storyID,
                    modifiers = { storyID = chosen.storyID, situationId = sitId, bondDriven = true },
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

    local runner = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.AmbientCircleRunner or nil
    if runner and type(runner.SelectStory) == "function" and type(partner) == "table" then
        local circlePick = runner.SelectStory({ record, partner }, {
            situationId = sitId,
            factionID = factionID,
            actorA = record,
            actorB = partner,
            pairContext = pairCtx,
            surface = "live",
        })
        if type(circlePick) == "table" and circlePick.providerID ~= nil
            and type(circlePick.storyID) == "string" and circlePick.storyID ~= ""
            and not isStoryOnCooldown(scopeKey, circlePick.storyID, now)
        then
            return {
                motive = "SOCIALIZE",
                intent = "AMBIENT_BANTER",
                speechAct = "CHAT",
                subject = tostring(circlePick.subject or "AMBIENT"),
                topic = tostring(circlePick.topic or circlePick.storyID),
                storyID = circlePick.storyID,
                tokens = circlePick.tokens,
                modifiers = {
                    storyID = circlePick.storyID,
                    situationId = sitId,
                    providerID = circlePick.providerID,
                },
            }
        end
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


I.resolveRecordById = resolveRecordById
I.buildParticipantsAndAudience = buildParticipantsAndAudience
I.resolvePairDialogueContext = resolvePairDialogueContext
I.selectAmbientTopicSeed = selectAmbientTopicSeed
I.STORY_ID_BY_MOMENT_TOPIC = STORY_ID_BY_MOMENT_TOPIC
I.markStoryCooldown = markStoryCooldown
