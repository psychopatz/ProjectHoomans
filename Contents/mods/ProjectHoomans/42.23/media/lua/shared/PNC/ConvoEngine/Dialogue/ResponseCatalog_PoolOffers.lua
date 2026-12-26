-- Canonical follow-up offer definitions & pool bindings for Dialogue-backed response pools.
-- Restores pool->offer projection for ResponseCatalog.OffersForSelection, SocialReactions
-- fact-grounded follow-up filtering, and OfferRealizer.BuildForPool.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local PoolOffers = PNC.ConvoEngine.ResponseCatalogPoolOffers or {}
PNC.ConvoEngine.ResponseCatalogPoolOffers = PoolOffers

local function makeOffer(spec)
    local frame = {
        intent = spec.intent,
        speechAct = spec.speechAct or spec.intent,
        action = spec.action,
        subject = spec.subject,
        target = spec.target,
        reference = spec.reference,
        stateValue = spec.stateValue,
    }
    return {
        id = spec.id,
        label = spec.label,
        say = spec.say or spec.label,
        labelKey = spec.labelKey or ("convo.offer." .. tostring(spec.id) .. ".label"),
        utteranceKey = spec.utteranceKey or ("convo.offer." .. tostring(spec.id) .. ".say"),
        labelFallback = spec.label,
        utteranceFallback = spec.say or spec.label,
        utility = spec.utility,
        intent = spec.intent,
        subject = spec.subject,
        reference = spec.reference,
        tone = spec.tone,
        aiBias = spec.aiBias,
        when = spec.when,
        consumers = spec.consumers or { "participant" },
        frame = frame,
    }
end

