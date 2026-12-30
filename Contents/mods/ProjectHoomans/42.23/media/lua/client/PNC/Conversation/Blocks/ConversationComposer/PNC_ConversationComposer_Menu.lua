-- Client-side semantic conversation root-menu & greeting coordinator.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal

local dialoguePayload = Internal.DialoguePayload
local payload = Internal.Payload
local buildComposerDialogueContext = Internal.BuildComposerDialogueContext

function Composer.BuildGreeting(context)
    local ok, ctrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    local switchCtrl = (ok and type(ctrl) == "table" and ctrl)
        or (PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
    if type(switchCtrl) == "table" and type(switchCtrl.ResolveOpeningLine) == "function" then
        local entry = context and context.entry or nil
        local actor = type(entry) == "table" and entry or {
            id = context and context.npcID,
            name = context and context.npcName,
            npcType = context and context.npcType,
        }
        local baseCtx, tokens = buildComposerDialogueContext(context, { channel = "in_person" })
        baseCtx.tokens = tokens
        local partner = {
            id = context and context.characterUUID,
            name = context and (context.playerAddressName or context.playerFirstName or context.playerName),
            firstName = context and context.playerFirstName,
            isFemale = context and context.playerIsFemale,
        }
        local salt = tostring(context and (context.phraseSalt or context.npcID) or "greet")
            .. ":" .. tostring(baseCtx.timeOfDay or context and context.hour or "")
        local dynamicLine = switchCtrl.ResolveOpeningLine(nil, actor, partner, baseCtx, salt)
        if type(dynamicLine) == "string" and dynamicLine ~= "" then
            return { fallback = dynamicLine, text = dynamicLine }, nil
        end
    end
    return nil, "no_greeting"
end

Internal.MenuDialoguePayload = dialoguePayload
Internal.MenuPayload = payload

require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Menu_Root_Choices"
do -- [folded from PNC_ConversationComposer_Menu_Root]
local Choices = Internal.MenuRootChoices
if not Choices then return Composer end

function Composer.BuildRootNode(context, options)
    options = type(options) == "table" and options or {}
    local greeting = Composer.BuildGreeting(context)
    local choices = Choices.Build(context, options)
    return {
        npc = greeting,
        portraitAnimation = nil,
        choices = choices,
    }
end
end

function Composer.BuildMenuNode(context, options)
    local node = Composer.BuildRootNode(context, options)
    node.npc = nil
    return node
end

return Composer
