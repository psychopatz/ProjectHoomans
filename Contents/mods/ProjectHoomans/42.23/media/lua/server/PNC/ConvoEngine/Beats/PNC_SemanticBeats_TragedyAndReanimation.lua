-- Bond-aware reactive beats for NPC death and Knox zombie reanimation.
-- Prioritizes family > lover > friend > squadmate witnesses in the player's
-- local bubble, allows alerted/in-combat speakers, and records a StoryMoment.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Beats = PNC.ConvoEngine.DialogueBeats or {}
PNC.ConvoEngine.DialogueBeats = Beats

local TRAGEDY_PLAYER_RADIUS = 28
local TRAGEDY_WITNESS_RADIUS = 24
local DEDUPE_MS = 12000

local recentKeys = {}
local recentOrder = {}

local function nowMs(at)
    if at ~= nil then return tonumber(at) or 0 end
    if PNC.Core and type(PNC.Core.Now) == "function" then
        return tonumber(PNC.Core.Now()) or 0
    end
    if type(getTimestampMs) == "function" then
        return tonumber(getTimestampMs()) or 0
    end
    return 0
end

local function isDeduped(key, now)
    local untilAt = tonumber(recentKeys[key]) or 0
    return now < untilAt
end

local function markDeduped(key, now)
    if recentKeys[key] == nil then
        while #recentOrder >= 48 do
            local oldest = table.remove(recentOrder, 1)
            recentKeys[oldest] = nil
        end
        recentOrder[#recentOrder + 1] = key
    end
    recentKeys[key] = now + DEDUPE_MS
end

local function firstNameOf(rec)
    local full = tostring(rec and (rec.name or rec.displayName) or "them")
    local first = string.match(full, "^([^%s]+)")
    return (first and first ~= "") and first or full
end

local ActorProfile = require "PNC/ConvoEngine/ActorDialogueProfile"

local TRAGEDY_WITNESS_DIST_SQ = 18 * 18

local function pickWitnesses(victim, vx, vy, vz, now, targetObj)
    local list = {}
    if PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        list = PNC.SpatialIndex.QueryNPCs(vx, vy, 18) or {}
    elseif type(Beats.GetPlayerBubbleWitnesses) == "function" then
        list = Beats.GetPlayerBubbleWitnesses(now, TRAGEDY_WITNESS_RADIUS) or {}
    end
    local canSeeFn = PNC.Perception and type(PNC.Perception.CanSeeWorldObject) == "function"
        and PNC.Perception.CanSeeWorldObject or nil
    local ranked = {}
    local vid = tostring(victim and victim.id or "")
    for i = 1, #list do
        local rec = list[i]
        if type(rec) == "table" and rec.alive ~= false
            and tostring(rec.id or "") ~= vid
            and not (rec.health and rec.health.state == "incapacitated")
        then
            local rz = tonumber(rec.z) or 0
            local rx = tonumber(rec.x)
            local ry = tonumber(rec.y)
            local distSq = (rx and ry) and (((rx - vx) ^ 2) + ((ry - vy) ^ 2)) or 0
            if math.abs(rz - vz) <= 1 and distSq <= TRAGEDY_WITNESS_DIST_SQ then
                local bond = ActorProfile.ResolveBond(rec, victim)
                local score = tonumber(bond.bondScore) or 15
                if targetObj ~= nil and canSeeFn then
                    local okLos, sees = pcall(canSeeFn, rec, targetObj)
                    if okLos and sees == true then
                        score = score + 12
                    end
                end
                score = score - (distSq * 0.02)
                ranked[#ranked + 1] = { rec = rec, bond = bond, score = score }
            end
        end
    end
    -- Insert-sort tiny ranked list (<= 24 witnesses) without bare table.sort.
    for i = 2, #ranked do
        local cur = ranked[i]
        local j = i - 1
        while j >= 1 and ranked[j].score < cur.score do
            ranked[j + 1] = ranked[j]
            j = j - 1
        end
        ranked[j + 1] = cur
    end
    return ranked
end

Beats.RegisterHook("combat.ally_reanimated", {
    eventTypes = { "combat.ally_reanimated" },
    priority = 88,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        local b = payload.partner or payload.addressee
        if type(a) ~= "table" or type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "reanimated:" .. tostring(payload.victimID or "npc"),
            family = "combat_ally_reanimated",
            poolID = "semantic.corpse.reanimated",
            eventType = "combat_ally_reanimated",
            domain = "social",
            channel = "social",
            topic = tostring(payload.bondTier or "default"),
            openAct = "WARN",
            replyAct = "REACT",
            openRole = payload.reencounter == true and "reencounter" or "open",
            replyRole = "reply",
            priority = 88,
            delayMs = tonumber(payload.openDelayMs) or 1100,
            cooldownMs = 0,
            familyCooldownMs = 0,
            streamKey = "tragedy_reanim:" .. tostring(a.id),
            interrupt = payload.openDelayMs == nil,
            allowInCombat = true,
            acousticClass = "shout",
            tokens = {
                ["target.name"] = tostring(payload.victimName or "them"),
                ["slot.bond.vocative"] = tostring(payload.bondVocative or payload.victimName or "them"),
                ["slot.bond.noun"] = tostring(payload.bondNoun or payload.victimName or "them"),
            },
        })
    end,
})

