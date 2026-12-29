-- Unified deterministic disposition and affect projection for ConvoEngine.
-- Delegates traits-only baseline derivation to PsychopatzCore.ActorPersonality
-- (zero duplicate FALLBACK_TRAIT_DELTAS). Read-only: never mutates actor storage.
-- Pure Kahlua2-safe Lua 5.1 (zero per-tick loops).

local okPers, ActorPersonality = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
if not okPers or type(ActorPersonality) ~= "table" then
    ActorPersonality = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Projection = PNC.ConvoEngine.DispositionProjection or {}
PNC.ConvoEngine.DispositionProjection = Projection

Projection.VERSION = 2

Projection.DIMENSIONS = {
    "bravery", "confidence", "aggression", "compassion",
    "sociability", "forgiveness", "materialism", "loyalty",
}

Projection.DEMEANOR_AXES = {
    "moraleHope", "scarcityAnxiety", "vigilanceFear",
    "hostilityIrritability", "griefStress", "confidencePressure",
}

Projection.STYLES = {
    "brave", "aggressive", "shaken", "supportive",
    "cold", "reserved", "practical", "default",
}

local Internal = {}
local attachStyle = require "PNC/ConvoEngine/DispositionProjection_Style"
if type(attachStyle) == "function" then attachStyle(Projection, Internal) end

local clamp = Internal.clamp
local round2 = Internal.round2
local hasNumericSource = Internal.hasNumericSource
local normalizeDemeanor = Internal.normalizeDemeanor
local normalizeCondition = Internal.normalizeCondition
local normalizeDispositionTable = Internal.normalizeDispositionTable

local function pickNumericSource(actor, opts)
    if type(opts) == "table" then
        if hasNumericSource(opts.baseDisposition) then return opts.baseDisposition end
        if hasNumericSource(opts.personality) then return opts.personality end
        if hasNumericSource(opts.disposition) then return opts.disposition end
    end
    if type(actor) ~= "table" then return nil end
    if hasNumericSource(actor.baseDisposition) then return actor.baseDisposition end
    if hasNumericSource(actor.personality) then return actor.personality end
    if type(actor.socialProfile) == "table" then
        if hasNumericSource(actor.socialProfile.personality) then return actor.socialProfile.personality end
        if hasNumericSource(actor.socialProfile) then return actor.socialProfile end
    end
    if type(actor.social) == "table" and hasNumericSource(actor.social.personality) then
        return actor.social.personality
    end
    if hasNumericSource(actor.disposition) then return actor.disposition end
    return nil
end

local function ensureTraitCatalogLoaded()
    local ct = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if ct and type(ct.Definitions) == "table" and ct.Definitions["pnc_berserker"] then return end
    if not (PNC and PNC.NPCTraits and PNC.NPCTraits.Definitions and PNC.NPCTraits.Definitions["pnc_berserker"]) then
        pcall(require, "PNC/Core/Traits/PNC_NPCTraitRegistry")
        pcall(require, "PNC/Core/Traits/PNC_NPCTraitDefinitions")
    end
end

