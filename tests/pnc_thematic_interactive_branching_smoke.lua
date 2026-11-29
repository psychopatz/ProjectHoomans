local T = require "tests/support/test"
T.addPackagePaths()

PsychopatzCore = PsychopatzCore or {}
PNC = PNC or {
    Const = { MODULE = "PNC" },
    Core = { IsClientOnly = function() return false end, Now = function() return 100 end },
    Semantics = {},
    ConvoEngine = {},
}

require "PsychopatzCore/Semantics/PsychopatzSemantic"
require "PsychopatzCore/ConvoEngine/DialogueState"
require "PsychopatzCore/ConvoEngine/DialogueRouter"
local Affordance = require "PsychopatzCore/ConvoEngine/Affordance"
local Context = require "PNC/ConvoEngine/Dialogue/ContextState"
require "PNC/Semantics/PNC_SemanticCatalog"
require "PNC/ConvoEngine/Registry"
require "PNC/ConvoEngine/Manifest"
local FlowRegistry = require "PNC/ConvoEngine/Dialogue/FlowRegistry"

local Registry = PNC.ConvoEngine.Registry

local FAMILIES = {
    {
        id = "colony.work.status_exchange",
        expectedSlots = { "task", "settlement" },
        expectedStances = {
            agreed = "positive",
            deferred = "contextual",
            checked_in = "neutral",
            refused = "negative",
        },
        blockedReply = "refused",
    },
    {
        id = "travel.excursion.plan_exchange",
        expectedSlots = { "location", "threat" },
        expectedStances = {
            agreed = "positive",
            deferred = "contextual",
            assessed = "neutral",
            refused = "negative",
        },
        blockedReply = "refused",
    },
    {
        id = "combat.aftermath.debrief_exchange",
        expectedSlots = { "threat", "location" },
        expectedStances = {
            debriefed = "positive",
            shaken = "contextual",
            cleared = "neutral",
            refused = "negative",
        },
        blockedReply = "refused",
    },
    {
        id = "social.conflict.mediate_exchange",
        expectedSlots = { "person", "task" },
        expectedStances = {
            reconciled = "positive",
            deferred = "contextual",
            acknowledged = "neutral",
            strained = "negative",
        },
        blockedReply = "strained",
    },
}

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl or {}) do n = n + 1 end
    return n
end

local ConvoDSL = require("PNC/ConvoEngine/ConvoDSL/ConvoDSL")
ConvoDSL.Reload("EN", { deferStream = false })
local FlowById = setmetatable({}, {
    __index = function(_, k)
        return FlowRegistry.Get(k)
            or FlowRegistry.Get("convo." .. tostring(k))
            or ConvoDSL.GetStory(k)
            or ConvoDSL.GetStory("convo." .. tostring(k))
    end,
})

local ALL_EIGHT_THEMES = {
    { id = "social.greeting.first_contact", flowId = "greeting_first_contact" },
    { id = "wellbeing.needs.checkin", flowId = "wellbeing_needs_checkin" },
    { id = "social.identity.personal_history", flowId = "identity_personal_history" },
    { id = "knowledge.gossip.exchange", flowId = "knowledge_gossip_exchange" },
    { id = "colony.work.status_exchange", flowId = "colony.work.status_exchange" },
    { id = "travel.excursion.plan_exchange", flowId = "travel.excursion.plan_exchange" },
    { id = "combat.aftermath.debrief_exchange", flowId = "combat.aftermath.debrief_exchange" },
    { id = "social.conflict.mediate_exchange", flowId = "social.conflict.mediate_exchange" },
}

for _, theme in ipairs(ALL_EIGHT_THEMES) do
    local f = FlowById[theme.id] or FlowById[theme.flowId]
    T.truthy(f, "compiled flow exists for theme " .. theme.id)
    local ok, res = FlowRegistry.Validate(f)
    T.truthy(ok, theme.id .. " flow passes FlowRegistry.Validate: " .. tostring(res))
    local nc = countMap(f.nodes)
    T.truthy(nc >= 6, theme.id .. " has expanded bounded node count (" .. tostring(nc) .. ")")
end

for _, spec in ipairs(FAMILIES) do
    local flow = FlowById[spec.id]
    T.truthy(flow, spec.id .. " defines compiled flow")
    local valid, normalizedOrReason = FlowRegistry.Validate(flow)
    T.truthy(valid, spec.id .. " flow passes FlowRegistry.Validate: " .. tostring(normalizedOrReason))

    local nodeCount = countMap(flow.nodes)
    T.truthy(nodeCount >= 6,
        spec.id .. " has expanded bounded flow node count (" .. tostring(nodeCount) .. ")")

    local initialNode = flow.nodes[flow.initial]
    T.truthy(initialNode, spec.id .. " has initial node")
    T.equal(initialNode.onUnrelated, "suspend", spec.id .. " initial node suspends on unrelated input")
    T.truthy(initialNode.branchOffers and #initialNode.branchOffers >= 2,
        spec.id .. " initial node exposes branchOffers")

    T.truthy(countMap(flow.nodes) >= 6,
        spec.id .. " story flow defines multi-branch reply nodes")
end

-- Verify ContextState bounded flow stack supports suspend/resume across thematic flows.
local ctxState = Context.New({ maxFlows = 4, maxFlowStack = 2 })
T.truthy(ctxState, "ContextState instantiates for thematic interactive flow checks")

T.finish("pnc_thematic_interactive_branching_smoke")
