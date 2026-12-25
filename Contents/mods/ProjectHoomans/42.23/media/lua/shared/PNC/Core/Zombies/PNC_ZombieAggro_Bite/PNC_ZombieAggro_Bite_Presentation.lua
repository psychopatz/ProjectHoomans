--[[
    PNC Zombie Aggro Bite Presentation
    Single unified presentation applier for zombie-vs-NPC bite/attack phases.
    Shared by Singleplayer, Listen-Host, and Multiplayer clients so wild
    zombies and victim NPCs animate identically across every topology without
    mutating wild zombies with NPC-only PNCActor variables.
]]

local PC_RuntimeRole = require "PsychopatzCore/Runtime/PC_RuntimeRole"
local ZombieAggro = PNC.ZombieAggro
local BiteInternal = ZombieAggro.BiteInternal
local Core = PNC.Core
local Const = PNC.Const or {}

local ZOMBIE_BUMP_ALIASES = {
    bite = "PNC_Bite",
    pnc_bite = "PNC_Bite",
    bitelow = "PNC_BiteLow",
    pnc_bitelow = "PNC_BiteLow",
    bitestart = "PNC_ZombieBiteStart",
    pnc_zombiebitestart = "PNC_ZombieBiteStart",
    bitelowstart = "PNC_ZombieBiteLowStart",
    pnc_zombiebitelowstart = "PNC_ZombieBiteLowStart",
    bitefail = "PNC_ZombieBiteFail",
    pnc_zombiebitefail = "PNC_ZombieBiteFail",
    enddeath = "PNC_ZombieEndDeath",
    pnc_zombieenddeath = "PNC_ZombieEndDeath",
    eatdowned = "PNC_ZombieEatDowned",
    pnc_zombieeatdowned = "PNC_ZombieEatDowned",
    eatdownedknees = "PNC_ZombieEatDownedOnKnees",
    pnc_zombieeatdownedonknees = "PNC_ZombieEatDownedOnKnees",
}

local ZOMBIE_BITE_BUMP_SET = {
    PNC_Bite = true,
    PNC_BiteLow = true,
    PNC_ZombieBiteStart = true,
    PNC_ZombieBiteLowStart = true,
    PNC_ZombieBiteFail = true,
    PNC_ZombieEndDeath = true,
    PNC_ZombieEatDowned = true,
    PNC_ZombieEatDownedOnKnees = true,
    Bite = true,
    BiteLow = true,
}

function BiteInternal.IsZombieBiteBumpType(bumpType)
    return ZOMBIE_BITE_BUMP_SET[tostring(bumpType or "")] == true
end

function BiteInternal.ResolveZombieBumpType(bumpType, fallback)
    local key = string.lower(tostring(bumpType or ""))
    if key ~= "" and ZOMBIE_BUMP_ALIASES[key] then
        return ZOMBIE_BUMP_ALIASES[key]
    end
    local fbKey = string.lower(tostring(fallback or ""))
    if fbKey ~= "" and ZOMBIE_BUMP_ALIASES[fbKey] then
        return ZOMBIE_BUMP_ALIASES[fbKey]
    end
    return "PNC_Bite"
end

local function resolveRuntimeRole()
    if PsychopatzCore and PsychopatzCore.RuntimeRole then
        return PsychopatzCore.RuntimeRole
    end
    local ok, mod = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
    if ok and type(mod) == "table" then
        return mod
    end
    return nil
end

function BiteInternal.HasLocalClientPresentation()
    local role = resolveRuntimeRole()
    if role and type(role.HasLocalClient) == "function" then
        return role.HasLocalClient() == true
    end
    return not PC_RuntimeRole.IsServer()
end

function BiteInternal.HasRemoteClientReplication()
    local role = resolveRuntimeRole()
    if role and type(role.HasRemoteClients) == "function" then
        return role.HasRemoteClients() == true
    end
    return PC_RuntimeRole.IsServer() and sendServerCommand ~= nil
end