local function collectTraitIDs(actor, opts)
    local out = {}
    local seen = {}
    local function addFrom(src)
        if type(src) ~= "table" then return end
        for k, v in pairs(src) do
            local id = nil
            if type(k) == "string" and v == true then id = k
            elseif type(v) == "string" and v ~= "" then id = v
            elseif type(v) == "table" then id = v.id or v.type or v.name end
            if type(id) == "string" and id ~= "" and not seen[id] then
                seen[id] = true
                out[#out + 1] = id
            end
        end
    end
    if type(opts) == "table" then addFrom(opts.traits); addFrom(opts.playerTraits) end
    if type(actor) == "table" then
        addFrom(actor.npcTraits); addFrom(actor.dynamicTraits)
        addFrom(actor.traits); addFrom(actor.playerTraits)
    end
    return out
end

local function deriveBaselineViaCore(actor, opts)
    local traitIDs = collectTraitIDs(actor, opts)
    if #traitIDs > 0 then ensureTraitCatalogLoaded() end
    local seed = (type(opts) == "table" and (opts.identitySeed or opts.seed))
        or (type(actor) == "table" and (actor.identitySeed or actor.seed))
        or nil
    local pers = ActorPersonality or (PsychopatzCore and PsychopatzCore.ActorPersonality) or nil
    local axes = nil
    if pers and type(pers.Resolve) == "function" then
        local synth = {
            id = (type(actor) == "table" and (actor.id or actor.actorID or actor.actorId)) or "npc",
            identitySeed = seed,
            role = (type(actor) == "table" and (actor.role or actor.archetypeID)) or nil,
            traits = traitIDs,
        }
        local prof = pers.Resolve(synth, { neutralBase = (seed == nil or seed == ""), skipCache = true })
        axes = type(prof) == "table" and prof.axes or nil
    end
    local base = normalizeDispositionTable(axes)
    return base, traitIDs
end

function Projection.Resolve(actor, opts)
    opts = type(opts) == "table" and opts or {}

    local numericSource = pickNumericSource(actor, opts)
    local baseDisposition
    local derivedFromTraits = false
    local appliedTraits = {}

    if numericSource then
        baseDisposition = normalizeDispositionTable(numericSource)
    else
        baseDisposition, appliedTraits = deriveBaselineViaCore(actor, opts)
        derivedFromTraits = #appliedTraits > 0
    end

    local temporaryDemeanor = normalizeDemeanor(actor, opts)
    local cond = normalizeCondition(actor, opts)

    local moraleHope = temporaryDemeanor.moraleHope
    local scarcityAnxiety = temporaryDemeanor.scarcityAnxiety
    local vigilanceFear = temporaryDemeanor.vigilanceFear
    local hostilityIrritability = temporaryDemeanor.hostilityIrritability
    local griefStress = temporaryDemeanor.griefStress
    local confidencePressure = temporaryDemeanor.confidencePressure

    local panicPenalty = math.max(0, cond.panic - 0.40) * 65
    local stressPenalty = math.max(0, cond.stress - 0.35) * 36
    local fatiguePenalty = math.max(0, cond.fatigue - 0.50) * 30
    local injuryPenalty = cond.injury * 25
        + (cond.bleeding and 10 or 0)
        + math.max(0, cond.pain - 0.35) * 18

    local effective = {
        bravery = baseDisposition.bravery + 0.35 * moraleHope - 0.60 * vigilanceFear
            - 0.50 * griefStress - 0.50 * confidencePressure
            - panicPenalty - stressPenalty * 0.60 - fatiguePenalty * 0.40 - injuryPenalty * 0.50,
        confidence = baseDisposition.confidence + 0.45 * moraleHope - 0.20 * scarcityAnxiety
            - 0.55 * vigilanceFear - 0.55 * griefStress - 0.70 * confidencePressure
            - panicPenalty * 1.10 - stressPenalty * 0.80 - fatiguePenalty * 0.50 - injuryPenalty * 0.70,
        aggression = baseDisposition.aggression - 0.15 * moraleHope + 0.20 * scarcityAnxiety
            + 0.65 * hostilityIrritability + stressPenalty * 0.45 - fatiguePenalty * 0.25,
        compassion = baseDisposition.compassion + 0.25 * moraleHope - 0.25 * scarcityAnxiety
            - 0.40 * hostilityIrritability - 0.15 * griefStress - stressPenalty * 0.35 - fatiguePenalty * 0.20,
        sociability = baseDisposition.sociability + 0.30 * moraleHope - 0.20 * vigilanceFear
            - 0.35 * hostilityIrritability - 0.40 * griefStress
            - panicPenalty * 0.40 - stressPenalty * 0.30 - fatiguePenalty * 0.50 - injuryPenalty * 0.30,
        forgiveness = baseDisposition.forgiveness + 0.25 * moraleHope - 0.30 * scarcityAnxiety
            - 0.15 * vigilanceFear - 0.45 * hostilityIrritability - stressPenalty * 0.35 - fatiguePenalty * 0.25,
        materialism = baseDisposition.materialism + 0.50 * scarcityAnxiety - 0.15 * moraleHope,
        loyalty = baseDisposition.loyalty + 0.20 * moraleHope - 0.15 * scarcityAnxiety - 0.25 * hostilityIrritability,
    }

    for index = 1, #Projection.DIMENSIONS do
        local dim = Projection.DIMENSIONS[index]
        effective[dim] = round2(clamp(effective[dim], 0, 100))
    end

    local styleProfile = Projection.ResolveStyle(effective, cond, opts)

    local resolvedFeeling = nil
    local Feeling = (PsychopatzCore and PsychopatzCore.Feeling) or nil
    if not Feeling then
        local okF, loadedF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        if okF and type(loadedF) == "table" then Feeling = loadedF end
    end
    if Feeling and type(Feeling.Resolve) == "function" then
        local actorRef = type(actor) == "table" and actor or { actorID = tostring(opts.actorID or "npc") }
        local fCtx = {
            actorID = actorRef.coreActorID or actorRef.actorID or actorRef.actorId or actorRef.id,
            relationshipState = opts.relationshipState,
            approval = opts.approval, respect = opts.respect, familiarity = opts.familiarity,
            panicked = (cond.panic >= 0.45) or (vigilanceFear >= 18),
            grieving = (griefStress >= 15),
            injured = (cond.injury >= 0.25) or cond.bleeding or (cond.pain >= 0.45),
            tired = (cond.fatigue >= 0.60),
            hungry = (scarcityAnxiety >= 18),
            annoyed = (hostilityIrritability >= 16),
            hostilityCount = (hostilityIrritability >= 28) and 2 or nil,
        }
        if moraleHope >= 18 and (tonumber(fCtx.approval) or 0) >= 0 then
            fCtx.approval = math.max(tonumber(fCtx.approval) or 0, 30)
        end
        resolvedFeeling = Feeling.Resolve(actorRef, fCtx)
    end

    return {
        schemaVersion = Projection.VERSION,
        baseDisposition = baseDisposition,
        temporaryDemeanor = temporaryDemeanor,
        effectiveDisposition = effective,
        condition = cond,
        styleProfile = styleProfile,
        derivedFromTraits = derivedFromTraits,
        appliedTraits = appliedTraits,
        feeling = resolvedFeeling and resolvedFeeling.feeling or "calm",
        feelingFamily = resolvedFeeling and resolvedFeeling.feelingFamily or "baseline",
        feelingIntensity = resolvedFeeling and resolvedFeeling.feelingIntensity or "mild",
        secondaryFeeling = resolvedFeeling and resolvedFeeling.secondaryFeeling or nil,
        feelingSource = resolvedFeeling and resolvedFeeling.source or "baseline",
        feelingReasons = resolvedFeeling and resolvedFeeling.reasons or nil,
        feelingTrace = (Feeling and resolvedFeeling and type(Feeling.FormatTrace) == "function")
            and Feeling.FormatTrace(resolvedFeeling) or nil,
    }
end

return Projection
