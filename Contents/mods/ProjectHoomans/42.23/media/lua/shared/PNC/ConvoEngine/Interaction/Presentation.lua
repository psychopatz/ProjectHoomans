-- Presentation adapters for an already-selected InteractionPlan.
-- This module never selects behavior, content identity, or gameplay authority.
PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local ConversationRegistry = require
    "PNC/ConvoEngine/Registry"
local ResponsePlan = require
    "PNC/ConvoEngine/Dialogue/ResponsePlan"
local SpeechRealization = require "PNC/ConvoEngine/SpeechRealization"
local ValueBounds = require "PNC/ConvoEngine/PNC_SemanticValueBounds"
local TacticalLanguage = require
    "PNC/ConvoEngine/PNC_SemanticTacticalSpatialLanguage"

local Presentation = PNC.ConvoEngine.InteractionPresentation or {}
PNC.ConvoEngine.InteractionPresentation = Presentation

Presentation.VERSION = 1

local function copy(value)
    return ValueBounds.Copy(value)
end

local function styleContext(projection, actorID)
    projection = type(projection) == "table" and projection or {}
    local actor = type(projection.actor) == "table"
        and projection.actor or {}
    local disposition = type(actor.disposition) == "table"
        and actor.disposition or {}
    local relationship = type(projection.relationship) == "table"
        and projection.relationship or {}
    local world = type(projection.world) == "table"
        and projection.world or {}
    return {
        actorID = actorID or actor.id,
        npcID = actorID or actor.id,
        actorConversationContext = {
            personality = {
                aggression = disposition.aggression,
                sociability = disposition.sociability,
                forgiveness = disposition.forgiveness,
                compassion = disposition.empathy,
                bravery = disposition.confidence,
            },
            relationship = {
                state = relationship.state,
                approval = relationship.approval,
                respect = relationship.respect,
                familiarity = relationship.familiarity,
            },
            traits = copy(actor.traits) or {},
            roles = {},
            situation = {
                inCombat = world.immediateDanger == true,
            },
            bond = {},
        },
        phraseSalt = tostring(actorID or actor.id or "interaction-actor"),
    }
end

local function initialFallback(templateID)
    local family, phrases = ConversationRegistry.FamilyFor(
        templateID, "neutral"
    )
    if type(family) ~= "table" or type(phrases) ~= "table" then
        local ConvoPlanFamily = PNC.ConvoEngine and PNC.ConvoEngine.ConvoPlanFamily or nil
        if type(ConvoPlanFamily) ~= "table" then
            local ok, loaded = pcall(
                require,
                "PNC/ConvoEngine/ResponseCatalog/ConvoPlanFamily"
            )
            if ok and type(loaded) == "table" then ConvoPlanFamily = loaded end
        end
        if type(ConvoPlanFamily) == "table"
            and type(ConvoPlanFamily.install) == "function"
        then
            ConvoPlanFamily.install(templateID)
            family, phrases = ConversationRegistry.FamilyFor(
                templateID, "neutral"
            )
        end
    end
    if type(family) ~= "table"
        or type(phrases) ~= "table"
        or type(phrases[1]) ~= "table"
    then
        return nil, "dialogue_content_family_unavailable"
    end
    return tostring(phrases[1].fallback or "")
end

local function decorateTacticalSpeech(realized, plan, projection)
    if type(realized) ~= "table" or type(plan) ~= "table"
        or tostring(plan.behaviorID or "") ~= "behavior.scene_horde_prompt"
    then
        return realized
    end
    local world = type(projection) == "table"
        and type(projection.world) == "table" and projection.world or {}
    local danger = type(world.danger) == "table" and world.danger or {}
    local spatial = type(danger.spatial) == "table" and danger.spatial or nil
    if not spatial then
        realized.tacticalSpatialSuppressionReason = "spatial_unavailable"
        return realized
    end
    local text, reason, metadata = TacticalLanguage.Decorate(
        realized.fallback,
        "zombie_group",
        spatial,
        spatial.presentationMode
    )
    if metadata then
        realized.fallback = text
        realized.tacticalSpatialPresentation = metadata
    else
        realized.tacticalSpatialSuppressionReason = reason
    end
    return realized
