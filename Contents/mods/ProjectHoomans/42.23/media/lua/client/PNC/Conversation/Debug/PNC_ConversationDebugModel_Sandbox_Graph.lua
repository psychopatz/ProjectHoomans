-- Conversation sandbox graph composition root.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local SandboxGraph = {}
do -- [folded from PNC_ConversationDebugModel_Sandbox_Graph_Choices]
-- Conversation sandbox choice node provider.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local Selector = PNC.Conversation.Selector
local SandboxContext = H.SandboxContext
local SandboxChoices = {}

if not SandboxContext then return Model end

function SandboxChoices.Build(block, nodeID, choice, context, categoryNodeID)
    local runtime = {}
    local function eligible()
        return Selector.IsChoiceEligible(block, nodeID, choice, context)
    end
    local function choiceText()
        local passed, reason = eligible()
        if passed then
            return SandboxContext.Text(block, choice.textKey, context)
        end
        local label = PsychopatzCore.Conversation.Text.Resolve(
            SandboxContext.Text(block, choice.textKey, context)
        )
        local reasonKey = choice.lockedReasonKey or reason
        local explanation = reasonKey and PsychopatzCore.Conversation.Text.Resolve(
            SandboxContext.Text(block, reasonKey, context)
        ) or tostring(reason or "gated")
        return { text = label .. " (" .. explanation .. ")" }
    end
    return {
        id = choice.id,
        text = choiceText,
        visible = true,
        enabled = function() return eligible() end,
        action = function(_, _, session)
            local result, reason = Model.ExecuteSandbox(
                block.id,
                nodeID,
                choice.id,
                context
            )
            runtime.result = result
            runtime.reason = reason
            if not result then return end
            context.relationship = H.Copy(result.after.relationship)
            context.historyEntry = context.historyEntry or { useCount = 0 }
            context.historyEntry.useCount =
                (tonumber(context.historyEntry.useCount) or 0) + 1
            context.historyEntry.lastUsedWorldHour = context.worldAgeHours
            context.historyEntry.lastOutcomeID = result.outcomeID
            context.historySlot = context.historyEntry.useCount
            Model.lastSandbox = H.Copy(result)
            SandboxContext.UpdateRelationship(session, context)
        end,
        response = function()
            if runtime.result and runtime.result.responseKey then
                return SandboxContext.Text(
                    block,
                    runtime.result.responseKey,
                    context
                )
            end
            if runtime.reason then
                return { text = "Sandbox rejected: " .. tostring(runtime.reason) }
            end
            return nil
        end,
        next = function()
            if not runtime.result then
                return SandboxContext.BlockNodeID(block.id, nodeID)
            end
            local nextNodeID = runtime.result.nextNodeID
            if nextNodeID and nextNodeID ~= "$root" then
                return SandboxContext.BlockNodeID(block.id, nextNodeID)
            end
            return categoryNodeID
        end,
        close = false,
    }
end

H.SandboxChoices = SandboxChoices
end
do -- [folded from PNC_ConversationDebugModel_Sandbox_Graph_Blocks]
-- Conversation sandbox block graph provider.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local Registry = PsychopatzCore.Conversation.Registry
local Loader = PsychopatzCore.Conversation.TextCatalog
local SandboxContext = H.SandboxContext
local SandboxChoices = H.SandboxChoices
local SandboxBlocks = {}

if not SandboxContext or not SandboxChoices then return Model end

