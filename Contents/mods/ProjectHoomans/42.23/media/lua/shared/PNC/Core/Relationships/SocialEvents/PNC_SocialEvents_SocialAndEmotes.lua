-- Self-registering dialogue, emote, greeting & Necroa social event definitions.
local SocialEvents = require "PNC/Core/Relationships/PNC_SocialEventRegistry"
local Definitions = {}

Definitions.player_emote_insult = {
    id = "player_emote_insult",
    allowedSourceSystems = { player_emote = true },
    targetMemory = {
        type = "player_insulted",
        approvalEffect = -4,
        respectEffect = -3,
        moraleEffect = -1,
        -- Repeated direct abuse is still a real interaction.  A small
        -- familiarity gain lets a previously unknown NPC cross the social
        -- state gate instead of remaining permanently "unknown".
        familiarityGain = 1,
        strength = 1,
        decayPerDay = 0.05,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { hostile = true, emote = true, abuse = true },
    },
    -- Keep the cumulative contribution bounded by the normal relationship
    -- range, but do not stop insults while the NPC is still only disliked.
    -- The old -40/-35 caps made the enemy threshold unreachable from a
    -- neutral baseline and silently turned later insults into no-ops.
    contributionCaps = { approval = -100, respect = -100 },
}

local function dialogueHostilityDefinition(
    id,
    memoryType,
    approval,
    respect,
    morale,
    decayPerDay,
    tags,
    sourceSystem
)
    return {
        id = id,
        allowedSourceSystems = {
            [sourceSystem or "semantic_dialogue"] = true,
        },
        targetMemory = {
            type = memoryType,
            approvalEffect = approval,
            respectEffect = respect,
            moraleEffect = morale,
            familiarityGain = 1,
            strength = 1,
            decayPerDay = decayPerDay,
            permanent = false,
            shareable = false,
            knowledgeSource = "experienced",
            tags = tags,
        },
        contributionCaps = { approval = -100, respect = -100 },
    }
end

Definitions.player_dialogue_hostile_remark = dialogueHostilityDefinition(
    "player_dialogue_hostile_remark",
    "player_spoke_hostile_remark",
    -2,
    -2,
    -1,
    0.08,
    { hostile = true, dialogue = true, profanity = true }
)

Definitions.player_dialogue_insult = dialogueHostilityDefinition(
    "player_dialogue_insult",
    "player_spoke_insult",
    -4,
    -3,
    -1,
    0.05,
    { hostile = true, dialogue = true, abuse = true }
)

Definitions.player_dialogue_threat = dialogueHostilityDefinition(
    "player_dialogue_threat",
    "player_threatened_npc",
    -8,
    -8,
    -4,
    0.025,
    { hostile = true, dialogue = true, threat = true }
)

-- Autonomous semantic Scenes use NPC-specific event types rather than
-- masquerading as player dialogue. SocialEventService remains the only owner
-- of relationship/conduct mutation for these consequences.
Definitions.npc_dialogue_hostile_remark = dialogueHostilityDefinition(
    "npc_dialogue_hostile_remark",
    "npc_spoke_hostile_remark",
    -2,
    -2,
    -1,
    0.08,
    { hostile = true, dialogue = true, profanity = true, npc = true },
    "semantic_scene"
)

Definitions.npc_dialogue_insult = dialogueHostilityDefinition(
    "npc_dialogue_insult",
    "npc_spoke_insult",
    -4,
    -3,
    -1,
    0.05,
    { hostile = true, dialogue = true, abuse = true, npc = true },
    "semantic_scene"
)

Definitions.npc_dialogue_threat = dialogueHostilityDefinition(
    "npc_dialogue_threat",
    "npc_threatened_npc",
    -8,
    -8,
    -4,
    0.025,
    { hostile = true, dialogue = true, threat = true, npc = true },
    "semantic_scene"
)

