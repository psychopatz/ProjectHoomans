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

    -- Interleave authored conversation categories right after ask_name (order < 20)
    -- and before dossier/stories/companion/farewell (order >= 50).
    local choices = {}
    local categoriesInserted = false
    local categories = categoryChoices(context)
    local function insertCategories()
        if categoriesInserted then return end
        categoriesInserted = true
        for i = 1, #categories do
            choices[#choices + 1] = categories[i]
        end
    end
    for i = 1, #registered do
        local row = registered[i]
        if not categoriesInserted and (tonumber(row.order) or 50) >= 20 then
            insertCategories()
        end
        choices[#choices + 1] = row
    end
    insertCategories()
    return choices
end

Internal.MenuRootChoices = Choices

return Choices
