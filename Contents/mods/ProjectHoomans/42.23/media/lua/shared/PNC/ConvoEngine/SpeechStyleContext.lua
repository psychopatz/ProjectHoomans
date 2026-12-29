-- Transient, deterministic speech-style projection.
-- Delegates voice register, social style, verbosity, warmth, and PAD tone derivation
-- to Core PsychopatzActorPersonality_Voice + PAD (L2), keeping PH's exact public schema.
-- Kahlua2-safe Lua 5.1; <= 210 LOC.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ActorPersonality = require "PsychopatzCore/Actors/PsychopatzActorPersonality"
local PAD = require "PsychopatzCore/Actors/PsychopatzFeeling_PAD"
local ActorContext = require "PNC/ConvoEngine/PNC_ActorConversationContext"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Style = PNC.ConvoEngine.SpeechStyleContext or {}
PNC.ConvoEngine.SpeechStyleContext = Style

Style.VERSION = 2
Style.SCHEMA = "speech.style.context.v1"

local DIMENSIONS = { "warmth", "formality", "directness", "verbosity", "hostility", "openness", "deference" }

local function clamp(v)
    v = tonumber(v) or 0.5
    if v < 0 then v = 0 elseif v > 1 then v = 1 end
    return math.floor(v * 1000 + 0.5) / 1000
end

local function num(v, fallback)
    v = tonumber(v)
    if v == nil or v ~= v or v == math.huge or v == -math.huge then return fallback end
    return v
end

local function to100(v)
    local n = num(v, 0.5)
    return (n <= 1.0 and n >= 0) and (n * 100) or n
end

local function normSigned(v)
    return math.max(0, math.min(1, (num(v, 0) + 100) / 200))
end

local function resolveVariant(values, voice)
    if values.hostility >= 0.68 or (values.openness <= 0.25 and values.hostility >= 0.55) then
        return "guarded"
    end
    if values.verbosity <= 0.32 or values.directness >= 0.76 then return "terse" end
    if values.warmth >= 0.67 and values.openness >= 0.55 then return "warm" end
    local style = voice and voice.socialStyle or "neutral"
    if style == "guarded" or style == "terse" or style == "warm" then return style end
    return "neutral"
end

