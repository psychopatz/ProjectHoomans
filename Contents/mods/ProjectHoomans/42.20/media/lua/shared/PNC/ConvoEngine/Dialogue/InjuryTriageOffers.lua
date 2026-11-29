-- Projects the existing generated triage-flow offers for the observation Beat and Scene.
local Offers = {
    FLOW_ID = "combat.injury.triage_exchange",
    INITIAL_NODE = "observation_reply",
    SUPPLY_NODE = "observation_supply",
    FOLLOWUP_NODE = "observation_followup",
}
local PLAN_PREFIX = "semantic.flow.combat.injury.triage."
local nodes

function Offers.PlanID(node)
    return PLAN_PREFIX .. node
end

local function offersForNode(node)
    if not nodes then
        local dsl = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ConvoDSL or nil
        if type(dsl) ~= "table" then
            local okDsl, mod = pcall(require, "PNC/ConvoEngine/ConvoDSL/ConvoDSL")
            if okDsl and type(mod) == "table" then dsl = mod end
        end
        if type(dsl) == "table" then
            if type(dsl.EnsureActiveLanguage) == "function" then dsl.EnsureActiveLanguage() end
            if type(dsl.FlushStream) == "function" and type(dsl.PendingCount) == "function" and dsl.PendingCount() > 0 then
                dsl.FlushStream()
            end
        end
        local reg = (PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueFlowRegistry)
            or require "PNC/ConvoEngine/Dialogue/FlowRegistry"
        local flow = type(reg) == "table" and type(reg.Get) == "function" and reg.Get(Offers.FLOW_ID) or nil
        nodes = (type(flow) == "table" and flow.nodes) or {}
    end
    local target = nodes[node] or (node == Offers.INITIAL_NODE and nodes.start) or nil
    return target and target.branchOffers or {}
end

function Offers.ForPlan(plan)
    if plan == Offers.PlanID(Offers.INITIAL_NODE) then return offersForNode(Offers.INITIAL_NODE) end
    if plan == Offers.PlanID(Offers.SUPPLY_NODE) then return offersForNode(Offers.SUPPLY_NODE) end
    if plan == Offers.PlanID(Offers.FOLLOWUP_NODE) then return offersForNode(Offers.FOLLOWUP_NODE) end
    return {}
end

function Offers.IDs(node)
    local output = {}
    for i, offer in ipairs(offersForNode(node)) do output[i] = offer.id end
    return output
end

function Offers.Resolve(plan, offerID)
    for _, offer in ipairs(Offers.ForPlan(plan)) do
        if offer.id == offerID then return offer end
    end
end

return Offers
