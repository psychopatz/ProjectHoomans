local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Registry = PsychopatzCore.Conversation.Registry
local Selector = Conversation.Selector
local Loader = PsychopatzCore.Conversation.TextCatalog
local Internal = Composer.Internal

local conversationDebugEnabled = Internal.ConversationDebugEnabled
local dialoguePayload = Internal.DialoguePayload
local ensureBlockText = Internal.EnsureBlockText
local payload = Internal.Payload
local selectedTextKey = Internal.SelectedTextKey
local buildComposerDialogueContext = Internal.BuildComposerDialogueContext

local function evaluateCategory(context, category)
    local categoryEligible, categoryReason = Selector.IsCategoryEligible(
        category.id, context, false
    )
    local categoryTextValid, categoryTextReason = Loader.ValidateSource(
        category.textSource,
        { category.labelKey }
    )
    local selected, selection = Selector.SelectBlock(category.id, context)
    local textValid
    local textReason
    if selected then
        textValid, textReason = ensureBlockText(selected)
    end

    -- A category may declare the optional companion mod it depends on. When
    -- that mod is absent the entry stays in the menu but disabled, so the player
    -- learns why the feature is missing instead of it silently disappearing.
    local unavailable = false
    local unavailableText
    local requiredModID = category.requiresModID
    if type(requiredModID) == "string" and requiredModID ~= "" then
        local compatibility = PNC.Compatibility
        local hasMod = compatibility
            and type(compatibility.HasMod) == "function"
            and compatibility.HasMod(requiredModID)
        if not hasMod then
            unavailable = true
            unavailableText = category.unavailableTextKey
                and payload(category.textSource, category.unavailableTextKey)
                or nil
        end
    end

    local visible = categoryEligible and selected and textValid
        and categoryTextValid or false
    local reason = "visible"
    if unavailable then
        reason = "integration_unavailable"
        visible = false
    elseif not categoryEligible then
        reason = categoryReason or "category_ineligible"
    elseif not categoryTextValid then
        reason = categoryTextReason or "category_text_invalid"
    elseif not selected then
        reason = "no_eligible_block"
        for _, candidate in ipairs(selection and selection.candidates or {}) do
            if candidate.reason then
                reason = candidate.reason
                break
            end
        end
    elseif not textValid then
        reason = textReason or "block_text_invalid"
    end

    return {
        category = category,
        categoryEligible = categoryEligible == true,
        categoryReason = categoryReason,
        selected = selected,
        selection = selection,
        textValid = textValid == true,
        categoryTextValid = categoryTextValid == true,
        visible = visible == true,
        reason = reason,
        -- Disabled-but-shown: the integration is missing, nothing else failed.
        unavailable = unavailable,
        unavailableText = unavailableText,
    }
end

function Composer.BuildCategoryDiagnostics(context)
    local categories = Registry.ListCategories()
    if type(categories) ~= "table" or #categories == 0 then
        return {}
    end
    local diagnostics = {}
    for _, category in ipairs(categories) do
        local result = evaluateCategory(context, category)
        local candidates = result.selection
            and result.selection.candidates or {}
        diagnostics[#diagnostics + 1] = {
            id = category.id,
            labelKey = category.labelKey,
            visible = result.visible,
            reason = result.reason,
            categoryEligible = result.categoryEligible,
            categoryReason = result.categoryReason,
            categoryTextValid = result.categoryTextValid,
            selectedBlockID = result.selected and result.selected.id or nil,
            blockEligibleCount = result.selection
                and result.selection.eligibleCount or 0,
            candidates = candidates,
        }
    end
    return diagnostics
end

function Composer.BuildGreeting(context)
    local block = nil
    local hasGreetingCategory = type(Registry.GetCategory) == "function"
        and Registry.GetCategory("projecthoomans:greetings") ~= nil
    local categoryEligible = hasGreetingCategory and Selector.IsCategoryEligible(
        "projecthoomans:greetings", context, true
    ) or false
    if categoryEligible then
        block = Selector.SelectBlock("projecthoomans:greetings", context)
        if block then
            local valid = ensureBlockText(block)
            if not valid then block = nil end
        end
    end
    local ok, ctrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    local switchCtrl = (ok and type(ctrl) == "table" and ctrl)
        or (PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
    local hasSpecificGreetingBlock = type(block) == "table"
        and type(block.id) == "string"
        and string.find(block.id, "projecthoomans:greeting_", 1, true) == 1
    if not hasSpecificGreetingBlock
        and type(switchCtrl) == "table"
        and type(switchCtrl.ResolveOpeningLine) == "function"
    then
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
            return { fallback = dynamicLine, text = dynamicLine }, block
        end
    end
    if not categoryEligible then return nil, "greeting_category_unavailable" end
    if not block then return nil, "no_greeting" end
    local node = block.nodes[block.entryNode]
    return dialoguePayload(
        block.textSource,
        selectedTextKey(block, block.entryNode, node, context),
        context
    ), block
end


Internal.MenuConversationDebugEnabled = conversationDebugEnabled
Internal.MenuDialoguePayload = dialoguePayload
Internal.MenuPayload = payload

require "PNC/Conversation/Blocks/ConversationComposer/PNC_ConversationComposer_Menu_Root_Choices"
do -- [folded from PNC_ConversationComposer_Menu_Root]
-- Client-side conversation root-menu coordinator.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Internal = Composer.Internal
local Choices = Internal.MenuRootChoices

if not Choices then return Composer end

function Composer.BuildRootNode(context, options)
    options = type(options) == "table" and options or {}
    context.categoryDiagnostics = Composer.BuildCategoryDiagnostics(context)
    local greeting, greetingBlock = Composer.BuildGreeting(context)
    local choices = Choices.Build(context, options, greetingBlock)
    local greetingNode = greetingBlock
        and greetingBlock.nodes
        and greetingBlock.nodes[greetingBlock.entryNode or "opening"]
        or nil
    return {
        npc = greeting,
        portraitAnimation = greetingNode
            and greetingNode.portraitAnimation or nil,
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