function Style.Resolve(source)
    local context = type(source) == "table" and source or {}
    local actor = type(context.actorConversationContext) == "table"
        and context.actorConversationContext or ActorContext.Build(context)
    local personality = actor.personality or {}
    local relationship = actor.relationship or {}
    local bond = actor.bond or {}
    local roles = actor.roles or {}
    local situation = actor.situation or {}

    local provenance = {
        personality = { "core_actor_personality_voice" },
        relationship = {}, traits = {}, temporaryDemeanor = {},
        roles = {}, situation = {}, bond = {},
    }

    local DP = PNC and PNC.ConvoEngine and PNC.ConvoEngine.DispositionProjection or nil
    local proj = type(context.dispositionProjection) == "table" and context.dispositionProjection or nil
    if not proj and DP and type(DP.Resolve) == "function" then
        local record = type(context.npcRecord) == "table" and context.npcRecord
            or (type(context.actor) == "table" and context.actor or actor)
        proj = DP.Resolve(record, {
            personality = type(context.npcPersonality) == "table" and context.npcPersonality or personality,
            traits = actor.traits or context.npcTraits,
            playerTraits = context.playerTraits,
            condition = context.condition or (type(context.npcRecord) == "table" and context.npcRecord.conditionStats) or nil,
            temporaryDemeanor = context.temporaryDemeanor or actor.temporaryDemeanor,
            relationshipState = relationship.state,
            isHostile = roles.hostile == true,
            tactical = roles.role == "guard" or roles.role == "soldier" or roles.role == "scout",
            identitySeed = context.identitySeed,
        })
    end

    local eff = (proj and type(proj.effectiveDisposition) == "table") and proj.effectiveDisposition or personality
    local axes100 = {
        compassion = to100(eff.compassion), sociability = to100(eff.sociability),
        materialism = to100(eff.materialism), aggression = to100(eff.aggression),
        loyalty = to100(eff.loyalty), forgiveness = to100(eff.forgiveness), bravery = to100(eff.bravery),
    }

    -- Delegate primary voice & PAD derivation directly to Core ActorPersonality_Voice + PAD.
    local padSnap = type(context.pad) == "table" and context.pad or nil
    if not padSnap and PAD and type(PAD.Baseline) == "function" then
        local feelingMod = PsychopatzCore and PsychopatzCore.Feeling or nil
        if feelingMod and type(feelingMod.GetPAD) == "function" and type(context.actor) == "table" then
            padSnap = feelingMod.GetPAD(context.actor)
        elseif type(context.padContext) == "table" then
            padSnap = PAD.Baseline(axes100, context.padContext)
        end
    end
    local moodHint = (roles.hostile or relationship.state == "enemy") and "hostile"
        or (situation.inCombat and "panicked")
        or (padSnap and (tonumber(padSnap.v) or 0) <= -30 and "angry")
        or (proj and proj.feeling) or "calm"
    local voice = (ActorPersonality and type(ActorPersonality.DeriveVoice) == "function")
        and ActorPersonality.DeriveVoice(axes100, context.actor or actor, moodHint, context.speechStyle)
        or { voiceRegister = "guarded", socialStyle = "neutral", verbosity = "normal", profanityStyle = "mild", warmth = "steady" }

    local values = {
        warmth = 0.5 + (axes100.compassion - 50) * 0.003 + (axes100.sociability - 50) * 0.0022 + (axes100.forgiveness - 50) * 0.0022,
        openness = 0.5 + (axes100.sociability - 50) * 0.003 + (axes100.forgiveness - 50) * 0.0018,
        formality = 0.5 + (axes100.materialism - 50) * 0.0014,
        directness = 0.5 + (axes100.aggression - 50) * 0.0018 + (axes100.bravery - 50) * 0.0016,
        hostility = 0.5 + (axes100.aggression - 50) * 0.0024 - (axes100.forgiveness - 50) * 0.0010,
        deference = 0.5 + (axes100.loyalty - 50) * 0.0016 - (axes100.bravery - 50) * 0.0005,
        verbosity = 0.5 + (axes100.sociability - 50) * 0.0022,
    }

    if padSnap then
        local pv = num(padSnap.v, 0) / 100
        local pa = num(padSnap.a, 0) / 100
        values.warmth = values.warmth + pv * 0.14
        values.hostility = values.hostility - pv * 0.16 + math.max(0, pa) * 0.08
        values.verbosity = values.verbosity - math.max(0, pa) * 0.10
        provenance.situation[#provenance.situation + 1] = "core_pad"
    end

    local socialStyle = string.lower(tostring(personality.socialStyle or ""))
    if socialStyle == "friendly" or socialStyle == "protective" then
        values.warmth, values.openness, values.verbosity = values.warmth + 0.14, values.openness + 0.10, values.verbosity + 0.06
    elseif socialStyle == "withdrawn" or socialStyle == "reserved" then
        values.warmth, values.openness, values.verbosity, values.directness = values.warmth - 0.08, values.openness - 0.18, values.verbosity - 0.10, values.directness + 0.04
    end

    local approval, respect = normSigned(relationship.approval), normSigned(relationship.respect)
    values.warmth = values.warmth + (approval - 0.5) * 0.28
    values.deference = values.deference + (respect - 0.5) * 0.18
    values.openness = values.openness + (num(relationship.familiarity, 0) / 100 - 0.5) * 0.28
    local negApp, negResp = math.max(0, 0.5 - approval), math.max(0, 0.5 - respect)
    if negApp > 0 or negResp > 0 then
        values.hostility = values.hostility + negApp * 0.46 + negResp * 0.28
        values.directness = values.directness + negApp * 0.18 + negResp * 0.12
        values.openness = values.openness - negApp * 0.12 - negResp * 0.08
        provenance.relationship[#provenance.relationship + 1] = "negative_standing_pressure"
    end
    if relationship.state == "friend" then values.warmth, values.openness = values.warmth + 0.12, values.openness + 0.10
    elseif relationship.state == "rival" then values.hostility, values.openness = values.hostility + 0.13, values.openness - 0.10
    elseif relationship.state == "enemy" then values.hostility, values.openness, values.directness = values.hostility + 0.28, values.openness - 0.22, values.directness + 0.12 end
    if relationship.identityTrust == "trusted" then values.openness = values.openness + 0.12
    elseif relationship.identityTrust == "untrustworthy" then values.openness, values.hostility = values.openness - 0.20, values.hostility + 0.10 end

    if bond.class == "family" then values.warmth, values.openness = values.warmth + 0.08, values.openness + 0.05
    elseif bond.class == "lover" then values.warmth, values.openness, values.deference = values.warmth + 0.10, values.openness + 0.08, values.deference - 0.02
    elseif bond.class == "friend" then values.warmth, values.openness = values.warmth + 0.04, values.openness + 0.04 end

    if roles.hostile then values.hostility, values.directness, values.verbosity = values.hostility + 0.30, values.directness + 0.18, values.verbosity - 0.10 end
    if roles.trader then values.formality, values.deference = values.formality + 0.08, values.deference + 0.04 end
    if roles.companion then values.warmth = values.warmth + 0.04 end
    if situation.activeBehavior == "busy" or situation.activeBehavior == "searching" or situation.activeBehavior == "fleeing" then
        values.verbosity, values.directness = values.verbosity - 0.16, values.directness + 0.08
    end
    if situation.inCombat then values.hostility, values.directness, values.verbosity = values.hostility + 0.28, values.directness + 0.22, values.verbosity - 0.20 end
    if situation.healthState == "critical" or situation.healthState == "injured" or situation.healthState == "wounded" then
        values.verbosity = values.verbosity - 0.06
    end

    if proj and proj.derivedFromTraits == true and type(proj.appliedTraits) == "table" then
        for i = 1, #proj.appliedTraits do provenance.traits[#provenance.traits + 1] = tostring(proj.appliedTraits[i]) end
    end
    if proj and type(proj.temporaryDemeanor) == "table" then
        for axis, delta in pairs(proj.temporaryDemeanor) do
            if (tonumber(delta) or 0) ~= 0 then provenance.temporaryDemeanor[#provenance.temporaryDemeanor + 1] = tostring(axis) end
        end
        PC_Util.sort(provenance.temporaryDemeanor, PC_Util.compareMixedAsc)
    end

    for i = 1, #DIMENSIONS do values[DIMENSIONS[i]] = clamp(values[DIMENSIONS[i]]) end
    local resolvedVariant = resolveVariant(values, voice)
    return {
        schemaVersion = Style.VERSION, schema = Style.SCHEMA, variant = resolvedVariant,
        voice = voice, voiceRegister = voice.voiceRegister,
        styleProfile = proj and proj.styleProfile or nil,
        baseDisposition = proj and proj.baseDisposition or nil,
        temporaryDemeanor = proj and proj.temporaryDemeanor or nil,
        effectiveDisposition = proj and proj.effectiveDisposition or nil,
        feeling = proj and proj.feeling or "calm",
        feelingFamily = proj and proj.feelingFamily or "baseline",
        feelingIntensity = proj and proj.feelingIntensity or "mild",
        secondaryFeeling = proj and proj.secondaryFeeling or nil,
        feelingTrace = proj and proj.feelingTrace or nil,
        reason = resolvedVariant == "guarded" and "hostile_or_defensive_context" or "core_voice_pad_style_resolution",
        dimensions = values,
        bond = { class = bond.class, kind = bond.kind, term = bond.term },
        provenance = provenance, revisions = actor.revisions,
        privacy = { genderUsed = false, privateProfileFieldsUsed = false, semanticMeaningChanged = false },
    }
end

function Style.PublicView(value)
    value = type(value) == "table" and value or {}
    return {
        schemaVersion = value.schemaVersion, schema = value.schema,
        variant = value.variant or "neutral", voiceRegister = value.voiceRegister,
        feeling = value.feeling or "calm", feelingFamily = value.feelingFamily or "baseline",
        feelingIntensity = value.feelingIntensity or "mild", secondaryFeeling = value.secondaryFeeling or nil,
        dimensions = value.dimensions, provenance = value.provenance,
        reason = value.variant == "guarded" and "hostile_or_defensive_context" or "core_voice_pad_style_resolution",
        revisions = value.revisions,
        bond = { class = value.bond and value.bond.class or nil, kind = value.bond and value.bond.kind or nil, term = value.bond and value.bond.term or nil },
        privacy = { genderUsed = false, privateProfileFieldsUsed = false, semanticMeaningChanged = false },
    }
end

return Style
