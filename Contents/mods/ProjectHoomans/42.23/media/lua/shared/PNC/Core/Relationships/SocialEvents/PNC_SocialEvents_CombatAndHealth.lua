-- Self-registering combat & medical social event definitions.
local SocialEvents = require "PNC/Core/Relationships/PNC_SocialEventRegistry"
local Definitions = {}

Definitions.treated_wound = {
    id = "treated_wound",
    allowedSourceSystems = { health = true, wounds = true },
    targetMemory = {
        type = "treated_wound",
        approvalEffect = 4,
        respectEffect = 2,
        moraleEffect = 2,
        familiarityGain = 2,
        strength = 1,
        decayPerDay = 0.05,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { help = true, health = true, treatment = true },
    },
    cooldownHours = 12,
    contributionCaps = { approval = 20, respect = 15 },
}

Definitions.saved_from_incapacitation = {
    id = "saved_from_incapacitation",
    allowedSourceSystems = { health = true },
    targetMemory = {
        type = "saved_from_incapacitation",
        approvalEffect = 18,
        respectEffect = 25,
        moraleEffect = 12,
        familiarityGain = 8,
        strength = 1,
        decayPerDay = 0.008,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = {
            help = true,
            health = true,
            rescue = true,
            life_saving = true,
        },
    },
    contributionCaps = { approval = 70, respect = 80 },
}

Definitions.protected_from_attacker = {
    id = "protected_from_attacker",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "protected_from_attacker",
        approvalEffect = 8,
        respectEffect = 14,
        moraleEffect = 5,
        familiarityGain = 4,
        strength = 1,
        decayPerDay = 0.02,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = { help = true, combat = true, protective = true },
    },
    contributionCaps = { approval = 50, respect = 70 },
}

Definitions.witnessed_player_hurt = {
    id = "witnessed_player_hurt",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "witnessed_player_hurt",
        approvalEffect = -2,
        respectEffect = -3,
        moraleEffect = -1,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.03,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = { combat = true, witnessed = true, vulnerability = true },
    },
}

Definitions.player_damaged_npc = {
    id = "player_damaged_npc",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "player_damaged_npc",
        approvalEffect = -3,
        respectEffect = -4,
        moraleEffect = -1,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.025,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = { combat = true, witnessed = false, hostility = true },
    },
}

Definitions.player_harassed_friendly_npc = {
    id = "player_harassed_friendly_npc",
    allowedSourceSystems = { combat = true, social = true, semantics = true },
    targetMemory = {
        type = "player_harassed_friendly_npc",
        approvalEffect = -4,
        respectEffect = -3,
        moraleEffect = -2,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.04,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { combat = true, social = true, harassment = true },
    },
}

Definitions.faction_member_attacked = {
    id = "faction_member_attacked",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "faction_member_attacked",
        approvalEffect = -2,
        respectEffect = -3,
        moraleEffect = -1,
        familiarityGain = 0,
        strength = 1,
        decayPerDay = 0.025,
        permanent = false,
        shareable = true,
        knowledgeSource = "community_rumor",
        tags = {
            combat = true,
            faction = true,
            retaliation = true,
            hostility = true,
        },
    },
}

Definitions.survived_combat_together = {
    id = "survived_combat_together",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "survived_combat_together",
        approvalEffect = 3,
        respectEffect = 6,
        moraleEffect = 3,
        familiarityGain = 4,
        strength = 1,
        decayPerDay = 0.035,
        permanent = false,
        shareable = false,
        knowledgeSource = "experienced",
        tags = { combat = true, shared_danger = true, teamwork = true },
    },
    contributionCaps = { approval = 30, respect = 50 },
    reciprocalNPCObservers = true,
}

Definitions.survived_horde_attack = {
    id = "survived_horde_attack",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "survived_horde_attack",
        approvalEffect = 4,
        respectEffect = 8,
        moraleEffect = 4,
        familiarityGain = 5,
        strength = 1,
        decayPerDay = 0.02,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = {
            combat = true,
            shared_danger = true,
            teamwork = true,
            horde = true,
        },
    },
    contributionCaps = { approval = 35, respect = 60 },
    reciprocalNPCObservers = true,
}

Definitions.abandoned_in_combat = {
    id = "abandoned_in_combat",
    allowedSourceSystems = { combat = true },
    targetMemory = {
        type = "abandoned_in_combat",
        approvalEffect = -20,
        respectEffect = -18,
        moraleEffect = -10,
        familiarityGain = 5,
        strength = 1,
        decayPerDay = 0.006,
        permanent = false,
        shareable = true,
        knowledgeSource = "experienced",
        tags = { abandonment = true, combat = true, betrayal = true },
    },
    contributionCaps = { approval = -80, respect = -80 },
}


SocialEvents.Define({ owner = "ProjectHoomans", events = Definitions })
return Definitions