function SandboxBlocks.Build(context)
    local nodes = {}
    local blocksByCategory = {}
    local runnableBlocks = 0
    for _, block in ipairs(Registry.ListBlocks()) do
        local categoryNodeID = SandboxContext.CategoryNodeID(block.category)
        local textValid = Loader.EnsureSource(
            block.textSource,
            Registry.CollectTextKeys(block)
        )
        local blockEntry = {
            block = block,
            textValid = textValid == true,
        }
        blocksByCategory[block.category] = blocksByCategory[block.category]
            or {}
        blocksByCategory[block.category][#blocksByCategory[block.category] + 1]
            = blockEntry
        if textValid then
            runnableBlocks = runnableBlocks + 1
            for nodeID, node in pairs(block.nodes or {}) do
                local choices = {}
                for _, choice in ipairs(node.choices or {}) do
                    choices[#choices + 1] = SandboxChoices.Build(
                        block,
                        nodeID,
                        choice,
                        context,
                        categoryNodeID
                    )
                end
                choices[#choices + 1] = {
                    id = "sandbox_back_to_blocks",
                    text = SandboxContext.DebugText("UI_PsychopatzConversation_Debugger_Sandbox_BackToBlocks"),
                    log = false,
                    next = categoryNodeID,
                }
                nodes[SandboxContext.BlockNodeID(block.id, nodeID)] = {
                    npc = SandboxContext.Text(
                        block,
                        SandboxContext.NodeTextKey(
                            block,
                            nodeID,
                            node,
                            context
                        ),
                        context
                    ),
                    choices = choices,
                }
            end
        end
    end
    return {
        nodes = nodes,
        blocksByCategory = blocksByCategory,
        runnableBlocks = runnableBlocks,
    }
end

H.SandboxBlocks = SandboxBlocks
end
do -- [folded from PNC_ConversationDebugModel_Sandbox_Graph_Categories]
-- Conversation sandbox category graph provider.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local Registry = PsychopatzCore.Conversation.Registry
local Selector = PNC.Conversation.Selector
local Loader = PsychopatzCore.Conversation.TextCatalog
local SandboxContext = H.SandboxContext
local SandboxCategories = {}

if not SandboxContext then return Model end

function SandboxCategories.Append(graph, context)
    local categoryChoices = {}
    for _, category in ipairs(Registry.ListCategories()) do
        local entries = graph.blocksByCategory[category.id] or {}
        if #entries > 0 then
            Loader.ValidateSource(category.textSource, { category.labelKey })
            local categoryLabel = Loader.Payload(
                category.textSource,
                category.labelKey
            )
            categoryChoices[#categoryChoices + 1] = {
                id = category.id,
                text = categoryLabel,
                log = false,
                next = SandboxContext.CategoryNodeID(category.id),
            }
            local blockChoices = {}
            for _, entry in ipairs(entries) do
                local eligible, reason = Selector.IsBlockEligible(
                    entry.block,
                    context
                )
                blockChoices[#blockChoices + 1] = {
                    id = entry.block.id,
                    text = SandboxContext.DebugText("UI_PsychopatzConversation_Debugger_Sandbox_BlockChoice", {
                        id = entry.block.id,
                        audiences = table.concat(
                            entry.block.audiences or {},
                            ","
                        ),
                        status = not entry.textValid
                            and "missing translation"
                            or eligible and "eligible"
                            or "gated: " .. tostring(reason or "unknown"),
                    }),
                    log = false,
                    enabled = entry.textValid,
                    next = entry.textValid and SandboxContext.BlockNodeID(
                        entry.block.id,
                        entry.block.entryNode
                    ) or nil,
                }
            end
            blockChoices[#blockChoices + 1] = {
                id = "sandbox_back_to_categories",
                text = SandboxContext.DebugText(
                    "UI_PsychopatzConversation_Debugger_Sandbox_BackToCategories"
                ),
                log = false,
                next = "sandbox:categories",
            }
            graph.nodes[SandboxContext.CategoryNodeID(category.id)] = {
                npc = SandboxContext.DebugText("UI_PsychopatzConversation_Debugger_Sandbox_CategoryPrompt", {
                    category = PsychopatzCore.Conversation.Text.Resolve(
                        categoryLabel
                    ),
                    count = #entries,
                }),
                choices = blockChoices,
            }
        end
    end
    graph.nodes["sandbox:categories"] = {
        npc = SandboxContext.DebugText("UI_PsychopatzConversation_Debugger_Sandbox_CategoriesPrompt", {
            count = graph.runnableBlocks,
        }),
        choices = categoryChoices,
    }
end

H.SandboxCategories = SandboxCategories
end
local SandboxBlocks = H.SandboxBlocks
local SandboxCategories = H.SandboxCategories
if not SandboxBlocks or not SandboxCategories then return Model end

function SandboxGraph.Build(state)
    local graph = SandboxBlocks.Build(state.context)
    SandboxCategories.Append(graph, state.context)
    state.context.sandboxBlockCount = graph.runnableBlocks
    return graph
end

H.SandboxGraph = SandboxGraph

return Model