local BLUEPRINTS = {
    ["offer.combat_horde_tactical"] = {
        makeOffer({
            id = "semantic.combat.horde.choice.engage",
            label = "Take them.",
            say = "Take them.",
            utility = "assertive",
            intent = "COMMAND",
            speechAct = "ORDER",
            action = "COMBAT_ENGAGE",
            subject = "COMBAT",
            target = "SELF",
        }),
        makeOffer({
            id = "semantic.combat.horde.choice.avoid",
            label = "Too many of them. Skirt around and stay quiet.",
            say = "Too many of them. Skirt around and stay quiet.",
            utility = "caution",
            intent = "COMMAND",
            speechAct = "ORDER",
            action = "COMBAT_AVOID",
            subject = "COMBAT",
            target = "SELF",
        }),
        makeOffer({
            id = "semantic.combat.horde.choice.hold",
            label = "Hold position and watch their movement.",
            say = "Hold position and watch their movement.",
            utility = "caution",
            intent = "COMMAND",
            speechAct = "ORDER",
            action = "COMBAT_HOLD",
            subject = "COMBAT",
            target = "SELF",
        }),
    },
    ["offer.combat_breach_tactical"] = {
        makeOffer({
            id = "semantic.combat.breach.choice.hold",
            label = "Watch that entry - get ready.",
            say = "Watch that entry - get ready.",
            utility = "caution",
            intent = "COMMAND",
            speechAct = "ORDER",
            action = "COMBAT_HOLD",
            subject = "COMBAT",
            target = "SELF",
        }),
        makeOffer({
            id = "semantic.combat.breach.choice.fallback",
            label = "Forget it - fall back.",
            say = "Forget it - fall back.",
            utility = "caution",
            intent = "COMMAND",
            speechAct = "ORDER",
            action = "COMBAT_AVOID",
            subject = "COMBAT",
            target = "SELF",
        }),
    },
    ["offer.combat_horde_nudges"] = {
        makeOffer({
            id = "combat.horde.what_happened",
            label = "What's out there?",
            say = "What's out there?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_WHAT_HAPPENED",
        }),
        makeOffer({
            id = "combat.horde.how_many",
            label = "How many?",
            say = "How many are there?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_QUANTITY",
        }),
        makeOffer({
            id = "semantic.followup.event.location",
            label = "Where are they?",
            say = "Where are they coming from?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_LOCATION",
        }),
    },
    ["offer.combat_kill_nudges"] = {
        makeOffer({
            id = "combat.kill.what_happened",
            label = "What happened?",
            say = "What happened?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_WHAT_HAPPENED",
        }),
        makeOffer({
            id = "combat.kill.how_many",
            label = "How many left?",
            say = "How many left?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_QUANTITY",
        }),
        makeOffer({
            id = "combat.kill.are_you_ok",
            label = "You okay?",
            say = "Are you okay?",
            utility = "openness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_HEALTH",
        }),
        makeOffer({
            id = "combat.kill.whats_next",
            label = "What's next?",
            say = "What's the plan?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_NEXT",
        }),
    },
    ["offer.combat_injury_nudges"] = {
        makeOffer({
            id = "combat.injury.check_where_hit",
            label = "Where did they get you? Is that wrap still holding?",
            say = "Where did they get you? Is that wrap still holding?",
            utility = "directness",
            intent = "QUESTION",
            subject = "COMBAT_INJURY",
        }),
        makeOffer({
            id = "combat.injury.offer_cover_wrap",
            when = { medicalOpenWounds = true },
            label = "I have eyes on the dead. Tie that wound off right now!",
            say = "I have eyes on the dead. Tie that wound off right now!",
            utility = "openness",
            intent = "ACCEPT",
            subject = "COMBAT_INJURY",
        }),
        makeOffer({
            id = "combat.injury.check_bite_exposure",
            when = { medicalIsBitten = true },
            label = "Wait, was that teeth? Let me see that bite right now!",
            say = "Wait, was that teeth? Let me see that bite right now!",
            utility = "directness",
            intent = "WARN",
            subject = "COMBAT_INJURY",
        }),
    },
    ["offer.medical_distress_nudges"] = {
        makeOffer({
            id = "medical.what_happened",
            label = "What happened?",
            say = "What happened?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_WHAT_HAPPENED",
        }),
        makeOffer({
            id = "medical.who_hurt_you",
            label = "Who hurt you?",
            say = "Who hurt you?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_ATTACKER",
        }),
        makeOffer({
            id = "medical.what_need",
            label = "What do you need?",
            say = "What do you need?",
            utility = "openness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_NEED",
        }),
    },
    ["offer.redundant_follow_nudges"] = {
        makeOffer({
            id = "follow.switch_stay",
            when = { stateAlreadyFollowing = true },
            label = "Actually, stay here",
            say = "Actually, hold up and stay here instead.",
            utility = "directness",
            intent = "REQUEST",
            subject = "STAY",
        }),
        makeOffer({
            id = "follow.sorry_nag",
            when = { npcAnnoyed = true },
            label = "Sorry, my bad",
            say = "Sorry - didn't mean to keep repeating myself.",
            utility = "openness",
            intent = "APOLOGY",
            subject = "SOCIAL",
        }),
    },
    ["offer.social_repair"] = {
        makeOffer({
            id = "repair.apologize",
            when = { playerRude = true },
            label = "[Apologize] Sorry, {listener.name} - didn't mean to snap like that.",
            say = "Sorry, {listener.name} - didn't mean to snap like that.",
            utility = "openness",
            intent = "APOLOGIZE",
            subject = "SOCIAL",
        }),
    },
    ["offer.post_assist_nudges"] = {
        makeOffer({
            id = "assist.check_wound",
            when = { anyInjured = true },
            label = "Hold still, let me check {listener.his_her} wound{end}",
            say = "Hold still, let me check {listener.his_her} wound{end}",
            utility = "compassion",
            intent = "OFFER",
            subject = "MEDICAL",
        }),
        makeOffer({
            id = "assist.ask_supplies",
            label = "Do you have {mention.items|list_a}?",
            say = "You got any spare {mention.items|list}?",
            utility = "openness",
            intent = "QUESTION",
            subject = "INVENTORY",
        }),
        makeOffer({
            id = "assist.stay_safe",
            label = "Stay safe out there.",
            say = "{clause.stay_sharp}",
            utility = "caution",
            intent = "FAREWELL",
            subject = "SOCIAL",
        }),
    },
}