Definitions.player_emote_thumbsdown = {
    id = "player_emote_thumbsdown",
    allowedSourceSystems = { player_emote = true },
    targetMemory = {
        type = "player_disapproved",
        approvalEffect = -1,
        respectEffect = -1,
        moraleEffect = 0,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.08,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { hostile = true, emote = true, disapproval = true },
    },
    contributionCaps = { approval = -15, respect = -15 },
}

local function positiveEmoteDefinition(id, memoryType, approval, respect,
    morale, familiarity, decay, cooldown, caps, tags)
    return {
        id = id,
        allowedSourceSystems = { player_emote = true },
        targetMemory = {
            type = memoryType,
            approvalEffect = approval,
            respectEffect = respect,
            moraleEffect = morale,
            familiarityGain = familiarity,
            strength = 1,
            decayPerDay = decay,
            permanent = false,
            shareable = false,
            knowledgeSource = "experienced",
            tags = tags,
        },
        cooldownHours = cooldown,
        contributionCaps = caps,
    }
end

Definitions.player_emote_wavehi = positiveEmoteDefinition(
    "player_emote_wavehi", "player_greeted", 2, 0, 1, 2, 0.08, 2,
    { approval = 20, respect = 10 }, { greeting = true, emote = true }
)

-- NPC-initiated proximity greetings use the same daily greeting ledger as
-- wavehi.  There is deliberately no cooldown here: the daily gate and the
-- server-side enter edge prevent farming without suppressing negative emotes.
Definitions.npc_proximity_greeting = {
    id = "npc_proximity_greeting",
    allowedSourceSystems = { proximity_greeting = true },
    targetMemory = {
        type = "npc_greeted_player",
        approvalEffect = 2,
        respectEffect = 0,
        moraleEffect = 1,
        familiarityGain = 2,
        strength = 1,
        decayPerDay = 0.08,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = {
            greeting = true,
            npc_initiated = true,
            proximity = true,
        },
    },
    contributionCaps = { approval = 20, respect = 10 },
}

Definitions.necroa_mask_removed = {
    id = "necroa_mask_removed",
    allowedSourceSystems = { necroa = true },
    targetMemory = {
        type = "necroa_mask_removed",
        approvalEffect = -3,
        respectEffect = -3,
        moraleEffect = -2,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.04,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { health = true, safety = true, hostility = true },
    },
    contributionCaps = { approval = -30, respect = -30 },
}

Definitions.necroa_player_mask_removed = {
    id = "necroa_player_mask_removed",
    allowedSourceSystems = { necroa = true },
    targetMemory = {
        type = "necroa_player_mask_removed",
        approvalEffect = -6,
        respectEffect = -5,
        moraleEffect = -2,
        familiarityGain = 1,
        strength = 1,
        decayPerDay = 0.035,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { health = true, safety = true, hostility = true },
    },
    contributionCaps = { approval = -60, respect = -50 },
}

Definitions.player_emote_wavebye = positiveEmoteDefinition(
    "player_emote_wavebye", "player_farewelled", 1, 0, 0, 1, 0.10, 2,
    { approval = 10, respect = 5 }, { farewell = true, emote = true }
)
Definitions.player_emote_thankyou = positiveEmoteDefinition(
    "player_emote_thankyou", "player_thanked", 3, 1, 1, 1, 0.05, 1,
    { approval = 25, respect = 15 }, { gratitude = true, emote = true }
)
Definitions.player_emote_thumbsup = positiveEmoteDefinition(
    "player_emote_thumbsup", "player_praised", 3, 2, 1, 1, 0.05, 1,
    { approval = 25, respect = 20 }, { praise = true, emote = true }
)
Definitions.player_emote_clap = positiveEmoteDefinition(
    "player_emote_clap", "player_praised", 3, 2, 1, 1, 0.05, 1,
    { approval = 25, respect = 20 }, { praise = true, emote = true }
)
Definitions.player_emote_salute = positiveEmoteDefinition(
    "player_emote_salute", "player_saluted", 0, 3, 0, 1, 0.05, 2,
    { approval = 10, respect = 25 }, { respect = true, emote = true }
)


SocialEvents.Define({ owner = "ProjectHoomans", events = Definitions })
return Definitions
