-- Bounded witness banter service for completed social affection scenes
-- (e.g., siblings teasing Mom & Dad, or squadmates commenting on a hug/kiss).
-- RAM-only cooldowns (0 bytes persisted), zero OnTick loops.
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
require "PsychopatzCore/Dialogue/Social/social_affection"

PNC = PNC or {}
PNC.Choreography = PNC.Choreography or {}

local Witness = PNC.Choreography.SocialWitness or {}
PNC.Choreography.SocialWitness = Witness

Witness.VERSION = 1
Witness.RADIUS_TILES = 8.0
Witness.DEFAULT_CHANCE = 0.25
Witness.COOLDOWN_MS = 180000

Witness._cooldownUntil = Witness._cooldownUntil or {}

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

local function isWitnessEligible(rec, actorAId, actorBId, current)
    if type(rec) ~= "table" or rec.alive == false then return false end
    local id = tostring(rec.id or "")
    if id == "" or id == tostring(actorAId) or id == tostring(actorBId) then
        return false
    end
    if tostring(rec.tacticalClass or "") == "hostile" then return false end
    local hMode = string.lower(tostring(rec.hostility and rec.hostility.mode or ""))
    if hMode == "hostile" then return false end
    local lbc = PNC.LiveBodyControl
    if lbc then
        if type(lbc.IsPresentationCombatActive) == "function"
            and lbc.IsPresentationCombatActive(rec)
        then
            return false
        end
        if type(lbc.IsSleeping) == "function" and lbc.IsSleeping(rec) then
            return false
        end
    end
    local cdUntil = tonumber(Witness._cooldownUntil[id]) or 0
    if current < cdUntil then return false end
    return true
end

local function resolveWitnessBond(witnessRec, actorAId, actorBId)
    local rels = PNC.Relationships
    local function checkOne(targetId)
        if not targetId or targetId == "" then return nil end
        local key = string.sub(targetId, 1, 4) == "npc:" and targetId
            or (string.sub(targetId, 1, 7) == "player:" and targetId or ("npc:" .. targetId))
        if rels and PNC.RelationshipTypes ~= nil and type(rels.GetDurableBond) == "function" then
            local b = rels.GetDurableBond(witnessRec.id, key)
            if type(b) == "table" and b.class and b.class ~= "none" then
                return string.lower(tostring(b.class))
            end
        end
        local stored = witnessRec.social and witnessRec.social.relationships
            and (witnessRec.social.relationships[key] or witnessRec.social.relationships[targetId]) or nil
        if type(stored) == "table" and type(stored.bond) == "table"
            and stored.bond.class and stored.bond.class ~= "none"
        then
            return string.lower(tostring(stored.bond.class))
        end
        return nil
    end
    local bA = checkOne(tostring(actorAId or ""))
    if bA == "family" then return "family" end
    local bB = checkOne(tostring(actorBId or ""))
    if bB == "family" then return "family" end
    if bA == "friend" or bA == "lover" or bB == "friend" or bB == "lover" then
        return "friend"
    end
    return "none"
end

function Witness.NotifyAffectionCompleted(actorAId, actorBId, interactionId, opts)
    opts = type(opts) == "table" and opts or {}
    local current = nowMs(opts.now)
    local chance = tonumber(opts.chance) or Witness.DEFAULT_CHANCE
    local roll = tonumber(opts.roll)
    if opts.force ~= true then
        if roll == nil then
            roll = (ZombRand and (ZombRand(100) / 100.0)) or math.random()
        end
        if roll > chance then
            return false, "roll_skipped"
        end
    end

    local candidates = opts.candidates
    if type(candidates) ~= "table" then
        local reg = PNC.Registry
        local anchor = reg and type(reg.Get) == "function"
            and (reg.Get(actorAId) or reg.Get(actorBId)) or nil
        local ax = tonumber(opts.x) or (anchor and tonumber(anchor.x))
        local ay = tonumber(opts.y) or (anchor and tonumber(anchor.y))
        if ax and ay and PNC.SpatialIndex and type(PNC.SpatialIndex.QueryNPCs) == "function" then
            candidates = PNC.SpatialIndex.QueryNPCs(ax, ay, Witness.RADIUS_TILES) or {}
        else
            candidates = {}
        end
    end

    local chosen = nil
    local chosenBond = "none"
    for i = 1, #candidates do
        local rec = candidates[i]
        if isWitnessEligible(rec, actorAId, actorBId, current) then
            local b = resolveWitnessBond(rec, actorAId, actorBId)
            if not chosen or (b == "family" and chosenBond ~= "family") then
                chosen = rec
                chosenBond = b
                if chosenBond == "family" then break end
            end
        end
    end
    if not chosen then
        return false, "no_eligible_witness"
    end

    Witness._cooldownUntil[tostring(chosen.id)] = current + Witness.COOLDOWN_MS

    local line = Dialogue.Select("social.affection.witness", {
        actorID = tostring(chosen.id),
        witnessBond = chosenBond,
        topic = tostring(interactionId or "affection"),
    }, nil, "witness:" .. tostring(chosen.id) .. ":" .. tostring(current))

    if type(line) ~= "string" or line == "" then
        return false, "no_witness_line"
    end

    local transport = opts.transport or (PNC.ConvoEngine and PNC.ConvoEngine.SpeechTransport) or nil
    if transport and type(transport.Deliver) == "function" then
        transport.Deliver(chosen, current, {
            eventType = "social_affection_witness",
            eventRef = "aff_wit:" .. tostring(chosen.id) .. ":" .. tostring(current),
            act = "REACT",
            topic = "affection_witness",
            text = line,
            poolID = "social.affection.witness",
            lane = "beat",
            priority = 30,
            witnessRadius = 16,
            ttlMs = 4500,
        })
    end

    return true, tostring(chosen.id), line, chosenBond
end

function Witness.Reset()
    Witness._cooldownUntil = {}
end

return Witness