-- Base-game actiongroups/zombie/bumped/to_pathfind.xml exits bumped immediately
-- whenever bPathfind == true (without waiting for BumpAnimFinished). Clear the
-- writable pursuit variables before entering the scripted zombie bite bump.
-- Do NOT write "bMovingNetwork": IsoZombie.java:783-789 registers it as a
-- read-only callback variable (writing it logs AnimationVariableSlotCallback
-- warnings every call, and its getter already returns false while bumped).
local function haltZombiePursuitForBite(zombie)
    if not zombie then return end
    local behavior = zombie.getPathFindBehavior2
        and zombie:getPathFindBehavior2() or nil
    if behavior and behavior.cancel then
        behavior:cancel()
    end
    if zombie.setPath2 then
        zombie:setPath2(nil)
    end
    if zombie.setVariable then
        zombie:setVariable("bPathfind", false)
        zombie:setVariable("bMoving", false)
        zombie:setVariable("PNCZombieLunge", false)
    end
end

function BiteInternal.PlayZombieAttackVisual(zombie, bumpType, targetBody, now)
    local Pursuit = ZombieAggro and ZombieAggro.Pursuit or nil
    local resolved
    local isCrawling
    if not zombie or (zombie.isDead and zombie:isDead()) then
        return false, "zombie_dead"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    if Pursuit and type(Pursuit.CanWriteNative) == "function" then
        local allowed, _, reason = Pursuit.CanWriteNative(
            zombie, "ProjectHoomans", now, 100
        )
        if allowed == false then
            return false, "owner:" .. tostring(reason or "foreign")
        end
    end
    resolved = BiteInternal.ResolveZombieBumpType(bumpType, "PNC_Bite")
    haltZombiePursuitForBite(zombie)
    isCrawling = zombie.isCrawling and zombie:isCrawling() == true or false
    if targetBody and not isCrawling then
        if zombie.faceThisObject then
            zombie:faceThisObject(targetBody)
        elseif zombie.faceLocation and targetBody.getX and targetBody.getY then
            zombie:faceLocation(targetBody:getX(), targetBody:getY())
        end
    end
    if targetBody and zombie.setBumpedChr then
        zombie:setBumpedChr(targetBody)
    end
    if zombie.setBumpFall then
        zombie:setBumpFall(false)
    end
    if zombie.setBumpDone then
        zombie:setBumpDone(false)
    end
    if zombie.setVariable then
        zombie:setVariable("PNCZombieBitingNPC", true)
        zombie:setVariable("BumpDone", false)
        zombie:setVariable("BumpAnimFinished", false)
        zombie:setVariable("BumpFall", false)
        zombie:setVariable("BumpFallType", "")
    end
    if zombie.setBumpType then
        zombie:setBumpType(resolved)
    end
    return true, resolved
end

function BiteInternal.ReleaseZombieAttackVisual(zombie, finalize, forceRecover)
    if not zombie then return end
    if zombie.setBumpDone then
        zombie:setBumpDone(true)
    end
    if zombie.setVariable then
        zombie:setVariable("BumpDone", true)
        zombie:setVariable("BumpAnimFinished", true)
    end
    if finalize == true then
        if zombie.setBumpType then
            zombie:setBumpType("")
        end
        if zombie.setBumpedChr then
            zombie:setBumpedChr(nil)
        end
        if zombie.setVariable then
            zombie:setVariable("PNCZombieBitingNPC", false)
        end
        if forceRecover == true then
            local action = BiteInternal.ActionState
                and string.lower(BiteInternal.ActionState(zombie))
                or ""
            if action == "bumped" then
                if zombie.reportEvent then
                    zombie:reportEvent("ActiveAnimFinishing")
                end
                if zombie.changeState
                    and ZombieIdleState and ZombieIdleState.instance
                then
                    zombie:changeState(ZombieIdleState.instance())
                end
            end
        end
    end
end

