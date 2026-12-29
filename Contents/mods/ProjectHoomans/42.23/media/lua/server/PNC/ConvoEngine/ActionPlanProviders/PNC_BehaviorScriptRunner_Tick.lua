-- Per-tick 12-primitive step execution with displacement stall watchdog & soft-failure continuation.
-- Kahlua2-safe Lua 5.1; <= 300 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local Speech = require "PNC/ConvoEngine/ActionPlanProviders/PNC_BehaviorScriptRunner_Speech"

local Tick = {}

local function resolveMoveCoords(record, body, step)
    local t = type(step) == "table" and step.target or nil
    if type(t) ~= "table" then return nil end
    if tonumber(t.x) and tonumber(t.y) then
        return tonumber(t.x), tonumber(t.y), tonumber(t.z) or (record and tonumber(record.z)) or 0
    end
    if step.targetKind == "home" or t.kind == "home" then
        local hx = record and (tonumber(record.homeX) or (type(record.home) == "table" and tonumber(record.home.x))) or nil
        local hy = record and (tonumber(record.homeY) or (type(record.home) == "table" and tonumber(record.home.y))) or nil
        local hz = record and (tonumber(record.homeZ) or (type(record.home) == "table" and tonumber(record.home.z))) or 0
        if hx and hy then return hx, hy, hz end
    end
    local resolver = PNC and PNC.ConvoEngine and PNC.ConvoEngine.WorldTargetResolver or nil
    if resolver and type(resolver.Resolve) == "function" and t.text then
        local resolved = resolver.Resolve({ kind = t.kind or "phrase", text = t.text }, {
            record = record, body = body,
        })
        if type(resolved) == "table" and tonumber(resolved.x) and tonumber(resolved.y) then
            t.x, t.y, t.z = tonumber(resolved.x), tonumber(resolved.y), tonumber(resolved.z) or 0
            return t.x, t.y, t.z
        end
    end
    return nil
end

local function getPickupProvider()
    local providers = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanProviders or nil
    if providers and providers.Pickup then return providers.Pickup end
    local ok, mod = pcall(require, "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider")
    return ok and mod or nil
end

local function getActionsProvider()
    local providers = PNC and PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanProviders or nil
    if providers and providers.Actions then return providers.Actions end
    local ok, mod = pcall(require, "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanWorldInteractProvider")
    return ok and mod or nil
end

local function recordSoftFailure(bs, reason)
    bs.metadata = type(bs.metadata) == "table" and bs.metadata or {}
    bs.metadata.softFailures = type(bs.metadata.softFailures) == "table" and bs.metadata.softFailures or {}
    bs.metadata.softFailures[#bs.metadata.softFailures + 1] = {
        stepIndex = bs.currentIndex or 1,
        reason = tostring(reason or "step_soft_failed"),
    }
    bs.metadata.lastFailureReason = tostring(reason or "step_soft_failed")
end

local function advanceStep(record, bs, now, delayMs, projectPlan)
    bs.currentIndex = (bs.currentIndex or 1) + 1
    bs.nextStepAt = now + (delayMs or 250)
    if projectPlan then
        projectPlan(record, bs, { status = "active", currentStepIndex = bs.currentIndex, updatedAt = now })
    end
end

