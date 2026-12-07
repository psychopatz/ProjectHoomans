-- Projects the existing generated triage-flow offers for the observation Beat and Scene.
local Offers = {
    FLOW_ID = "combat.injury.triage_exchange",
    INITIAL_NODE = "observation_reply",
    SUPPLY_NODE = "observation_supply",
    FOLLOWUP_NODE = "observation_followup",
}
local PLAN_PREFIX = "semantic.flow.combat.injury.triage."
local nodes

local function makeOffer(id, intent, stateValue, labelFallback, labelKey, utteranceKey)
    return {
        id = id,
        consumers = { "participant" },
        frame = {
            intent = intent,
            speechAct = intent,
            stateValue = stateValue,
            subject = "COMBAT_INJURY",
        },
        labelFallback = labelFallback,
        labelKey = labelKey,
        utteranceFallback = labelFallback,
        utteranceKey = utteranceKey,
    }
end

local DEFAULT_OBSERVATION_OFFERS = {
    observation_reply = {
        makeOffer(
            "combat.injury.observation_known", "ACKNOWLEDGE", "observation_known",
            "I know.",
            "UI_PNC_InjuryObservation_observation_known_Label",
            "UI_PNC_InjuryObservation_observation_known_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_no_dressing", "INFORM", "observation_no_dressing",
            "I don't have a bandage.",
            "UI_PNC_InjuryObservation_observation_no_dressing_Label",
            "UI_PNC_InjuryObservation_observation_no_dressing_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_help", "QUESTION", "observation_help",
            "Can you help me?",
            "UI_PNC_InjuryObservation_observation_help_Label",
            "UI_PNC_InjuryObservation_observation_help_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_minimize", "DISAGREE", "observation_minimize",
            "It's not that bad.",
            "UI_PNC_InjuryObservation_observation_minimize_Label",
            "UI_PNC_InjuryObservation_observation_minimize_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_dismiss", "REFUSE", "observation_dismiss",
            "Mind your own business.",
            "UI_PNC_InjuryObservation_observation_dismiss_Label",
            "UI_PNC_InjuryObservation_observation_dismiss_Utterance"
        ),
    },
    observation_supply = {
        makeOffer(
            "combat.injury.observation_accept_aid", "ACCEPT", "observation_accept_aid",
            "Yes, I could use it.",
            "UI_PNC_InjuryObservation_observation_accept_aid_Label",
            "UI_PNC_InjuryObservation_observation_accept_aid_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_decline_aid", "REFUSE", "observation_decline_aid",
            "Keep it. I'll manage.",
            "UI_PNC_InjuryObservation_observation_decline_aid_Label",
            "UI_PNC_InjuryObservation_observation_decline_aid_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_decline_costly", "REFUSE", "observation_decline_costly",
            "Don't waste it on me.",
            "UI_PNC_InjuryObservation_observation_decline_costly_Label",
            "UI_PNC_InjuryObservation_observation_decline_costly_Utterance"
        ),
    },
    observation_followup = {
        makeOffer(
            "combat.injury.observation_thanks", "ACKNOWLEDGE", "observation_thanks",
            "Thanks.",
            "UI_PNC_InjuryObservation_observation_thanks_Label",
            "UI_PNC_InjuryObservation_observation_thanks_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_owe", "INFORM", "observation_owe",
            "I owe you.",
            "UI_PNC_InjuryObservation_observation_owe_Label",
            "UI_PNC_InjuryObservation_observation_owe_Utterance"
        ),
        makeOffer(
            "combat.injury.observation_sure", "QUESTION", "observation_sure",
            "You're sure?",
            "UI_PNC_InjuryObservation_observation_sure_Label",
            "UI_PNC_InjuryObservation_observation_sure_Utterance"
        ),
    },
}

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
        local reg = (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.FlowRegistry)
            or require "PsychopatzCore/ConvoEngine/FlowRegistry"
        local flow = type(reg) == "table" and type(reg.Get) == "function" and reg.Get(Offers.FLOW_ID) or nil
        nodes = (type(flow) == "table" and flow.nodes) or {}
    end
    local target = nodes[node]
    if target and type(target.branchOffers) == "table" and #target.branchOffers > 0 then
        return target.branchOffers
    end
    if DEFAULT_OBSERVATION_OFFERS[node] then
        return DEFAULT_OBSERVATION_OFFERS[node]
    end
    local fallback = (node == Offers.INITIAL_NODE and nodes.start) or nil
    return fallback and fallback.branchOffers or {}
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
