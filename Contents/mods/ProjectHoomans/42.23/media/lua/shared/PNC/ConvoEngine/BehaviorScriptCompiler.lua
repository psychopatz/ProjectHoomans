-- Modular 12-Primitive Behavior Script Compiler for ConvoEngine.
-- Compiles single/chained natural-language commands into ordered ActionPlan steps.
-- Strictly gated to controllable NPCs + DialogueFlow compliance gate. <= 340 LOC.

PNC = PNC or {}
PNC.ConvoEngine = PNC.ConvoEngine or {}

local Compiler = PNC.ConvoEngine.BehaviorScriptCompiler or {}
PNC.ConvoEngine.BehaviorScriptCompiler = Compiler

Compiler.VERSION = 3
Compiler.MAX_STEPS = 12
Compiler.ActionCompilers = Compiler.ActionCompilers or {}
Compiler.PRIMITIVES = {
    "MOVE", "HOLD", "TRANSFER", "USE_ITEM", "WORLD_OP", "POSTURE",
    "VEHICLE", "COMBAT_STANCE", "EMOTE", "SOCIAL_ACT", "TRADE_OP", "CONTROL",
}

local CANCEL_PHRASES = {
    ["okay thats enough"] = true, ["ok thats enough"] = true,
    ["thats enough"] = true, ["that is enough"] = true, ["enough"] = true,
    ["stop"] = true, ["stop that"] = true, ["stop it"] = true,
    ["cancel"] = true, ["cancel that"] = true, ["abort"] = true,
    ["never mind"] = true, ["nevermind"] = true, ["nvm"] = true,
    ["forget it"] = true, ["leave it"] = true, ["stand down"] = true,
}

local COMPLIANCE_OUTCOMES = {
    {
        id = "REFUSE_DANGER", baseWeight = 20, hardLock = true,
        gates = { { field = "hasDanger", value = true } },
    },
    {
        id = "REFUSE_NEED", baseWeight = 15, hardLock = true,
        gates = { { field = "hasCriticalNeed", value = true } },
    },
    { id = "COMPLY_GRUDGINGLY", baseWeight = 28, pad = { v = -0.8, a = 0.2 }, standing = { approval = -0.4 }, urgency = { exhausted = 20, hungry = 20 } },
    { id = "COMPLY_WILLINGLY", baseWeight = 55, pad = { v = 1.2, d = 0.2 }, standing = { approval = 0.9, respect = 0.4, familiarity = 0.2 } },
}

local function safeCall(obj, m, ...)
    local fn = obj and obj[m]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, obj, ...)
    return ok and v or nil
end

function Compiler.IsCancelPhrase(rawText)
    local s = string.lower(tostring(rawText or "")):gsub("['’`]", ""):gsub("[^%w%s]", " "):gsub("%s+", " ")
    s = (s:gsub("^%s+", ""):gsub("%s+$", ""))
    return CANCEL_PHRASES[s] == true
end

function Compiler.ResolvePlayerRoomContext(player)
    if not player then return nil end
    local sq = safeCall(player, "getCurrentSquare") or safeCall(player, "getSquare")
    if not sq then return nil end
    local room = safeCall(sq, "getRoom")
    local roomName = room and safeCall(room, "getName") or nil
    roomName = (type(roomName) == "string" and roomName ~= "") and string.lower(roomName) or nil
    return {
        roomName = roomName,
        roomX = math.floor(tonumber(safeCall(sq, "getX") or safeCall(player, "getX")) or 0),
        roomY = math.floor(tonumber(safeCall(sq, "getY") or safeCall(player, "getY")) or 0),
        roomZ = math.floor(tonumber(safeCall(sq, "getZ") or safeCall(player, "getZ")) or 0),
    }
end

local Actions = require "PNC/ConvoEngine/BehaviorScriptCompiler_Actions"
local Describe = require "PNC/ConvoEngine/BehaviorScriptCompiler_Describe"
local Preconditions = require "PNC/ConvoEngine/BehaviorScriptCompiler_Preconditions"