function Tick.attach(Runner, deps)
    local nowMs = deps.nowMs
    local isAuditEnabled = deps.isAuditEnabled
    local auditLog = deps.auditLog
    local resetMovement = deps.resetMovement
    local requestMoveTo = deps.requestMoveTo
    local projectPlan = deps.projectPlan
    local Watchdog = deps.watchdog
    local shortItemLabel = Speech.shortItemLabel
    local emitLootGrabBeat = Speech.emitLootGrabBeat

    function Runner.Tick(record, body, at)
        local ok, why = Runner.Reconcile(record, body, at)
        if not ok then return false, why end
        local now = nowMs(at)
        local bs = record.runtime.behaviorScript
        if now < (tonumber(bs.nextStepAt) or 0) then return true end
        local step = bs.steps and bs.steps[bs.currentIndex or 1] or nil
        if not step then
            Runner.Complete(record, body, nil, now)
            return false
        end

        local kind = tostring(step.kind or step.primitive or "")
        record.activeJob = "BehaviorScript"

        -- Displacement-based stall watchdog (< 0.5 tiles over 3 non-combat windows).
        if Watchdog and Watchdog.IsStallTrackedAction(kind) then
            local bx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or 0
            local by = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or 0
            local stalled = Watchdog.CheckStall(bs.planId, tostring(bs.currentIndex) .. ":" .. kind, bx, by, now, false)
            if stalled then
                Watchdog.Clear(bs.planId)
                if step.onFailure == "CONTINUE" and (bs.currentIndex or 1) < #(bs.steps or {}) then
                    recordSoftFailure(bs, "movement_stalled")
                    advanceStep(record, bs, now, 250, projectPlan)
                    return true
                end
                Runner.Cancel(record, body, "movement_stalled", nil, now)
                return false, "movement_stalled"
            end
        end

        if kind == "WAIT" or (step.primitive == "HOLD" and step.mode == "wait") then
            record.activeBehavior = (step.autoSeat == true) and "BehaviorScript:WAIT_SEAT" or "BehaviorScript:WAIT"
            bs.nextStepAt = now + 500
            return true
        elseif kind == "FOLLOW" or (step.primitive == "HOLD" and step.mode == "follow") then
            Runner.Cancel(record, body, "follow_override", nil, now)
            return false
        elseif kind == "GUARD" or (step.primitive == "HOLD" and step.mode == "guard") then
            record.activeBehavior = "BehaviorScript:GUARD"
            bs.nextStepAt = now + 500
            return true
        elseif kind == "MOVE_TO" or kind == "MOVE" then
            record.activeBehavior = "BehaviorScript:MOVE_TO"
            local tx, ty, tz = resolveMoveCoords(record, body, step)
            if not tx then
                recordSoftFailure(bs, "move_target_unresolved")
                advanceStep(record, bs, now, 200, projectPlan)
            else
                local bx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or tx
                local by = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or ty
                local dx, dy = tx - bx, ty - by
                if (dx * dx + dy * dy) <= 2.56 or (bs.moveStartedAt and (now - bs.moveStartedAt) > 12000) then
                    bs.moveStartedAt = nil
                    advanceStep(record, bs, now, 250, projectPlan)
                else
                    bs.moveStartedAt = bs.moveStartedAt or now
                    local moved, moveState = requestMoveTo(record, body, tx, ty, tz, "behavior_script_move")
                    if isAuditEnabled() then
                        auditLog("move_step", record, "tx=" .. tostring(tx) .. " ty=" .. tostring(ty) .. " moved=" .. tostring(moved) .. " state=" .. tostring(moveState))
                    end
                    bs.nextStepAt = now + 400
                    return true
                end
            end
        elseif kind == "PICKUP" or (step.primitive == "TRANSFER" and step.direction == "take") then
            local pickup = getPickupProvider()
            if not pickup then
                recordSoftFailure(bs, "pickup_provider_missing")
                advanceStep(record, bs, now, 250, projectPlan)
            else
                local cell = bs.cell or (type(getCell) == "function" and getCell() or nil)
                local maxTotal = (type(step.quantity) == "number" and step.quantity)
                    or (step.quantity == "one" and 1)
                    or (pickup.MAX_ITEMS_PER_STEP or 12)
                local pickedSoFar = tonumber(bs.stepPickedCount) or 0
                local remaining = maxTotal - pickedSoFar
                if remaining <= 0 then
                    bs.stepPickedCount, bs.lootMoveStartedAt = 0, nil
                    advanceStep(record, bs, now, 300, projectPlan)
                else
                    local spot = type(pickup.FindNextLootSpot) == "function"
                        and pickup.FindNextLootSpot(record, body, step, { cell = cell, now = now }) or nil
                    if not spot then
                        if pickedSoFar == 0 then
                            recordSoftFailure(bs, "no_matching_items")
                        end
                        bs.stepPickedCount, bs.lootMoveStartedAt = 0, nil
                        advanceStep(record, bs, now, 300, projectPlan)
                    elseif spot.distSq > 3.24
                        and body and PNC and PNC.BehaviorCommon and type(PNC.BehaviorCommon.MoveRecord) == "function"
                        and not (bs.lootMoveStartedAt and (now - bs.lootMoveStartedAt) > 7000)
                    then
                        bs.lootMoveStartedAt = bs.lootMoveStartedAt or now
                        local itemTag = shortItemLabel(spot.itemName)
                        record.activeBehavior = itemTag ~= "" and ("BehaviorScript:PICKUP_MOVE:" .. itemTag) or "BehaviorScript:PICKUP_MOVE"
                        local rx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or (spot.x + 0.5)
                        local ry = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or (spot.y + 0.5)
                        local moveX, moveY, moveZ = spot.x + 0.5, spot.y + 0.5, spot.z or 0
                        local wl = PNC.WorldLoot
                        if wl and type(wl.ResolveApproachPosition) == "function" then
                            local ax, ay, az = wl.ResolveApproachPosition(spot, rx, ry, { cell = cell })
                            if ax and ay then moveX, moveY, moveZ = ax, ay, az or moveZ end
                        end
                        requestMoveTo(record, body, moveX, moveY, moveZ, "behavior_script_loot_approach")
                        bs.nextStepAt = now + 400
                        return true
                    else
                        bs.lootMoveStartedAt = nil
                        local itemTag = shortItemLabel(spot.itemName)
                        record.activeBehavior = itemTag ~= "" and ("BehaviorScript:PICKUP_GRAB:" .. itemTag) or "BehaviorScript:PICKUP_GRAB"
                        local scenes = PNC and PNC.AnimationScenes
                        if not bs.lootAnimPending and body and scenes and type(scenes.Request) == "function" then
                            resetMovement(record, body, "behavior_script_loot_anim")
                            if type(body.faceLocation) == "function" then pcall(body.faceLocation, body, spot.x + 0.5, spot.y + 0.5) end
                            local sceneId = (spot.sourceKind == "ground" or spot.sourceKind == "corpse")
                                and "scavenge.loot_low" or "scavenge.loot_high"
                            pcall(scenes.Request, record, body, sceneId, { reason = "behavior_script_loot", now = now })
                            bs.lootAnimPending = true
                            bs.nextStepAt = now + 650
                            return true
                        end
                        bs.lootAnimPending = false
                        local _, reasonPick, countPick, pickedNames, pickedDetails = pickup.ExecutePickup(record, body, step, {
                            cell = cell, originX = spot.x, originY = spot.y, originZ = spot.z,
                            radius = 1, maxCount = math.min(3, remaining),
                        })
                        local n = tonumber(countPick) or 0
                        bs.stepPickedCount = pickedSoFar + n
                        if type(pickedDetails) == "table" and #pickedDetails > 0 then
                            bs.collectedItems = bs.collectedItems or {}
                            for dIdx = 1, #pickedDetails do bs.collectedItems[#bs.collectedItems + 1] = pickedDetails[dIdx] end
                        end
                        if n > 0 and type(pickedNames) == "table" and pickedNames[1] then
                            emitLootGrabBeat(record, pickedNames[1], now)
                        end
                        if reasonPick == "pack_full" or bs.stepPickedCount >= maxTotal or n == 0 then
                            if n == 0 and bs.stepPickedCount == 0 then recordSoftFailure(bs, reasonPick or "no_matching_items") end
                            bs.stepPickedCount = 0
                            advanceStep(record, bs, now, 400, projectPlan)
                        else
                            bs.nextStepAt = now + 750
                            return true
                        end
                    end
                end
            end
        elseif kind == "STORE" or (step.primitive == "TRANSFER" and step.direction == "store") then
            record.activeBehavior = "BehaviorScript:STORE"
            local pickup = getPickupProvider()
            if pickup and type(pickup.ExecuteStore) == "function" then
                local cell = type(getCell) == "function" and getCell() or nil
                pcall(pickup.ExecuteStore, record, body, step, { cell = cell })
            end
            advanceStep(record, bs, now, 450, projectPlan)
        else
            record.activeBehavior = "BehaviorScript:" .. kind
            local actions = getActionsProvider()
            if actions then
                local fnMap = {
                    INTERACT = actions.ExecuteInteract, WORLD_OP = actions.ExecuteInteract,
                    EQUIP = actions.ExecuteEquip, USE_ITEM = actions.ExecuteEquip,
                    POSTURE = actions.ExecutePosture,
                    ENGAGE = actions.ExecuteEngage, COMBAT_STANCE = actions.ExecuteEngage,
                    EMOTE = actions.ExecuteEmote, DROP = actions.ExecuteDrop, GIVE = actions.ExecuteGive,
                    VEHICLE = actions.ExecuteVehicle, SOCIAL_ACT = actions.ExecuteSocialAct,
                    TRADE_OP = actions.ExecuteTradeOp, CONTROL = actions.ExecuteControl,
                }
                local fn = fnMap[kind] or fnMap[tostring(step.primitive or "")]
                if type(fn) == "function" then pcall(fn, record, body, step, {}) end
            end
            advanceStep(record, bs, now, 450, projectPlan)
        end

        if (bs.currentIndex or 1) > #(bs.steps or {}) then
            Runner.Complete(record, body, nil, now)
            return false
        end
        return true
    end
end

return Tick
