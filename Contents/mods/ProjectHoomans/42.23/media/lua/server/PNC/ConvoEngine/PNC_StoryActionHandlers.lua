-- Server-authoritative ProjectHoomans action handlers for PsychopatzCore
-- DialogueStories closure actions (`bond_milestone_check`, `share_gossip`,
-- `mend_estrangement`, `escalate_rivalry`, `camp`, `follow`, `guard_perimeter`,
-- `stay`). Zero cross-mod coupling; all mutations respect authority & bounds.
-- Kahlua2-safe Lua 5.1.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Handlers = PNC.ConvoEngine.StoryActionHandlers or {}
PNC.ConvoEngine.StoryActionHandlers = Handlers

local Stories = PsychopatzCore and PsychopatzCore.ConvoEngine
    and PsychopatzCore.ConvoEngine.DialogueStories or nil
if not Stories then
    local okS, modS = pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
    if okS and type(modS) == "table" then Stories = modS end
end

local function worldAgeHours(opts)
    local explicit = type(opts) == "table" and tonumber(opts.worldAgeHours or opts.now) or nil
    if explicit ~= nil and explicit >= 0 then return explicit end
    if getGameTime and getGameTime() and getGameTime().getWorldAgeHours then
        return math.max(0, tonumber(getGameTime():getWorldAgeHours()) or 0)
    end
    return 0
end

local function resolveNPCID(ref)
    if type(ref) == "table" then ref = ref.id or ref.actorId end
    local s = tostring(ref or "")
    if s == "" then return nil end
    local stripped = string.match(s, "^npc:(.+)$") or string.match(s, "^actor:(.+)$")
    return stripped or s
end

local function isNPCRef(ref)
    local s = tostring(ref or "")
    if string.sub(s, 1, 7) == "player:" or string.sub(s, 1, 6) == "steam:" then
        return false
    end
    return s ~= ""
end

local function toTargetKey(ref)
    local s = tostring(ref or "")
    if s == "" then return nil end
    if string.match(s, "^[%w_]+:") then return s end
    if PNC.EntityRef and type(PNC.EntityRef.ForNPC) == "function" then
        return PNC.EntityRef.ForNPC(s)
    end
    return "npc:" .. s
end

local function handleBondMilestoneCheck(actorID, targetKey, ctx, opts)
    local relSvc = PNC.Relationships
    local registry = PNC.Registry
    if not relSvc or not registry or type(registry.Get) ~= "function" then
        return false, "relationships_unavailable"
    end
    local npcID = resolveNPCID(actorID)
    local record = npcID and registry.Get(npcID) or nil
    if not record or record.alive == false then return false, "actor_not_found" end
    local tKey = toTargetKey(targetKey)
    if not tKey then return false, "target_required" end
    local at = worldAgeHours(opts)
    local promoted = false
    if relSvc.Internal and type(relSvc.Internal.EvaluateDurableBond) == "function" then
        local okF = relSvc.Internal.EvaluateDurableBond(record, tKey, at)
        if okF == true then promoted = true end
    end
    if isNPCRef(tKey) and type(relSvc.EvaluateNPCRomancePromotion) == "function" then
        local otherID = resolveNPCID(tKey)
        if otherID and otherID ~= npcID then
            local okR = relSvc.EvaluateNPCRomancePromotion(npcID, otherID, at)
            if okR == true then promoted = true end
        end
    end
    return true, promoted and "bond_promoted" or "checked"
end

local function handleShareGossip(actorID, targetKey, ctx, opts)
    local witness = PNC.SocialWitness
    local registry = PNC.Registry
    if not witness or type(witness.PropagateHearsay) ~= "function"
        or not registry or type(registry.Get) ~= "function"
    then
        return false, "witness_service_unavailable"
    end
    local npcA = resolveNPCID(actorID)
    local recA = npcA and registry.Get(npcA) or nil
    if not recA or recA.alive == false then return false, "speaker_not_found" end
    if not isNPCRef(targetKey) then
        return true, "player_gossip_noted"
    end
    local npcB = resolveNPCID(targetKey)
    local recB = npcB and registry.Get(npcB) or nil
    if not recB or recB.alive == false or npcA == npcB then
        return false, "listener_not_found"
    end
    local at = worldAgeHours(opts)
    local r1 = witness.PropagateHearsay(recA, recB, { worldAgeHours = at })
    local r2 = witness.PropagateHearsay(recB, recA, { worldAgeHours = at })
    local anyProp = (r1 and r1.propagated == true) or (r2 and r2.propagated == true)
    return true, anyProp and "hearsay_propagated" or "no_new_hearsay"
end

local function handleMendEstrangement(actorID, targetKey, ctx, opts)
    local relSvc = PNC.Relationships
    if not relSvc or type(relSvc.ApplyEventMutation) ~= "function" then
        return false, "relationships_unavailable"
    end
    local npcID = resolveNPCID(actorID)
    local tKey = toTargetKey(targetKey)
    if not npcID or not tKey then return false, "participants_required" end
    local at = worldAgeHours(opts)
    local evID = "story:mend:" .. tostring(npcID) .. ":" .. tostring(tKey) .. ":" .. tostring(math.floor(at))
    local ok, reason = relSvc.ApplyEventMutation(npcID, tKey, {
        eventID = evID,
        sourceSystem = "dialogue_story",
        interactionType = "mend_estrangement",
        worldAgeHours = at,
        familiarityDelta = 3,
        moraleDelta = 4,
        memory = {
            id = "memory:" .. evID,
            type = "reconciled_difference",
            aboutKey = tKey,
            createdAt = at,
            lastEvaluatedAt = at,
            approvalEffect = 14,
            respectEffect = 5,
            strength = 1,
            decayPerDay = 0.02,
            permanent = false,
            retentionClass = "LONG",
            shareable = true,
            knowledgeSource = "experienced",
            tags = { story_reconciliation = true },
        },
    })
    return ok == true, reason or "mended"