function BiteInternal.PlayNPCVictimVisual(
    npcBody, record, npcBumpType, attackerZombie, durationMs, now, attackSide
)
    local Animation = PNC.Animation
    local LiveBodyControl = PNC.LiveBodyControl
    if not npcBody or not npcBumpType or npcBumpType == "" then
        return false, "no_npc_bump"
    end
    if npcBody.isDead and npcBody:isDead() then
        return false, "npc_dead"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    -- Skip victim bite bump if the NPC is mid-climb/traversal so we don't
    -- generate expected traversal_owner bump_rejected warnings.
    if LiveBodyControl then
        local modData = npcBody.getModData and npcBody:getModData() or nil
        local leaseActive = modData and (
            modData.PNC_BumpActionLease == true
            or modData.PNC_BumpReleasePending == true
        ) or false
        if leaseActive and LiveBodyControl.IsTraversalBumpType
            and LiveBodyControl.IsTraversalBumpType(modData.PNC_BumpRequestedType)
        then
            return false, "traversal_owner"
        end
        if LiveBodyControl.IsNativePassageState then
            local actionState = LiveBodyControl.GetActionContextStateName
                and LiveBodyControl.GetActionContextStateName(npcBody)
                or (npcBody.getActionStateName
                    and string.lower(tostring(npcBody:getActionStateName() or ""))
                    or "")
            if LiveBodyControl.IsNativePassageState(actionState) then
                return false, "native_passage_owner"
            end
        end
    end
    if attackerZombie
        and string.lower(tostring(attackSide or "front")) ~= "behind"
        and npcBody.faceThisObject
    then
        npcBody:faceThisObject(attackerZombie)
    end
    if not Animation or type(Animation.PlayBump) ~= "function" then
        return false, "animation_unavailable"
    end
    local ok, accepted, reason = pcall(
        Animation.PlayBump,
        npcBody,
        record,
        tostring(npcBumpType),
        {
            leaseUntil = now + math.max(300, tonumber(durationMs) or 600),
            allowInCombat = true,
        }
    )
    if not ok then
        return false, "error"
    end
    return accepted == true, tostring(reason or (accepted and "played" or "rejected"))
end

local NPC_BITE_BUMP_SET = {
    PNC_NPCBiteReactFront = true,
    PNC_NPCBiteReactBehind = true,
    PNC_NPCBiteReactLeft = true,
    PNC_NPCBiteReactRight = true,
    PNC_NPCBiteReactLow = true,
    PNC_NPCBiteDefended = true,
    PNC_NPCEndDeath = true,
}

local function releaseNPCVictimVisualIfOwned(npcBody)
    local Animation = PNC.Animation
    if not npcBody or not Animation or type(Animation.FinishBump) ~= "function" then
        return false
    end
    local modData = npcBody.getModData and npcBody:getModData() or nil
    local requested = modData and tostring(modData.PNC_BumpRequestedType or "") or ""
    local liveBump = npcBody.getBumpType and tostring(npcBody:getBumpType() or "") or ""
    if NPC_BITE_BUMP_SET[requested] == true or NPC_BITE_BUMP_SET[liveBump] == true then
        Animation.FinishBump(npcBody, false)
        return true
    end
    return false
end

