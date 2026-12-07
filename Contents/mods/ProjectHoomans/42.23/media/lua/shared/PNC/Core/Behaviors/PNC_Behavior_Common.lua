--[[
    PNC Behavior Common
    Shared behavior helpers for combat debug state, owner resolution, and
    movement intent routing. Focused modules call through here instead of
    reimplementing the same record mutations.
]]

PNC = PNC or {}
PNC.BehaviorCommon = PNC.BehaviorCommon or {}

local Common = PNC.BehaviorCommon
local Core = PNC.Core
local Const = PNC.Const
local PathService = PNC.PathService
local Equipment = PNC.Equipment
local Combat = PNC.Combat
local NavigationRouter = PNC.NavigationRouter
local Diagnostics = PNC.PerformanceScalingDiagnostics
local ActorControl = PNC.ActorControl

Common.MAX_COMBAT_TARGET_LISTENERS = 16
Common._combatTargetListeners = Common._combatTargetListeners or {}

function Common.RegisterCombatTargetListener(id, listener)
    id = tostring(id or "")
    if id == "" or #id > 96 or type(listener) ~= "function" then
        return false, "combat_target_listener_invalid"
    end
    local listeners = Common._combatTargetListeners
    if listeners[id] == nil then
        local count = 0
        for _ in pairs(listeners) do count = count + 1 end
        if count >= Common.MAX_COMBAT_TARGET_LISTENERS then
            return false, "combat_target_listener_limit"
        end
    end
    listeners[id] = listener
    return true
end

function Common.UnregisterCombatTargetListener(id)
    id = tostring(id or "")
    if Common._combatTargetListeners[id] == nil then
        return false, "combat_target_listener_missing"
    end
    Common._combatTargetListeners[id] = nil
    return true
end

local function compareListenerID(a, b)
    if type(a) == "number" and type(b) == "number" then return a < b end
    return tostring(a) < tostring(b)
end