end

local function realizeContent(
    templateID, dialogueAct, projection, actorID, selectionPrefix
)
    if type(templateID) ~= "string" or templateID == "" then
        return nil, "content_template_missing"
    end
    local fallback, reason = initialFallback(templateID)
    if fallback == nil then return nil, reason end
    local response = {
        templateID = templateID,
        fallback = fallback,
        args = {},
        selectionID = tostring(selectionPrefix or "interaction")
            .. ":" .. templateID,
        selectionSource = "interaction_presentation",
    }
    local plan, planReason = ResponsePlan.Attach(
        response, dialogueAct or "ACKNOWLEDGE", nil
    )
    if type(plan) ~= "table" then
        return nil, planReason or "response_plan_unavailable"
    end
    local realized = SpeechRealization.Apply(
        response,
        styleContext(projection, actorID)
    )
    return realized
end

local function expandStoryText(rawText, projection, actorID, options)
    local text = tostring(rawText or "")
    if text == "" or not string.find(text, "{", 1, true) then
        return text
    end
    local actor = type(projection) == "table" and type(projection.actor) == "table"
        and projection.actor or {}
    local tokens = {
        ["speaker.name"] = actor.name or actor.displayName or "someone",
        ["slot.gossip_time"] = (type(options) == "table" and options.gossipTime) or "earlier",
        ["scene.location"] = (type(options) == "table" and options.locationLabel) or "nearby",
        ["term.address"] = "friend",
    }
    local lex = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SurfaceLexicon or nil
    if type(lex) == "table" and type(lex.Expand) == "function" then
        text = lex.Expand(text, { actor = actor }, tokens, {
            salt = tostring(actorID or "") .. ":story_open",
        })
    end
    local fmt = PNC.ConvoEngine and PNC.ConvoEngine.TokenFormatter or nil
    if type(fmt) == "table" and type(fmt.Format) == "function" then
        text = fmt.Format(text, tokens)
    end
    return text
end

local function realizeStoryNode(storyID, nodeID, dialogueAct, projection, actorID, options)
    if type(storyID) ~= "string" or storyID == "" then return nil end
    local storiesMod = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.DialogueStories or nil
    local story = storiesMod and type(storiesMod.Get) == "function" and storiesMod.Get(storyID) or nil
    if type(story) ~= "table" then return nil end
    local node = {
        id = nodeID or "start",
        responsePool = (nodeID == nil or nodeID == "start") and story.opening or nil,
    }
    if type(story.nodes) == "table" and story.nodes[nodeID or "start"] then
        node = story.nodes[nodeID or "start"]
    end
    local selectCtx = {
        topic = type(options) == "table" and options.topic or nil,
        actor = type(projection) == "table" and projection.actor or nil,
    }
    local salt = tostring(actorID or "story") .. ":" .. storyID .. ":" .. tostring(node.id or "start")
    local rawFallback, variantID, templateID, familyID = nil, nil, nil, nil
    if type(node.responsePool) == "string" and node.responsePool ~= "" then
        local catalog = PNC.ConvoEngine and PNC.ConvoEngine.ResponseCatalog or nil
        if type(catalog) == "table" and type(catalog.Select) == "function" then
            local variant = catalog.Select(node.responsePool, selectCtx, salt)
            if type(variant) == "table" and type(variant.fallback) == "string" and variant.fallback ~= "" then
                rawFallback = variant.fallback
                variantID = variant.id
                templateID = variant.templateID or node.responsePool
                familyID = node.responsePool
            end
        end
    end
    if not rawFallback and type(dsl) == "table" and type(dsl.ResolveReaction) == "function" then
        local reaction = dsl.ResolveReaction(storyID, node.id, selectCtx, { seed = salt })
        if type(reaction) == "table" and type(reaction.line) == "string" and reaction.line ~= "" then
            rawFallback = reaction.line
            variantID = reaction.reactionID or node.id
            templateID = "story." .. storyID .. "." .. tostring(node.id)
            familyID = templateID
        end
    end
    if not rawFallback then return nil end
    local rendered = expandStoryText(rawFallback, projection, actorID, options)
    if rendered == "" then return nil end
    local response = {
        templateID = templateID or ("story." .. storyID),
        fallback = rendered,
        args = {},
        selectionID = "interaction.story:" .. storyID .. ":" .. tostring(variantID or "1"),
        selectionSource = "interaction_story_node",
        realizationFamily = familyID or ("story." .. storyID),
        phraseID = variantID,
        storyID = storyID,
        storyNodeID = node.id,
    }
    local plan = ResponsePlan.Attach(response, dialogueAct or "INFORM", node.responsePool)
    if type(plan) == "table" then
        plan.storyID = storyID
        plan.storyNodeID = node.id
        if type(node.branchOffers) == "table" and #node.branchOffers > 0
            and type(plan.turns) == "table" and type(plan.turns[1]) == "table"
        then
            plan.turns[1].offers = node.branchOffers
        end
    end
    return response