Beats.RegisterHook("combat.ally_death_witness", {
    eventTypes = { "combat.ally_death_witness" },
    priority = 86,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        local b = payload.partner or payload.addressee
        if type(a) ~= "table" or type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "death:" .. tostring(payload.victimID or "npc"),
            family = "combat_ally_death_witness",
            poolID = "semantic.corpse.death_witness",
            eventType = "combat_ally_death_witness",
            domain = "social",
            channel = "social",
            topic = tostring(payload.bondTier or "default"),
            openAct = "REACT",
            replyAct = "COMFORT",
            openRole = "open",
            replyRole = "reply",
            priority = 86,
            delayMs = 1250,
            allowInCombat = true,
            acousticClass = "shout",
            tokens = {
                ["target.name"] = tostring(payload.victimName or "them"),
                ["slot.bond.vocative"] = tostring(payload.bondVocative or payload.victimName or "them"),
                ["slot.bond.noun"] = tostring(payload.bondNoun or payload.victimName or "them"),
            },
        })
    end,
})

local function emitTragedyBeat(eventName, storyKind, victim, at, targetObj, opts)
    if type(victim) ~= "table" or not victim.id then return false, "victim_missing" end
    local now = nowMs(at)
    local key = eventName .. ":" .. tostring(victim.id)
    if isDeduped(key, now) then return false, "tragedy_deduped" end

    local vx = tonumber(victim.x) or 0
    local vy = tonumber(victim.y) or 0
    local vz = tonumber(victim.z) or 0
    if type(Beats.IsNearAnyPlayer) == "function"
        and not Beats.IsNearAnyPlayer(vx, vy, TRAGEDY_PLAYER_RADIUS)
    then
        return false, "out_of_player_range"
    end

    local ranked = pickWitnesses(victim, vx, vy, vz, now, targetObj)
    local forced = type(opts) == "table" and opts.forcedSpeaker or nil
    if type(forced) == "table" and forced.alive ~= false
        and not (forced.health and forced.health.state == "incapacitated")
    then
        local fBond = ActorProfile.ResolveBond(forced, victim)
        table.insert(ranked, 1, { rec = forced, bond = fBond, score = 999 })
    end
    if #ranked == 0 then return false, "no_witness" end

    local ok, res = false, "no_witness"
    local reencounter = type(opts) == "table" and opts.reencounter == true
    local attempts = math.min(#ranked, 3)
    for idx = 1, attempts do
        local entry = ranked[idx]
        local hesitateKey = "turned_hesitate:" .. tostring(entry.rec.id or "") .. ":" .. tostring(victim.id)
        local sameSpeakerHesitated = eventName == "combat.ally_reanimated" and isDeduped(hesitateKey, now)
        if sameSpeakerHesitated and idx < attempts then
            entry = nil
        end
        if entry then
            local partner = nil
            for pIdx = 1, #ranked do
                if pIdx ~= idx and tostring(ranked[pIdx].rec.id or "") ~= tostring(entry.rec.id or "") then
                    partner = ranked[pIdx].rec
                    break
                end
            end
            ok, res = Beats.Emit(eventName, {
                anchor = entry.rec,
                partner = partner,
                victimID = tostring(victim.id),
                victimName = firstNameOf(victim),
                bondTier = entry.bond.bondTier,
                bondVocative = entry.bond.bondVocative,
                bondNoun = entry.bond.bondNoun,
                reencounter = reencounter,
                openDelayMs = sameSpeakerHesitated and 1500 or nil,
            }, now)
            if ok then break end
        end
    end
    if ok then
        markDeduped(key, now)
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if Dir and type(Dir.RecordStoryMoment) == "function" then
            Dir.RecordStoryMoment("world:nearby", {
                kind = storyKind,
                topic = "post_tragedy",
                actorId = victim.id,
                salience = 92,
                valence = -2,
                ttlMs = 600000,
            }, now)
        end
    end
    return ok == true, res
end

Beats.RegisterHook("combat.ally_turned_hesitation", {
    eventTypes = { "combat.ally_turned_hesitation" },
    priority = 89,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        if type(a) ~= "table" or type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, nil, {
            refPrefix = "turned_hesitate:" .. tostring(payload.victimID or "npc"),
            family = "combat_ally_turned_hesitation",
            poolID = "semantic.corpse.turned_hesitation",
            eventType = "combat_ally_turned_hesitation",
            domain = "social",
            channel = "social",
            topic = tostring(payload.bondTier or "squad"),
            openAct = "REACT",
            openRole = "open",
            priority = 89,
            cooldownMs = 0,
            familyCooldownMs = 0,
            streamKey = "turned_hesitate:" .. tostring(a.id),
            interrupt = true,
            allowInCombat = true,
            acousticClass = "shout",
            tokens = {
                ["target.name"] = tostring(payload.victimName or "them"),
            },
        })
    end,
})