function Compiler.EvaluatePreconditions(record, plan, body, options)
    return Preconditions.Evaluate(record, plan, body, options)
end

function Compiler.CanExecuteScript(record, player)
    if type(record) ~= "table" or record.alive == false then return false, "actor_unavailable" end
    local tc = string.lower(tostring(record.tacticalClass or ""))
    if tc == "hostile" or record.isHostile == true then return false, "colonist_control_required" end
    if PNC.Types and type(PNC.Types.IsColonist) == "function" and PNC.Types.IsColonist(record) == true then
        return true, "colonist"
    end
    if tc == "colonist" or record.colonist == true or record.recruited == true then return true, "colonist" end
    if player then
        local oid = player.getOnlineID and tostring(player:getOnlineID()) or nil
        local uname = player.getUsername and tostring(player:getUsername()) or nil
        if (oid and record.ownerOnlineID ~= nil and tostring(record.ownerOnlineID) == oid)
            or (uname and record.ownerUsername ~= nil and tostring(record.ownerUsername) == uname)
        then
            return true, "player_owned"
        end
    end
    return false, "colonist_control_required"
end

function Compiler.RegisterActionCompiler(actionID, fn)
    local key = string.upper(tostring(actionID or ""))
    if key == "" or type(fn) ~= "function" then return false end
    Compiler.ActionCompilers[key] = fn
    return true
end

Actions.RegisterDefaults(Compiler)

