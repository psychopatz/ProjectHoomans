-- ProjectHoomans adapter over PsychopatzCore.RelationshipGraph.
-- Keeps PH-specific recruitment constants, personality resolution, and domain
-- requirement registrations here without duplicating graph math or storage.
-- Kahlua2-safe Lua 5.1.

local Graph = require "PsychopatzCore/Actors/PsychopatzRelationshipGraph"

PNC = PNC or {}
PNC.RelationshipGraph = Graph

Graph.RECRUIT_APPROVAL_MINIMUM = 25
Graph.RECRUIT_RESPECT_MINIMUM = 35
Graph.RECRUIT_SCORE_THRESHOLD = 70
Graph.RECRUIT_LOYALTY_PENALTY = 20
Graph.RECRUIT_FEAR_APPROVAL_MAXIMUM = -30
Graph.RECRUIT_FEAR_RESPECT_MINIMUM = 70
Graph.RECRUIT_FEAR_SCORE_THRESHOLD = 60
Graph.RECRUIT_FEAR_BRAVERY_MAXIMUM = 0.85

local function finite(value, fallback)
    value = tonumber(value)
    if value == nil or value ~= value
        or value == math.huge or value == -math.huge
    then
        value = tonumber(fallback) or 0
    end
    return value
end

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, finite(value, 0)))
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local output = {}
    for key, item in pairs(value) do
        output[key] = copy(item)
    end
    return output
end

local function personalityPolicy(personality, context)
    local Policy = PNC.RecruitmentPersonalityPolicy
    if Policy and Policy.Evaluate then
        return Policy.Evaluate(personality, context)
    end
    local loyalty = clamp(personality and personality.loyalty, 0, 1)
    local bravery = clamp(personality and personality.bravery, 0, 1)
    local loyaltyPenalty = loyalty * finite(
        context and context.loyaltyPenaltyScale,
        Graph.RECRUIT_LOYALTY_PENALTY
    )
    local braveryPenalty = bravery * finite(
        context and context.fearBraveryPenaltyScale,
        25
    )
    return {
        version = 0,
        loyalty = loyalty,
        bravery = bravery,
        loyaltyPenalty = loyaltyPenalty,
        braveryPenalty = braveryPenalty,
        admire = { scoreModifier = -loyaltyPenalty, modifiers = {} },
        fear = {
            scoreModifier = -loyaltyPenalty - braveryPenalty,
            modifiers = {},
        },
    }
end

local function rawNPCPersonality(record)
    if type(record) ~= "table" then return {} end
    if type(record.personality) == "table" then return record.personality end
    if type(record.socialProfile) == "table" then
        if type(record.socialProfile.personality) == "table" then
            return record.socialProfile.personality
        end
        return record.socialProfile
    end
    if type(record.social) == "table"
        and type(record.social.personality) == "table"
    then
        return record.social.personality
    end
    return {}
end

local function resolvePHPersonality(record)
    local raw = rawNPCPersonality(record)
    local Types = PNC.SocialProfileTypes
    if Types and Types.NormalizeNPCPersonality then
        local identity = type(record) == "table"
            and type(record.identity) == "table" and record.identity or {}
        local social = type(record) == "table"
            and type(record.social) == "table" and record.social or {}
        return Types.NormalizeNPCPersonality(
            raw,
            record and (record.identitySeed or identity.seed),
            record and (record.archetypeID or identity.archetypeID),
            social.personalityOverrides,
            record
        )
    end
    return raw
end

if Graph.SetPersonalityResolver then
    Graph.SetPersonalityResolver(resolvePHPersonality)
end
Graph.ResolveNPCPersonality = resolvePHPersonality

local _flowMod = nil
local function getDialogueFlow()
    if _flowMod ~= nil then return _flowMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _flowMod = mod
    return mod or nil
end

