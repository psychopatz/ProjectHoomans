-- Client-side conversation root choice composition provider.

local Conversation = PNC.Conversation
local Composer = Conversation.Composer
local Registry = PsychopatzCore.Conversation.Registry
local Loader = PsychopatzCore.Conversation.TextCatalog
local Internal = Composer.Internal
local Choices = {}
local CompanionChoices = Internal.MenuRootCompanionChoices

local conversationDebugEnabled = Internal.MenuConversationDebugEnabled
local dialoguePayload = Internal.MenuDialoguePayload
local payload = Internal.MenuPayload
local buildComposerDialogueContext = Internal.BuildComposerDialogueContext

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
                log = selectedCategory.id
                    ~= "projecthoomans:ask_about",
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

local function addDebugChoice(choices, context)
    if not conversationDebugEnabled() then return end
    choices[#choices + 1] = {
        id = "show_debug_text",
        text = dialoguePayload(
            nil, "UI_PsychopatzConversation_Choice_ShowDebugText", context
        ),
        semantic = {
            route = "conversation_root_choice",
            actionID = "show_debug_text",
            groupID = "conversation_utilities",
        },
        log = false,
        next = "menu",
        action = function()
            local debugUI = PNC.ConversationDebugUI
            if debugUI and type(debugUI.Open) == "function" then
                debugUI.Open(context)
            end
        end,
    }
end

function Choices.Build(context, options, greetingBlock)
    options = type(options) == "table" and options or {}
    local choices = {}
    if context.audiences.hostile then
        local opening = greetingBlock and greetingBlock.nodes
            and greetingBlock.nodes.opening or nil
        local choice = opening and opening.choices
            and opening.choices[1] or nil
        if choice then
            choices[#choices + 1] = {
                id = "ceasefire",
                text = dialoguePayload(
                    greetingBlock.textSource, choice.textKey, context
                ),
                semantic = {
                    route = "conversation_category",
                    categoryID = "projecthoomans:greetings",
                    topic = "greeting",
                    choiceID = choice.id,
                    groupID = "topic:greeting",
                },
                action = function()
                    Composer.RequestCategory(
                        context.npcID,
                        "projecthoomans:greetings",
                        choice.id
                    )
                end,
            }
        end
    else
        choices = categoryChoices(context)
        if options.askNameChoice then
            table.insert(choices, 1, options.askNameChoice)
        end
        if options.dossierChoice then choices[#choices + 1] = options.dossierChoice end
        local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.DialogueStories or nil
        if Stories and type(Stories.OpenInSession) == "function" then
            pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")
            local function openCoreStory(storyID)
                local view = Internal.ActiveView and Internal.ActiveView(context.npcID) or nil
                local sess = view and view.session or nil
                if not sess then return false end
                local dCtx, tokens = buildComposerDialogueContext(context, { channel = "in_person" })
                dCtx.tokens = tokens
                return Stories.OpenInSession(sess, storyID, dCtx, {
                    actorID = context.npcID,
                    targetKey = "player:" .. tostring(context.characterUUID or "local"),
                    returnNode = "menu",
                    allowBackout = true,
                    onComplete = function(step)
                        local diary = PNC.Conversation and PNC.Conversation.Diary or nil
                        if diary and type(diary.Append) == "function" and type(step) == "table" then
                            diary.Append(context.npcID, {
                                kind = "story",
                                choiceID = step.choiceID,
                                playerText = step.playerSay,
                                npcText = step.reply,
                                delta = step.effects or {},
                            })
                        end
                        if PNC.Client and type(PNC.Client.RequestConversationRelationship) == "function" then
                            pcall(PNC.Client.RequestConversationRelationship, context.npcID)
                        end
                    end,
                })
            end
            choices[#choices + 1] = {
                id = "story_bond_checkin",
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "story_bond_checkin",
                    groupID = "conversation_social",
                },
                text = { fallback = "How are you holding up, really?", text = "How are you holding up, really?" },
                log = false,
                suppressNextPrompt = true,
                action = function() openCoreStory("core.social.bond_checkin") end,
            }
            choices[#choices + 1] = {
                id = "story_road_news",
                semantic = {
                    route = "conversation_root_choice",
                    actionID = "story_road_news",
                    groupID = "conversation_social",
                },
                text = { fallback = "Heard any word from the roads lately?", text = "Heard any word from the roads lately?" },
                log = false,
                suppressNextPrompt = true,
                action = function() openCoreStory("core.social.road_news_exchange") end,
            }
        end
        if CompanionChoices then
            CompanionChoices.Append(choices, context)
        end
    end

    local okFw, fwCtrl = pcall(require, "PNC/ConvoEngine/Dialogue/ConversationSwitchAndFarewell")
    local farewellCtrl = (okFw and type(fwCtrl) == "table" and fwCtrl)
        or (PNC.ConvoEngine and PNC.ConvoEngine.ConversationSwitchAndFarewell)
    local dynamicFw = nil
    if type(farewellCtrl) == "table" and type(farewellCtrl.ResolveFarewell) == "function" then
        local entry = context and context.entry or nil
        local actor = type(entry) == "table" and entry or {
            id = context and context.npcID,
            name = context and context.npcName,
            npcType = context and context.npcType,
        }
        local fwCtx, fwTokens = buildComposerDialogueContext(context, { channel = "in_person" })
        fwCtx.tokens = fwTokens
        local partner = {
            id = context and context.characterUUID,
            name = context and (context.playerAddressName or context.playerFirstName or context.playerName),
            firstName = context and context.playerFirstName,
            isFemale = context and context.playerIsFemale,
        }
        local fwSalt = tostring(context and (context.phraseSalt or context.npcID) or "bye")
        local okRes, res = pcall(farewellCtrl.ResolveFarewell, actor, partner, fwCtx, fwSalt)
        if okRes and type(res) == "table" and tostring(res.playerLine or "") ~= "" then
            dynamicFw = res
        end
    end
    local goodbyeText = dynamicFw and { fallback = dynamicFw.playerLine, text = dynamicFw.playerLine }
        or { fallback = "Stay safe.", text = "Stay safe." }
    local goodbyeResp = (dynamicFw and tostring(dynamicFw.npcReply or "") ~= "")
        and { fallback = dynamicFw.npcReply, text = dynamicFw.npcReply }
        or { fallback = "Stay safe.", text = "Stay safe." }
    choices[#choices + 1] = {
        id = "goodbye",
        semanticRole = "farewell",
        isFarewell = true,
        variant = "danger",
        text = goodbyeText,
        semantic = {
            route = "conversation_root_choice",
            actionID = "goodbye",
            groupID = "conversation_utilities",
        },
        response = goodbyeResp,
        close = true,
        closeReason = "goodbye",
    }
    addDebugChoice(choices, context)
    return choices
end

Internal.MenuRootChoices = Choices

return Choices
