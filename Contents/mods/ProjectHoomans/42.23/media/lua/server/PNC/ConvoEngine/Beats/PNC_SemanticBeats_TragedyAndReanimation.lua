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

local function pickWitnesses(victim, vx, vy, vz, now)
    local list = {}
    if type(Beats.GetPlayerBubbleWitnesses) == "function" then
        list = Beats.GetPlayerBubbleWitnesses(now, TRAGEDY_WITNESS_RADIUS) or {}
    elseif PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        list = PNC.SpatialIndex.QueryNPCs(vx, vy, TRAGEDY_WITNESS_RADIUS) or {}
    end
    local best, bestScore, bestBond = nil, -1, nil
    local second, secondScore = nil, -1
    local vid = tostring(victim and victim.id or "")
    for i = 1, #list do
        local rec = list[i]
        if type(rec) == "table" and rec.alive ~= false and tostring(rec.id or "") ~= vid then
            local rz = tonumber(rec.z) or 0
            if math.abs(rz - vz) <= 1 then
                local bond = ActorProfile.ResolveBond(rec, victim)
                if bond.bondScore > bestScore then
                    second, secondScore = best, bestScore
                    best, bestScore, bestBond = rec, bond.bondScore, bond
                elseif bond.bondScore > secondScore then
                    second, secondScore = rec, bond.bondScore
                end
            end
        end
    end
    return best, second, bestBond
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
            openRole = "open",
            replyRole = "reply",
            priority = 88,
            delayMs = 1100,
            cooldownMs = 0,
            familyCooldownMs = 0,
            streamKey = "tragedy_reanim:" .. tostring(a.id),
            interrupt = true,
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

local function emitTragedyBeat(eventName, storyKind, victim, at)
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

    local anchor, partner, bond = pickWitnesses(victim, vx, vy, vz, now)
    if not anchor or not bond then return false, "no_witness" end

    local ok, res = Beats.Emit(eventName, {
        anchor = anchor,
        partner = partner,
        victimID = tostring(victim.id),
        victimName = firstNameOf(victim),
        bondTier = bond.bondTier,
        bondVocative = bond.bondVocative,
        bondNoun = bond.bondNoun,
    }, now)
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
    local _, partner = pickWitnesses(victim, vx, vy, vz, now)
    if partner and tostring(partner.id or "") == tostring(killer.id or "") then
        partner = nil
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

function Beats.OnNPCReanimated(record, _, at)
    return emitTragedyBeat("combat.ally_reanimated", "ally_reanimated", record, at)
end

function Beats.OnNPCDeathWitnessed(record, _, at)
    return emitTragedyBeat("combat.ally_death_witness", "ally_death", record, at)
end

function Beats.ResetTragedyRuntime()
    recentKeys = {}
    recentOrder = {}
end

return Beats
