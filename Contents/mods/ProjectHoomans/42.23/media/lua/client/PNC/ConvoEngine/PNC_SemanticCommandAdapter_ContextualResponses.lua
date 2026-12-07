-- Contextual semantic variants for queued companion-command acknowledgements.
-- Conditions remain capability metadata; wording lives in Conversation content.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

require "PNC/ConvoEngine/PNC_SemanticCommandAdapter_Registry"
local Adapter = PNC.ConvoEngine.CommandAdapter

local TEMPLATE_BASE = {
    FOLLOW = "command.follow.queued",
    STAY = "command.stay.queued",
    STOP = "command.stop_following.queued",
    GO = "command.return_home.queued",
    DEPOSIT_STORAGE = "command.deposit_storage.queued",
    DEPOSIT_STORAGE_RETURN = "command.deposit_storage_return.queued",
    CAMP = "command.camp.queued",
}

local function attachContextualQueuedResponses()
    for action, base in pairs(TEMPLATE_BASE) do
        local definition = Adapter.Actions[action]
        local response = definition and definition.responsePools
            and definition.responsePools.queued
        if response then
            response.variants = {
                {
                    id = "friendly",
                    templateID = base .. ".friendly",
                    when = { socialStyle = "friendly" },
                    priority = 2,
                },
                {
                    id = "trusted",
                    templateID = base .. ".trusted",
                    when = {
                        relationshipState = {
                            "Friend", "Trusted", "Ally", "Member", "Lover",
                        },
                    },
                    priority = 3,
                },
                {
                    id = "withdrawn",
                    templateID = base .. ".withdrawn",
                    when = { socialStyle = "withdrawn" },
                    priority = 1,
                },
                {
                    id = "repeated",
                    templateID = base .. ".repeated",
                    when = { previousAction = action },
                    priority = 4,
                },
                {
                    id = "redundant",
                    templateID = base .. ".repeated",
                    when = { commandRedundant = true },
                    priority = 5,
                },
            }
        end
    end
end

attachContextualQueuedResponses()

return Adapter
