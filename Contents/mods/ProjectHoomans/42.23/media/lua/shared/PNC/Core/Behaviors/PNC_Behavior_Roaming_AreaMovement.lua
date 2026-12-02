-- Goal progression and movement plan for area roaming.

PNC = PNC or {}
PNC.BehaviorRoaming = PNC.BehaviorRoaming or {}

local Roaming = PNC.BehaviorRoaming
local H = Roaming.Internal and Roaming.Internal.AreaMovement
if type(H) ~= "table" then
    return Roaming
end

local Core = H.Core
local Const = H.Const
local Common = H.Common
local ChooseAreaGoal = H.ChooseAreaGoal
local SyncAreaBounds = H.SyncAreaBounds
local AreaStateChanged = H.AreaStateChanged
local HasActivePassage = H.HasActivePassage
local BeginAreaPause = H.BeginAreaPause

local function selectAreaGoal(record, order, state, now, forceAdvance)
    local groupNav = PNC.GroupNavigationService
    if (order.sharedGroupGoal == true or record.factionID or record.factionId)
        and groupNav and type(groupNav.ResolveSharedRoamGoal) == "function"
    then
        if groupNav.ResolveSharedRoamGoal(record, order, state, now, forceAdvance) ~= nil then
            return
        end
    end
    ChooseAreaGoal(record, order, state)
end

function H.Run(record, zombie, order, state, now)
    local reachedDistance = math.max(
        0.1,
        tonumber(order.reachedDistance) or Const.ROAM_REACHED_DISTANCE
    )

    if state.pausePending then
        if HasActivePassage(record) then
            Common.ClearCombatTarget(record, "roam_pause_deferred", zombie)
            Common.MoveRecord(
                record,
                zombie,
                state.goalX,
                state.goalY,
                state.goalZ,
                tostring(order.moveMode or "walk"),
                reachedDistance,
                "roam_area"
            )
            return true
        end
        state.pausePending = nil
        if BeginAreaPause(record, zombie, order, state, now) then
            return true
        end
    end

    if AreaStateChanged(record, order, state) then
        state.waitUntil = nil
        SyncAreaBounds(record, order, state)
        if BeginAreaPause(record, zombie, order, state, now) then
            return true
        end
        selectAreaGoal(record, order, state, now, true)
    elseif state.waitUntil then
        if now < state.waitUntil then
            state.phase = "idle"
            record.activeBehavior = "Roam:area:idle"
            local tasking = PNC.Tasking
            if tasking and tasking.Events and type(tasking.Events.Emit) == "function" then
                local nextAmbientAt = tonumber(state._nextRoamAmbientAt) or 0
                if now >= nextAmbientAt or now < (nextAmbientAt - 30000) then
                    local jitter = ((string.byte(tostring(record.id or "a"), 1) or 0) % 5) * 1000
                    state._nextRoamAmbientAt = now + 6000 + jitter
                    tasking.Events.Emit("AMBIENT_OPPORTUNITY", {
                        record = record,
                        source = "Behavior.RoamArea",
                        cause = "roam_idle",
                    })
                end
            end
            return true
        end
        state.waitUntil = nil
        selectAreaGoal(record, order, state, now, true)
    elseif not state.goalX then
        selectAreaGoal(record, order, state, now, false)
    elseif Core.Distance(record.x, record.y, state.goalX, state.goalY)
        <= reachedDistance
    then
        local paused, deferred = BeginAreaPause(
            record,
            zombie,
            order,
            state,
            now
        )
        if paused then return true end
        if deferred then
            Common.ClearCombatTarget(record, "roam_pause_deferred", zombie)
            Common.MoveRecord(
                record,
                zombie,
                state.goalX,
                state.goalY,
                state.goalZ,
                tostring(order.moveMode or "walk"),
                reachedDistance,
                "roam_area"
            )
            return true
        end
        selectAreaGoal(record, order, state, now, true)
    end

    Common.ClearCombatTarget(record, "roaming")
    Common.MoveRecord(
        record,
        zombie,
        state.goalX,
        state.goalY,
        state.goalZ,
        tostring(order.moveMode or "walk"),
        reachedDistance,
        "roam_area"
    )
    return true
end

return Roaming