end

local function handleEscalateRivalry(actorID, targetKey, ctx, opts)
    local relSvc = PNC.Relationships
    if not relSvc or type(relSvc.ApplyEventMutation) ~= "function" then
        return false, "relationships_unavailable"
    end
    local npcID = resolveNPCID(actorID)
    local tKey = toTargetKey(targetKey)
    if not npcID or not tKey then return false, "participants_required" end
    local at = worldAgeHours(opts)
    local evID = "story:rivalry:" .. tostring(npcID) .. ":" .. tostring(tKey) .. ":" .. tostring(math.floor(at))
    local ok, reason = relSvc.ApplyEventMutation(npcID, tKey, {
        eventID = evID,
        sourceSystem = "dialogue_story",
        interactionType = "escalate_rivalry",
        worldAgeHours = at,
        familiarityDelta = 2,
        moraleDelta = -4,
        memory = {
            id = "memory:" .. evID,
            type = "heated_argument",
            aboutKey = tKey,
            createdAt = at,
            lastEvaluatedAt = at,
            approvalEffect = -14,
            respectEffect = -4,
            strength = 1,
            decayPerDay = 0.03,
            permanent = false,
            retentionClass = "LONG",
            shareable = true,
            knowledgeSource = "experienced",
            tags = { story_conflict = true },
        },
    })
    if ok == true and type(relSvc.Get) == "function" and type(relSvc.SetDurableBond) == "function" then
        local rel = relSvc.Get(npcID, tKey)
        local app = tonumber(rel and rel.approval) or 0
        local bond = type(rel and rel.bond) == "table" and rel.bond or nil
        local cls = bond and tostring(bond.class or "none") or "none"
        local kind = bond and tostring(bond.kind or "") or ""
        if cls == "lover" and kind ~= "ex_lover" and app <= -25 then
            pcall(relSvc.SetDurableBond, npcID, tKey, { class = "lover", kind = "ex_lover" }, at, "story_breakup")
        elseif (cls == "none" or cls == "friend") and app <= -25 then
            pcall(relSvc.SetDurableBond, npcID, tKey, { class = "enmity", kind = "rival" }, at, "story_rivalry")
        elseif cls == "enmity" and kind == "rival" and app <= -65 then
            pcall(relSvc.SetDurableBond, npcID, tKey, { class = "enmity", kind = "nemesis" }, at, "story_feud")
        end
    end
    return ok == true, reason or "escalated"
end

local function dispatchCompanionOrder(orderKind)
    return function(actorID, targetKey, ctx, opts)
        local registry = PNC.Registry
        local orderSys = PNC.OrderSystem
        local Const = PNC.Const or {}
        if not registry or type(registry.Get) ~= "function"
            or not orderSys or type(orderSys.SetOrder) ~= "function"
        then
            return false, "order_system_unavailable"
        end
        local npcID = resolveNPCID(actorID)
        local record = npcID and registry.Get(npcID) or nil
        if not record or record.alive == false then return false, "actor_not_found" end
        if record.recruited ~= true and record.colonyOwned ~= true then
            return false, "not_companion"
        end
        local spec = nil
        if orderKind == "follow" then
            spec = { kind = Const.ORDER_FOLLOW or "follow" }
        elseif orderKind == "stay" then
            spec = { kind = Const.ORDER_STAY or "stay", x = record.x, y = record.y, z = record.z or 0 }
        elseif orderKind == "guard_perimeter" then
            spec = { kind = Const.ORDER_GUARD or "guard", x = record.x, y = record.y, z = record.z or 0 }
        elseif orderKind == "camp" then
            spec = { kind = Const.ORDER_CAMP or "camp", x = record.x, y = record.y, z = record.z or 0 }
        end
        if not spec then return false, "unsupported_order" end
        local ok, res = pcall(orderSys.SetOrder, record, spec)
        return ok and res ~= false, orderKind
    end
end

function Handlers.RegisterAll()
    if not Stories or type(Stories.RegisterActionHandler) ~= "function" then
        return false, "dialogue_stories_unavailable"
    end
    Stories.RegisterActionHandler("bond_milestone_check", handleBondMilestoneCheck)
    Stories.RegisterActionHandler("share_gossip", handleShareGossip)
    Stories.RegisterActionHandler("mend_estrangement", handleMendEstrangement)
    Stories.RegisterActionHandler("escalate_rivalry", handleEscalateRivalry)
    Stories.RegisterActionHandler("follow", dispatchCompanionOrder("follow"))
    Stories.RegisterActionHandler("stay", dispatchCompanionOrder("stay"))
    Stories.RegisterActionHandler("guard_perimeter", dispatchCompanionOrder("guard_perimeter"))
    Stories.RegisterActionHandler("camp", dispatchCompanionOrder("camp"))
    Handlers._registered = true
    return true
end

Handlers.RegisterAll()

return Handlers
