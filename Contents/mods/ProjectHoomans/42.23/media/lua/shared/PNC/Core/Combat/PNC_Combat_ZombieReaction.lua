-- Collision-safe shove displacement and engine-owned hit settling.
PNC = PNC or {}
PNC.CombatZombieReaction = PNC.CombatZombieReaction or {}

require "PNC/Core/Combat/PNC_Combat_ZombieReaction/PNC_Combat_ZombieReaction_Core"
require "PNC/Core/Combat/PNC_Combat_ZombieReaction/PNC_Combat_ZombieReaction_Profile"
require "PNC/Core/Combat/PNC_Combat_ZombieReaction/PNC_Combat_ZombieReaction_Shove"
require "PNC/Core/Combat/PNC_Combat_ZombieReaction/PNC_Combat_ZombieReaction_Hits"
-- [folded from PNC_Combat_ZombieReaction_Runtime.lua]
local ZombieReaction = PNC.CombatZombieReaction
local Internal = ZombieReaction.Internal

local PUMP_SCRATCH = {}

function ZombieReaction.IsEngineHitSettling(targetZombie, now)
    local _
    local state
    _, state = Internal.GetReactionState(targetZombie)
    if not state or state.engineOwned ~= true then return false end
    now = tonumber(now) or PNC.Core.Now()
    if now >= (tonumber(state.expiresAt) or 0) then return false end
    if now < ((tonumber(state.startedAt) or now)
        + Internal.MIN_ENGINE_REACTION_MS)
    then
        return true
    end
    return Internal.IsDamageReactionState(targetZombie)
end

function ZombieReaction.Clear(targetZombie)
    local modData = targetZombie and targetZombie.getModData
        and targetZombie:getModData() or nil
    Internal.ClearReactionState(targetZombie, modData)
end

function ZombieReaction.Pump(targetZombie, now)
    local modData
    local state
    local remainingPush
    local stepDistance
    local nx
    local ny
    local nz
    local actionState
    local isGroundOrFall
    local inActiveReaction
    local hardStuckAt

    if not targetZombie or (targetZombie.isDead and targetZombie:isDead()) then
        ZombieReaction.Clear(targetZombie)
        return false
    end

    now = tonumber(now) or PNC.Core.Now()
    modData, state = Internal.GetReactionState(targetZombie)
    if not state then
        Internal.UntrackReactionZombie(targetZombie)
        return false
    end

    actionState = targetZombie.getActionStateName
        and string.lower(tostring(targetZombie:getActionStateName() or ""))
        or ""
    isGroundOrFall = Internal.IsGroundOrFallStateName
        and Internal.IsGroundOrFallStateName(actionState) == true
        or false
    local orphanedBiteBump = actionState == "bumped"
        and targetZombie.getVariableBoolean
        and targetZombie:getVariableBoolean("PNCZombieBitingNPC") == true
        or false
    if orphanedBiteBump then
        local aggro = PNC.ZombieAggro
        local bites = aggro and aggro.State and aggro.State.bites or nil
        if type(bites) == "table" then
            local zId = modData and modData.PNC_ZombieID
            if zId ~= nil and bites[tostring(zId)] ~= nil then
                orphanedBiteBump = false
            end
        end
    end
    inActiveReaction = (not isGroundOrFall) and (
        actionState:find("hitreaction", 1, true) ~= nil
        or actionState:find("stagger", 1, true) ~= nil
        or actionState:find("hitwhilestaggered", 1, true) ~= nil
        or orphanedBiteBump
    )

    -- Once the engine naturally leaves its damage state (or lands on the
    -- floor where ZombieOnGroundState owns reanimation), release tracking
    -- cleanly without stripping HitReaction mid-clip.
    if now >= ((tonumber(state.startedAt) or now)
        + Internal.MIN_ENGINE_REACTION_MS)
        and (isGroundOrFall or not inActiveReaction)
        and (state.engineOwned == true
            or (tonumber(state.remainingPush) or 0) <= 0
            or now >= (tonumber(state.pushExpiresAt) or 0))
    then
        Internal.ReleaseReactionState(targetZombie, state, false)
        Internal.ClearReactionState(targetZombie, modData)
        return false
    end

    hardStuckAt = tonumber(state.hardStuckAt)
        or ((tonumber(state.expiresAt) or now) + 600)

    if now >= (tonumber(state.expiresAt) or 0) then
        if not inActiveReaction then
            -- Already exited hitreaction/staggerback: safe cleanup.
            Internal.ReleaseReactionState(targetZombie, state, false)
            Internal.ClearReactionState(targetZombie, modData)
            return false
        end
        if now >= hardStuckAt then
            -- Hard stuck-state watchdog: zombie remained wedged in
            -- hitreaction/staggerback past its full clip budget. Recover to
            -- ZombieIdleState and clear stale knockdown/ragdoll flags.
            Internal.ReleaseReactionState(targetZombie, state, true)
            Internal.ClearReactionState(targetZombie, modData)
            return false
        end
        -- Still playing its legitimate ActionGraph clip: stop manual push
        -- displacement, keep watching, and NEVER wipe HitReaction("") early.
        state.remainingPush = 0
        return true
    end

    remainingPush = math.max(0, tonumber(state.remainingPush) or 0)
    if remainingPush > 0
        and now < (tonumber(state.pushExpiresAt) or 0)
        and (now - (tonumber(state.lastPushAt) or 0))
            >= Internal.PUSH_INTERVAL_MS
    then
        stepDistance = math.min(remainingPush,
            math.max(0.02,
                tonumber(state.stepDistance)
                    or Internal.DEFAULT_STEP_DISTANCE))
        nz = targetZombie:getZ()
        nx = targetZombie:getX()
            + ((tonumber(state.dirX) or 0) * stepDistance)
        ny = targetZombie:getY()
            + ((tonumber(state.dirY) or 0) * stepDistance)
        if Internal.IsSquareWalkable(
            nx,
            ny,
            nz,
            targetZombie:getX(),
            targetZombie:getY(),
            targetZombie:getZ()
        ) then
            targetZombie:setX(nx)
            targetZombie:setY(ny)
            state.remainingPush = math.max(0, remainingPush - stepDistance)
        else
            state.remainingPush = 0
        end
        state.lastPushAt = now
    end

    return true
end

-- Pump every tracked reaction zombie even if it dropped out of
-- ZombieAggro.ActiveSet so no zombie can remain wedged after an NPC retreats
-- or switches targets.
function ZombieReaction.PumpAll(now)
    local active = Internal.ActiveReactions
    local count = 0
    local i
    if not active then return 0 end
    now = tonumber(now) or PNC.Core.Now()
    for zombie, _ in pairs(active) do
        count = count + 1
        PUMP_SCRATCH[count] = zombie
    end
    for i = 1, count do
        local zombie = PUMP_SCRATCH[i]
        PUMP_SCRATCH[i] = nil
        ZombieReaction.Pump(zombie, now)
    end
    return count
end

return PNC.CombatZombieReaction
