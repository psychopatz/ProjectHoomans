local Engagement = PNC.CombatEngagement
local Internal = Engagement.Internal
local Core = PNC.Core
local Const = PNC.Const
local Combat = PNC.Combat
local Equipment = PNC.Equipment
local Tactics = PNC.CombatTactics
local Stance = PNC.CombatStance
local Defense = PNC.CombatDefense
local Common = PNC.BehaviorCommon
local PathService = PNC.PathService
local setDebug = Internal.SetDebug
local refreshDistance = Internal.RefreshDistance
local restoreMixedRanged = Internal.RestoreMixedRanged
local haltForAttack = Internal.HaltForAttack
local clearRetreatFor = Internal.ClearRetreatFor
local prepareMeleeLane = Internal.PrepareMeleeLane
local tryTacticalPrecheck = Internal.TryTacticalPrecheck
local handleMelee = Internal.HandleMelee
local handleRanged = Internal.HandleRanged
local COMBAT_NAVIGATION = Internal.CombatNavigation

local function investigateHiddenTarget(context)
    local reason = context.target.visible == false
        and "investigating_last_seen"
        or "approaching_visible_window"
    Common.MoveRecord(
        context.record,
        context.zombie,
        context.target.x,
        context.target.y,
        context.target.z,
        Common.ResolveCombatApproachMode(
            context.distance,
            "walk"
        ),
        0.75,
        reason,
        COMBAT_NAVIGATION
    )
    setDebug(context, reason)
end

local maintainRangedSpacing = function(context)
    local moved
    local reason
    if context.mode ~= "ranged"
        and context.mode ~= "mixed"
    then
        return false
    end
    if not Tactics or not Tactics.MaintainRangedSpacing then
        return false
    end
    moved, reason = Tactics.MaintainRangedSpacing(
        context.record,
        context.zombie,
        context.target
    )
    if moved then
        setDebug(context, reason or "ranged_disengage")
    end
    return moved
end

local NO_PROGRESS_TIMEOUT_MS = 1800
local NO_PROGRESS_MOVE_DIST_SQ = 0.35 * 0.35
local NO_PROGRESS_SUPPRESS_MS = 2500

local function targetProgressKey(target)
    if type(target) ~= "table" then return "" end
    return tostring(target.kind or "") .. ":"
        .. tostring(target.zombieId or target.id or target.onlineID or target.actorId or "")
end

local function updateEngagementProgressWatchdog(record, zombie, target, now, madeAttack, prevBlockReason)
    local rt = record.runtime
    local prog = rt.combatProgress
    if type(prog) ~= "table" then
        prog = { targetKey = "", lastProgressAt = now, x = record.x, y = record.y, noProgressMs = 0 }
        rt.combatProgress = prog
    end
    local key = targetProgressKey(target)
    local cx = zombie and zombie.getX and tonumber(zombie:getX()) or tonumber(record.x) or 0
    local cy = zombie and zombie.getY and tonumber(zombie:getY()) or tonumber(record.y) or 0
    local retreatState = rt.combatRetreat
    local recoveringStamina = retreatState and retreatState.lowStaminaPhase == "recover"
    local animThrottled = zombie
        and type(zombie.isAnimationUpdatingThisFrame) == "function"
        and zombie:isAnimationUpdatingThisFrame() == false
    local lastReason = tostring(prevBlockReason or rt.combatBlockReason or "")
    local activeCombatWait = lastReason == "cooldown_active"
        or lastReason == "building_aim_confidence"
        or lastReason == "aiming"
        or lastReason == "reloading"
    if madeAttack or key ~= prog.targetKey or recoveringStamina or animThrottled or activeCombatWait then
        prog.targetKey = key
        prog.lastProgressAt = now
        prog.x = cx
        prog.y = cy
        prog.noProgressMs = 0
        return false
    end
    local dx = cx - (tonumber(prog.x) or cx)
    local dy = cy - (tonumber(prog.y) or cy)
    if ((dx * dx) + (dy * dy)) >= NO_PROGRESS_MOVE_DIST_SQ then
        prog.x = cx
        prog.y = cy
        prog.lastProgressAt = now
        prog.noProgressMs = 0
        return false
    end
    local elapsed = now - (tonumber(prog.lastProgressAt) or now)
    prog.noProgressMs = math.max(0, elapsed)
    local timeoutMs = tonumber(Const.COMBAT_ENGAGING_NO_PROGRESS_MS) or NO_PROGRESS_TIMEOUT_MS
    if elapsed >= timeoutMs then
        prog.lastProgressAt = now
        prog.noProgressMs = 0
        if PNC.Perception and type(PNC.Perception.SuppressUnreachableAssist) == "function" then
            PNC.Perception.SuppressUnreachableAssist(record, target, now, NO_PROGRESS_SUPPRESS_MS)
        end
        if Common and Common.ClearCombatTarget then
            Common.ClearCombatTarget(record, "combat_no_progress_watchdog", zombie)
        end
        return true
    end
    return false
