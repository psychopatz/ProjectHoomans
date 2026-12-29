-- Client-side conversation root choice composition provider.
-- Projects all single-source-of-truth shortcuts (RootChoices, CoreSocialInquiry,
-- TradeRegistry, and any future self-registering addon providers) through
-- PsychopatzCore.ConvoEngine.TopicRegistry.ProjectShortcuts.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local TopicRegistry = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry)
    or require "PsychopatzCore/ConvoEngine/TopicRegistry"
local RootChoices = (PNC.ConvoEngine and PNC.ConvoEngine.RootChoices)
    or require "PNC/ConvoEngine/Topics/RootChoices"
local Internal = Composer.Internal
local Choices = {}

function Choices.Build(context, options, greetingBlock)
    options = type(options) == "table" and options or {}
    if RootChoices and type(RootChoices.Register) == "function" then
        RootChoices.Register()
    end

    local projected = TopicRegistry.ProjectShortcuts(context, {
        surface = "root",
        activeHub = options.activeHub,
        liveComposer = true,
        greetingBlock = greetingBlock,
        askNameChoice = options.askNameChoice,
        dossierChoice = options.dossierChoice,
    })
    return projected
end

Internal.MenuRootChoices = Choices

return Choices
