-- Pure constants for the persistent directed relationship foundation.

PNC = PNC or {}
PNC.RelationshipConstants = PNC.RelationshipConstants or {}

local Constants = PNC.RelationshipConstants

Constants.SOCIAL_SCHEMA_VERSION = 4
Constants.DURABLE_BOND_SCHEMA_VERSION = 2
Constants.MEMORY_LIMIT = 20
Constants.RECENT_EVENT_ID_LIMIT = 64
-- The interaction diary is presentation history attached to the same
-- directed relationship record. Keep it bounded so a long-running world
-- cannot grow an unbounded per-player NPC payload.
Constants.INTERACTION_JOURNAL_LIMIT = 80

Constants.APPROVAL_MIN = -100
Constants.APPROVAL_MAX = 100
Constants.RESPECT_MIN = -100
Constants.RESPECT_MAX = 100
Constants.FAMILIARITY_MIN = 0
Constants.FAMILIARITY_MAX = 100
Constants.MORALE_MIN = -100
Constants.MORALE_MAX = 100
Constants.MEMORY_STRENGTH_MIN = 0
Constants.MEMORY_STRENGTH_MAX = 1
Constants.MEMORY_EFFECT_MIN = -100
Constants.MEMORY_EFFECT_MAX = 100
Constants.DECAY_PER_DAY_MIN = 0
Constants.DECAY_PER_DAY_MAX = 1

Constants.STATE_UNKNOWN = "unknown"
Constants.STATE_NEUTRAL = "neutral"
Constants.STATE_FRIEND = "friend"
Constants.STATE_RIVAL = "rival"
Constants.STATE_ENEMY = "enemy"
Constants.VALID_STATES = {
    unknown = true,
    neutral = true,
    friend = true,
    rival = true,
    enemy = true,
}

Constants.KNOWLEDGE_EXPERIENCED = "experienced"
Constants.KNOWLEDGE_WITNESSED = "witnessed"
Constants.KNOWLEDGE_TOLD_TRUSTED = "told_by_trusted_person"
Constants.KNOWLEDGE_TOLD_STRANGER = "told_by_stranger"
Constants.KNOWLEDGE_COMMUNITY_RUMOR = "community_rumor"
Constants.KNOWLEDGE_INFERRED = "inferred"
Constants.VALID_KNOWLEDGE_SOURCES = {
    experienced = true,
    witnessed = true,
    told_by_trusted_person = true,
    told_by_stranger = true,
    community_rumor = true,
    inferred = true,
}

Constants.UNKNOWN_FAMILIARITY_EXIT = 5
Constants.FRIEND_APPROVAL_ENTER = 35
Constants.FRIEND_RESPECT_ENTER = 15
Constants.FRIEND_APPROVAL_EXIT = 25
Constants.FRIEND_RESPECT_EXIT = 5
Constants.RIVAL_APPROVAL_ENTER = -25
Constants.RIVAL_RESPECT_ENTER = 25
Constants.RIVAL_APPROVAL_EXIT = -15
Constants.RIVAL_RESPECT_EXIT = 15
local okCons, CoreConsequences = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialConsequences")
local CORE_ENEMY = (okCons and type(CoreConsequences) == "table" and tonumber(CoreConsequences.ENEMY)) or -35
local CORE_CUTOFF = (okCons and type(CoreConsequences) == "table" and tonumber(CoreConsequences.CUTOFF)) or -20

Constants.ENEMY_APPROVAL_ENTER = CORE_ENEMY
Constants.ENEMY_RESPECT_MAX_ENTER = 10
Constants.ENEMY_APPROVAL_EXIT = CORE_CUTOFF
Constants.FRIEND_BOND_APPROVAL_ENTER = 80
Constants.FRIEND_BOND_RESPECT_ENTER = 50
Constants.FRIEND_BOND_FAMILIARITY_ENTER = 60
Constants.RELATIONSHIP_PROPOSAL_ACTION = "RELATIONSHIP_PROPOSAL"
Constants.RELATIONSHIP_PROPOSAL_COOLDOWN_TYPE = "relationship_proposal"
Constants.RELATIONSHIP_PROPOSAL_COOLDOWN_HOURS = 24
Constants.RELATIONSHIP_PROPOSAL_APPROVAL_ENTER = 85
Constants.RELATIONSHIP_PROPOSAL_RESPECT_ENTER = 60
Constants.RELATIONSHIP_PROPOSAL_FAMILIARITY_ENTER = 80
Constants.RELATIONSHIP_PROPOSAL_ACCEPTANCE_BASE = 0.50
Constants.RELATIONSHIP_PROPOSAL_ACCEPTANCE_MIN = 0.05
Constants.RELATIONSHIP_PROPOSAL_ACCEPTANCE_MAX = 0.95
Constants.RELATIONSHIP_PROPOSAL_FLIRTY_BONUS = 0.25
Constants.RELATIONSHIP_PROPOSAL_RESERVED_PENALTY = 0.25
Constants.VALID_BOND_CLASSES = {
    none = true,
    friend = true,
    lover = true,
    family = true,
    enmity = true,
}
Constants.VALID_FAMILY_BOND_KINDS = {
    mother = true,
    father = true,
    son = true,
    daughter = true,
    sister = true,
    brother = true,
    grandmother = true,
    grandfather = true,
    grandson = true,
    granddaughter = true,
    aunt = true,
    uncle = true,
    niece = true,
    nephew = true,
    cousin = true,
}
Constants.VALID_LOVER_BOND_KINDS = {
    lover = true,
    spouse = true,
    ex_lover = true,
}
Constants.VALID_FRIEND_BOND_KINDS = {
    friend = true,
    close_friend = true,
}
Constants.VALID_ENMITY_BOND_KINDS = {
    rival = true,
    nemesis = true,
}

return Constants