function Graph.EvaluateRecruitment(approval, respect, personality, context)
    personality = type(personality) == "table" and personality or {}
    local policy = personalityPolicy(personality, {
        loyaltyPenaltyScale = Graph.RECRUIT_LOYALTY_PENALTY,
        fearBraveryPenaltyScale = 25,
    })
    local graphContext = type(context) == "table" and copy(context) or {}
    graphContext.bonus = finite(graphContext.bonus, 0) + policy.admire.scoreModifier
    local evaluation = Graph.Evaluate(approval, respect, "recruit", graphContext)
    local fearScore = evaluation.respect * 0.70
        + math.max(0, -evaluation.approval) * 0.30
        + policy.fear.scoreModifier
    local normal = evaluation.insideSuccessRegion
    local fear = evaluation.approval <= Graph.RECRUIT_FEAR_APPROVAL_MAXIMUM
        and evaluation.respect >= Graph.RECRUIT_FEAR_RESPECT_MINIMUM
        and fearScore >= Graph.RECRUIT_FEAR_SCORE_THRESHOLD
        and policy.bravery < Graph.RECRUIT_FEAR_BRAVERY_MAXIMUM
    local utilityOutcome, utilityDiag = nil, nil
    local flow = getDialogueFlow()
    if flow and type(flow.ResolveRecruitOutcome) == "function" then
        local uCtx = type(context) == "table" and copy(context) or {}
        uCtx.approval = evaluation.approval
        uCtx.respect = evaluation.respect
        uCtx.personality = uCtx.personality or personality
        local picked, diag = flow.ResolveRecruitOutcome(uCtx, type(context) == "table" and context.seed or nil)
        utilityOutcome = type(picked) == "table" and picked.id or nil
        utilityDiag = diag
    end
    return {
        approval = evaluation.approval,
        respect = evaluation.respect,
        attitude = evaluation.attitude,
        requirement = evaluation.requirement,
        score = evaluation.finalScore,
        baseScore = evaluation.baseScore,
        contextBonus = evaluation.contextBonus,
        threshold = evaluation.threshold,
        margin = evaluation.margin,
        meetsMinimums = evaluation.meetsMinimums,
        normal = normal,
        fear = fear,
        loyalty = policy.loyalty,
        bravery = policy.bravery,
        loyaltyPenalty = policy.loyaltyPenalty,
        braveryPenalty = policy.braveryPenalty,
        personalityBreakdown = policy,
        admireScore = evaluation.finalScore,
        fearScore = fearScore,
        utilityOutcome = utilityOutcome,
        utilityDiag = utilityDiag,
        graph = evaluation,
    }
end

local PH_REQUIREMENTS = {
    {
        id = "departure",
        label = "Disband threshold",
        description = "Shows the relationship line at which a colonist leaves.",
        enabled = false,
    },
    {
        id = "recruit",
        label = "Recruit",
        description = "Goodwill and recognized capability can both qualify.",
        approvalWeight = 0.45,
        respectWeight = 0.55,
        threshold = Graph.RECRUIT_SCORE_THRESHOLD,
        minimumApproval = Graph.RECRUIT_APPROVAL_MINIMUM,
        minimumRespect = Graph.RECRUIT_RESPECT_MINIMUM,
        deterministic = true,
    },
    {
        id = "request_mercy",
        label = "Ask for mercy",
        description = "Mostly approval; compassion and desperation are context.",
        approvalWeight = 0.80,
        respectWeight = 0.10,
        threshold = 30,
    },
    {
        id = "offer_less",
        label = "Offer less",
        description = "Goodwill and some respect support a reduced demand.",
        approvalWeight = 0.55,
        respectWeight = 0.25,
        threshold = 28,
    },
    {
        id = "challenge_extorter",
        label = "Try it",
        description = "Mostly respect and perceived threat, not affection.",
        approvalWeight = 0.10,
        respectWeight = 0.80,
        threshold = 35,
    },
    {
        id = "lie_about_supplies",
        label = "We barely have anything",
        description = "A relationship estimate; trust and deception remain contextual.",
        approvalWeight = 0.15,
        respectWeight = -0.05,
        threshold = 20,
    },
}

for _, definition in ipairs(PH_REQUIREMENTS) do
    Graph.RegisterRequirement(definition.id, definition)
end

return Graph