local function notifyCombatTargetChanged(record, target, previousTarget, source, at)
    local event = {
        type = "COMBAT_TARGET_CHANGED",
        actorID = tostring(record and record.id or ""),
        target = target,
        previousTarget = previousTarget,
        source = tostring(source or "combat"),
        at = at,
    }
    local ids = {}
    for id in pairs(Common._combatTargetListeners) do ids[#ids + 1] = id end
    if Core and type(Core.Sort) == "function" then
        Core.Sort(ids, compareListenerID)
    else
        local util = PsychopatzCore and PsychopatzCore.Util or nil
        if util and type(util.sort) == "function" then
            util.sort(ids, compareListenerID)
        else
            for i = 2, #ids do
                local item = ids[i]
                local j = i - 1
                while j >= 1 and compareListenerID(item, ids[j]) do
                    ids[j + 1] = ids[j]
                    j = j - 1
                end
                ids[j + 1] = item
            end
        end
    end
    for index = 1, math.min(#ids, Common.MAX_COMBAT_TARGET_LISTENERS) do
        local listener = Common._combatTargetListeners[ids[index]]
        if type(listener) == "function" then
            -- Listener hooks are a generic extension boundary; presentation
            -- failures must never break combat target ownership.
            pcall(listener, event, record)
        end
    end
end

local function resolveMoveIntent()
    return PNC.BehaviorMoveIntent
end

function Common.SetCombatDebug(record, target, reason, modeResolved, weaponStatus)
    record.runtime = record.runtime or {}
    record.runtime.targetKind = target and target.kind or "none"
    record.runtime.combatModeResolved = modeResolved or tostring(record.weaponMode or "melee")
    record.runtime.weaponStatus = weaponStatus or record.runtime.weaponStatus or "unknown"
    record.runtime.combatBlockReason = reason or "idle"
end

-- The runtime target is a combat lease, never a movement destination. Keep
-- every producer on one write path so a passive presentation can distinguish
-- an owned combat handoff from stale or foreign state.
function Common.SetCombatTarget(record, target, source)
    local runtime
    local previousTarget
    local previousSource
    local previousKey
    local targetKey
    local targetChanged
    if not record or type(target) ~= "table" or target.kind == nil then
        return false
    end
    record.runtime = record.runtime or {}
    runtime = record.runtime
    previousTarget = runtime.target
    previousSource = runtime.targetSource
    previousKey = previousTarget
        and tostring(previousTarget.zombieId
            or previousTarget.id
            or previousTarget.onlineID or "") or ""
    targetKey = tostring(target.zombieId or target.id
        or target.onlineID or "")
    targetChanged = previousTarget == nil
        or tostring(previousTarget.kind or "") ~= tostring(target.kind or "")
        or previousKey ~= targetKey
        or tostring(previousSource or "") ~= tostring(source or "combat")
    runtime.target = target
    runtime.targetSource = tostring(source or "combat")
    runtime.targetAt = Core and Core.Now and Core.Now() or nil
    -- Acquiring a target is the instant fighting mode begins.  Start the
    -- weapon-drawn hold here so presentation never depends on the next
    -- engagement tick having already run.
    if PNC.CombatStance and PNC.CombatStance.Maintain then
        PNC.CombatStance.Maintain(record, runtime.targetAt)
    end
    if targetChanged
        and Diagnostics and Diagnostics.NPCThreatAuditEnabled == true
        and Diagnostics.LogNPCThreatAudit
    then
        Diagnostics.LogNPCThreatAudit("combat_target_set", {
            "npc=" .. tostring(record.id or ""),
            "targetKind=" .. tostring(target.kind or ""),
            "targetId=" .. tostring(target.zombieId or target.id or ""),
            "source=" .. tostring(source or "combat"),
            "proximityAlert=" .. tostring(target.proximityAlert == true),
            "alertOnly=" .. tostring(target.alertOnly == true),
        })
    end
    if targetChanged then
        notifyCombatTargetChanged(
            record, target, previousTarget, runtime.targetSource, runtime.targetAt
        )
    end
    return true
end

function Common.ClearCombatTarget(record, reason, zombie)
    local previousTarget = record and record.runtime
        and record.runtime.target or nil
    record.runtime = record.runtime or {}
    local runtime = record.runtime
    local recoveryActive = (type(runtime.combatRecovery) == "table"
            and runtime.combatRecovery.active == true)
        or (type(runtime.combatRetreat) == "table"
            and runtime.combatRetreat.lowStaminaPhase ~= nil)
    if previousTarget == nil
        and runtime.attackAction == nil
        and (tonumber(runtime.inCombatUntil) or 0) <= 0
        and not (runtime.equipmentLeaseState
            and runtime.equipmentLeaseState.entries
            and runtime.equipmentLeaseState.entries.combat)
        and not recoveryActive
        and runtime.equipmentAttackModeApplied == false
        and runtime.targetKind == "none"
    then
        runtime.targetSource = nil
        runtime.targetAt = nil
        runtime.combatBlockReason = reason or "no_target"
        return
    end
    local combatTactics = PNC.CombatTactics
    local committedAttack
    local equipmentInfo
    runtime.target = nil
    runtime.targetSource = nil
    runtime.targetAt = nil
    if previousTarget
        and Diagnostics and Diagnostics.NPCThreatAuditEnabled == true
        and Diagnostics.LogNPCThreatAudit
    then
        Diagnostics.LogNPCThreatAudit("combat_target_clear", {
            "npc=" .. tostring(record and record.id or ""),
            "targetKind=" .. tostring(previousTarget
                and previousTarget.kind or ""),
            "targetId=" .. tostring(previousTarget
                and (previousTarget.zombieId or previousTarget.id) or ""),
            "reason=" .. tostring(reason or "no_target"),
            "behavior=" .. tostring(record and record.activeBehavior or ""),
        })
    end
    if combatTactics and combatTactics.EndStaminaRecovery then
        combatTactics.EndStaminaRecovery(record)
    end
    if type(runtime.combatRetreat) == "table"
        and runtime.combatRetreat.lowStaminaPhase ~= nil
    then
        runtime.combatRetreat.lowStaminaPhase = nil
        runtime.combatRetreat.lowStaminaAttackUntil = 0
    end
    committedAttack = Combat and Combat.HasActiveAttack
        and Combat.HasActiveAttack(record, Core.Now())
        or false
    if not committedAttack then
        -- A combat hold is useful while a target is being reassessed, but an
        -- explicit disengage is authoritative. Leaving the old lease alive
        -- kept both the activity label and weapon presentation in Fighting
        -- after ordinary movement had already resumed.
        runtime.inCombatUntil = 0
        if Equipment.ReleaseCombatLease then
            Equipment.ReleaseCombatLease(record, zombie, "combat_target_clear")
        end
    end
    if not zombie and PNC.Registry and PNC.Registry.GetLiveZombie then
        zombie = PNC.Registry.GetLiveZombie(record.id)
    end
    local keepArmed = committedAttack == true
        or (PNC.CombatStance and PNC.CombatStance.IsArmed
            and PNC.CombatStance.IsArmed(record) == true)
        or false
    if Equipment.ApplyCombatState and zombie then
        Equipment.ApplyCombatState(zombie, record, keepArmed)
    end
    equipmentInfo = Equipment.Describe(record)
    Common.SetCombatDebug(
        record,
        nil,
        reason or "no_target",
        equipmentInfo.combatModeResolved or tostring(record.weaponMode or "melee"),
        equipmentInfo.weaponStatus or runtime.weaponStatus
    )
    if previousTarget ~= nil and record and record.alive ~= false then
        local callouts = PNC.ConvoEngine and PNC.ConvoEngine.CombatTargetCallouts or nil
        if callouts and type(callouts.OnTargetCleared) == "function" then
            callouts.OnTargetCleared(
                record, previousTarget, reason, Core and Core.Now and Core.Now() or 0
            )
        end
    end
end

local function expectedOwnerCharacterUUID(record, orderSpec)
    local generation = record and record.generation or nil
    local expected = record and record.ownerCharacterUUID or nil
    if expected == nil and orderSpec then
        expected = orderSpec.ownerCharacterUUID
    end
    if expected == nil
        and generation
        and tostring(generation.source or "") == "starting_companion_trait"
    then
        expected = generation.playerCharacterUUID
    end
    if expected == nil or tostring(expected) == "" then return nil end
    return tostring(expected)
end

local function ownerCharacterMatches(record, orderSpec, owner)
    local expected = expectedOwnerCharacterUUID(record, orderSpec)
    local service
    local actual
    if not expected then return true end
    service = PNC.PlayerCharacters
    if not service or not service.GetCharacterUUID then
        -- Client/UI contexts may not own the authoritative character service.
        -- Server simulation has it and therefore enforces the durable UUID.
        return true
    end
    actual = service.GetCharacterUUID(owner)
    return actual ~= nil and tostring(actual) == expected
end

local function resolveOwnerByCharacterUUID(record, orderSpec)
    local expected = expectedOwnerCharacterUUID(record, orderSpec)
    local service = PNC.PlayerCharacters
    if not expected or not service then return nil end
    local bound = service.RuntimeByUUID and service.RuntimeByUUID[expected] or nil
    if bound and ownerCharacterMatches(record, orderSpec, bound) then
        return bound
    end
    return nil
end

function Common.GetOwner(record)
    local orderSpec
    local username
    local onlineID
    local owner
    local expectedUUID
    if not record then return nil end
    orderSpec = record.orderSpec
    username = record.ownerUsername
    onlineID = record.ownerOnlineID
    if orderSpec
        and tostring(orderSpec.kind or "") == tostring(
            Const.ORDER_FOLLOW or "follow"
        )
    then
        username = username or orderSpec.ownerUsername
        onlineID = onlineID or orderSpec.ownerOnlineID
    end
    expectedUUID = expectedOwnerCharacterUUID(record, orderSpec)
    owner = Core.ResolvePlayerByOnlineID(onlineID)
    if owner then
        local uuidVerified = expectedUUID ~= nil
            and PNC.PlayerCharacters ~= nil
            and type(PNC.PlayerCharacters.GetCharacterUUID) == "function"
            and ownerCharacterMatches(record, orderSpec, owner)
        if uuidVerified then
            return owner
        end
        if (username == nil
            or not owner.getUsername
            or owner:getUsername() == username)
            and ownerCharacterMatches(record, orderSpec, owner)
        then
            return owner
        end
    end
    owner = Core.ResolvePlayerByUsername(username)
    if owner and ownerCharacterMatches(record, orderSpec, owner) then
        return owner
    end
    return resolveOwnerByCharacterUUID(record, orderSpec)
end

-- Returns the already-selected hostile target only while a follow-order
-- companion still has an active combat lane.  This is deliberately a pure
-- state check: callers must not use it as a reason to start a perception
-- scan.  Presence and social systems use this same predicate so an abstract
-- transition cannot disagree with the abandonment attribution.
function Common.IsActiveFollowCombatTarget(record, now)
    local orderSpec = record and record.orderSpec or nil
    local runtime = record and record.runtime or nil
    local target = runtime and runtime.target or nil
    local followState = runtime and runtime.followState or nil
    local mode = followState and tostring(followState.mode or "") or ""
    local attack = runtime and runtime.attackAction or nil
    local attackActive = false
    local modeActive = mode == "combat"
        or mode == "combat_self_defense"
        or mode == "combat_retreat"
    local kind
    if not orderSpec
        or tostring(orderSpec.kind or "") ~= tostring(Const.ORDER_FOLLOW or "follow")
        or type(target) ~= "table"
    then
        return nil
    end
    kind = tostring(target.kind or "")
    if kind ~= "zombie" and kind ~= "npc" then return nil end
    now = tonumber(now)
    if now == nil and Core and Core.Now then now = Core.Now() end
    if type(attack) == "table" and now ~= nil then
        attackActive = tonumber(attack.finishAt) ~= nil
            and now < tonumber(attack.finishAt)
    end
    if not modeActive and not attackActive then return nil end
    return target, kind, modeActive and "follow_combat_mode"
        or "follow_attack_action"
end


function Common.ResolveCombatApproachMode(dist, preferredMode)
    if preferredMode == "run" and tonumber(dist) and tonumber(dist) <= 3.5 then
        return "walk"
    end
    return preferredMode
end

Common.Internal = Common.Internal or {}
Common.Internal.MovementHalt = {
    Const = Const,
    PathService = PathService,
    ActorControl = ActorControl,
    resolveMoveIntent = resolveMoveIntent,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_MovementHalt"
Common.Internal.StationaryMovementHold = {
    Core = Core,
    Diagnostics = Diagnostics,
    HaltMovement = Common.HaltMovement,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_StationaryMovementHold"
Common.Internal.MovementRouting = {
    NavigationRouter = NavigationRouter,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_MovementRouting"
Common.Internal.MovementDispatch = {
    Const = Const,
    PathService = PathService,
    resolveMoveIntent = resolveMoveIntent,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_MovementDispatch"
Common.Internal.MoveRecordSeatingAudit = {
    Diagnostics = Diagnostics,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_MoveRecord_SeatingAudit"
Common.Internal.MoveRecord = {
    Const = Const,
    PathService = PathService,
    ActorControl = ActorControl,
    SeatingAudit = Common.Internal.MoveRecordSeatingAudit,
}
require "PNC/Core/Behaviors/PNC_Behavior_Common_MoveRecord"