local DIRECT_OFFERS = {
    ["semantic.companion.reaction"] = {
        makeOffer({
            id = "companion.who_chased",
            label = "Who was chasing you?",
            say = "Who was chasing you?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_PURSUER",
        }),
    },
    ["semantic.leader_loss.reaction"] = {
        makeOffer({
            id = "semantic.followup.event.what_happened",
            label = "What happened?",
            say = "What happened?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_WHAT_HAPPENED",
        }),
        makeOffer({
            id = "semantic.followup.event.person",
            label = "Who was it?",
            say = "Who did we lose?",
            utility = "openness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_DECEASED",
        }),
        makeOffer({
            id = "semantic.followup.event.next",
            label = "What's next?",
            say = "What do we do now?",
            utility = "directness",
            intent = "QUESTION",
            subject = "CONTEXT_REFERENCE",
            reference = "EVENT_NEXT",
        }),
    },
}

local POOL_USES = {
    ["semantic.combat.horde"] = { "offer.combat_horde_nudges" },
    ["semantic.combat.horde.prompt"] = { "offer.combat_horde_tactical" },
    ["semantic.combat.breach.prompt"] = { "offer.combat_breach_tactical" },
    ["semantic.combat.reaction"] = { "offer.combat_horde_nudges" },
    ["semantic.combat.fighting.injured_callout"] = { "offer.combat_injury_nudges" },
    ["semantic.combat.wound.received_beat"] = { "offer.combat_injury_nudges" },
    ["semantic.combat.wound.ally_reaction"] = { "offer.combat_injury_nudges" },
    ["semantic.combat.injury.pain_reaction"] = { "offer.combat_injury_nudges" },
    ["semantic.combat.injury.visible_observation"] = { "offer.combat_injury_nudges" },
    ["semantic.medical.distress"] = { "offer.medical_distress_nudges" },
    ["semantic.medical.distress.call"] = { "offer.medical_distress_nudges" },
    ["semantic.medical.distress.update"] = { "offer.medical_distress_nudges" },
    ["semantic.medical.distress.repeat"] = { "offer.medical_distress_nudges" },
    ["semantic.medical.distress.teammate"] = { "offer.medical_distress_nudges" },
    ["semantic.medical.distress.treatment"] = { "offer.medical_distress_nudges" },
    ["command.follow.redundant"] = { "offer.redundant_follow_nudges" },
    ["social.annoyance.nag"] = { "offer.social_repair" },
    ["semantic.combat.assist.gratitude"] = { "offer.post_assist_nudges", "offer.social_repair" },
}

local PREFIX_USES = {
    { prefix = "semantic.combat.kill.", blueprint = "offer.combat_kill_nudges" },
    { prefix = "semantic.combat.human_kill.", blueprint = "offer.combat_kill_nudges" },
    { prefix = "semantic.medical.distress.", blueprint = "offer.medical_distress_nudges" },
}