Beats.RegisterHook("combat.ally_mercy_kill", {
    eventTypes = { "combat.ally_mercy_kill" },
    priority = 87,
    cooldownMs = 0,
    evaluate = function(_, payload)
        local a = payload.anchor or payload.speaker
        local b = payload.partner or payload.addressee
        if type(a) ~= "table" or type(Beats.BuildWorldThread) ~= "function" then return nil end
        return Beats.BuildWorldThread(a, b, {
            refPrefix = "mercy_kill:" .. tostring(payload.victimID or "npc"),
            family = "combat_ally_mercy_kill",
            poolID = "semantic.corpse.mercy_kill",
            eventType = "combat_ally_mercy_kill",
            domain = "social",
            channel = "social",
            topic = tostring(payload.bondTier or "squad"),
            openAct = "REACT",
            replyAct = "COMFORT",
            openRole = "open",
            replyRole = "reply",
            priority = 87,
            delayMs = 1200,
            cooldownMs = 0,
            familyCooldownMs = 0,
            streamKey = "mercy_kill:" .. tostring(a.id),
            interrupt = true,
            allowInCombat = true,
            acousticClass = "shout",
            tokens = {
                ["target.name"] = tostring(payload.victimName or "them"),
            },
        })
    end,
})

function Beats.OnTurnedAllyHesitation(speaker, victim, at)
    if type(speaker) ~= "table" or speaker.alive == false or type(victim) ~= "table" then
        return false, "invalid_args"
    end
    local now = nowMs(at)
    local key = "turned_hesitate:" .. tostring(speaker.id or "") .. ":" .. tostring(victim.id or "")
    if isDeduped(key, now) then return false, "tragedy_deduped" end
    local ok, res = Beats.Emit("combat.ally_turned_hesitation", {
        anchor = speaker,
        victimID = tostring(victim.id or "npc"),
        victimName = firstNameOf(victim),
        bondTier = tostring(victim.bondTier or "squad"),
    }, now)
    if ok then markDeduped(key, now) end
    return ok == true, res
end

function Beats.OnTurnedAllyPutDown(killer, victim, at)
    if type(killer) ~= "table" or killer.alive == false or type(victim) ~= "table" then
        return false, "invalid_args"
    end
    local now = nowMs(at)
    local key = "mercy_kill:" .. tostring(victim.id or "")
    if isDeduped(key, now) then return false, "tragedy_deduped" end
    local vx = tonumber(victim.x) or tonumber(killer.x) or 0
    local vy = tonumber(victim.y) or tonumber(killer.y) or 0
    local vz = tonumber(victim.z) or tonumber(killer.z) or 0
    if type(Beats.IsNearAnyPlayer) == "function"
        and not Beats.IsNearAnyPlayer(vx, vy, TRAGEDY_PLAYER_RADIUS)
    then
        return false, "out_of_player_range"
    end
    local bond = ActorProfile and type(ActorProfile.ResolveBond) == "function"
        and ActorProfile.ResolveBond(killer, victim) or nil
    local ranked = pickWitnesses(victim, vx, vy, vz, now, nil)
    local partner = nil
    for i = 1, #ranked do
        if tostring(ranked[i].rec.id or "") ~= tostring(killer.id or "") then
            partner = ranked[i].rec
            break
        end
    end
    local ok, res = Beats.Emit("combat.ally_mercy_kill", {
        anchor = killer,
        partner = partner,
        victimID = tostring(victim.id or "npc"),
        victimName = firstNameOf(victim),
        bondTier = bond and bond.bondTier or "squad",
    }, now)
    if ok then
        markDeduped(key, now)
        local Dir = PNC.ConvoEngine and PNC.ConvoEngine.ConversationDirector or nil
        if Dir and type(Dir.RecordStoryMoment) == "function" then
            Dir.RecordStoryMoment("world:nearby", {
                kind = "put_down_turned_ally",
                topic = "post_tragedy",
                actorId = victim.id,
                salience = 94,
                valence = -2,
                ttlMs = 600000,
            }, now)
        end
    end
    return ok == true, res
end

function Beats.OnNPCReanimated(record, zombie, at, opts)
    return emitTragedyBeat("combat.ally_reanimated", "ally_reanimated", record, at, zombie, opts)
end

function Beats.OnNPCDeathWitnessed(record, _, at, actorObj)
    return emitTragedyBeat("combat.ally_death_witness", "ally_death", record, at, actorObj, nil)
end

function Beats.ResetTragedyRuntime()
    recentKeys = {}
    recentOrder = {}
end

return Beats
