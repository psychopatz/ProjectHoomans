-- Unified ActionPlan provider for WORLD_OP (INTERACT), USE_ITEM (EQUIP), POSTURE,
-- VEHICLE, COMBAT_STANCE (ENGAGE), EMOTE, SOCIAL_ACT, TRADE_OP, CONTROL, GIVE, DROP.
-- Routes WORLD_OP lookup via PNC_NearbyResourceLocator + PC_RingCache(128). <= 335 LOC.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode() then return end

local RingCache = require "PsychopatzCore/Collections/PC_RingCache"

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}
PNC.ConvoEngine.ActionPlanProviders = PNC.ConvoEngine.ActionPlanProviders or {}

local Compiler = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptCompiler
    or require "PNC/ConvoEngine/BehaviorScriptCompiler"
local PickupProvider = PNC.ConvoEngine.ActionPlanProviders.Pickup
    or require "PNC/ConvoEngine/ActionPlanProviders/PNC_SemanticActionPlanPickupProvider"

local Provider = PNC.ConvoEngine.ActionPlanProviders.Actions or {}
PNC.ConvoEngine.ActionPlanProviders.Actions = Provider

Provider.VERSION = 2
Provider.MAX_INTERACT_PER_STEP = 8
Provider.InteractCache = Provider.InteractCache or RingCache.NewMap(128)

