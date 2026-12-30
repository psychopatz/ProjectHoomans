-- Greeting, farewell, command acknowledgement, clarification/OOD, and
-- Core declarative fallback branch resolvers for LocalResponse.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.LocalResponse = PNC.ConvoEngine.LocalResponse or {}

local Response = PNC.ConvoEngine.LocalResponse
Response.Internal = Response.Internal or {}
local Internal = Response.Internal

local FarewellRole = require "PNC/ConvoEngine/Dialogue/FarewellRole"

local ACK_ROLE = {
    FOLLOW = "ack_follow",
    STAY = "ack_stay",
    STOP = "ack_stay",
    WAIT_AT = "ack_wait_at",
    GUARD = "ack_guard",
    SIT = "ack_sit",
    STAND = "ack_stand",
    HOLD_FIRE = "ack_hold_fire",
    ATTACK = "ack_attack",
    HEAL = "ack_heal",
    SCAVENGE = "ack_scavenge",
    HAUL_CORPSES = "ack_corpse_haul",
    OPEN_INVENTORY = "ack_inventory",
    DEPOSIT_STORAGE = "ack_deposit_storage",
    DEPOSIT_STORAGE_RETURN = "ack_deposit_storage",
    BOARD_VEHICLE = "ack_board_vehicle",
    EXIT_VEHICLE = "ack_exit_vehicle",
    RETREAT = "ack_retreat",
    FLANK = "ack_retreat",
    STEALTH = "ack_guard",
    CARRY_ALLY = "ack_heal",
    OFFER_MEDICAL_AID = "ack_medical_aid",
    HAGGLE = "ack_haggle",
    CANCEL_RENDEZVOUS = "ack_cancel_rendezvous",
    DELAY_RENDEZVOUS = "ack_delay_rendezvous",
    CAMP = "ack_camp",
    EAT = "ack_eat",
    DRINK = "ack_drink",
    SLEEP = "ack_sleep",
}

local function loadCoreSocialDefaultRouter()
    local coreRouter = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.SocialDefaultRouter or nil
    if not coreRouter then
        local okR, loaded = pcall(require, "PsychopatzCore/ConvoEngine/SocialDefaultRouter")
        if okR and type(loaded) == "table" then coreRouter = loaded end
    end
    return coreRouter
end

function Internal.ResolveGreet(ir, state, context)
    local situation = type(context) == "table" and context.dialogueSituation or nil
    local actorCtx = type(context) == "table" and context.actorConversationContext or nil
    local actorRoles = type(actorCtx) == "table" and actorCtx.roles or nil
    local npc = type(situation) == "table" and situation.npc or nil
    local hostility = type(npc) == "table" and npc.hostility
        or (type(context) == "table" and context.hostility or nil)
    local roles = type(situation) == "table" and situation.roles or nil
    local ctxRoles = type(context) == "table" and context.roles or nil
    local style = type(context) == "table" and context.speechStyle or nil
    local activeBehavior = type(situation) == "table" and tostring(situation.activeBehavior or "") or ""
    local social = type(context) == "table" and context.socialContext or nil
    local tactical = type(social) == "table" and social.tacticalHostility or nil
    local audience = type(social) == "table" and social.conversationAudience or nil
    local isHostile = (type(actorRoles) == "table" and actorRoles.hostile == true)
        or (type(ctxRoles) == "table" and ctxRoles.hostile == true)
        or (type(roles) == "table" and roles.hostile == true)
        or (type(hostility) == "table" and (tostring(hostility.mode or "") == "hostile" or hostility.attackPlayers == true))
        or (type(style) == "table" and tostring(style.variant or "") == "guarded")
        or activeBehavior == "hostile"
        or activeBehavior == "combat"
        or (type(tactical) == "table" and tostring(tactical.mode or "") == "hostile")
        or (type(audience) == "table" and tostring(audience.audience or "") == "hostile")
    if isHostile then
        return {
            dialogueAct = "GREET_ACKNOWLEDGED",
            selectionSource = "flow_pool",
            responsePool = "actor.opening.lead",
            templateID = "flow.greeting.opening.default",
            fallback = "State your business. Keep your distance.",
            args = {},
        }
    end
    return Internal.CatalogResponse("actor.opening.lead", ir, state, context, {
        topic = state and state.currentTopic,
    })
end

function Internal.ResolveFarewell(ir, state, context)
    local role = FarewellRole.ResolveFromContext(context)
    local farewellCtx = Internal.CopyArgs(context)
    farewellCtx.socialRole = role
    farewellCtx.farewellSpeaker = "npc"
    if role == "hostile" then
        farewellCtx.socialStyle = "withdrawn"
    elseif role == "lover" or role == "family" or role == "friend" or role == "colonist" then
        farewellCtx.socialStyle = "friendly"
    end
    return Internal.CatalogResponse("semantic.social.farewell.depart", ir, state, farewellCtx, {
        topic = "farewell",
    })
end