local function sameMoveTarget(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if a.primitive ~= "MOVE" or b.primitive ~= "MOVE" then return false end
    local ta, tb = a.target, b.target
    if type(ta) ~= "table" or type(tb) ~= "table" then return false end
    if ta.kind and tb.kind and ta.kind ~= "object" and ta.kind == tb.kind
        and (not ta.text or not tb.text or ta.text == tb.text)
    then
        return true
    end
    return ta.text ~= nil and ta.text == tb.text
end

function Compiler.EvaluateCompliance(record, plan, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local evalCtx = {}
    for k, v in pairs(ctx) do evalCtx[k] = v end
    local rt = type(record) == "table" and type(record.runtime) == "table" and record.runtime or {}
    local needs = type(record) == "table" and type(record.needs) == "table" and record.needs or {}
    if evalCtx.inCombat == nil then evalCtx.inCombat = (rt.target ~= nil or rt.combatTarget ~= nil or rt.attackAction ~= nil) end
    if evalCtx.injured == nil and type(record) == "table" then evalCtx.injured = (record.injured == true or (tonumber(record.health) or 100) < 40) end
    if evalCtx.hungry == nil and tonumber(needs.hunger) then evalCtx.hungry = tonumber(needs.hunger) >= 0.8 end
    if evalCtx.exhausted == nil and tonumber(needs.fatigue) then evalCtx.exhausted = tonumber(needs.fatigue) >= 0.85 end
    local st1 = type(plan) == "table" and type(plan.steps) == "table" and plan.steps[1] or nil
    if st1 and (st1.primitive == "COMBAT_STANCE" or st1.primitive == "CONTROL") then
        evalCtx.inCombat, evalCtx.inImmediateDanger, evalCtx.threatLevel = false, false, 0
    end
    evalCtx.hasDanger = (evalCtx.inImmediateDanger == true or evalCtx.inCombat == true or (tonumber(evalCtx.threatLevel) or 0) >= 0.7)
    evalCtx.hasCriticalNeed = (evalCtx.injured == true or evalCtx.speakerInjured == true or evalCtx.exhausted == true or evalCtx.hungry == true or (tonumber(evalCtx.padV) or 0) <= -55)
    local flow = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not flow then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        if ok and type(mod) == "table" then flow = mod end
    end
    local chosenID, diag = "COMPLY_WILLINGLY", nil
    if flow and type(flow.ResolveUtilityOutcome) == "function" then
        local picked, d = flow.ResolveUtilityOutcome(COMPLIANCE_OUTCOMES, evalCtx, ctx.seed)
        if type(picked) == "table" and picked.id then chosenID, diag = picked.id, d end
    elseif evalCtx.inImmediateDanger or evalCtx.inCombat or (tonumber(evalCtx.threatLevel) or 0) >= 0.7 then
        chosenID = "REFUSE_DANGER"
    elseif evalCtx.injured or evalCtx.exhausted then
        chosenID = "REFUSE_NEED"
    elseif (tonumber(evalCtx.padV) or 0) <= -20 then
        chosenID = "COMPLY_GRUDGINGLY"
    end
    local accepted = (chosenID == "COMPLY_WILLINGLY" or chosenID == "COMPLY_GRUDGINGLY")
    return { outcome = chosenID, accepted = accepted, grudging = (chosenID == "COMPLY_GRUDGINGLY"), reason = accepted and nil or string.lower(chosenID), diagnostics = diag }
end

function Compiler.CompileIRList(irList, record, player)
    local allowed, authReason = Compiler.CanExecuteScript(record, player)
    if not allowed then return nil, authReason end
    if type(irList) ~= "table" or #irList == 0 then return nil, "empty_script" end

    local steps = {}
    for i = 1, #irList do
        local ir = irList[i]
        local action = type(ir) == "table" and string.upper(tostring(ir.action or "")) or ""
        local fn = Compiler.ActionCompilers[action]
        if fn then
            local compiled = fn(ir)
            if type(compiled) == "table" then
                for j = 1, #compiled do
                    if #steps >= Compiler.MAX_STEPS then break end
                    local st = compiled[j]
                    if not sameMoveTarget(steps[#steps], st) then
                        st.stepIndex = #steps + 1
                        st.sourceAction = action
                        steps[#steps + 1] = st
                    end
                end
            end
        end
    end
    if #steps == 0 then return nil, "no_compilable_steps" end
    for idx = 1, #steps do
        steps[idx].stepIndex = idx
        if steps[idx].primitive == "TRANSFER" and idx < #steps and steps[idx].onFailure == nil then
            steps[idx].onFailure = "CONTINUE"
        end
    end
    return { version = Compiler.VERSION, authorized = true, authKind = authReason, actorId = tostring(record.id), steps = steps, stepCount = #steps }, nil
end

function Compiler.ResolvePlayerSeatContext(player, options)
    options = type(options) == "table" and options or {}
    if type(options.nearbySeat) == "table" and options.nearbySeat.seatType then return options.nearbySeat end
    if not player then return nil end
    local resolver = PNC.ConvoEngine and PNC.ConvoEngine.WorldTargetResolver or nil
    if resolver and type(resolver.FindNearbySeat) == "function" then
        return resolver.FindNearbySeat(player, { radius = options.seatRadius or 5, cell = options.cell })
    end
    return nil
end

function Compiler.DescribePlan(plan) return Describe.DescribePlan(plan) end

local function enrichOpenEndedWaitSteps(plan, player, playerRoom, options)
    if type(plan) ~= "table" or type(plan.steps) ~= "table" then return end
    local expanded, changed = {}, false
    for i = 1, #plan.steps do
        local st, prev = plan.steps[i], plan.steps[i - 1]
        local isOpenWait = (st.kind == "WAIT" and (not prev or prev.kind ~= "MOVE_TO") and not st.target and not st.anchor)
        if isOpenWait then
            local seat = Compiler.ResolvePlayerSeatContext(player, options)
            if seat and seat.seatType and (#expanded + 3 <= Compiler.MAX_STEPS) then
                changed = true
                expanded[#expanded + 1] = { primitive = "MOVE", kind = "MOVE_TO", targetKind = "object", autoSeat = true, sourceAction = st.sourceAction, target = { kind = "seat", text = seat.seatType, x = seat.x, y = seat.y, z = seat.z, resourceKey = seat.resourceKey } }
                expanded[#expanded + 1] = { primitive = "POSTURE", kind = "POSTURE", pose = "sit", autoSeat = true, sourceAction = st.sourceAction, seat = { kind = "seat", seatType = seat.seatType, x = seat.x, y = seat.y, z = seat.z, resourceKey = seat.resourceKey }, seatTarget = { kind = "seat", seatType = seat.seatType, x = seat.x, y = seat.y, z = seat.z } }
                expanded[#expanded + 1] = { primitive = "HOLD", kind = "WAIT", mode = "wait", autoSeat = true, sourceAction = st.sourceAction, anchor = { x = seat.x, y = seat.y, z = seat.z, seatType = seat.seatType, resourceKey = seat.resourceKey } }
            else
                if playerRoom then st.anchor = { x = playerRoom.roomX, y = playerRoom.roomY, z = playerRoom.roomZ, room = playerRoom.roomName } end
                expanded[#expanded + 1] = st
            end
        else
            expanded[#expanded + 1] = st
        end
    end
    if changed then
        for idx = 1, #expanded do expanded[idx].stepIndex = idx end
        plan.steps, plan.stepCount = expanded, #expanded
    end
end

local function groundAreaScopes(plan, playerRoom)
    if not playerRoom then return end
    for i = 1, #plan.steps do
        local st = plan.steps[i]
        local scope = st.areaScope
        if type(scope) == "table" and (scope.kind == "room" or scope.kind == "area" or scope.kind == "building")
            and (scope.currentOnly == true or scope.room == "room" or scope.room == "place"
                or scope.room == "area" or scope.room == "house" or scope.room == "building"
                or scope.label == "here" or scope.label == "right here" or scope.label == "around here")
        then
            local isBroad = (scope.room == "place" or scope.room == "house" or scope.room == "building"
                or scope.label == "here" or scope.label == "right here" or scope.label == "around here")
            if isBroad then
                scope.kind = playerRoom.roomName and "building" or "area"
                scope.room, scope.currentOnly = scope.kind, true
            elseif playerRoom.roomName and (scope.room == "room" or scope.room == "area" or scope.room == nil) then
                scope.kind, scope.room, scope.currentOnly = "room", playerRoom.roomName, true
            end
            scope.roomX, scope.roomY, scope.roomZ = playerRoom.roomX, playerRoom.roomY, playerRoom.roomZ
            if st.kind == "PICKUP" then st.includeContainers = true end
        elseif st.kind == "PICKUP" and scope == nil and not st.target then
            st.areaScope = { kind = playerRoom.roomName and "building" or "area", room = playerRoom.roomName and "building" or "area", currentOnly = true, roomX = playerRoom.roomX, roomY = playerRoom.roomY, roomZ = playerRoom.roomZ }
            st.includeContainers = true
        end
    end
end

function Compiler.CompileFromText(rawText, record, player, options)
    local allowed, authReason = Compiler.CanExecuteScript(record, player)
    if not allowed then return nil, authReason end
    if Compiler.IsCancelPhrase(rawText) then
        return { version = Compiler.VERSION, authorized = true, isCancel = true, actorId = tostring(record.id), steps = {}, stepCount = 0, rawText = rawText }, nil
    end
    local sem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    local splitter = sem and sem.ClauseSplitter or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticClauseSplitter"
    local parser = sem and sem.Parser or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
    local parsed = splitter.ParseScript(rawText, parser, options)
    local plan, err = Compiler.CompileIRList(parsed.steps, record, player)
    if not plan then return nil, err end
    local playerRoom = Compiler.ResolvePlayerRoomContext(player)
    groundAreaScopes(plan, playerRoom)
    enrichOpenEndedWaitSteps(plan, player, playerRoom, options)
    plan.rawText, plan.audienceScope, plan.isChained = rawText, parsed.audienceScope, parsed.isChained
    plan.selfCorrected = parsed.selfCorrected == true
    plan.summary = Compiler.DescribePlan(plan)
    return plan, nil
end

return Compiler
