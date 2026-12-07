-- Bond-aware reactive beats for NPC death and Knox zombie reanimation.
-- Prioritizes family > lover > friend > squadmate witnesses in the player's
-- local bubble, allows alerted/in-combat speakers, and records a StoryMoment.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.Semantics = PNC.Semantics or {}

local Beats = PNC.Semantics.DialogueBeats or {}
PNC.Semantics.DialogueBeats = Beats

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

local KINSHIP_TERMS = {
    mother  = { vocative = "Mom",  noun = "my mom" },
    father  = { vocative = "Dad",  noun = "my dad" },
    sister  = { vocative = "sis",  noun = "my sister" },
    brother = { vocative = "bro",  noun = "my brother" },
}

local function resolveBondTerms(bondClass, bondKind, victim)
    local kind = string.lower(tostring(bondKind or ""))
    if KINSHIP_TERMS[kind] then
        return KINSHIP_TERMS[kind].vocative, KINSHIP_TERMS[kind].noun
    end
    local name = firstNameOf(victim)
    if bondClass == "friend" then
        return name, "my friend"
    end
    return name, name
end

local function resolveBondTier(witness, victim)
    if type(witness) ~= "table" or type(victim) ~= "table" then return "default", 0, "" end
    local rels = PNC.Relationships
    local key = "npc:" .. tostring(victim.id or "")
    local row = nil
    if rels and type(rels.Get) == "function" then
        row = rels.Get(witness.id, key) or rels.Get(witness.id, tostring(victim.id or ""))
    end
    if type(row) ~= "table" and type(witness.social) == "table"
        and type(witness.social.relationships) == "table"
    then
        row = witness.social.relationships[key] or witness.social.relationships[tostring(victim.id or "")]
    end
    local bond = type(row) == "table" and type(row.bond) == "table" and row.bond or nil
    local bondClass = bond and string.lower(tostring(bond.class or "")) or ""
    local bondKind = bond and string.lower(tostring(bond.kind or "")) or ""
    local relState = type(row) == "table"
        and string.lower(tostring(row.state or row.category or "")) or ""
    local approval = type(row) == "table" and (tonumber(row.approval) or 0) or 0

    if bondClass == "family" or relState == "family" then return "family", 100, bondKind end
    if bondClass == "lover" or relState == "lover" then return "lover", 95, bondKind end
    if bondClass == "friend" or relState == "friend" or approval >= 35 then return "friend", 75, bondKind end

    local fW = witness.affiliation and witness.affiliation.factionID or witness.factionID
    local fV = victim.affiliation and victim.affiliation.factionID or victim.factionID
    if fW and fV and tostring(fW) == tostring(fV) then
        return "squad", 45, ""
    end
    if witness.ownerOnlineID ~= nil and witness.ownerOnlineID == victim.ownerOnlineID then
        return "squad", 45, ""
    end
    return "default", 15, ""
end

local function pickWitnesses(victim, vx, vy, vz, now)
    local list = {}
    if type(Beats.GetPlayerBubbleWitnesses) == "function" then
        list = Beats.GetPlayerBubbleWitnesses(now, TRAGEDY_WITNESS_RADIUS) or {}
    elseif PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
        list = PNC.SpatialIndex.QueryNPCs(vx, vy, TRAGEDY_WITNESS_RADIUS) or {}
    end
    local best, bestScore, bestTier, bestKind = nil, -1, "default", ""
    local second, secondScore = nil, -1
    local vid = tostring(victim and victim.id or "")
    for i = 1, #list do
        local rec = list[i]
        if type(rec) == "table" and rec.alive ~= false and tostring(rec.id or "") ~= vid then
            local rz = tonumber(rec.z) or 0
            if math.abs(rz - vz) <= 1 then
                local tier, score, kind = resolveBondTier(rec, victim)
                if score > bestScore then
                    second, secondScore = best, bestScore
                    best, bestScore, bestTier, bestKind = rec, score, tier, kind
                elseif score > secondScore then
                    second, secondScore = rec, score
                end
            end
        end
    end
    return best, second, bestTier, bestKind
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
            allowInCombat = true,
            acousticClass = "shout",
            tokens = {
                ["slot.victim.name"] = tostring(payload.victimName or "them"),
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
                ["slot.victim.name"] = tostring(payload.victimName or "them"),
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

    local anchor, partner, bondTier, bondKind = pickWitnesses(victim, vx, vy, vz, now)
    if not anchor then return false, "no_witness" end
    local vocative, noun = resolveBondTerms(bondTier, bondKind, victim)

    local ok, res = Beats.Emit(eventName, {
        anchor = anchor,
        partner = partner,
        victimID = tostring(victim.id),
        victimName = firstNameOf(victim),
        bondTier = bondTier,
        bondVocative = vocative,
        bondNoun = noun,
    }, now)
    if ok then
        markDeduped(key, now)
        local Dir = PNC.Semantics and PNC.Semantics.ConversationDirector or nil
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