end

function Engagement.Tick(record, zombie, target)
    local context
    local actionActive
    local actionReason
    local meleeCommitRange
    local now = Core and Core.Now and Core.Now() or 0
    if not record or not zombie or not target then
        return false
    end
    record.runtime = record.runtime or {}
    local prevBlockReason = record.runtime.combatBlockReason
    context = {
        record = record,
        zombie = zombie,
        target = target,
        equipment = Equipment.Describe(record),
        previousWeaponStatus = record.runtime.weaponStatus,
    }
    context.mode = context.equipment.combatModeResolved
    refreshDistance(context)
    restoreMixedRanged(context)
    if Defense and Defense.Refresh then
        Defense.Refresh(record, zombie)
    end

    if Equipment.ApplyCombatState then
        -- Refresh the fighting-mode hold before presentation reads it, so a
        -- reload, a spacing reposition, or a target re-acquisition never
        -- re-holsters the weapon mid-fight.
        if Stance and Stance.Maintain then
            Stance.Maintain(record)
        end
        Equipment.ApplyCombatState(zombie, record, true)
    end
    setDebug(
        context,
        "engaging_" .. tostring(target.kind or "unknown")
    )
    if PathService
        and PathService.IsTraversalActive
        and PathService.IsTraversalActive(record, zombie)
    then
        updateEngagementProgressWatchdog(record, zombie, target, now, true)
        setDebug(context, "traversal_active")
        return true
    end
    if context.equipment.weaponStatus
        ~= context.previousWeaponStatus
    then
        Core.LogRecordDebug(
            record,
            "NPC " .. tostring(record.id)
                .. " weapon state="
                .. tostring(context.equipment.weaponStatus)
        )
    end
    if Combat and Combat.PumpAttackAction then
        actionActive, actionReason =
            Combat.PumpAttackAction(record, zombie)
        if actionActive then
            updateEngagementProgressWatchdog(record, zombie, target, now, true)
            if actionReason == "reloading"
                and Tactics
                and type(Tactics.StepReloadKite) == "function"
            then
                local kited, kiteReason = Tactics.StepReloadKite(
                    record, zombie, target, now
                )
                if kited then
                    setDebug(context, kiteReason or "reloading_kiting")
                    return true
                end
            end
            haltForAttack(context, "committed_attack")
            setDebug(
                context,
                actionReason or "attack_in_progress"
            )
            return true
        end
    end

    local constraint = PNC.CombatConstraints
        and type(PNC.CombatConstraints.Resolve) == "function"
        and PNC.CombatConstraints.Resolve(record, target, now) or nil
    if constraint and constraint.mode == "push_only" then
        updateEngagementProgressWatchdog(record, zombie, target, now, true)
        if constraint.barked ~= true and constraint.barkEvent ~= nil then
            constraint.barked = true
            if type(constraint.barkEvent) == "function" then
                constraint.barkEvent(record, zombie, target, constraint, now)
            end
        end
        local shoveRange = tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35
        if (tonumber(context.distance) or math.huge) <= shoveRange
            and Combat and Combat.TryShove
        then
            local shoved, shoveReason = Combat.TryShove(
                record, zombie, target, "constraint_push_only"
            )
            if shoved then
                haltForAttack(context, "constraint_push_only")
                setDebug(context, constraint.reason or "push_only_shove", "melee")
                return true
            end
            if shoveReason == "cooldown_active" then
                if Combat.FaceTarget then
                    Combat.FaceTarget(record, zombie, target, 350, "push_only_hold")
                end
                haltForAttack(context, "push_only_hold")
                setDebug(context, constraint.reason or "push_only_hold", "melee")
                return true
            end
        end
        if (tonumber(context.distance) or math.huge) <= 3.0
            and Tactics and Tactics.AvoidThreat
        then
            local backed, backReason = Tactics.AvoidThreat(record, zombie, target, {
                forceAvoid = true,
                distance = 2.6,
                mode = "walk",
                radius = 6,
                lockMs = 450,
                reason = "push_only_keep_distance",
            })
            if backed then
                setDebug(context, backReason or "push_only_keep_distance", context.mode)
                return true
            end
        end
        if Combat and Combat.FaceTarget then
            Combat.FaceTarget(record, zombie, target, 350, "push_only_hold")
        end
        haltForAttack(context, "push_only_hold")
        setDebug(context, constraint.reason or "push_only_hold", context.mode)
        return true
    elseif constraint and constraint.mode == "hold_fire"
        and (context.mode == "ranged" or context.mode == "mixed")
    then
        updateEngagementProgressWatchdog(record, zombie, target, now, true)
        if not maintainRangedSpacing(context) then
            if Combat and Combat.FaceTarget then
                Combat.FaceTarget(record, zombie, target, 350, "hold_fire_aim")
            end
            haltForAttack(context, "hold_fire_aim")
        end
        setDebug(context, constraint.reason or "hold_fire", context.mode)
        return true
    elseif constraint and constraint.mode == "non_lethal" then
        updateEngagementProgressWatchdog(record, zombie, target, now, true)
        local shoveRange = tonumber(Const.COMBAT_SHOVE_RANGE) or 1.35
        if (tonumber(context.distance) or math.huge) <= shoveRange
            and Combat and Combat.TryShove
        then
            local shoved = Combat.TryShove(record, zombie, target, "constraint_push_only")
            if shoved then
                haltForAttack(context, "non_lethal_shove")
                setDebug(context, constraint.reason or "non_lethal_shove", "melee")
                return true
            end
        end
        if Combat and Combat.FaceTarget then
            Combat.FaceTarget(record, zombie, target, 350, "non_lethal_hold")
        end
        haltForAttack(context, "non_lethal_hold")
        setDebug(context, constraint.reason or "non_lethal_hold", "melee")
        return true
    end

    if updateEngagementProgressWatchdog(record, zombie, target, now, false, prevBlockReason) then
        setDebug(context, "combat_no_progress_watchdog")
        return false
    end

    refreshDistance(context)
    if tryTacticalPrecheck(context) then
        return true
    end
    if target.visible == false
        or target.visibilityKind == "clearthroughwindow"
    then
        investigateHiddenTarget(context)
        return true
    end
    -- Mixed loadouts commit to melee before ranged spacing arbitrates. The
    -- previous order always backed away from a close zombie and could never
    -- reach the later MELEE_COMMIT_RANGE branch.
    if context.mode == "mixed"
        and context.distance
            <= (tonumber(Const.MIXED_MELEE_SWITCH_RANGE) or 2.4)
    then
        clearRetreatFor(context)
        prepareMeleeLane(context, "mixed_close")
        return handleMelee(context, "mixed", true)
    end
    if context.mode == "melee" then
        return handleMelee(context, "melee", true)
    end
    if context.mode == "ranged" then
        return handleRanged(context, "ranged", 0.8)
    end

    meleeCommitRange =
        tonumber(Const.MELEE_COMMIT_RANGE)
        or tonumber(Const.MELEE_APPROACH_STOP_DISTANCE)
        or 1.0
    if context.distance <= meleeCommitRange then
        prepareMeleeLane(context, "mixed_close")
        return handleMelee(context, "mixed", false)
    end
    return handleRanged(context, "mixed", 0.85)
end

Internal.MaintainRangedSpacing = maintainRangedSpacing

return Engagement