function Internal.ResolveCommandAccepted(ir, state, context)
    if ir.action == "SOCIAL_HUG" or ir.action == "SOCIAL_KISS" or ir.action == "SOCIAL_KISS_FOREHEAD" then
        local affResp = Internal.ResolveAffectionActionResponse(ir.action, ir, state, context)
        if type(affResp) == "table" then
            return affResp
        end
    end
    local ackRole = ACK_ROLE[tostring(ir.action)]
    if not ackRole then return nil end
    local ackCtx = Internal.CopyArgs(context)
    ackCtx.combatReactionRole = ackRole
    local resp = Internal.CatalogResponse("semantic.command.ack", ir, state, ackCtx, {
        action = ir.action,
        topic = "orders",
    })
    if type(resp) == "table" and (resp.text or resp.fallback) then
        local mp = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.MicroPlanner or nil
        if not mp then
            local okM, loadedM = pcall(require, "PsychopatzCore/ConvoEngine/MicroPlanner")
            if okM and type(loadedM) == "table" then mp = loadedM end
        end
        if mp and type(mp.Compose) == "function" then
            local baseText = resp.text or resp.fallback
            local composed = mp.Compose(baseText, {
                socialLead = ir.socialLead,
                feelingFamily = type(context) == "table" and context.feelingFamily or nil,
            })
            if type(mp.GuardConsistency) == "function" then
                composed = mp.GuardConsistency(composed, context, { outcome = "accepted" })
            end
            if type(composed) == "string" and composed ~= "" then
                resp.text = composed
                resp.fallback = composed
            end
        end
        return resp
    end
    return nil
end

function Internal.ResolveClarificationOrOOD(ir, state, context, branch)
    local wmMod = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.WorkingMemory or nil
    local coreRouter = loadCoreSocialDefaultRouter()
    local rec = nil
    if branch ~= "OOD_DEFLECT" and wmMod and type(wmMod.RecoverPartial) == "function" and type(ir) == "table" and ir.rawText then
        rec = wmMod.RecoverPartial(type(context) == "table" and context.workingMemory or nil, ir.rawText, context)
    end
    if type(rec) == "table" and rec.branch == "CLARIFY_DISAMBIGUATE" and coreRouter and type(coreRouter.ResolveClarify) == "function" then
        local dCtx = Internal.CopyArgs(context)
        dCtx.tokens = Internal.CopyArgs(type(context) == "table" and context.tokens or nil)
        if rec.entityName then
            dCtx.tokens["slot.entity_name"] = tostring(rec.entityName)
            if type(rec.peer) == "table" then
                dCtx.tokens["target.he_she"] = (rec.peer.isFemale == true or rec.peer.gender == "female") and "she" or "he"
                dCtx.tokens["target.him_her"] = (rec.peer.isFemale == true or rec.peer.gender == "female") and "her" or "him"
            end
        end
        local hit = coreRouter.ResolveClarify("disambiguate", dCtx, { tokens = dCtx.tokens })
        if type(hit) == "table" and hit.text then
            return {
                templateID = "semantic.ask_clarification",
                text = hit.text,
                fallback = hit.text,
                poolID = hit.poolID,
                sourcePoolID = hit.poolID,
                variantID = hit.variantID,
                branch = hit.branch,
                selectionSource = hit.source,
            }
        end
    end
    if type(rec) == "table" and rec.text and rec.branch == "CLARIFY_DISAMBIGUATE" then
        return {
            templateID = "semantic.ask_clarification",
            text = rec.text,
            fallback = rec.text,
            poolID = "social.clarify.disambiguate",
            sourcePoolID = "social.clarify.disambiguate",
            branch = "CLARIFY_DISAMBIGUATE",
            selectionSource = "WorkingMemory.RecoverPartial",
        }
    end
    if coreRouter and type(coreRouter.ResolveClarify) == "function" then
        local oodHit = coreRouter.ResolveClarify("ood", context)
        if type(oodHit) == "table" and oodHit.text then
            return {
                templateID = "semantic.ask_clarification",
                text = oodHit.text,
                fallback = oodHit.text,
                poolID = oodHit.poolID,
                sourcePoolID = oodHit.poolID,
                variantID = oodHit.variantID,
                branch = oodHit.branch,
                selectionSource = oodHit.source,
            }
        end
    end
    return Internal.CatalogResponse("semantic.ask_clarification", ir, state, context, {
        topic = state and state.currentTopic,
    })
end

function Internal.ResolveCoreDefaultFallback(ir, context, branch)
    local coreRouter = loadCoreSocialDefaultRouter()
    if coreRouter and type(coreRouter.Resolve) == "function" then
        local hit = coreRouter.Resolve(ir, context)
        if not hit and (branch == "CLARIFY_DISAMBIGUATE" or branch == "OOD_DEFLECT")
            and type(coreRouter.ResolveClarify) == "function"
        then
            hit = coreRouter.ResolveClarify(branch == "CLARIFY_DISAMBIGUATE" and "disambiguate" or "ood", context)
        end
        if type(hit) == "table" and hit.text then
            return {
                text = hit.text,
                fallback = hit.text,
                poolID = hit.poolID,
                sourcePoolID = hit.poolID,
                variantID = hit.variantID,
                branch = hit.branch,
                selectionSource = hit.source,
            }
        end
    end
    return nil
end

return Response