local function call(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
end

local function lower(v) return string.lower(tostring(v or "")) end

local function listSize(list)
    local sz = call(list, "size")
    if sz ~= nil then return math.max(0, math.floor(tonumber(sz) or 0)) end
    return type(list) == "table" and #list or 0
end

local function listItem(list, idx)
    local it = call(list, "get", idx)
    if it ~= nil then return it end
    return type(list) == "table" and list[idx + 1] or nil
end

local function objectMatchesTarget(obj, targetText)
    if not obj then return false end
    local t = lower(targetText)
    if t == "" then return true end
    local n1, n2, n3 = call(obj, "getObjectName"), call(obj, "getName"), call(obj, "getSpriteName")
    return (n1 and string.find(lower(n1), t, 1, true) ~= nil)
        or (n2 and string.find(lower(n2), t, 1, true) ~= nil)
        or (n3 and string.find(lower(n3), t, 1, true) ~= nil)
end

local function applyObjectOp(obj, body, op)
    if not obj then return false end
    if op == "close" or op == "open" or op == "toggle" then
        local isOpen = call(obj, "IsOpen")
        if isOpen ~= nil then
            if (op == "close" and isOpen == false) or (op == "open" and isOpen == true) then return false end
            if type(obj.ToggleDoor) == "function" then return pcall(obj.ToggleDoor, obj, body) == true end
            if type(obj.ToggleWindow) == "function" then return pcall(obj.ToggleWindow, obj, body) == true end
        end
    end
    if op == "lock" or op == "unlock" then
        if type(obj.setLockedByKey) == "function" then return pcall(obj.setLockedByKey, obj, op == "lock") == true end
    end
    if op == "turn_off" or op == "turn_on" or op == "toggle" then
        local wantOn = (op == "turn_on")
        if type(obj.setActive) == "function" then
            if op == "toggle" then wantOn = not (call(obj, "isActivated") == true) end
            return pcall(obj.setActive, obj, wantOn) == true
        end
        local dd = call(obj, "getDeviceData")
        if dd and type(dd.setIsTurnedOn) == "function" then
            if op == "toggle" then wantOn = not (call(dd, "getIsTurnedOn") == true) end
            return pcall(dd.setIsTurnedOn, dd, wantOn) == true
        end
    end
    return false
end

function Provider.ResetRuntime() Provider.InteractCache:Clear() end

function Provider.ExecuteInteract(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0 end

    local op = tostring(step.op or "toggle")
    if context.targetObject then
        local ok = applyObjectOp(context.targetObject, body, op)
        return ok, ok and "interacted" or "interact_no_change", ok and 1 or 0
    end

    local cell = context.cell or (type(getCell) == "function" and getCell()) or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return false, "world_cell_unavailable", 0 end
    local ax = math.floor(tonumber(call(body, "getX") or record.x) or 0)
    local ay = math.floor(tonumber(call(body, "getY") or record.y) or 0)
    local az = math.floor(tonumber(call(body, "getZ") or record.z) or 0)
    local actorRoom = call(cell:getGridSquare(ax, ay, az), "getRoom")
    local radius = math.max(1, math.min(12, tonumber(step.radius) or 8))
    local targetText = (type(step.target) == "table" and step.target.text) or (type(step.targetRef) == "table" and step.targetRef.text) or ""
    local cacheKey = tostring(ax) .. ":" .. tostring(ay) .. ":" .. tostring(az) .. ":" .. lower(targetText)

    local locator = PNC.NearbyResourceLocator
    if locator and type(locator.FindObject) == "function" then
        local origin = { getX = function() return ax end, getY = function() return ay end, getZ = function() return az end }
        local cand = locator.FindObject(origin, {
            cell = cell, radius = radius, cacheKey = "world_op:" .. lower(targetText),
            accept = function(entry)
                if not entry or not entry.object then return false end
                if step.areaScope and step.areaScope.kind == "room" and actorRoom
                    and entry.square and call(entry.square, "getRoom") ~= actorRoom
                then return false end
                return objectMatchesTarget(entry.object, targetText)
            end,
        })
        if cand and cand.object then
            Provider.InteractCache:Put(cacheKey, { x = cand.x, y = cand.y, z = cand.z, key = cand.key })
            if applyObjectOp(cand.object, body, op) then return true, "interacted", 1 end
        end
        return false, "no_matching_interactable", 0
    end

    local acted = 0
    for dx = -1, 1 do
        for dy = -1, 1 do
            if acted >= Provider.MAX_INTERACT_PER_STEP then break end
            local sq = cell:getGridSquare(ax + dx, ay + dy, az)
            if sq and not (step.areaScope and step.areaScope.kind == "room" and actorRoom and call(sq, "getRoom") ~= actorRoom) then
                local objs = call(sq, "getObjects")
                for i = 0, listSize(objs) - 1 do
                    if acted >= Provider.MAX_INTERACT_PER_STEP then break end
                    local obj = listItem(objs, i)
                    if objectMatchesTarget(obj, targetText) and applyObjectOp(obj, body, op) then acted = acted + 1 end
                end
            end
        end
    end
    return acted > 0, acted > 0 and "interacted" or "no_matching_interactable", acted
end

function Provider.ExecuteEquip(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason end
    if step.unequip == true or step.mode == "unequip" then
        if type(body and body.setPrimaryHandItem) == "function" then pcall(body.setPrimaryHandItem, body, nil) end
        return true, "unequipped"
    end
    local items = call(call(body, "getInventory"), "getItems")
    if not items then return false, "inventory_unavailable" end
    local filter = step.itemFilter or step.filter or "weapon"
    for i = 0, listSize(items) - 1 do
        local item = listItem(items, i)
        if item and PickupProvider.ItemMatchesFilter(item, filter) and type(body.setPrimaryHandItem) == "function" then
            pcall(body.setPrimaryHandItem, body, item)
            return true, "equipped", item
        end
    end
    return false, "equip_item_not_found"
end

function Provider.ExecutePosture(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason end
    local pose = lower(step.pose or "sit")
    local now = PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0
    record.runtime = record.runtime or {}
    local mirrorSit = PNC.BehaviorCompanion and PNC.BehaviorCompanion.Internal and PNC.BehaviorCompanion.Internal.MirrorSit or nil
    if pose == "sit" then
        record.runtime.companionBreakSitUntil = now + 60000
        if mirrorSit and type(mirrorSit.TryStart) == "function" then mirrorSit.TryStart(record, body, nil, 0, nil, nil, false, nil, now) end
        return true, "sitting"
    elseif pose == "stand" then
        record.runtime.companionBreakSitUntil = nil
        if mirrorSit and type(mirrorSit.Stop) == "function" then mirrorSit.Stop(record, body, "script_stand") end
        record.runtime.stealthActive = false
        return true, "standing"
    elseif pose == "sneak" then
        record.runtime.stealthActive = true
        return true, "sneaking"
    elseif pose == "sleep" then
        record.runtime.scriptSleepRequestedAt = now
        return true, "sleep_requested"
    end
    return false, "unsupported_posture"
end

function Provider.ExecuteEngage(record, _body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason end
    local mode = lower(step.mode or "hold_fire")
    local enableAttack = (mode ~= "hold_fire" and mode ~= "retreat")
    local commands = PNC.CompanionCommands
    if commands and type(commands.SetAttackEnabled) == "function" then
        commands.SetAttackEnabled(record, enableAttack, enableAttack and "semantic_weapons_free" or "semantic_hold_fire")
        if PNC.Network and type(PNC.Network.BroadcastRecord) == "function" then
            PNC.Network.BroadcastRecord(record, enableAttack and "companion_command_attack_enable" or "companion_command_attack_none")
        end
    else
        local noneType = tostring(PNC.Const and PNC.Const.ATTACK_TYPE_NONE or "none")
        local autoType = tostring(PNC.Const and PNC.Const.ATTACK_TYPE_AUTO or "auto")
        record.attackType = enableAttack and (record.previousAttackType or autoType) or noneType
    end
    return true, enableAttack and "weapons_free" or (mode == "retreat" and "retreating" or "holding_fire")
end

function Provider.ExecuteEmote(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason end
    local emote = lower(step.emoteID or step.emote or "dance")
    record.runtime = record.runtime or {}
    record.runtime.scriptEmote = { name = emote, startedAt = PNC.Core and type(PNC.Core.Now) == "function" and PNC.Core.Now() or 0 }
    if body and PNC.Animation and type(PNC.Animation.PlayBump) == "function" then pcall(PNC.Animation.PlayBump, body, record, emote) end
    return true, "emoting:" .. emote
end

function Provider.ExecuteDrop(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0 end
    local bodyInv, sq = call(body, "getInventory"), context.square or call(body, "getSquare")
    local items = call(bodyInv, "getItems")
    if not items or not sq then return false, "drop_unavailable", 0 end
    local filter, dropped = step.itemFilter or step.filter or "all", 0
    for i = listSize(items) - 1, 0, -1 do
        if dropped >= 12 then break end
        local item = listItem(items, i)
        if item and PickupProvider.ItemMatchesFilter(item, filter, nil, step.excludeFilter) then
            if type(sq.AddWorldInventoryItem) == "function" then pcall(sq.AddWorldInventoryItem, sq, item, 0.5, 0.5, 0) end
            call(bodyInv, "Remove", item); dropped = dropped + 1
        end
    end
    return dropped > 0, dropped > 0 and "dropped" or "no_matching_items_to_drop", dropped
end

function Provider.ExecuteGive(record, body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason, 0 end
    local bodyInv = call(body, "getInventory")
    local items, targetInv = call(bodyInv, "getItems"), call(context.recipientBody or context.player, "getInventory")
    if not items or not targetInv then return false, "give_unavailable", 0 end
    local filter = step.itemFilter or step.filter or "all"
    local maxCount = (type(step.quantity) == "number" and step.quantity) or ((step.quantity == "all") and 12 or 1)
    local given = 0
    for i = listSize(items) - 1, 0, -1 do
        if given >= maxCount then break end
        local item = listItem(items, i)
        if item and PickupProvider.ItemMatchesFilter(item, filter, nil, step.excludeFilter) and pcall(targetInv.AddItem, targetInv, item) then
            call(bodyInv, "Remove", item); given = given + 1
        end
    end
    return given > 0, given > 0 and "given" or "no_matching_items_to_give", given
end

function Provider.ExecuteVehicle(record, _body, step, context)
    context = type(context) == "table" and context or {}
    local allowed, authReason = Compiler.CanExecuteScript(record, context.player)
    if not allowed then return false, authReason end
    record.runtime = record.runtime or {}
    record.runtime.scriptVehicleOp = { op = lower(step.op or "board"), seat = step.seat }
    return true, "vehicle:" .. lower(step.op or "board")
end

function Provider.ExecuteSocialAct(record, _body, step, _context)
    record.runtime = record.runtime or {}
    record.runtime.lastSocialAct = { actID = tostring(step.actID or "greet"), topic = step.topic }
    return true, "social_act:" .. tostring(step.actID or "greet")
end

function Provider.ExecuteTradeOp(record, _body, step, _context)
    record.runtime = record.runtime or {}
    record.runtime.lastTradeOp = { op = tostring(step.op or "open"), category = step.category }
    return true, "trade_op:" .. tostring(step.op or "open")
end

function Provider.ExecuteControl(record, body, step, context)
    local op = lower(step.op or "cancel")
    local svc = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
    if op == "pause" and svc and type(svc.Pause) == "function" then svc.Pause(record.id, "control_pause")
    elseif op == "resume" and svc and type(svc.Resume) == "function" then svc.Resume(record.id)
    elseif op == "cancel" then
        local runner = PNC.ConvoEngine and PNC.ConvoEngine.BehaviorScriptRunner or nil
        if runner and type(runner.Cancel) == "function" then runner.Cancel(record, body, "player_cancelled", context and context.player) end
    end
    return true, "control:" .. op
end

local DISPATCH_TABLE = {
    WORLD_OP = Provider.ExecuteInteract, INTERACT = Provider.ExecuteInteract,
    USE_ITEM = Provider.ExecuteEquip, EQUIP = Provider.ExecuteEquip,
    POSTURE = Provider.ExecutePosture, VEHICLE = Provider.ExecuteVehicle,
    COMBAT_STANCE = Provider.ExecuteEngage, ENGAGE = Provider.ExecuteEngage,
    EMOTE = Provider.ExecuteEmote, SOCIAL_ACT = Provider.ExecuteSocialAct,
    TRADE_OP = Provider.ExecuteTradeOp, CONTROL = Provider.ExecuteControl,
    DROP = Provider.ExecuteDrop, GIVE = Provider.ExecuteGive,
}

function Provider.Resolve(_plan, step, _record) return { action = step.action } end

function Provider.Start(plan, step, record)
    local rt = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService
        and PNC.ConvoEngine.ActionPlanService.GetRuntimeContext(plan and plan.planID) or {}
    local fn = DISPATCH_TABLE[tostring(step.action or "")]
    if type(fn) ~= "function" then return { failed = true, reason = "unsupported_primitive" } end
    local ok, reason = fn(record, rt.body, type(step.parameters) == "table" and step.parameters or step, rt)
    if ok then return { complete = true, result = { reason = reason } } end
    return { softFail = (step.onFailure == "CONTINUE"), failed = (step.onFailure ~= "CONTINUE"), reason = reason }
end

function Provider.Tick(plan, step, record) return Provider.Start(plan, step, record) end

do
    local okR, resetMod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoRuntimeReset")
    if okR and type(resetMod) == "table" and type(resetMod.Register) == "function" then
        resetMod.Register("ph.action_plan_world_interact_provider", Provider.ResetRuntime)
    end
end

local Service = PNC.ConvoEngine and PNC.ConvoEngine.ActionPlanService or nil
if Service and type(Service.RegisterProvider) == "function" then
    for actionName in pairs(DISPATCH_TABLE) do Service.RegisterProvider(actionName, Provider) end
end

return Provider