function BiteInternal.ApplyBitePhaseVisuals(payload, zombie, npcBody, record, now)
    local phase
    local applyDelay
    local visualHold
    local zombiePlayed = false
    local zombieReason = nil
    local npcPlayed = false
    if type(payload) ~= "table" then
        return false, "invalid_payload"
    end
    now = tonumber(now) or (Core and Core.Now and Core.Now() or 0)
    phase = tostring(payload.phase or "start")
    applyDelay = tonumber(Const.ZOMBIE_BITE_APPLY_DELAY_MS) or 450
    visualHold = math.max(1500, tonumber(Const.BITE_RELEASE_TIMEOUT_MS) or 650)

    if phase == "clear" then
        BiteInternal.ReleaseZombieAttackVisual(zombie, false, false)
        releaseNPCVictimVisualIfOwned(npcBody)
        return true, "cleared"
    end

    if phase == "defended" then
        -- Release the attacking zombie out of bumped immediately so its
        -- break-free reaction (BiteDefended / StaggerBack) enters cleanly.
        BiteInternal.ReleaseZombieAttackVisual(zombie, true, false)
        if payload.soundName and payload.soundName ~= ""
            and zombie and zombie.playSound
        then
            zombie:playSound(tostring(payload.soundName))
        end
        if npcBody and payload.npcBumpType then
            local defendHold = payload.npcBumpType == "PNC_NPCBiteDefended" and 1550 or 750
            npcPlayed = BiteInternal.PlayNPCVictimVisual(
                npcBody,
                record,
                payload.npcBumpType,
                zombie,
                defendHold,
                now,
                payload.attackSide
            )
        end
        return npcPlayed == true or zombie ~= nil, "defended"
    end

    if phase == "fail" then
        if zombie then
            zombiePlayed, zombieReason = BiteInternal.PlayZombieAttackVisual(
                zombie,
                payload.bumpType or "PNC_ZombieBiteFail",
                npcBody,
                now
            )
            if payload.soundName and payload.soundName ~= "" and zombie.playSound then
                zombie:playSound(tostring(payload.soundName))
            end
        end
        if npcBody and payload.npcBumpType then
            npcPlayed = BiteInternal.PlayNPCVictimVisual(
                npcBody,
                record,
                payload.npcBumpType,
                zombie,
                950,
                now,
                payload.attackSide
            )
        end
        return zombiePlayed or npcPlayed, zombieReason or "fail"
    end

    if phase == "impact" then
        if zombie then
            zombiePlayed, zombieReason = BiteInternal.PlayZombieAttackVisual(
                zombie,
                payload.bumpType or "PNC_Bite",
                npcBody,
                now
            )
            if payload.soundName and payload.soundName ~= "" and zombie.playSound then
                zombie:playSound(tostring(payload.soundName))
            end
        end
        if npcBody and payload.npcBumpType then
            local impactHold = payload.npcBumpType == "PNC_NPCEndDeath"
                and 2600 or visualHold
            npcPlayed = BiteInternal.PlayNPCVictimVisual(
                npcBody,
                record,
                payload.npcBumpType,
                zombie,
                impactHold,
                now,
                payload.attackSide
            )
        end
        return zombiePlayed or npcPlayed, zombieReason or "impact"
    end

    -- phase == "start": lunge grab + victim struggle start simultaneously.
    if zombie then
        zombiePlayed, zombieReason = BiteInternal.PlayZombieAttackVisual(
            zombie,
            payload.bumpType or "PNC_ZombieBiteStart",
            npcBody,
            now
        )
    end
    if npcBody and payload.npcBumpType then
        npcPlayed = BiteInternal.PlayNPCVictimVisual(
            npcBody,
            record,
            payload.npcBumpType,
            zombie,
            math.max(900, applyDelay + 350),
            now,
            payload.attackSide
        )
    end
    return zombiePlayed or npcPlayed, zombieReason or "start"
end

function BiteInternal.DispatchBitePhase(
    zombie, npcBody, record, phase, bumpType, woundType, npcBumpType, attackSide, now, soundName
)
    local npcId = record and record.id or nil
    if PNC.Network and type(PNC.Network.BroadcastZombieBite) == "function" then
        return PNC.Network.BroadcastZombieBite(
            zombie,
            npcBody,
            npcId,
            phase,
            bumpType,
            woundType,
            npcBumpType,
            {
                record = record,
                attackSide = attackSide,
                soundName = soundName,
                now = now,
            }
        )
    end
    if BiteInternal.HasLocalClientPresentation() then
        return BiteInternal.ApplyBitePhaseVisuals({
            phase = phase,
            npcId = npcId,
            bumpType = bumpType,
            woundType = woundType,
            npcBumpType = npcBumpType,
            attackSide = attackSide,
            soundName = soundName,
        }, zombie, npcBody, record, now)
    end
    return false
end

return ZombieAggro