function PoolOffers.OffersForPool(poolID)
    local key = tostring(poolID or "")
    if key == "" then return nil end
    local out = {}
    local seen = {}
    local function appendList(list)
        if type(list) ~= "table" then return end
        for i = 1, #list do
            local item = list[i]
            if type(item) == "table" and item.id and not seen[item.id] then
                seen[item.id] = true
                out[#out + 1] = item
            end
        end
    end
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dlg = ce and ce.Dialogue or nil
    local pMeta = dlg and type(dlg.PoolMeta) == "function" and dlg.PoolMeta(key) or nil
    if type(pMeta) == "table" and type(pMeta.offers) == "table" then
        for i = 1, #pMeta.offers do
            local item = pMeta.offers[i]
            if type(item) == "string" then
                appendList(BLUEPRINTS[item])
            elseif type(item) == "table" then
                appendList({ item.frame and item or makeOffer(item) })
            end
        end
    end
    appendList(DIRECT_OFFERS[key])
    local uses = POOL_USES[key]
    if type(uses) == "table" then
        for i = 1, #uses do
            appendList(BLUEPRINTS[uses[i]])
        end
    else
        for i = 1, #PREFIX_USES do
            local entry = PREFIX_USES[i]
            if string.sub(key, 1, #entry.prefix) == entry.prefix then
                appendList(BLUEPRINTS[entry.blueprint])
                break
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

function PoolOffers.DefineBlueprint(id, rawOffers)
    local key = tostring(id or "")
    if key == "" or type(rawOffers) ~= "table" then return false end
    local list = BLUEPRINTS[key] or {}
    for i = 1, #rawOffers do
        local item = rawOffers[i]
        if type(item) == "table" then
            list[#list + 1] = item.frame and item or makeOffer(item)
        end
    end
    BLUEPRINTS[key] = list
    return true
end

function PoolOffers.BindPool(poolID, spec)
    local key = tostring(poolID or "")
    if key == "" or type(spec) ~= "table" then return false end
    if type(spec.blueprints) == "table" then
        local uses = POOL_USES[key] or {}
        for i = 1, #spec.blueprints do
            uses[#uses + 1] = tostring(spec.blueprints[i])
        end
        POOL_USES[key] = uses
    end
    if type(spec.offers) == "table" then
        local direct = DIRECT_OFFERS[key] or {}
        for i = 1, #spec.offers do
            local item = spec.offers[i]
            if type(item) == "table" then
                direct[#direct + 1] = item.frame and item or makeOffer(item)
            end
        end
        DIRECT_OFFERS[key] = direct
    end
    return true
end

function PoolOffers.PresentationClassForPool(poolID)
    local key = tostring(poolID or "")
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dlg = ce and ce.Dialogue or nil
    local pMeta = dlg and type(dlg.PoolMeta) == "function" and dlg.PoolMeta(key) or nil
    if type(pMeta) == "table" and type(pMeta.presentationClass) == "string" then
        return pMeta.presentationClass
    end
    if key == "semantic.combat.horde.prompt" then
        return "TACTICAL_PROMPT"
    end
    if string.sub(key, 1, 16) == "semantic.combat." then
        return "BARK"
    end
    return nil
end

function PoolOffers.BuildPlanForPool(poolID, variantID, fallbackText)
    local offers = PoolOffers.OffersForPool(poolID)
    local pCls = PoolOffers.PresentationClassForPool(poolID)
    if not offers and not pCls then return nil end
    local tid = tostring(variantID or "turn_1")
    local fb = tostring(fallbackText or "")
    if fb == "" then fb = tid end
    local planMod = PNC.ConvoEngine and PNC.ConvoEngine.ResponsePlan or nil
    if type(planMod) ~= "table" then
        local okP, modP = pcall(require, "PNC/ConvoEngine/Dialogue/ResponsePlan")
        if okP and type(modP) == "table" then planMod = modP end
    end
    if planMod and type(planMod.Build) == "function" then
        local ok, built = planMod.Build({
            dialogueAct = "REPLY",
            sourcePoolID = tostring(poolID or ""),
            presentationClass = pCls,
            turns = {
                {
                    id = tid,
                    segments = {
                        {
                            kind = "translation",
                            templateID = tid,
                            fallback = fb,
                        },
                    },
                    offers = offers or {},
                },
            },
        })
        if ok and type(built) == "table" then return built end
    end
    return {
        sourcePoolID = tostring(poolID or ""),
        presentationClass = pCls,
        turns = {
            {
                id = tid,
                offers = offers or {},
            },
        },
    }
end

function PoolOffers.BindToOfferRealizer()
    local ok, coreRealizer = pcall(require, "PsychopatzCore/ConvoEngine/OfferRealizer")
    if ok and type(coreRealizer) == "table" and type(coreRealizer.BindStores) == "function" then
        coreRealizer.BindStores({
            OfferBlueprints = BLUEPRINTS,
            GeneratedOffers = DIRECT_OFFERS,
            GeneratedOfferUses = POOL_USES,
        })
    end
end

PoolOffers.BindToOfferRealizer()

return PoolOffers
