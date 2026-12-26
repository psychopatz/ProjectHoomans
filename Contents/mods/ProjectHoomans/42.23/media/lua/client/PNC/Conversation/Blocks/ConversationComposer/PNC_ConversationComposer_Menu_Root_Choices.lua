-- Client-side conversation root choice composition provider.
-- Composes registered conversation categories with single-source-of-truth
-- ProjectHoomans root choices from PsychopatzCore.ConvoEngine.TopicRegistry.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Registry = PsychopatzCore.Conversation.Registry
local TopicRegistry = (PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.TopicRegistry)
    or require "PsychopatzCore/ConvoEngine/TopicRegistry"
local RootChoices = (PNC.ConvoEngine and PNC.ConvoEngine.RootChoices)
    or require "PNC/ConvoEngine/Topics/RootChoices"
local Internal = Composer.Internal
local Choices = {}

local payload = Internal.MenuPayload

local function categoryChoices(context)
    local choices = {}
    local diagnostics = context.categoryDiagnostics
    if type(diagnostics) ~= "table" then
        diagnostics = Composer.BuildCategoryDiagnostics(context)
        context.categoryDiagnostics = diagnostics
    end
    for _, diagnostic in ipairs(diagnostics) do
        if diagnostic.visible or diagnostic.unavailable then
            local selectedCategory = Registry.GetCategory(diagnostic.id)
            local label = payload(
                selectedCategory.textSource,
                selectedCategory.labelKey
            )
            local choicesEntry = {
                id = selectedCategory.id,
                text = label,
                order = 20,
                semantic = {
                    route = "conversation_category",
                    categoryID = selectedCategory.id,
                    topic = string.gsub(
                        tostring(selectedCategory.id),
                        "^projecthoomans:",
                        ""
                    ),
                    groupID = "topic:" .. string.gsub(
                        tostring(selectedCategory.id),
                        "^projecthoomans:",
                        ""
                    ),
                },
                -- Ask About is a topic browser and stays out of the
                -- transcript; ordinary categories are player lines.
                log = selectedCategory.id ~= "projecthoomans:ask_about",
                action = function()
                    Composer.RequestCategory(context.npcID, selectedCategory.id)
                end,
            }
            if diagnostic.unavailable then
                choicesEntry.enabled = false
                choicesEntry.tooltip = diagnostic.unavailableText
                if diagnostic.unavailableText then
                    choicesEntry.text = label
                        .. " (" .. tostring(diagnostic.unavailableText) .. ")"
                end
            end
            choices[#choices + 1] = choicesEntry
        end
    end
    return choices
end

function Choices.Build(context, options, greetingBlock)
    options = type(options) == "table" and options or {}
    if RootChoices and type(RootChoices.Register) == "function" then
        RootChoices.Register()
    end

    local registered = TopicRegistry.BuildChoices(RootChoices.OWNER, context, {
        liveComposer = true,
        greetingBlock = greetingBlock,
        askNameChoice = options.askNameChoice,
        dossierChoice = options.dossierChoice,
    })

    local isHostile = type(context) == "table"
        and type(context.audiences) == "table"
        and context.audiences.hostile == true
    if isHostile then
        return registered
    end

    -- Unified Core TradeRegistry choice (opens DT merchant, DT guard referral,
    -- Hoomans grounded survivor barter, or any future mod's trade provider).
    local tradeChoice = nil
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local tradeReg = actors and actors.TradeRegistry or nil
    if tradeReg and type(tradeReg.ResolveForActor) == "function"
        and type(context) == "table" and context.npcID
    then
        local provider, meta = tradeReg.ResolveForActor(context)
        if provider and provider.kind == "barter" and type(provider.open) == "function" then
            tradeChoice = {
                id = "core.trade." .. tostring(provider.id),
                text = tostring(provider.label or "Want to trade supplies?"),
                order = 38,
                log = false,
                action = function()
                    provider.open(context, { accessMode = "in_person" }, meta)
                end,
            }
        end
    end

    -- Interleave authored conversation categories right after ask_name (order < 20),
    -- discovered-peer SocialInquiry follow-up chips right after who_else (order 33..37),
    -- trade at order 38, and dossier/stories/companion/farewell (order >= 50).
    local peerFollowUps = {}
    local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    if coreInq and type(coreInq.BuildFollowUpChoices) == "function" then
        local builtPeers = coreInq.BuildFollowUpChoices(context)
        for i = 1, #builtPeers do
            local pc = builtPeers[i]
            if pc.kind ~= "ui_utility" then
                pc.suppressNextPrompt = true
                pc.response = function()
                    local res = coreInq.TryDispatch(context, { rawText = pc.utterance or pc.text })
                    return type(res) == "table" and res.text or ""
                end
            else
                pc.suppressNextPrompt = true
            end
            peerFollowUps[#peerFollowUps + 1] = pc
        end
    end

    local choices = {}
    local categoriesInserted = false
    local peersInserted = false
    local tradeInserted = false
    local categories = categoryChoices(context)
    local function insertCategories()
        if categoriesInserted then return end
        categoriesInserted = true
        for i = 1, #categories do
            choices[#choices + 1] = categories[i]
        end
    end
    local function insertPeers()
        if peersInserted then return end
        peersInserted = true
        for i = 1, #peerFollowUps do
            choices[#choices + 1] = peerFollowUps[i]
        end
    end
    for i = 1, #registered do
        local row = registered[i]
        local rowOrder = tonumber(row.order) or 50
        if not categoriesInserted and rowOrder >= 20 then
            insertCategories()
        end
        if not peersInserted and rowOrder >= 33 then
            insertPeers()
        end
        if tradeChoice and not tradeInserted and rowOrder >= 38 then
            tradeInserted = true
            choices[#choices + 1] = tradeChoice
        end
        choices[#choices + 1] = row
    end
    insertCategories()
    insertPeers()
    if tradeChoice and not tradeInserted then
        choices[#choices + 1] = tradeChoice
    end
    return choices
end

Internal.MenuRootChoices = Choices

return Choices
