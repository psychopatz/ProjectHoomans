PNC = PNC or {}
PNC.API = PNC.API or {}
PNC.API.Internal = PNC.API.Internal or {}

local API = PNC.API

-- Versioned cross-mod conversation capability summary.
-- Spoken dialogue and topics self-register directly onto PsychopatzCore's
-- ConvoEngine.Dialogue / DialogueStories / TopicRegistry.
API.Conversations = API.Conversations or {}

API.Conversations.API_VERSION = 2
API.Conversations.SCHEMA_VERSION = 2

function API.Conversations.GetVersion()
    return API.Conversations.API_VERSION
end

function API.Conversations.GetCapabilities()
    return {
        apiVersion = API.Conversations.API_VERSION,
        schemaVersion = API.Conversations.SCHEMA_VERSION,
        semanticDialogue = true,
        unifiedLuaDialogue = true,
        authoritativeEffects = true,
        modularJSONText = true,
        languageFallback = "EN",
        relationshipAxes = { "approval", "respect", "familiarity" },
        derivedAttitudes = { "ADMIRE", "PITY", "FEAR", "DESPISE" },
        repeatScopes = { "pair", "character", "npc", "world" },
        oncePerDayRepeat = true,
        giftFlow = true,
        recruitmentResolver = true,
        relationshipDeltaDebug = true,
    }
end
