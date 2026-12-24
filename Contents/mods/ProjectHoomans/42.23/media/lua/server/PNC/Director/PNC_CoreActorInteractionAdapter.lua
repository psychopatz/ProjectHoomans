-- Server-authoritative ProjectHoomans policy for PsychopatzCore.ActorInteraction.
--
-- Unifies radio & in-person access for live and abstract ProjectHoomans NPCs
-- (including distant abstracted companions with mutual radio + real RF range)
-- onto PsychopatzCore.ActorInteraction so no separate transport pipeline exists.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

PNC = PNC or {}
PNC.CoreActorInteractionAdapter = PNC.CoreActorInteractionAdapter or {}

local okIX, CoreInteraction = pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")
if not okIX or type(CoreInteraction) ~= "table"
    or type(CoreInteraction.RegisterPolicy) ~= "function"
then
    return PNC.CoreActorInteractionAdapter
end

local function resolveRecord(args)
    local id = tostring((type(args) == "table" and (args.npcID or args.actorID or args.targetID)) or "")
    if id == "" then return nil, "" end
    local reg = PNC.Registry
    local rec = reg and type(reg.Get) == "function" and reg.Get(id) or nil
    return rec, id
end

local function resolvePosition(args)
    local rec, id = resolveRecord(args)
    if not rec then return nil end
    local reg = PNC.Registry
    local body = reg and type(reg.GetLiveZombie) == "function" and reg.GetLiveZombie(id) or nil
    if body and type(body.getX) == "function" and type(body.getY) == "function" then
        local okX, bx = pcall(body.getX, body)
        local okY, by = pcall(body.getY, body)
        if okX and okY and tonumber(bx) and tonumber(by) then
            return { x = tonumber(bx), y = tonumber(by), z = 0 }
        end
    end
    if tonumber(rec.x) and tonumber(rec.y) then
        return { x = tonumber(rec.x), y = tonumber(rec.y), z = tonumber(rec.z) or 0 }
    end
    return nil
end

CoreInteraction.RegisterPolicy("projecthoomans:actor", {
    ownerMod = "ProjectHoomans",
    priority = 60,
    requirePlayerRadio = true,
    enforceRadioRange = true,
    matches = function(args)
        if type(args) ~= "table" then return false end
        if tostring(args.domain or "") == "projecthoomans:actor" then return true end
        local rec = resolveRecord(args)
        return rec ~= nil
    end,
    resolvePosition = resolvePosition,
    validate = function(player, args, ctx)
        local rec, id = resolveRecord(args)
        if not rec then return false, "npc_not_found" end
        if rec.alive == false then return false, "npc_dead" end

        local medium = tostring((ctx and ctx.medium) or args.medium or "radio")
        local cmds = PNC.CompanionCommands
        local isComp = cmds and type(cmds.IsCompanion) == "function" and cmds.IsCompanion(rec) == true
            or rec.recruited == true

        if medium == "radio" and isComp then
            local isOwned = not (cmds and type(cmds.IsOwnedByPlayer) == "function")
                or cmds.IsOwnedByPlayer(rec, player) == true
            if not isOwned then
                return false, "not_owner"
            end
            local gear = PNC.Equipment and PNC.Equipment.RadioGear or nil
            local hasNpcRadio = gear and type(gear.HasEquipped) == "function"
                and gear.HasEquipped(rec) == true or false
            if not hasNpcRadio then
                return false, "npc_radio_missing"
            end
        end

        local live = tostring(PNC.Const and PNC.Const.PRESENCE_LIVE or "live")
        local providerState = tostring(rec.presenceState or live) == live and "materialized" or "abstract"
        local name = (type(rec.identity) == "table" and rec.identity.displayName)
            or rec.displayName or rec.name or id
        return true, "authorized", {
            targetID = id,
            actorID = id,
            npcID = id,
            provider = "ProjectHoomans",
            providerState = providerState,
            displayName = tostring(name),
            isCompanion = isComp == true,
        }
    end,
})

return PNC.CoreActorInteractionAdapter