end

function Presentation.Build(plan, policy, projection, actorID, options)
    plan = type(plan) == "table" and plan or {}
    policy = type(policy) == "table" and policy or {}
    projection = type(projection) == "table" and projection or {}
    options = type(options) == "table" and options or nil
    local actor = type(projection.actor) == "table"
        and projection.actor or {}
    local capabilities = type(actor.capabilities) == "table"
        and actor.capabilities or {}
    local outputs = type(plan.outputs) == "table" and plan.outputs or {}
    local result = {
        schemaVersion = Presentation.VERSION,
        behaviorID = plan.behaviorID,
        behaviorAct = plan.behaviorAct,
        semanticOnly = policy.semanticOnly == true,
        speech = nil,
        emote = nil,
        flavor = nil,
        gameplayIntent = nil,
        suppressed = {},
    }

    local speech = outputs.speech
    if type(speech) == "table" then
        if policy.speech == true and capabilities.speech == true then
            local realized, reason = nil, nil
            local storyID = options and options.storyID or nil
            if type(storyID) == "string" and storyID ~= "" then
                realized = realizeStoryNode(
                    storyID,
                    options.storyNodeID,
                    speech.dialogueAct,
                    projection,
                    actorID,
                    options
                )
            end
            if not realized then
                realized, reason = realizeContent(
                    speech.contentTemplateID,
                    speech.dialogueAct,
                    projection,
                    actorID,
                    "interaction.speech"
                )
            end
            if realized then
                result.speech = decorateTacticalSpeech(
                    realized, plan, projection
                )
            else
                result.suppressed[#result.suppressed + 1] = {
                    output = "speech",
                    reason = reason,
                }
            end
        else
            result.suppressed[#result.suppressed + 1] = {
                output = "speech",
                reason = policy.speech ~= true
                    and "lod_suppressed"
                    or capabilities.speech == false
                        and "capability_unavailable"
                        or "capability_unknown",
            }
        end
    end

    local emote = outputs.emote
    if type(emote) == "table" then
        if policy.emote == true and capabilities.emote == true then
            result.emote = {
                id = emote.id,
                actorID = actorID or actor.id,
                targetActorIDs = copy(plan.targetActorIDs) or {},
            }
        else
            result.suppressed[#result.suppressed + 1] = {
                output = "emote",
                reason = policy.emote ~= true
                    and "lod_suppressed"
                    or capabilities.emote == false
                        and "capability_unavailable"
                        or "capability_unknown",
            }
        end
    end

    local flavor = outputs.flavor
    if type(flavor) == "table" then
        if policy.flavor == true then
            local realized, reason = realizeContent(
                flavor.contentTemplateID,
                flavor.presentationAct or "AMBIENT_FLAVOR",
                projection,
                actorID,
                "interaction.flavor"
            )
            if realized then
                result.flavor = realized
            else
                result.suppressed[#result.suppressed + 1] = {
                    output = "flavor",
                    reason = reason,
                }
            end
        else
            result.suppressed[#result.suppressed + 1] = {
                output = "flavor",
                reason = "lod_suppressed",
            }
        end
    end

    if type(outputs.gameplayIntent) == "table" then
        result.gameplayIntent = {
            id = outputs.gameplayIntent.id,
            authorized = false,
            status = "intent_only",
        }
    end

    return result
end

return Presentation
