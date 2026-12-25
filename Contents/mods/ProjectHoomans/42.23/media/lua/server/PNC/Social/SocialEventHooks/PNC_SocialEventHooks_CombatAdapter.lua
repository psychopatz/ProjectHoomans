-- Stable social combat adapter composition root.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

PNC = PNC or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}
PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}

require "PNC/Social/SocialEventHooks/PNC_SocialEventHooks_CombatAdapter_Awareness"
-- [folded from PNC_SocialEventHooks_CombatAdapter_KillBridge.lua]
-- Server kill bridge consumed by PsychopatzCore's ZombieKillDetector.
--
-- This bridge records authoritative threat/encounter meaning and then hands
-- routine presentation to the ephemeral semantic combat-reaction service.
-- It does not create per-kill relationship or conduct memories.
PNC = PNC or {}
PNC.SocialEventHooks = PNC.SocialEventHooks or {}
PNC.SocialEventHooksInternal = PNC.SocialEventHooksInternal or {}

local Hooks = PNC.SocialEventHooks
local H = PNC.SocialEventHooksInternal
local ReactionService = PNC.SemanticCombatReactionService
    or PNC.ConvoEngine and PNC.ConvoEngine.CombatReactionService
if not ReactionService then
    local ok, loaded = pcall(
        require, "PNC/ConvoEngine/PNC_SemanticCombatReactionService"
    )
    ReactionService = ok and loaded or nil
end

local call = H.CombatCall or function(object, method, ...)
    if not object or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object, ...)
    return ok and value or nil
end
local audit = H.CombatAudit or function() end

local function isAuditEnabled()
    return PNC.Config
        and PNC.Config.Relationships
        and PNC.Config.Relationships.DebugCombatCallbacks == true
end

function H.OnWeaponHitCharacter(attacker, target, context)
    local result, reason = Hooks.OnPlayerWeaponHitThreat(attacker, target)
    if isAuditEnabled() then
        audit({
            "luaSide=server",
            "runtime=" .. tostring(context and context.runtime or "unknown"),
            "event=OnWeaponHitCharacter",
            "result=" .. tostring(result),
            "reason=" .. tostring(reason or "nil"),
            "attackerOnlineID="
                .. tostring(call(attacker, "getOnlineID") or "nil"),
            "zombieOnlineID="
                .. tostring(call(target, "getOnlineID") or "nil"),
        })
    end
    return result, reason
end

function H.OnZombieDead(killer, zombie, context)
    local threatID = context and context.threatID
        or tostring(call(zombie, "getOnlineID") or "nil")
    if zombie and PNC.BodyLifecycle
        and type(PNC.BodyLifecycle.OnReanimatedZombieKilled) == "function"
    then
        -- Unified turned-ally put-down pipeline (identical to NPC kills in
        -- CombatResolution_Zombie): stamps PNC_ReanimatedPutDown for the
        -- spawned IsoDeadBody, keeps container explored, and notifies witnesses.
        pcall(PNC.BodyLifecycle.OnReanimatedZombieKilled, zombie, killer, {
            killerKind = "player",
            x = call(zombie, "getX"),
            y = call(zombie, "getY"),
            z = call(zombie, "getZ") or 0,
        })
    end
    if zombie and PNC.WorkBlackboard
        and type(PNC.WorkBlackboard.OnZombieDeath) == "function"
    then
        local zx = call(zombie, "getX")
        local zy = call(zombie, "getY")
        local zz = call(zombie, "getZ") or 0
        if zx ~= nil and zy ~= nil then
            PNC.WorkBlackboard.OnZombieDeath(
                math.floor(tonumber(zx) or 0),
                math.floor(tonumber(zy) or 0),
                math.floor(tonumber(zz) or 0),
                { onlineID = call(zombie, "getOnlineID") }
            )
        end
    end
    local result, reason = Hooks.HandleClientZombieKill(
        killer, zombie, context
    )
    local reactions = 0
    local reactionReason = "kill_not_dispatched"
    if result == true and ReactionService
        and type(ReactionService.OnPlayerKill) == "function"
    then
        reactions, reactionReason = ReactionService.OnPlayerKill(
            killer, zombie, {
                source = context and (
                    context.killerSource or context.source
                ) or "zombie_kill_detector",
            }
        )
    end
    if isAuditEnabled() then
        audit({
            "luaSide=server",
            "event=PlayerKillSemanticReaction",
            "phase=ephemeral_presentation",
            "result=" .. tostring(reactions > 0),
            "reason=" .. tostring(reactionReason),
            "threatID=" .. tostring(threatID),
            "reactionCount=" .. tostring(reactions),
        })
    end
    return result, reason
end

return PNC.SocialEventHooks
