-- Per-tick primitive step execution for BehaviorScriptRunner.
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
    local resolver = PNC and PNC.ConvoEngine and PNC.ConvoEngine.WorldTargetResolver or nil
    if resolver and type(resolver.Resolve) == "function" and t.text then
        local resolved = resolver.Resolve({ kind = t.kind or "phrase", text = t.text }, {
            record = record,
            body = body,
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

function Tick.attach(Runner, deps)
    local nowMs = deps.nowMs
    local isAuditEnabled = deps.isAuditEnabled
    local auditLog = deps.auditLog
    local resetMovement = deps.resetMovement
    local requestMoveTo = deps.requestMoveTo
    local shortItemLabel = Speech.shortItemLabel
    local emitLootGrabBeat = Speech.emitLootGrabBeat

    function Runner.Tick(record, body, at)
        local ok, why = Runner.Reconcile(record, body, at)
        if not ok then return false, why end
        local now = nowMs(at)
        local rt = record.runtime
        local bs = rt.behaviorScript
        if now < (tonumber(bs.nextStepAt) or 0) then
            return true
        end
        local step = bs.steps and bs.steps[bs.currentIndex or 1] or nil
        if not step then
            Runner.Complete(record, body, nil, now)
            return false
        end

        local kind = tostring(step.kind or "")
        record.activeJob = "BehaviorScript"
        if kind == "WAIT" then
            record.activeBehavior = (step.autoSeat == true) and "BehaviorScript:WAIT_SEAT" or "BehaviorScript:WAIT"
            bs.nextStepAt = now + 500
            return true
        elseif kind == "FOLLOW" then
            Runner.Cancel(record, body, "follow_override", nil, now)
            return false
        elseif kind == "MOVE_TO" then
            record.activeBehavior = "BehaviorScript:MOVE_TO"
            local tx, ty, tz = resolveMoveCoords(record, body, step)
            if not tx then
                bs.currentIndex = (bs.currentIndex or 1) + 1
                bs.nextStepAt = now + 200
                return true
            end
            local bx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or tx
            local by = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or ty
            local dx, dy = tx - bx, ty - by
            if (dx * dx + dy * dy) <= 2.56 or (bs.moveStartedAt and (now - bs.moveStartedAt) > 12000) then
                bs.moveStartedAt = nil
                bs.currentIndex = (bs.currentIndex or 1) + 1
                bs.nextStepAt = now + 250
                return true
            end
            bs.moveStartedAt = bs.moveStartedAt or now
            local moved, moveState = requestMoveTo(record, body, tx, ty, tz, "behavior_script_move")
            if isAuditEnabled() then
                auditLog("move_step", record,
                    "tx=" .. tostring(tx) .. " ty=" .. tostring(ty) .. " moved=" .. tostring(moved) .. " state=" .. tostring(moveState))
            end
            bs.nextStepAt = now + 400
            return true
        elseif kind == "PICKUP" then
            local pickup = getPickupProvider()
            if not pickup then
                if isAuditEnabled() then auditLog("pickup_skip", record, "reason=pickup_provider_missing") end
                bs.currentIndex = (bs.currentIndex or 1) + 1
                bs.nextStepAt = now + 250
            else
                local cell = (bs.cell) or (type(getCell) == "function" and getCell() or nil)
                local maxTotal = (step.quantity == "one") and 1 or (pickup.MAX_ITEMS_PER_STEP or 12)
                local pickedSoFar = tonumber(bs.stepPickedCount) or 0
                local remaining = maxTotal - pickedSoFar
                if remaining <= 0 then
                    bs.stepPickedCount = 0
                    bs.lootMoveStartedAt = nil
                    bs.currentIndex = (bs.currentIndex or 1) + 1
                    bs.nextStepAt = now + 300
                else
                    local spot = type(pickup.FindNextLootSpot) == "function"
                        and pickup.FindNextLootSpot(record, body, step, { cell = cell }) or nil
                    if isAuditEnabled() then
                        auditLog("loot_spot", record,
                            "found=" .. tostring(spot ~= nil)
                            .. " pos=" .. tostring(spot and spot.x or "nil") .. "," .. tostring(spot and spot.y or "nil")
                            .. " distSq=" .. tostring(spot and math.floor((spot.distSq or 0) * 10) / 10 or "nil")
                            .. " src=" .. tostring(spot and spot.sourceKind or "nil")
                            .. " pickedSoFar=" .. tostring(pickedSoFar))
                    end
                    if not spot then
                        bs.stepPickedCount = 0
                        bs.lootMoveStartedAt = nil
                        bs.currentIndex = (bs.currentIndex or 1) + 1
                        bs.nextStepAt = now + 300
                    elseif spot.distSq > 3.24
                        and body and PNC and PNC.BehaviorCommon and type(PNC.BehaviorCommon.MoveRecord) == "function"
                        and not (bs.lootMoveStartedAt and (now - bs.lootMoveStartedAt) > 7000)
                    then
                        bs.lootMoveStartedAt = bs.lootMoveStartedAt or now
                        record.activeJob = "BehaviorScript"
                        local itemTag = shortItemLabel(spot.itemName)
                        record.activeBehavior = itemTag ~= ""
                            and ("BehaviorScript:PICKUP_MOVE:" .. itemTag)
                            or "BehaviorScript:PICKUP_MOVE"
                        local rx = (body and body.getX and tonumber(body:getX())) or tonumber(record.x) or (spot.x + 0.5)
                        local ry = (body and body.getY and tonumber(body:getY())) or tonumber(record.y) or (spot.y + 0.5)
                        local moveX, moveY, moveZ = spot.x + 0.5, spot.y + 0.5, spot.z or 0
                        local wl = PNC.WorldLoot
                        if wl and type(wl.ResolveApproachPosition) == "function" then
                            local ax, ay, az = wl.ResolveApproachPosition(spot, rx, ry, { cell = cell })
                            if ax and ay then
                                moveX, moveY, moveZ = ax, ay, az or moveZ
                            end
                        end
                        local moved, moveState = requestMoveTo(
                            record, body, moveX, moveY, moveZ, "behavior_script_loot_approach"
                        )
                        if isAuditEnabled() then
                            auditLog("loot_move", record,
                                "tx=" .. tostring(moveX) .. " ty=" .. tostring(moveY)
                                .. " moved=" .. tostring(moved) .. " state=" .. tostring(moveState))
                        end
                        bs.nextStepAt = now + 400
                        return true
                    else
                        bs.lootMoveStartedAt = nil
                        local itemTag = shortItemLabel(spot.itemName)
                        record.activeBehavior = itemTag ~= ""
                            and ("BehaviorScript:PICKUP_GRAB:" .. itemTag)
                            or "BehaviorScript:PICKUP_GRAB"
                        local scenes = PNC and PNC.AnimationScenes
                        if not bs.lootAnimPending
                            and body and scenes and type(scenes.Request) == "function"
                        then
                            resetMovement(record, body, "behavior_script_loot_anim")
                            if type(body.faceLocation) == "function" then
                                pcall(body.faceLocation, body, spot.x + 0.5, spot.y + 0.5)
                            end
                            local sceneId = (spot.sourceKind == "ground" or spot.sourceKind == "corpse")
                                and "scavenge.loot_low" or "scavenge.loot_high"
                            pcall(scenes.Request, record, body, sceneId, {
                                reason = "behavior_script_loot",
                                now = now,
                            })
                            if isAuditEnabled() then
                                auditLog("loot_anim", record, "scene=" .. tostring(sceneId) .. " src=" .. tostring(spot.sourceKind))
                            end
                            bs.lootAnimPending = true
                            bs.nextStepAt = now + 650
                            return true
                        end
                        bs.lootAnimPending = false
                        local okPick, reasonPick, countPick, pickedNames, pickedDetails = pickup.ExecutePickup(record, body, step, {
                            cell = cell,
                            originX = spot.x,
                            originY = spot.y,
                            originZ = spot.z,
                            radius = 1,
                            maxCount = math.min(3, remaining),
                        })
                        local n = tonumber(countPick) or 0
                        bs.stepPickedCount = pickedSoFar + n
                        if type(pickedDetails) == "table" and #pickedDetails > 0 then
                            bs.collectedItems = bs.collectedItems or {}
                            for dIdx = 1, #pickedDetails do
                                bs.collectedItems[#bs.collectedItems + 1] = pickedDetails[dIdx]
                            end
                        end
                        if isAuditEnabled() then
                            auditLog("loot_pickup", record,
                                "ok=" .. tostring(okPick)
                                .. " reason=" .. tostring(reasonPick)
                                .. " count=" .. tostring(n)
                                .. " first=" .. tostring(type(pickedNames) == "table" and pickedNames[1] or "nil")
                                .. " total=" .. tostring(bs.stepPickedCount))
                        end
                        if n > 0 and type(pickedNames) == "table" and pickedNames[1] then
                            emitLootGrabBeat(record, pickedNames[1], now)
                        end
                        if reasonPick == "pack_full" then
                            local beats = PNC and PNC.ConvoEngine and PNC.ConvoEngine.DialogueBeats or nil
                            local wl = PNC and PNC.WorldLoot
                            local bl = PNC and PNC.BehaviorLoot
                            local delegate = (wl and type(wl.FindBestSquadDelegate) == "function")
                                and wl.FindBestSquadDelegate(record, spot.x, spot.y, spot.z, 0.15) or nil
                            if delegate and spot.sourceKind == "container" and bl and type(bl.AssignContainerOrder) == "function" then
                                bl.AssignContainerOrder(delegate, {
                                    orderId = string.format("script:%d:%d:%d:%d", math.floor(spot.x), math.floor(spot.y), math.floor(spot.z or 0), math.floor(now)),
                                    x = spot.x,
                                    y = spot.y,
                                    z = spot.z or 0,
                                    filter = step.filter,
                                    containerName = type(step.target) == "table" and step.target.text or "container",
                                }, now)
                                if beats and type(beats.EmitWorldLootPackFullDelegate) == "function" then
                                    pcall(beats.EmitWorldLootPackFullDelegate, record, delegate,
                                        (type(step.target) == "table" and step.target.text) or "container",
                                        bs.issuerPlayer, now)
                                end
                            elseif beats and type(beats.EmitWorldLootPackFull) == "function" then
                                pcall(beats.EmitWorldLootPackFull, record, bs.issuerPlayer, now)
                            end
                        end
                        if reasonPick == "pack_full" or bs.stepPickedCount >= maxTotal or n == 0 then
                            bs.stepPickedCount = 0
                            bs.currentIndex = (bs.currentIndex or 1) + 1
                            bs.nextStepAt = now + 400
                        else
                            bs.nextStepAt = now + 750
                            return true
                        end
                    end
                end
            end
        elseif kind == "STORE" then
            record.activeBehavior = "BehaviorScript:STORE"
            local pickup = getPickupProvider()
            if pickup and type(pickup.ExecuteStore) == "function" then
                local cell = type(getCell) == "function" and getCell() or nil
                pcall(pickup.ExecuteStore, record, body, step, { cell = cell })
            end
            bs.currentIndex = (bs.currentIndex or 1) + 1
            bs.nextStepAt = now + 450
        else
            record.activeBehavior = "BehaviorScript:" .. kind
            local actions = getActionsProvider()
            if actions then
                local fnMap = {
                    INTERACT = actions.ExecuteInteract,
                    EQUIP = actions.ExecuteEquip,
                    POSTURE = actions.ExecutePosture,
                    ENGAGE = actions.ExecuteEngage,
                    EMOTE = actions.ExecuteEmote,
                    DROP = actions.ExecuteDrop,
                    GIVE = actions.ExecuteGive,
                }
                local fn = fnMap[kind]
                if type(fn) == "function" then
                    pcall(fn, record, body, step, {})
                end
            end
            bs.currentIndex = (bs.currentIndex or 1) + 1
            bs.nextStepAt = now + 450
        end

        if (bs.currentIndex or 1) > #(bs.steps or {}) then
            Runner.Complete(record, body, nil, now)
            return false
        end
        return true
    end
end

return Tick
