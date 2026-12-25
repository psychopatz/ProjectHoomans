-- Client-side conversation sandbox composition root.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
if not H.Copy then return Model end
do -- [folded from PNC_ConversationDebugModel_Sandbox_Context]
-- Conversation sandbox context and authored-text provider.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local copy = H.Copy
local Registry = PsychopatzCore.Conversation.Registry
local Selector = PNC.Conversation.Selector
local Loader = PsychopatzCore.Conversation.TextCatalog
local SandboxContext = {}

if not copy then return Model end

local function sandboxText(block, key, context)
    return Loader.Payload(block.textSource, key, context.textArgs)
end

local function debugText(key, args)
    return PsychopatzCore.Conversation.Text.Resolve({ key = key, args = args })
end

local function sandboxCategoryNodeID(categoryID)
    return "sandbox:category:" .. tostring(categoryID)
end

local function sandboxBlockNodeID(blockID, nodeID)
    return table.concat({ "sandbox:block", blockID, nodeID }, ":")
end

local function sandboxNodeTextKey(block, nodeID, node, context)
    if node.textKey then return node.textKey end
    local keys = node.textKeys or {}
    if #keys == 0 then return nil end
    local seed = Selector.Seed(
        context,
        table.concat({ "sandbox_node", block.id, nodeID }, ":")
    )
    return keys[seed % #keys + 1]
end

function SandboxContext.Build(blockID, input)
    local selectedBlock = Registry.GetBlock(blockID)
    if not selectedBlock then return nil, "block_not_found" end
    local context = Model.NormalizeContext(input)
    context.relationship = type(context.relationship) == "table"
        and context.relationship or {}
    context.relationship.exists = true
    context.playerName = context.playerName or "Sandbox Player"
    context.playerFullName = context.playerFullName or context.playerName
    context.playerFirstName = context.playerFirstName or "Sandbox"
    context.playerLastName = context.playerLastName or "Player"
    context.npcName = context.npcName or "Sandbox NPC"
    context.npcFullName = context.npcFullName or context.npcName
    context.npcFirstName = context.npcFirstName or "Sandbox"
    context.npcLastName = context.npcLastName or "NPC"
    context.textArgs = {
        playerName = context.playerName,
        playerFullName = context.playerFullName,
        playerFirstName = context.playerFirstName,
        playerLastName = context.playerLastName,
        npcName = context.npcName,
        npcFullName = context.npcFullName,
        npcFirstName = context.npcFirstName,
        npcLastName = context.npcLastName,
    }
    context.sandbox = true
    context.sandboxBlockID = selectedBlock.id
    return {
        selectedBlock = selectedBlock,
        context = context,
    }
end

function SandboxContext.Text(block, key, context)
    return sandboxText(block, key, context)
end

function SandboxContext.DebugText(key, args)
    return debugText(key, args)
end

function SandboxContext.CategoryNodeID(categoryID)
    return sandboxCategoryNodeID(categoryID)
end

function SandboxContext.BlockNodeID(blockID, nodeID)
    return sandboxBlockNodeID(blockID, nodeID)
end

function SandboxContext.NodeTextKey(block, nodeID, node, context)
    return sandboxNodeTextKey(block, nodeID, node, context)
end

function SandboxContext.UpdateRelationship(session, context)
    local panel = session and session.view and session.view.extensionParts
        and session.view.extensionParts.relationship or nil
    if panel and panel.setRelationship then
        local summary = copy(context.relationship)
        summary.exists = true
        panel:setRelationship(summary)
    end
end

H.SandboxContext = SandboxContext
end
require "PNC/Conversation/Debug/PNC_ConversationDebugModel_Sandbox_Graph"
do -- [folded from PNC_ConversationDebugModel_Sandbox_Definition]
-- Conversation sandbox definition and presentation provider.

PNC = PNC or {}
PNC.Conversation = PNC.Conversation or {}
PNC.ConversationDebugModel = PNC.ConversationDebugModel or {}
PNC.ConversationDebugModelInternal =
    PNC.ConversationDebugModelInternal or {}

local Model = PNC.ConversationDebugModel
local H = PNC.ConversationDebugModelInternal
local copy = H.Copy
local Selector = PNC.Conversation.Selector
local SandboxDefinition = {}

if not copy then return Model end

function SandboxDefinition.Build(state, graph)
    local context = state.context
    local selectedBlock = state.selectedBlock
    local extensions = {}
    if PNC.Conversation.CreateRelationshipPanel then
        extensions[#extensions + 1] = {
            partID = "relationship",
            factory = PNC.Conversation.CreateRelationshipPanel,
            relationship = copy(context.relationship),
            visible = true,
            title = {
                key = "UI_PsychopatzConversation_Panel_CurrentRelation",
            },
            editLabel = {
                key = "UI_PsychopatzConversation_Panel_CurrentRelationEdit",
            },
        }
    end
    local fakeEntry = {
        id = context.npcID,
        snapshot = {
            tacticalClass = context.audiences.hostile and "hostile" or "neutral",
        },
    }
    return {
        namespace = "ProjectHoomansConversationSandbox",
        npcID = "sandbox:registry",
        characterUUID = "sandbox-character",
        persistHistory = false,
        portrait = {
            id = "sandbox:registry",
            identitySeed = Selector.Seed(
                context,
                "sandbox_portrait:" .. selectedBlock.id
            ),
            isFemale = false,
            faceOnly = true,
            preferDescriptor = true,
            appearance = {},
            equipment = { worn = {} },
        },
        backgroundID = PNC.Conversation.Backgrounds
            and PNC.Conversation.Backgrounds.Get("twilight") or "twilight",
        theme = PNC.NPCTypePalette
            and PNC.NPCTypePalette.BuildConversationTheme(fakeEntry) or nil,
        context = context,
        extensionParts = extensions,
        start = "sandbox:category:" .. tostring(selectedBlock.category),
        nodes = graph.nodes,
        lifecycle = {
            begin = function() return {} end,
            finish = function(_, _, _, reason)
                if PNC.Core and PNC.Core.LogInfo then
                    PNC.Core.LogInfo("Conversation sandbox closed reason="
                        .. tostring(reason or "closed"))
                end
            end,
        },
    }
end

H.SandboxDefinition = SandboxDefinition
end
local SandboxContext = H.SandboxContext
local SandboxGraph = H.SandboxGraph
local SandboxDefinition = H.SandboxDefinition
if not SandboxContext or not SandboxGraph or not SandboxDefinition then
    return Model
end

function Model.BuildSandboxDefinition(blockID, context)
    local state, reason = SandboxContext.Build(blockID, context)
    if not state then return nil, reason end
    local graph = SandboxGraph.Build(state)
    return SandboxDefinition.Build(state, graph)
end

return Model
